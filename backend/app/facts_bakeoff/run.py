"""Running the bake-off: every menu to every chosen model, one at a time.

Requests go out one after another, so the seconds measured are a model's
own and not a queue's. Each one ends as a :class:`RequestRecord`:
``answered`` (the provider replied 200; the reply may still be unreadable),
``failed`` (an error; its dishes count as missing) or ``not_sent``.

A model's run stops early, leaving the rest ``not_sent``, when:

* its key is not in the environment (nothing is sent at all);
* the spending guard says no (:class:`~app.facts_bakeoff.cost.Budget`,
  ``--max-usd``): the guard asks with a deliberately high guess of the next
  request (twice the estimated input, and the whole output cap), so the
  limit is not passed even when a model thinks far more than expected;
* the provider has had every request it may get, over every run
  (:class:`~app.facts_bakeoff.request_cap.RequestCap`, ``--max-requests``);
* :data:`FAILURES_IN_A_ROW` requests failed one after another: a wrong
  model id or a refused key fails the same way every time.

A request whose bill is unknown (a timeout, a network error, a reply with
no token count) costs nothing in the report, which says so, but the guard
counts its high guess as spent.
"""

import json
from collections.abc import Callable, Mapping
from dataclasses import dataclass, field
from typing import Any, Final

import httpx

from app.facts_bakeoff.cost import Budget, Estimate
from app.facts_bakeoff.dishes import MenuRequest
from app.facts_bakeoff.request_cap import RequestCapReached
from app.facts_model.cost import estimate_tokens, request_usd
from app.facts_model.parse import MISSING, DishAnswer, parse_reply
from app.facts_model.prices import ModelEntry
from app.facts_model.prompt import user_message
from app.facts_model.providers import (
    MissingSecret,
    RequestSettings,
    build_body,
    destination,
    send,
)
from app.facts_model.schema import Schema

FAILURES_IN_A_ROW: Final = 3
"""Failed requests, one after another, that stop a model's run."""


@dataclass(frozen=True)
class RunOptions:
    """The settings of a run that are the same for every model."""

    max_output_tokens: int
    """The output cap of a request, thinking included."""

    timeout: float
    """Seconds a request may take."""

    output_tokens_per_dish: int
    """The output guessed per dish, for the dry run's estimate only."""


@dataclass(frozen=True)
class RequestRecord:
    """How one request to one model ended."""

    menu_id: str
    part: int
    parts: int
    dishes: int
    state: str
    """``answered``, ``failed`` or ``not_sent``."""

    stop: str | None = None
    """The reply's stop: ``complete``, ``truncated``, ``refused``, ..."""

    problem: str | None = None
    """Why an answered reply could not be read as a list of dishes."""

    error: str | None = None
    """A failed request's error line."""

    fenced: bool = False
    unexpected: int = 0
    input_tokens: int = 0
    output_tokens: int = 0
    thinking_tokens: int | None = None
    usage_reported: bool = False
    usd: float = 0.0
    seconds: float | None = None
    attempts: int = 0


@dataclass
class ModelRun:
    """Everything one model did in a run."""

    entry: ModelEntry
    effort: str | None
    """The thinking or reasoning level sent; ``None`` sent none."""

    requests: list[RequestRecord] = field(default_factory=list)
    answers: dict[str, DishAnswer] = field(default_factory=dict)
    """One answer per dish of every request that was sent, by dish id."""

    not_sent: list[str] = field(default_factory=list)
    """The dishes of the requests that were not sent."""

    halted: str | None = None
    """Why the run stopped early, in words; ``None`` when it did not."""


def body_for(
    entry: ModelEntry,
    effort: str | None,
    request: MenuRequest,
    schema: Schema,
    system: str,
    options: RunOptions,
) -> dict[str, Any]:
    """The JSON body of ``request`` for ``entry``."""
    ask = RequestSettings(effort=effort, max_output_tokens=options.max_output_tokens)
    return build_body(entry, system, user_message(request.numbered()), schema, ask)


def estimate(
    entry: ModelEntry, body: dict[str, Any], dishes: int, options: RunOptions
) -> Estimate:
    """A guess at a request from its body: everything in the body is input
    (the instructions, the dishes, any schema)."""
    input_tokens = estimate_tokens(json.dumps(body, ensure_ascii=False))
    output_tokens = dishes * options.output_tokens_per_dish
    return Estimate(
        input_tokens, output_tokens, request_usd(entry, input_tokens, output_tokens)
    )


def guard_usd(entry: ModelEntry, body: dict[str, Any], options: RunOptions) -> float:
    """The high guess the spending guard asks with: twice the estimated
    input and the whole output cap."""
    input_tokens = 2 * estimate_tokens(json.dumps(body, ensure_ascii=False))
    return request_usd(entry, input_tokens, options.max_output_tokens)


def _skip(run: ModelRun, request: MenuRequest) -> None:
    run.requests.append(
        RequestRecord(
            request.menu_id,
            request.part,
            request.parts,
            len(request.dishes),
            "not_sent",
        )
    )
    run.not_sent.extend(dish.id for dish in request.dishes)


def run_model(
    entry: ModelEntry,
    effort: str | None,
    requests: list[MenuRequest],
    schema: Schema,
    system: str,
    *,
    client: httpx.Client,
    env: Mapping[str, str],
    budget: Budget,
    options: RunOptions,
    sleep: Callable[[float], None],
    clock: Callable[[], float],
    progress: Callable[[str], None] = lambda line: None,
) -> ModelRun:
    """Sends ``requests`` to ``entry`` in order and reads every reply."""
    run = ModelRun(entry=entry, effort=effort)
    try:
        destination(entry, env)
    except MissingSecret as missing:
        run.halted = str(missing)
    failures = 0
    for number, request in enumerate(requests, start=1):
        body = body_for(entry, effort, request, schema, system, options)
        guard = guard_usd(entry, body, options)
        if run.halted is None and not budget.allows(guard):
            run.halted = (
                f"the spending limit of ${budget.max_usd:.2f} would be passed "
                f"(${budget.spent:.4f} spent)"
            )
        if run.halted is not None:
            _skip(run, request)
            continue
        try:
            outcome = send(
                client,
                entry,
                body,
                env,
                timeout=options.timeout,
                sleep=sleep,
                clock=clock,
            )
        except RequestCapReached as reached:
            # Refused before it left, or before a retry of an attempt the
            # provider had turned away: either way there is no answer.
            run.halted = str(reached)
            _skip(run, request)
            continue
        ids = request.local_ids()
        common = (request.menu_id, request.part, request.parts, len(request.dishes))
        if outcome.reply is None:
            failures += 1
            error = outcome.error or "failed"
            if error.startswith("network"):
                budget.spend(guard)
            run.requests.append(
                RequestRecord(
                    *common,
                    "failed",
                    error=error,
                    seconds=outcome.seconds,
                    attempts=outcome.attempts,
                )
            )
            run.answers.update({real: MISSING for real in ids.values()})
            progress(f"{entry.name}: request {number}/{len(requests)} failed")
            if failures >= FAILURES_IN_A_ROW:
                run.halted = f"{failures} requests in a row failed"
            continue
        failures = 0
        reply = outcome.reply
        cost = request_usd(entry, reply.input_tokens, reply.output_tokens)
        budget.spend(cost if reply.usage_reported else guard)
        parsed = parse_reply(reply.text, list(ids), schema)
        run.answers.update(
            {ids[local]: answer for local, answer in parsed.answers.items()}
        )
        run.requests.append(
            RequestRecord(
                *common,
                "answered",
                stop=reply.stop,
                problem=parsed.problem,
                fenced=parsed.fenced,
                unexpected=parsed.unexpected,
                input_tokens=reply.input_tokens,
                output_tokens=reply.output_tokens,
                thinking_tokens=reply.thinking_tokens,
                usage_reported=reply.usage_reported,
                usd=cost,
                seconds=outcome.seconds,
                attempts=outcome.attempts,
            )
        )
        progress(
            f"{entry.name}: request {number}/{len(requests)} answered, "
            f"${budget.spent:.4f} spent so far"
        )
    return run
