"""A model's reply as one answer per dish, with nothing dropped or mended.

Every dish a request sent ends in exactly one state:

* ``ok``: the reply holds one entry for it and its ``facts`` are valid under
  the fact schema.
* ``invalid``: the reply holds an entry for it whose ``facts`` break the
  schema, or more than one entry. The rules broken are kept; the facts are
  kept as the model wrote them and are never scored.
* ``missing``: the reply holds no entry for it, or could not be read as
  JSON at all, or never came.

Nothing is repaired: a wrong value is not coerced, a missing key is not
filled in. One leniency is counted instead of hidden: a reply that wraps
its JSON in a Markdown code fence is read from inside the fence, and the
request is marked ``fenced`` so the report can say how often a model failed
to answer bare JSON.
"""

import json
from dataclasses import dataclass
from typing import Any, Literal

from app.facts_bakeoff.schema import Schema, validate

Status = Literal["ok", "invalid", "missing"]

_FENCE = "```"


@dataclass(frozen=True)
class DishAnswer:
    """What a model answered for one dish."""

    status: Status
    facts: Any = None
    """The ``facts`` as the model wrote them; valid only when ``ok``."""

    errors: tuple[str, ...] = ()
    """The schema rules an ``invalid`` answer breaks."""


@dataclass(frozen=True)
class ParsedReply:
    """One reply, read."""

    answers: dict[str, DishAnswer]
    """One answer per id the request sent."""

    problem: str | None
    """Why the whole reply could not be read (``no_text``, ``not_json``,
    ``wrong_shape``); ``None`` when it could."""

    fenced: bool
    """Whether the JSON came inside a code fence."""

    unexpected: int
    """Entries that name no dish of the request."""


MISSING = DishAnswer(status="missing")


def _unfence(text: str) -> str | None:
    """The inside of the first code fence of ``text``, when it has one."""
    start = text.find(_FENCE)
    end = text.find(_FENCE, start + len(_FENCE)) if start >= 0 else -1
    if end < 0:
        return None
    inner = text[start + len(_FENCE) : end]
    first, _, rest = inner.partition("\n")
    return rest if first.strip().isalpha() else inner


def _load(text: str) -> tuple[object, bool, bool]:
    """``text`` as JSON: the value, whether it parsed, whether fenced."""
    try:
        return json.loads(text), True, False
    except ValueError:
        pass
    inner = _unfence(text)
    if inner is not None:
        try:
            return json.loads(inner), True, True
        except ValueError:
            pass
    return None, False, False


def parse_reply(text: str | None, ids: list[str], schema: Schema) -> ParsedReply:
    """The answers ``text`` gives for the dishes ``ids``. Never raises."""
    nothing = {dish_id: MISSING for dish_id in ids}
    if text is None or not text.strip():
        return ParsedReply(nothing, "no_text", False, 0)
    value, parsed, fenced = _load(text)
    if not parsed:
        return ParsedReply(nothing, "not_json", False, 0)
    entries = value.get("dishes") if isinstance(value, dict) else value
    if not isinstance(entries, list):
        return ParsedReply(nothing, "wrong_shape", fenced, 0)
    seen: dict[str, list[Any]] = {}
    unexpected = 0
    for entry in entries:
        dish_id = entry.get("id") if isinstance(entry, dict) else None
        if isinstance(dish_id, str) and dish_id in nothing:
            seen.setdefault(dish_id, []).append(entry.get("facts"))
        else:
            unexpected += 1
    answers = dict(nothing)
    for dish_id, found in seen.items():
        if len(found) > 1:
            answers[dish_id] = DishAnswer(
                "invalid", found[0], ("the reply holds this dish more than once",)
            )
            continue
        errors = validate(found[0], schema)
        answers[dish_id] = (
            DishAnswer("invalid", found[0], tuple(errors))
            if errors
            else DishAnswer("ok", found[0])
        )
    return ParsedReply(answers, None, fenced, unexpected)
