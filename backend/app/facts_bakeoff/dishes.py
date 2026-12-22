"""The bake-off's input: the dishes, the approved truth, and the requests.

**Dishes** are a JSONL file, one dish a line: Keton's dish input
(``app/model/dish_input.py``: ``category``, ``name``, ``description``,
``options``) with two more keys, ``id`` (unique in the file) and ``menu_id``
(the menu the dish belongs to)::

    {"id": "m1-1", "menu_id": "m1", "category": "Mains", "name": "Steak",
     "description": "With fries", "options": []}

**Truth** is a JSONL file, one approved fact record a line::

    {"id": "m1-1", "facts": {...a record of dish_facts.schema.json...}}

Both hold the owner's data and stay on her computer. An error names the
file's line and the rule broken, never a dish's text.

**Requests.** The dishes of one menu go to a model together, in the file's
order, at most ``cap`` in a request; a longer menu is split into parts. In
a request each dish is called ``d1``, ``d2``, ... so that the model copies
a short id and the file's own ids never leave the computer.
"""

import json
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from app.facts_model.schema import Schema, validate
from app.model.dish_input import InvalidDishInput, KetonDishInput
from app.model.dish_input import validate as validate_dish


class InputError(ValueError):
    """An input file cannot be used; the message names a line and a rule."""


@dataclass(frozen=True)
class BakeoffDish:
    """One dish of the input file."""

    id: str
    """Its id in the file."""

    menu_id: str
    """The menu it belongs to."""

    dish: KetonDishInput
    """What a model reads."""


@dataclass(frozen=True)
class MenuRequest:
    """The dishes one request carries: a menu, or one part of a long one."""

    menu_id: str
    """The menu."""

    part: int
    """Which part of the menu this is, from 1."""

    parts: int
    """How many parts the menu was split into."""

    dishes: tuple[BakeoffDish, ...]
    """The dishes, in the file's order."""

    def local_ids(self) -> dict[str, str]:
        """The request's own short ids, ``d1`` ... ``dN``, to the file's."""
        return {f"d{n}": dish.id for n, dish in enumerate(self.dishes, start=1)}

    def numbered(self) -> list[tuple[str, KetonDishInput]]:
        """Each dish a model reads, under its short id."""
        return [
            (local, dish.dish)
            for local, dish in zip(self.local_ids(), self.dishes, strict=True)
        ]


def _lines(path: Path) -> list[tuple[int, dict[str, Any]]]:
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as error:
        raise InputError(f"cannot read {path}") from error
    rows: list[tuple[int, dict[str, Any]]] = []
    for number, line in enumerate(text.splitlines(), start=1):
        if not line.strip():
            continue
        try:
            row = json.loads(line)
        except ValueError as error:
            raise InputError(f"{path.name} line {number}: is not JSON") from error
        if not isinstance(row, dict):
            raise InputError(f"{path.name} line {number}: must be an object")
        rows.append((number, row))
    if not rows:
        raise InputError(f"{path.name}: holds no rows")
    return rows


def _key(row: dict[str, Any], key: str, where: str) -> str:
    value = row.get(key)
    if not isinstance(value, str) or not value.strip():
        raise InputError(f"{where}: '{key}' must be a non-empty string")
    return value


def read_dishes(path: Path) -> list[BakeoffDish]:
    """The dishes of the JSONL file at ``path``, in its order."""
    dishes: list[BakeoffDish] = []
    seen: set[str] = set()
    for number, row in _lines(path):
        where = f"{path.name} line {number}"
        dish_id = _key(row, "id", where)
        menu_id = _key(row, "menu_id", where)
        if dish_id in seen:
            raise InputError(f"{where}: its 'id' is in the file twice")
        seen.add(dish_id)
        dish = validate_dish(
            {k: v for k, v in row.items() if k not in ("id", "menu_id")}
        )
        if isinstance(dish, InvalidDishInput):
            raise InputError(f"{where}: {'; '.join(dish.errors)}")
        dishes.append(BakeoffDish(id=dish_id, menu_id=menu_id, dish=dish))
    return dishes


def read_truth(path: Path, schema: Schema) -> dict[str, dict[str, Any]]:
    """The approved fact records of the JSONL file at ``path``, by dish id.

    Every record must be valid under ``schema``: a truth the scorer cannot
    read is refused, not skipped.
    """
    truth: dict[str, dict[str, Any]] = {}
    for number, row in _lines(path):
        where = f"{path.name} line {number}"
        dish_id = _key(row, "id", where)
        if dish_id in truth:
            raise InputError(f"{where}: its 'id' is in the file twice")
        errors = validate(row.get("facts"), schema)
        if errors:
            raise InputError(f"{where}: {'; '.join(errors[:5])}")
        truth[dish_id] = row["facts"]
    return truth


def plan_requests(dishes: list[BakeoffDish], cap: int) -> list[MenuRequest]:
    """One request per menu, menus in the order they first appear, a menu
    of more than ``cap`` dishes cut into parts of at most ``cap``."""
    if cap < 1:
        raise InputError("the number of dishes per request must be 1 or more")
    menus: dict[str, list[BakeoffDish]] = {}
    for dish in dishes:
        menus.setdefault(dish.menu_id, []).append(dish)
    requests: list[MenuRequest] = []
    for menu_id, items in menus.items():
        chunks = [items[start : start + cap] for start in range(0, len(items), cap)]
        requests.extend(
            MenuRequest(menu_id=menu_id, part=n, parts=len(chunks), dishes=tuple(chunk))
            for n, chunk in enumerate(chunks, start=1)
        )
    return requests
