"""Reading dishes into fact records with a paid model (D64).

:class:`FactsExtractor` is the seam ``app.services.facts`` reads menus
through: dishes in, validated records out. :class:`ModelExtractor` is its one
implementation, over the model ``FACTS_MODEL`` names in the price table;
nothing here or anywhere else names one.

**One menu** goes out in batches of ``FACTS_BATCH_DISHES`` dishes, at most
``FACTS_MAX_CONCURRENT_REQUESTS`` at once, each carrying the same
instructions and schema (:mod:`app.facts_model`, what the bake-off
measures). A dish is sent as the text Keton reads (category, name,
description, options) under a short id of the batch's own, ``d1`` to ``dN``:
no dish id, install id, venue name, address or place is ever in a request.

**Every record is checked.** An answer counts only for an id the batch asked
about, exactly once. :func:`app.facts.repair.repair` mends what has one
careful reading, :func:`app.facts.reading.as_kept` then corrects it from the
menu's own words, reads its bread by the owner's rule (D80), adds what such a
dish usually hides (D77) and asks about what the model was not sure of (D90), and
the record counts only when
:func:`app.facts.repair.answer_errors` then finds nothing wrong with it.
Dishes with no such answer are asked for once more, in one retry batch; a
dish that fails there too is given up on.

**Every request is paid for first.** The most it can cost is held from the
month's budget (:class:`app.services.facts_budget.SpendCap`) before it is
sent and settled to the bill after. A request that may have been billed and
says nothing of it keeps its hold.

**The instructions can be kept by the provider** between requests, at a tenth
of their price (prompt caching, ``FACTS_CACHE_INSTRUCTIONS``, off). What is kept
is there only once a request that carries it has begun to be answered, and the
requests of a menu leave together, so a menu of several first sends one that
carries no dish and asks for one token. When that does not work, the menu is
read as if nothing could be kept.

**What is not logged.** A log line holds counts, a status number and error
type names. A provider's own error text can quote the request, so it is
dropped, and a key reaches one header and nothing else. A price-table
address may carry an account's id in its path, so httpx's own request line
is cut to the host (:class:`_HostOnly`).
"""

import asyncio
import hashlib
import json
import logging
import os
import time
from collections.abc import (
    Awaitable,
    Callable,
    Collection,
    Iterator,
    Mapping,
    Sequence,
)
from dataclasses import dataclass, field
from typing import Any, Final, Literal, Protocol

import httpx

from app.config import Settings
from app.facts.menu_words import MenuLine
from app.facts.reading import READING_FINGERPRINT, as_kept
from app.facts.repair import answer_errors, repair
from app.facts_model.cost import (
    BYTES_PER_TOKEN,
    ceiling_usd,
    estimate_tokens,
    request_usd,
)
from app.facts_model.parse import parse_reply
from app.facts_model.prices import ModelEntry, PriceTableError, load_prices
from app.facts_model.prompt import system_prompt, user_message
from app.facts_model.providers import (
    BUSY_STATUSES,
    MissingSecret,
    Outcome,
    RequestSettings,
    build_body,
    can_sign,
    retry_delay,
    send_once,
)
from app.facts_model.schema import load_schema
from app.keto.text_menu import scrub_lone_surrogates
from app.model.dish_input import KetonDishInput
from app.model.dish_text import dish_text
from app.services.facts_budget import SpendCap
from app.services.metrics import FactsRequestOutcome, Metrics

logger = logging.getLogger("ketoclub.facts")

FACTS_BATCH_DISHES: Final = 25
"""Dishes in one request. Every request carries the instructions again (about
7,600 tokens), so fewer dishes cost more a dish; more take longer, and a reply
cut off at :data:`FACTS_MAX_OUTPUT_TOKENS` loses them all. A guess until the
chosen model is measured, like the two below."""

FACTS_CACHE_INSTRUCTIONS: Final = False
"""Whether to ask the provider to keep the instructions, when the price table
has the prices of that. Off until a real request has shown that it works
together with the schema (``tools/facts_server_check.py --cache``)."""

CACHE_SECONDS: Final = 270.0
"""How long kept instructions are taken to be there after the start of the last
request that used them: a little under the provider's five minutes."""

WARM_UP_SECONDS: Final = 15.0
"""The longest a menu waits for its instructions to be kept."""

WARM_UP_TEXT: Final = "warmup"
"""What the request that has them kept says in place of dishes."""

FACTS_MAX_OUTPUT_TOKENS: Final = 16_000
"""The output cap of one request, thinking included. All of it is held from
the month's budget while the request runs."""

FACTS_MAX_CONCURRENT_REQUESTS: Final = 6
"""Requests to the model at once, across the server."""

MAX_BATCH_CHARS: Final = 40_000
"""The most dish text one request carries, whatever the number of dishes: it
bounds what a request is held at, and keeps it under the prompt length past
which a provider charges more a token than the price table says."""

TOKENS_PER_DISH: Final = 280
"""A guess of the output of one dish, for :attr:`Plan.expected_usd` only."""

MIN_REQUEST_SECONDS: Final = 5.0
"""A request is not started with less time than this left: it would be paid
for and thrown away."""

FactsRecord = dict[str, Any]
"""One dish's record, as the wire and the cache hold it."""

FactsFailure = Literal["budgetSpent", "timeout", "badResponse", "internalError"]
"""Why no dish at all was read."""


@dataclass(frozen=True, slots=True)
class Extraction:
    """What became of the dishes an extractor was given. A dish in neither
    :attr:`records` nor :attr:`given_up` is worth asking about another time:
    no time, money or connection was left for it."""

    records: dict[str, FactsRecord] = field(default_factory=dict)
    """The valid records, by dish id."""

    unsure: dict[str, tuple[str, ...]] = field(default_factory=dict)
    """What the model said it had to guess in one of :attr:`records` (D90), by
    dish id; a dish with no doubt is not in it. The records already ask about
    it where that changes an answer: this is kept to be counted."""

    given_up: frozenset[str] = frozenset()
    """The dishes the model was asked about twice and gave no valid record
    for."""

    failure: FactsFailure | None = None
    """Set exactly when :attr:`records` is empty."""


@dataclass(frozen=True, slots=True)
class Plan:
    """What reading one menu would send, worked out without sending it."""

    requests: int
    """Requests when every one is answered well."""

    most_requests: int
    """With the retry."""

    expected_usd: float
    """A rough guess."""

    most_usd: float
    """A bound: every request at the most it can cost."""


class FactsExtractor(Protocol):
    """Something that reads dishes into fact records."""

    @property
    def name(self) -> str:
        """The extractor's id, the reply's ``model``."""
        ...

    @property
    def company(self) -> str:
        """Who receives the dish text (#812)."""
        ...

    @property
    def fingerprint(self) -> str:
        """Changes when the same dish could be answered differently: the
        model, its settings, the instructions or the schema."""
        ...

    @property
    def ready(self) -> bool:
        """Whether it has what it needs to be asked (a key, or none)."""
        ...

    def plan(self, dishes: Sequence[tuple[str, KetonDishInput]]) -> Plan:
        """What :meth:`extract` would send for ``dishes`` and could cost."""
        ...

    async def extract(
        self,
        dishes: Sequence[tuple[str, KetonDishInput]],
        *,
        deadline: float,
        may_use_kept: bool = False,
    ) -> Extraction:
        """Reads ``dishes`` (id and input, each id once) and answers by
        ``deadline``, a ``time.monotonic`` moment. ``may_use_kept``: the money
        kept for people with a pass may pay for it (D105)."""
        ...


Ask = Sequence[tuple[str, KetonDishInput]]


@dataclass(slots=True)
class _Asked:
    """How one batch ended."""

    records: dict[str, FactsRecord] = field(default_factory=dict)
    unsure: dict[str, tuple[str, ...]] = field(default_factory=dict)
    refused: list[str] = field(default_factory=list)
    """Dishes the model answered badly, or left out of its answer."""
    lost: list[str] = field(default_factory=list)
    """Dishes that got no answer at all."""
    failure: FactsFailure | None = None
    again: bool = True
    """Whether asking for the same dishes now could help."""
    wait: float = 0.0
    """Seconds the provider wants before it is asked again."""


class _HostOnly(logging.Filter):
    """Leaves only the host of the addresses it holds in httpx's request
    line."""

    def __init__(self) -> None:
        super().__init__()
        self.hosts: set[str] = set()

    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.args, tuple):
            record.args = tuple(
                arg.copy_with(path="/", query=None)
                if isinstance(arg, httpx.URL) and arg.host in self.hosts
                else arg
                for arg in record.args
            )
        return True


_HOST_ONLY: Final = _HostOnly()
logging.getLogger("httpx").addFilter(_HOST_ONLY)


class ModelExtractor:
    """:class:`FactsExtractor` over one entry of the price table (module
    docstring)."""

    def __init__(
        self,
        entry: ModelEntry,
        cap: SpendCap,
        client: Callable[[], httpx.AsyncClient],
        *,
        batch_dishes: int,
        max_output_tokens: int,
        max_concurrent: int,
        cache_instructions: bool = False,
        metrics: Metrics | None = None,
        env: Mapping[str, str] | None = None,
        sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
    ) -> None:
        """``client`` finds the app's HTTP client, which its lifespan makes;
        ``env`` (the process's environment by default) is read for the key
        at each request."""
        self._entry = entry
        self._cap = cap
        self._client = client
        self._batch_dishes = batch_dishes
        self._max_output = max_output_tokens
        self._slots = asyncio.Semaphore(max_concurrent)
        self._cache = cache_instructions and entry.caches
        self._kept_until = 0.0
        self._warming = asyncio.Lock()
        self._metrics = metrics if metrics is not None else Metrics()
        self._env = os.environ if env is None else env
        self._sleep = sleep
        self._system = system_prompt()
        self._schema = load_schema()
        _HOST_ONLY.hosts.add(httpx.URL(entry.base_url).host)

    @property
    def name(self) -> str:
        return self._entry.name

    @property
    def company(self) -> str:
        return self._entry.company

    @property
    def fingerprint(self) -> str:
        """The sha256 of a request with no dishes in it and of what the server
        does with its answers (D77, D80). The output cap is
        left out: it decides whether an answer fits, not what it says."""
        body = self._body("", max_output=0)
        text = json.dumps(body, ensure_ascii=False, sort_keys=True)
        return hashlib.sha256((text + READING_FINGERPRINT).encode("utf-8")).hexdigest()

    @property
    def ready(self) -> bool:
        return can_sign(self._entry, self._env)

    def _body(
        self, user: str, *, max_output: int, cached: bool = False
    ) -> dict[str, Any]:
        ask = RequestSettings(
            effort=self._entry.effort,
            max_output_tokens=max_output,
            cache_system=cached,
        )
        return build_body(self._entry, self._system, user, self._schema, ask)

    def plan(self, dishes: Ask) -> Plan:
        batches = list(self._batches(dishes))
        if not batches:
            return Plan(0, 0, 0.0, 0.0)
        costs = [self._cost(batch) for batch in batches]
        # The retry is one request, at worst of the longest dishes.
        longest = sorted(dishes, key=lambda d: len(dish_text(d[1])), reverse=True)
        retry = self._cost(next(self._batches(longest)))[1]
        requests = len(batches)
        expected = sum(cost for cost, _ in costs)
        most = sum(cost for _, cost in costs) + retry
        if self._cache and requests > 1:
            body = self._body(WARM_UP_TEXT, max_output=1, cached=True)
            warm = ceiling_usd(self._entry, body, 1, cached=True)
            requests += 1
            expected += warm / BYTES_PER_TOKEN
            most += warm
        return Plan(requests, requests + 1, expected, most)

    def _cost(self, batch: Ask) -> tuple[float, float]:
        """The expected and the most of one batch."""
        numbered = [(f"d{n}", dish) for n, (_, dish) in enumerate(batch, start=1)]
        body = self._body(
            user_message(numbered), max_output=self._max_output, cached=self._cache
        )
        tokens = estimate_tokens(json.dumps(body, ensure_ascii=False))
        kept = estimate_tokens(self._system) if self._cache else 0
        output = min(self._max_output, len(batch) * TOKENS_PER_DISH)
        return (
            request_usd(self._entry, tokens, output, cache_read_tokens=kept),
            ceiling_usd(self._entry, body, self._max_output, cached=self._cache),
        )

    async def extract(
        self, dishes: Ask, *, deadline: float, may_use_kept: bool = False
    ) -> Extraction:
        batches = list(self._batches(dishes))
        if self._cache and len(batches) > 1:
            await self._warm_up(deadline, may_use_kept)
        first = await asyncio.gather(
            *(self._ask(b, deadline, may_use_kept) for b in batches)
        )
        records = {k: v for asked in first for k, v in asked.records.items()}
        unsure = {k: v for asked in first for k, v in asked.unsure.items()}
        # Bad answers before lost ones: a lost dish is asked for again when
        # the menu is next opened, a badly answered one only here.
        wanted = [i for asked in first if asked.again for i in asked.refused]
        wanted += [i for asked in first if asked.again for i in asked.lost]
        given_up: frozenset[str] = frozenset()
        failures = [asked.failure for asked in first]
        by_id = dict(dishes)
        retry = next(self._batches([(i, by_id[i]) for i in wanted]), None)
        wait = max((asked.wait for asked in first), default=0.0)
        if retry and time.monotonic() + wait + MIN_REQUEST_SECONDS < deadline:
            if wait:
                await self._sleep(wait)
            asked = await self._ask(retry, deadline, may_use_kept)
            records.update(asked.records)
            unsure.update(asked.unsure)
            given_up = frozenset(asked.refused)
            failures.append(asked.failure)
        if records:
            return Extraction(records, unsure, given_up)
        return Extraction({}, {}, given_up, _worst(failures))

    def _batches(self, dishes: Ask) -> Iterator[Ask]:
        """``dishes`` in order, cut by count and by text."""
        batch: list[tuple[str, KetonDishInput]] = []
        chars = 0
        for dish in dishes:
            size = len(dish_text(dish[1]))
            if batch and (
                len(batch) == self._batch_dishes or chars + size > MAX_BATCH_CHARS
            ):
                yield batch
                batch, chars = [], 0
            batch.append(dish)
            chars += size
        if batch:
            yield batch

    async def _ask(self, dishes: Ask, deadline: float, may_use_kept: bool) -> _Asked:
        """One batch: a slot, the hold, the request, the bill, the reply."""
        lost = [dish_id for dish_id, _ in dishes]
        try:
            async with asyncio.timeout_at(_loop_time(deadline - MIN_REQUEST_SECONDS)):
                await self._slots.acquire()
        except TimeoutError:
            return _Asked(lost=lost, failure="timeout", again=False)
        try:
            return await self._paid(dishes, lost, deadline, may_use_kept)
        finally:
            self._slots.release()

    async def _paid(
        self, dishes: Ask, lost: list[str], deadline: float, may_use_kept: bool
    ) -> _Asked:
        local = {f"d{n}": dish_id for n, (dish_id, _) in enumerate(dishes, start=1)}
        numbered = list(zip(local, (dish for _, dish in dishes), strict=True))
        outcome = await self._send(
            user_message(numbered),
            max_output=self._max_output,
            cached=self._cache and time.monotonic() < self._kept_until,
            deadline=deadline,
            may_use_kept=may_use_kept,
        )
        if not isinstance(outcome, Outcome):
            return _Asked(lost=lost, failure=outcome, again=False)
        if outcome.reply is None:
            kind = _kind(outcome)
            return _Asked(
                lost=lost,
                failure="timeout" if outcome.timed_out else "badResponse",
                again=kind in ("busy", "failed"),
                wait=retry_delay(1, outcome.retry_after) if kind == "busy" else 0.0,
            )
        return self._read(outcome.reply.text, local, dict(numbered))

    async def _warm_up(self, deadline: float, may_use_kept: bool) -> None:
        """Has the provider keep the instructions, unless it still does. Menus
        opened together do it once. A provider that answers and keeps nothing,
        or refuses, is not asked again."""
        until = min(deadline, time.monotonic() + WARM_UP_SECONDS)
        try:
            async with asyncio.timeout_at(_loop_time(until)), self._warming:
                if time.monotonic() < self._kept_until:
                    return
                async with self._slots:
                    outcome = await self._send(
                        WARM_UP_TEXT,
                        max_output=1,
                        cached=True,
                        deadline=until,
                        may_use_kept=may_use_kept,
                    )
        except TimeoutError:
            return
        if not isinstance(outcome, Outcome) or self._kept_until > time.monotonic():
            return
        if _kind(outcome) in ("answered", "refused"):
            self._cache = False
            logger.warning("facts instructions are not kept by the provider")

    async def _send(
        self,
        user: str,
        *,
        max_output: int,
        cached: bool,
        deadline: float,
        may_use_kept: bool,
    ) -> Outcome | FactsFailure:
        """One request: the hold, the request, the bill. A failure means that
        nothing was sent."""
        body = self._body(user, max_output=max_output, cached=cached)
        try:
            hold = await self._cap.hold(
                ceiling_usd(self._entry, body, max_output, cached=cached),
                may_use_kept=may_use_kept,
            )
        except Exception as error:  # noqa: BLE001 - not counted, so not sent
            logger.warning("facts hold failed error=%s", type(error).__name__)
            return "internalError"
        if hold is None:
            return "budgetSpent"
        started = time.monotonic()
        if deadline - started < MIN_REQUEST_SECONDS / 2:
            await self._cap.settle(hold, 0.0)
            return "timeout"
        try:
            outcome = await send_once(
                self._client(),
                self._entry,
                body,
                self._env,
                timeout=deadline - started,
            )
        except MissingSecret:
            await self._cap.settle(hold, 0.0)
            return "badResponse"
        if not outcome.bill_unknown:
            await self._cap.settle(hold, self._bill(outcome))
        kind = _kind(outcome)
        self._metrics.count_facts_request(kind)
        if outcome.reply is None:
            logger.warning(
                "facts request failed kind=%s status=%s", kind, outcome.status
            )
        elif outcome.reply.cache_write_tokens or outcome.reply.cache_read_tokens:
            self._kept_until = max(self._kept_until, started + CACHE_SECONDS)
        return outcome

    def _bill(self, outcome: Outcome) -> float:
        reply = outcome.reply
        if reply is None:
            return 0.0
        return request_usd(
            self._entry,
            reply.input_tokens,
            reply.output_tokens,
            cache_write_tokens=reply.cache_write_tokens,
            cache_read_tokens=reply.cache_read_tokens,
        )

    def _read(
        self,
        text: str | None,
        local: Mapping[str, str],
        dishes: Mapping[str, KetonDishInput],
    ) -> _Asked:
        """The reply's records, each valid or refused."""
        asked = _Asked(failure="badResponse")
        for short, answer in parse_reply(
            text, list(local), self._schema
        ).answers.items():
            record = (
                served(answer.facts, dishes[short], unsure=answer.unsure)
                if answer.status == "ok"
                else None
            )
            if record is None or answer_errors(record):
                asked.refused.append(local[short])
            else:
                asked.records[local[short]] = record
                if answer.unsure:
                    asked.unsure[local[short]] = answer.unsure
        return asked


def served(
    facts: FactsRecord,
    dish: KetonDishInput,
    *,
    unsure: Collection[str] = (),
    dish_table: bool = True,
) -> FactsRecord:
    """A model's record of ``dish`` as the server would keep it: tidied,
    mended and, unless ``dish_table`` is off (only the bake-off turns it off),
    corrected from the dish's words and with a question for each fact that is
    ``unsure`` (:mod:`app.facts.reading`)."""
    if not dish_table:
        return repair(tidied(facts))
    line = MenuLine(
        name=dish.name,
        description=dish.description,
        category=dish.category,
        options=tuple(value.name for group in dish.options for value in group.values),
    )
    return as_kept(tidied(facts), line, unsure)


def tidied(facts: FactsRecord) -> FactsRecord:
    """A record of the schema's shape, less its empty evidence.

    A provider's strict mode needs every group named under ``evidence``, so
    the instructions ask for an empty string where there is nothing to show;
    in a record, no evidence is no entry. A lone
    surrogate in the copied words, which no reply could be written with,
    becomes U+FFFD.
    """
    if "evidence" not in facts:
        return facts
    evidence = {
        group: scrub_lone_surrogates(words)
        for group, words in facts["evidence"].items()
        if words.strip()
    }
    return {**facts, "evidence": evidence}


def _loop_time(moment: float) -> float:
    """A ``time.monotonic`` moment on the running loop's own clock."""
    return asyncio.get_running_loop().time() + (moment - time.monotonic())


def _kind(outcome: Outcome) -> FactsRequestOutcome:
    """What became of one request, as the counters name it."""
    if outcome.reply is not None:
        return "answered"
    if outcome.timed_out:
        return "timeout"
    if outcome.status in BUSY_STATUSES:
        return "busy"
    if outcome.status is not None and 300 <= outcome.status < 500:
        # A wrong key, model id or request: the same again would fail again.
        return "refused"
    return "failed"


_BY_WEIGHT: Final[tuple[FactsFailure, ...]] = (
    "budgetSpent",
    "timeout",
    "internalError",
    "badResponse",
)


def _worst(failures: Sequence[FactsFailure | None]) -> FactsFailure:
    """The reason to give when several batches failed differently."""
    return next((each for each in _BY_WEIGHT if each in failures), "badResponse")


def extractor_for(
    settings: Settings,
    cap: SpendCap,
    client: Callable[[], httpx.AsyncClient],
    metrics: Metrics,
) -> FactsExtractor | None:
    """The extractor ``FACTS_ENGINE`` and ``FACTS_MODEL`` name; None when it
    is ``off``. Sends nothing. A model the price table does not have is a
    ``ValueError``, so a typo stops the server at startup."""
    if settings.FACTS_ENGINE == "off":
        return None
    table = load_prices()
    entry = table.get(settings.FACTS_MODEL.strip())
    if entry is None:
        raise PriceTableError(
            "FACTS_MODEL names no model of the price table; it has: " + ", ".join(table)
        )
    return ModelExtractor(
        entry,
        cap,
        client,
        batch_dishes=FACTS_BATCH_DISHES,
        max_output_tokens=FACTS_MAX_OUTPUT_TOKENS,
        max_concurrent=FACTS_MAX_CONCURRENT_REQUESTS,
        cache_instructions=FACTS_CACHE_INSTRUCTIONS,
        metrics=metrics,
    )
