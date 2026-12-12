"""Pasted menus to Keton dish inputs: ``app.model.sources.text`` (#546)."""

import json
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import pytest

from app.keto.models import Dish, DishOption, Menu, MenuCategory, VenueRef
from app.keto.text_menu import parse
from app.model.dish_input import InvalidDishInput, KetonDishInput
from app.model.sources import converter_for
from app.model.sources.text import dish_inputs

_GOLDEN = Path(__file__).parent / "fixtures" / "golden" / "text_menu.json"
_ENTRIES: list[dict[str, Any]] = json.loads(_GOLDEN.read_text(encoding="utf-8"))
_PARSED = [entry for entry in _ENTRIES if entry["menu"] is not None]
_NOW = datetime(2026, 1, 1, tzinfo=UTC)


def _menu(*dishes: Dish) -> Menu:
    return Menu(
        venue_ref=VenueRef(source="scan", platform_id="abc123"),
        currency="ILS",
        fetched_at="2026-01-01T00:00:00.000Z",
        categories=[MenuCategory(id="c1", name="Mains", dishes=list(dishes))],
    )


def _dish(dish_id: str, name: str, options: list[DishOption]) -> Dish:
    return Dish(id=dish_id, name=name, price=0, options=options)


def test_the_golden_has_parsed_entries() -> None:
    assert len(_PARSED) >= 38


def test_the_converter_is_registered_under_scan() -> None:
    assert converter_for("scan") is dish_inputs


@pytest.mark.parametrize("entry", _PARSED, ids=lambda entry: entry["text"][:30])
def test_every_pasted_dish_validates(entry: dict[str, Any]) -> None:
    menu = parse(entry["text"], now=_NOW, uncategorised_name=entry["uncategorisedName"])
    assert menu is not None
    expected = [
        (dish.id, category.name, dish)
        for category in menu.categories
        for dish in category.dishes
    ]

    results = dish_inputs(menu)

    assert [dish_id for dish_id, _ in results] == [e[0] for e in expected]
    for (_, result), (_, category, dish) in zip(results, expected, strict=True):
        assert isinstance(result, KetonDishInput)
        assert result.options == []
        assert result.category == category
        assert result.name == dish.name
        assert result.description == dish.description


def test_a_dish_above_the_first_heading_keeps_the_placeholder_category() -> None:
    menu = parse("Steak 45\nSalads:\nCaesar 30", now=_NOW, uncategorised_name="סרוק")
    assert menu is not None

    results = dish_inputs(menu)

    categories = [r.category for _, r in results if isinstance(r, KetonDishInput)]
    assert categories == ["סרוק", "Salads"]


def test_an_option_group_is_sent_with_required_and_paid_unknown() -> None:
    option = DishOption(name="Side", values=["Salad", "Fries"])
    menu = _menu(_dish("p1", "Steak", [option]))

    [(dish_id, result)] = dish_inputs(menu)

    assert dish_id == "p1"
    assert isinstance(result, KetonDishInput)
    assert result.model_dump()["options"] == [
        {
            "label": "Side",
            "required": None,
            "values": [
                {"name": "Salad", "paid": None},
                {"name": "Fries", "paid": None},
            ],
        }
    ]


def test_a_blank_name_goes_to_the_rule_engine_and_the_rest_stay_valid() -> None:
    menu = _menu(
        _dish("p1", "Steak", []), _dish("p2", "   ", []), _dish("p3", "Egg", [])
    )

    results = dish_inputs(menu)

    assert [dish_id for dish_id, _ in results] == ["p1", "p2", "p3"]
    assert isinstance(results[0][1], KetonDishInput)
    assert results[1][1] == InvalidDishInput(
        errors=("name: must hold a non-whitespace character",)
    )
    assert isinstance(results[2][1], KetonDishInput)
