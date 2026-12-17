"""The Keton dish input: the one JSON shape every menu source converts to (#544).

Keton reads a dish as text built from four things, and this schema carries
exactly those, as the training data had them. The schema is based on the
training text builder in ``ml/tags/`` (not in git until #513):

* ``ml/tags/step8_data.py::text_of`` builds the training text from four
  fields of a row: ``category``, ``name``, ``description`` and ``options``.
* ``ml/tags/step1_items.py::groups_of`` reads each option group of a dish
  from a raw Wolt menu as ``(label, min, values)`` with each value a
  ``(name, price)``; ``text(gs, marked=True)`` in the same file writes the
  options text. A group is marked "mandatory choice" when ``min >= 1``,
  else "paid optional extra" when every value costs money, else not at
  all. So per group the model needs the label and whether a choice is
  required, and per value its name and whether it costs money.

The shape::

    {"category": str, "name": str, "description": str,
     "options": [{"label": str, "required": bool | null,
                  "values": [{"name": str, "paid": bool | null}]}]}

Every key is required and no other key is allowed, at every level.
``category`` and ``name`` must hold a non-whitespace character (training
never saw a blank one); ``description``, a group ``label`` and a value
``name`` may be blank, and ``options`` and ``values`` may be empty: the
text builder (#521) drops blank values and empty groups, as training did.
``null`` means "the source does not know", never a guess. No string may
hold a lone surrogate, since it cannot be encoded as UTF-8; JSON Schema
cannot say that, so this module, not the schema file, is the authority.
There is no length limit: the runtime truncates by tokens (#522).

``keton_dish_input.schema.json`` beside this file is ``schema_text()``,
pinned by ``tests/test_dish_input.py``. From ``backend/``, this one command
rewrites it::

    uv run python -c "from app.model.dish_input import write_schema; write_schema()"
"""

import json
from dataclasses import dataclass
from pathlib import Path
from typing import Annotated, Any, Final

from pydantic import (
    AfterValidator,
    BaseModel,
    ConfigDict,
    Field,
    ValidationError,
)
from pydantic_core import ErrorDetails, PydanticCustomError

SCHEMA_PATH: Final = Path(__file__).with_name("keton_dish_input.schema.json")
"""The committed JSON Schema file, the output of ``schema_text()``."""

_CONFIG: Final = ConfigDict(strict=True, extra="forbid", frozen=True)

_LONE_SURROGATE: Final = "lone_surrogate"


def _no_lone_surrogate(value: str) -> str:
    """``value`` unchanged, or a refusal when it cannot be encoded as UTF-8.

    Pydantic refuses a lone surrogate on some paths (a field with a
    ``pattern``) but keeps it on others (a plain ``str``), so every string
    of the schema goes through this check.
    """
    try:
        value.encode("utf-8")
    except UnicodeEncodeError:
        raise PydanticCustomError(_LONE_SURROGATE, "holds a lone surrogate") from None
    return value


_Text = Annotated[str, AfterValidator(_no_lone_surrogate)]
_NonBlankText = Annotated[str, Field(pattern=r"\S"), AfterValidator(_no_lone_surrogate)]
"""A ``_Text`` with a non-whitespace character; ``pattern`` must come before
the validator, or the JSON Schema loses it."""


class KetonOptionValue(BaseModel):
    """One value of an option group: its name and whether it costs money."""

    model_config = _CONFIG

    name: _Text
    """The value's name; may be blank (the text builder drops it)."""

    paid: bool | None
    """Whether choosing it costs money; ``None`` when the source does not know."""


class KetonOptionGroup(BaseModel):
    """One option group of a dish."""

    model_config = _CONFIG

    label: _Text
    """The group's label; may be blank."""

    required: bool | None
    """Whether the diner must choose; ``None`` when the source does not know."""

    values: list[KetonOptionValue]
    """The group's values in menu order; may be empty."""


class KetonDishInput(BaseModel):
    """One dish as Keton reads it: the four fields training saw."""

    model_config = _CONFIG

    category: _NonBlankText
    """The heading the dish sits under; never blank."""

    name: _NonBlankText
    """The dish's name; never blank."""

    description: _Text
    """The dish's description; may be empty."""

    options: list[KetonOptionGroup]
    """The dish's option groups in menu order; may be empty."""


@dataclass(frozen=True)
class InvalidDishInput:
    """A dish that did not validate; it is answered by the rule engine.

    Each error is ``"<field path>: <rule>"``, for example
    ``"options.0.values.1.paid: must be true, false or null"``. An error
    never holds the dish's text, nor the name of an unknown key.
    """

    errors: tuple[str, ...]
    """One line per broken rule, in the order pydantic found them."""


ROOT_PATH: Final = "(dish)"
"""The path an error names when the dish itself, not a field, is wrong."""

_RULES: Final[dict[str, str]] = {
    "model_type": "must be an object",
    "missing": "is required",
    "string_type": "must be a string",
    "string_unicode": "must not hold a lone surrogate",
    _LONE_SURROGATE: "must not hold a lone surrogate",
    "string_pattern_mismatch": "must hold a non-whitespace character",
    "bool_type": "must be true, false or null",
    "list_type": "must be a list",
}


def _path(loc: tuple[int | str, ...]) -> str:
    return ".".join(str(part) for part in loc) if loc else ROOT_PATH


def _error_line(error: ErrorDetails) -> str:
    """One error as ``path: rule``, built from its location and type only.

    Pydantic's own ``msg`` and ``input`` are never read, so no dish text
    can reach the line. An unknown key is reported on its parent's path,
    because the key itself came from the source.
    """
    kind = error["type"]
    loc = error["loc"]
    if kind == "extra_forbidden":
        return f"{_path(loc[:-1])}: has a key that is not allowed"
    return f"{_path(loc)}: {_RULES.get(kind, f'is invalid ({kind})')}"


def validate(raw: object) -> KetonDishInput | InvalidDishInput:
    """``raw`` as a ``KetonDishInput``, or the rules it breaks. Never raises."""
    try:
        return KetonDishInput.model_validate(raw)
    except ValidationError as error:
        return InvalidDishInput(
            errors=tuple(_error_line(detail) for detail in error.errors())
        )


def json_schema() -> dict[str, Any]:
    """The JSON Schema of ``KetonDishInput``, as the committed file holds it."""
    return KetonDishInput.model_json_schema()


def schema_text() -> str:
    """``json_schema()`` with sorted keys and a two-space indent, newline-ended."""
    return (
        json.dumps(json_schema(), ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    )


def write_schema() -> None:
    """Rewrites ``SCHEMA_PATH`` from the model."""
    SCHEMA_PATH.write_text(schema_text(), encoding="utf-8", newline="\n")
