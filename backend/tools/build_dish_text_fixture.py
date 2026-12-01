"""Write ``tests/fixtures/model/dish_text_rows.json`` (#521).

Each row pairs a Keton dish input (#544) with the text the training code
builds for that dish, so ``tests/test_model_dish_text.py`` can prove that
``app.model.dish_text.dish_text`` reproduces training byte for byte. The
expected text is never typed by hand: it comes from the training functions
themselves, ``groups_of`` and ``text`` of ``ml/tags/step1_items.py`` and
``text_of`` of ``ml/tags/step8_data.py``, imported by file path.

The rows come from raw Wolt assortment payloads that are already in git or
invented here:

* every entry of ``tests/fixtures/golden/wolt_menu.json`` whose ``menu`` is
  not null (the recorded ``wolt_hamosad_menu.json`` and the synthetic
  payloads of ``tool/golden/golden_corpus.dart``);
* :data:`INVENTED_MENU`, a payload of made-up dishes written by hand for the
  cases the committed payloads lack (blank values, an emptied group, paid
  and mandatory groups, direction marks, odd whitespace, an English dish).

A dish is one row per item that sits in a category, placed as the Wolt
mapper places it (``app.platforms.wolt_menu``): a category's ``item_ids``
first, then its subcategories' depth first, and the first category to claim
an item keeps it. The ``input`` is built from the same raw values as the
training groups: a group's ``label`` is the item option's name, else the
option's; ``required`` is ``min >= 1`` when the group's
``multi_choice_config.total_range.min`` is a number, else null; a value's
``paid`` is ``price > 0`` when the price is a number, else false (missing,
null or not a number; a bool is not a number). Blank values and emptied
groups stay in the input: dropping them is the builder's job.

The training code was written for well-formed payloads and raises on some
malformed ones (a ``multi_choice_config`` that is a string, a ``min`` that is
a string). It is never changed here. The training functions run one dish at
a time, and a dish on which they raise gets no row: it is listed under the
fixture's ``skipped`` with the exception, and the ``note`` names it, so the
coverage test can account for every dish the mapper keeps.

It reads files only: no network, no model. From ``backend/``::

    uv run python tools/build_dish_text_fixture.py
"""

import importlib.util
import json
import sys
from collections.abc import Callable
from pathlib import Path
from types import ModuleType
from typing import Any, Final, TypeGuard, cast

BACKEND: Final = Path(__file__).resolve().parents[1]
ML_TAGS: Final = BACKEND.parent / "ml" / "tags"
GOLDEN: Final = BACKEND / "tests" / "fixtures" / "golden" / "wolt_menu.json"
OUT: Final = BACKEND / "tests" / "fixtures" / "model" / "dish_text_rows.json"

COMMAND: Final = "cd backend && uv run python tools/build_dish_text_fixture.py"
"""The command the fixture's ``note`` records."""

INVENTED_SOURCE: Final = "invented_by_hand"
"""The ``source`` of the rows built from :data:`INVENTED_MENU`."""

_RLE: Final = "‫"
_PDF: Final = "‬"
_LRM: Final = "‎"
_RLM: Final = "‏"
_FSI: Final = "⁨"
_PDI: Final = "⁩"
_NBSP: Final = " "

INVENTED_MENU: Final[dict[str, Any]] = {
    "categories": [
        {
            "id": "cat-mains",
            "name": "עיקריות",
            "item_ids": ["steak", "chicken", "salmon", "missing-item"],
            "subcategories": [{"item_ids": ["omelette", "steak"]}],
        },
        {
            "id": "cat-rtl",
            "name": f"{_RLE}מנות{_PDF} ראשונות",
            "item_ids": ["carpaccio", "steak", "soup"],
        },
        {
            "id": "cat-en",
            "name": "Burgers\tand  Grill",
            "item_ids": ["burger", "salad"],
        },
    ],
    "options": [
        {
            "id": "opt-side",
            "name": "תוספת",
            "values": [
                {"name": "פירה", "price": 0},
                {"name": "סלט ירוק", "price": 0},
                {"name": "   ", "price": 0},
            ],
        },
        {
            "id": "opt-extras",
            "name": "תוספות בתשלום",
            "values": [
                {"name": "ביצת עין", "price": 500},
                {"name": "אבוקדו", "price": 700},
                {"name": "", "price": 0},
            ],
        },
        {
            "id": "opt-mixed-price",
            "name": "רטבים",
            "values": [
                {"name": "צ'ימיצ'ורי", "price": 300},
                {"name": "איולי"},
            ],
        },
        {
            "id": "opt-blank",
            "name": "הערות",
            "values": [{"name": ""}, {"name": f" {_NBSP}\t"}],
        },
        {
            "id": "opt-doneness",
            "name": "מידת עשייה",
            "values": [
                {"name": f"{_RLM}מדיום{_LRM}", "price": 0},
                {"name": f"{_FSI}מדיום-וול{_PDI}", "price": 0},
            ],
        },
        {
            "id": "opt-paid-required",
            "name": "גודל",
            "values": [
                {"name": "200 גרם", "price": 1000},
                {"name": "300 גרם", "price": 2000},
            ],
        },
        {
            "id": "opt-cheese",
            "name": "Cheese",
            "values": [
                {"name": "Cheddar", "price": 400},
                {"name": "Blue cheese", "price": 500},
            ],
        },
        {
            "id": "opt-bun",
            "name": "Bun",
            "values": [
                {"name": "Brioche bun", "price": 0},
                {"name": "Lettuce wrap", "price": 0},
            ],
        },
        {
            "id": "opt-removals",
            "name": "הסרות",
            "values": [
                {"name": "בלי בצל", "price": 0},
                {"name": "בלי עגבניה", "price": 0},
            ],
        },
    ],
    "items": [
        {
            "id": "steak",
            "name": "סטייק אנטריקוט",
            "description": "300 גרם, על הגריל.\nמוגש עם תוספת לבחירה",
            "options": [
                {
                    "option_id": "opt-paid-required",
                    "multi_choice_config": {"total_range": {"min": 1, "max": 1}},
                },
                {
                    "option_id": "opt-side",
                    "name": "בחרו תוספת",
                    "multi_choice_config": {"total_range": {"min": 1, "max": 1}},
                },
                {
                    "option_id": "opt-doneness",
                    "multi_choice_config": {"total_range": {"min": 0, "max": 1}},
                },
                {
                    "option_id": "opt-extras",
                    "multi_choice_config": {"total_range": {"min": 0, "max": 3}},
                },
                {"option_id": "opt-unknown"},
            ],
        },
        {
            "id": "chicken",
            "name": f"פרגית {_RLM}על האש{_LRM}",
            "description": "",
            "options": [
                {
                    "option_id": "opt-mixed-price",
                    "multi_choice_config": {"total_range": {"min": 0}},
                },
                {
                    "option_id": "opt-blank",
                    "multi_choice_config": {"total_range": {"min": 1}},
                },
            ],
        },
        {
            "id": "salmon",
            "name": "סלמון\tצרוב",
            "description": f"פילה{_NBSP}סלמון  עם\nירקות\tמוקפצים",
            "options": [
                {"option_id": "opt-extras"},
                {"option_id": "opt-removals", "name": ""},
            ],
        },
        {
            "id": "omelette",
            "name": "חביתה",
            "description": None,
            "options": [],
        },
        {
            "id": "carpaccio",
            "name": "קרפצ'יו בקר",
            "description": f"{_RLE}פרוסות בקר דקות{_PDF}, שמן זית, רוקט",
            "options": [
                {
                    "option_id": "opt-extras",
                    "name": "  תוספות   בתשלום ",
                    "multi_choice_config": {"total_range": {}},
                },
            ],
        },
        {
            "id": "soup",
            "name": "מרק היום",
            "description": "שאלו את המלצר",
        },
        {
            "id": "burger",
            "name": "Classic Burger",
            "description": "220g beef patty, pickles and house sauce",
            "options": [
                {
                    "option_id": "opt-bun",
                    "multi_choice_config": {"total_range": {"min": 1, "max": 1}},
                },
                {
                    "option_id": "opt-cheese",
                    "multi_choice_config": {"total_range": {"min": 0, "max": 2}},
                },
            ],
        },
        {
            "id": "salad",
            "name": "Greek Salad",
            "description": "Tomato, cucumber, feta  and olives ",
            "options": [
                {
                    "option_id": "opt-cheese",
                    "name": "Extra cheese",
                    "multi_choice_config": {"total_range": {"min": 0, "max": 2}},
                },
            ],
        },
        {
            "id": "not-in-a-category",
            "name": "מנה בלי קטגוריה",
            "description": "",
        },
    ],
}
"""Made-up dishes in Wolt's assortment shape. Not a real menu."""


def _load(name: str) -> ModuleType:
    """``ml/tags/<name>.py`` as a module; its own siblings import too."""
    if str(ML_TAGS) not in sys.path:
        sys.path.insert(0, str(ML_TAGS))
    spec = importlib.util.spec_from_file_location(
        f"ml_tags_{name}", ML_TAGS / f"{name}.py"
    )
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


_Groups = list[tuple[str, Any, list[tuple[str, Any]]]]


def _training_functions() -> tuple[
    Callable[[dict[str, Any]], dict[str, _Groups]],
    Callable[[_Groups, bool], str],
    Callable[[dict[str, str]], str],
]:
    """``groups_of``, ``text`` and ``text_of`` of the training code."""
    step1 = _load("step1_items")
    step8 = _load("step8_data")
    return (
        cast(Callable[[dict[str, Any]], dict[str, _Groups]], step1.groups_of),
        cast(Callable[[_Groups, bool], str], step1.text),
        cast(Callable[[dict[str, str]], str], step8.text_of),
    )


def _item_ids(raw: object) -> list[str] | None:
    """``raw`` as a list of id strings, else ``None`` (the mapper's rule)."""
    if not isinstance(raw, list) or not all(isinstance(i, str) for i in raw):
        return None
    return cast(list[str], raw)


def _subcategory_item_ids(category: dict[str, Any]) -> list[str]:
    """Every item id under ``category``'s subcategories, depth first."""
    subcategories = category.get("subcategories")
    if not isinstance(subcategories, list):
        return []
    ids: list[str] = []
    for sub in subcategories:
        if not isinstance(sub, dict):
            continue
        own = _item_ids(sub.get("item_ids"))
        if own is None:
            continue
        ids.extend(own)
        ids.extend(_subcategory_item_ids(sub))
    return ids


def placements(raw: dict[str, Any]) -> list[tuple[str, str]]:
    """``(category name, item id)`` for every item that sits in a category,
    in menu order; the first category to claim an item keeps it."""
    known = {item["id"] for item in raw.get("items") or []}
    used: set[str] = set()
    out: list[tuple[str, str]] = []
    for category in raw.get("categories") or []:
        ids = [*(_item_ids(category.get("item_ids")) or [])]
        for item_id in [*ids, *_subcategory_item_ids(category)]:
            if item_id in known and item_id not in used:
                used.add(item_id)
                out.append((category["name"], item_id))
    return out


def _is_number(value: object) -> TypeGuard[int | float]:
    """An int or a float, never a bool (``app.platforms._dart.is_num``)."""
    return isinstance(value, int | float) and not isinstance(value, bool)


def _paid(price: object) -> bool:
    """``price > 0`` when ``price`` is a number, else false."""
    return _is_number(price) and price > 0


def dish_input(category: str, item: dict[str, Any], raw: dict[str, Any]) -> Any:
    """The Keton dish input of ``item``, from the raw values training read."""
    table = {
        option["id"]: option
        for option in raw.get("options") or []
        if isinstance(option, dict) and option.get("id")
    }
    groups = []
    for item_option in item.get("options") or []:
        option = table.get(item_option.get("option_id"))
        if not option:
            continue
        config = item_option.get("multi_choice_config")
        total_range = config.get("total_range") if isinstance(config, dict) else None
        minimum = total_range.get("min") if isinstance(total_range, dict) else None
        required = minimum >= 1 if _is_number(minimum) else None
        groups.append(
            {
                "label": item_option.get("name") or option.get("name") or "",
                "required": required,
                "values": [
                    {
                        "name": value.get("name") or "",
                        "paid": _paid(value.get("price")),
                    }
                    for value in option.get("values") or []
                    if isinstance(value, dict)
                ],
            }
        )
    return {
        "category": category,
        "name": item["name"],
        "description": item.get("description") or "",
        "options": groups,
    }


def rows_of(
    source: str, raw: dict[str, Any]
) -> tuple[list[dict[str, Any]], list[dict[str, str]]]:
    """One fixture row per placed item of ``raw`` the training code can
    read, and one skip record per placed item it cannot.

    ``groups_of`` reads a whole menu at once and raises on the first item it
    cannot read, which would lose every other dish of that menu. So it runs
    here on a menu of one item at a time, with the payload's own option
    table: a dish's groups depend only on that item and the table, so each
    readable dish gets exactly the groups the whole-menu call would give.
    A dish on which ``groups_of`` or ``text`` raises is never given a row:
    its ``source``, ``id`` and the exception go into the skip list instead.
    """
    groups_of, text, text_of = _training_functions()
    items = {item["id"]: item for item in raw.get("items") or []}
    rows: list[dict[str, Any]] = []
    skipped: list[dict[str, str]] = []
    for category, item_id in placements(raw):
        item = items[item_id]
        try:
            groups = groups_of({"options": raw.get("options"), "items": [item]})
            options = text(groups[item_id], True)
        except Exception as error:  # noqa: BLE001 - training code, any raise
            skipped.append(
                {
                    "source": source,
                    "id": item_id,
                    "reason": f"{type(error).__name__}: {error}",
                }
            )
            continue
        training_text = text_of(
            {
                "category": category,
                "name": item["name"],
                "description": item.get("description") or "",
                "options": options,
            }
        )
        rows.append(
            {
                "source": source,
                "id": item_id,
                "input": dish_input(category, item, raw),
                "text": training_text,
            }
        )
    return rows, skipped


def golden_payloads() -> list[tuple[str, dict[str, Any]]]:
    """``(entry name, raw payload)`` of every golden entry with a menu."""
    entries = json.loads(GOLDEN.read_text(encoding="utf-8"))
    return [(entry["name"], entry["raw"]) for entry in entries if entry["menu"]]


def build() -> dict[str, Any]:
    """The fixture document."""
    rows: list[dict[str, Any]] = []
    skipped: list[dict[str, str]] = []
    for name, raw in [*golden_payloads(), (INVENTED_SOURCE, INVENTED_MENU)]:
        source_rows, source_skipped = rows_of(name, raw)
        rows.extend(source_rows)
        skipped.extend(source_skipped)
    return {
        "note": (
            f"Written by `{COMMAND}` (#521). Each `text` is the output of the "
            "training functions ml/tags/step1_items.py (groups_of, text) and "
            "ml/tags/step8_data.py (text_of); never edit it by hand. Sources: "
            "the golden Wolt payloads with a menu "
            "(tests/fixtures/golden/wolt_menu.json) and invented_by_hand, "
            "made-up dishes in the tool itself. The training functions run "
            "one dish at a time; a dish on which they raise has no row and is "
            "listed under `skipped` with the exception: " + _skip_summary(skipped)
        ),
        "skipped": skipped,
        "rows": rows,
    }


def _skip_summary(skipped: list[dict[str, str]]) -> str:
    """The skip list as one sentence for the ``note``."""
    if not skipped:
        return "none."
    return (
        "; ".join(
            f"{entry['source']}/{entry['id']} ({entry['reason']})" for entry in skipped
        )
        + "."
    )


def main() -> None:
    """Writes :data:`OUT`."""
    document = build()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(
        json.dumps(document, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    print(f"{len(document['rows'])} rows -> {OUT.relative_to(BACKEND)}")


if __name__ == "__main__":
    main()
