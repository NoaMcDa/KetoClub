"""A model's reply as one answer per dish, with no value guessed.

Every dish a request sent ends in exactly one state:

* ``ok``: the reply holds one entry for it and its ``facts`` are valid under
  the fact schema.
* ``invalid``: the reply holds an entry for it whose ``facts`` break the
  schema, or more than one entry. The rules broken are kept; the facts are
  kept as the model wrote them and are never scored.
* ``missing``: the reply holds no entry for it, or could not be read as
  JSON at all, or never came.

Nothing is repaired: a wrong value is not coerced, a missing key is not
filled in. Three leniencies change only where something is written:

* A reply that wraps its JSON in a Markdown code fence is read from inside
  the fence, and the request is marked ``fenced`` so the report can say how
  often a model failed to answer bare JSON.
* A carb fact or flag written beside its list as ``"name": true`` is put in
  the list, and one written as ``false`` is left out, which is what both
  say (see ``_filed``).
* ``unsure``, the reader's own doubts (D90), is read beside the facts or inside
  them. One that is missing or cannot be read is no doubt, and never costs the
  dish its facts (:func:`app.facts.doubts.readable_doubts`).
"""

import json
from dataclasses import dataclass
from typing import Any, Literal

from app.facts.doubts import readable_doubts
from app.facts_model.schema import Schema, validate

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

    unsure: tuple[str, ...] = ()
    """The facts the model said it had to guess, of
    :data:`app.facts.doubts.DOUBTS`; empty unless ``ok``."""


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


def load_json(text: str) -> tuple[object, bool, bool]:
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


def _filed(facts: Any, schema: Schema) -> Any:
    """``facts`` with each carb fact and flag inside the list it belongs to.

    A model sometimes writes ``"keto_option_exists": true`` as a key of its
    own. The words are the schema's and the meaning is plain, so the dish is
    not thrown away for it. Any other unknown key still breaks the schema.
    """
    if not isinstance(facts, dict):
        return facts
    filed = {key: value for key, value in facts.items() if key != "unsure"}
    for name in ("carb_facts", "carb_flags"):
        if not isinstance(filed.get(name), list):
            continue
        for word in schema["properties"][name]["items"]["enum"]:
            if word in filed and isinstance(filed[word], bool):
                if filed.pop(word) and word not in filed[name]:
                    filed[name] = [*filed[name], word]
    return filed


def _doubts(entry: dict[str, Any]) -> object:
    """What ``entry`` gives as ``unsure``, beside its facts or, failing that,
    inside them."""
    facts = entry.get("facts")
    inside = facts.get("unsure") if isinstance(facts, dict) else None
    beside = entry.get("unsure")
    return inside if beside is None else beside


def parse_reply(text: str | None, ids: list[str], schema: Schema) -> ParsedReply:
    """The answers ``text`` gives for the dishes ``ids``. Never raises."""
    nothing = {dish_id: MISSING for dish_id in ids}
    if text is None or not text.strip():
        return ParsedReply(nothing, "no_text", False, 0)
    value, parsed, fenced = load_json(text)
    if not parsed:
        return ParsedReply(nothing, "not_json", False, 0)
    entries = value.get("dishes") if isinstance(value, dict) else value
    if not isinstance(entries, list):
        return ParsedReply(nothing, "wrong_shape", fenced, 0)
    seen: dict[str, list[Any]] = {}
    unsure: dict[str, tuple[str, ...]] = {}
    unexpected = 0
    for entry in entries:
        dish_id = entry.get("id") if isinstance(entry, dict) else None
        if isinstance(dish_id, str) and dish_id in nothing:
            seen.setdefault(dish_id, []).append(_filed(entry.get("facts"), schema))
            unsure[dish_id] = readable_doubts(_doubts(entry))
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
            else DishAnswer("ok", found[0], unsure=unsure[dish_id])
        )
    return ParsedReply(answers, None, fenced, unexpected)
