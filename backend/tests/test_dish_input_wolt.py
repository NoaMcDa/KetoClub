"""Wolt menus as Keton dish inputs (#516, part 3).

Replays every mappable entry of ``fixtures/golden/wolt_menu.json`` through
``map_wolt_menu`` and the Wolt converter. ``wolt_inventa_menu.json`` is an
invented menu in the shape of a real reply (#22, #168); the ``synthetic_*``
entries are smaller hand-built payloads of ``tool/golden/golden_corpus.dart``.
Wolt is the one source whose ``required`` and ``paid`` are filled, so they
are checked against the mapper's ``DishOption`` here.
"""

import json
from pathlib import Path
from typing import Any

import pytest

from app.keto.models import Dish, DishOption, Menu, MenuCategory, VenueRef
from app.model.dish_input import InvalidDishInput, KetonDishInput
from app.model.sources import CONVERTERS, converter_for
from app.model.sources.wolt import dish_inputs
from app.platforms.wolt_menu import map_wolt_menu

_GOLDEN = Path(__file__).parent / "fixtures" / "golden" / "wolt_menu.json"
_ENTRIES: list[dict[str, Any]] = [
    entry
    for entry in json.loads(_GOLDEN.read_text(encoding="utf-8"))
    if entry["menu"] is not None
]
_REAL = "wolt_inventa_menu.json"


def _map(entry: dict[str, Any]) -> Menu:
    menu = map_wolt_menu(
        entry["raw"],
        ref=VenueRef.model_validate(entry["ref"]),
        fetched_at=entry["fetchedAt"],
    )
    assert menu is not None
    return menu


def _menu(*options: DishOption) -> Menu:
    return Menu(
        venue_ref=VenueRef(source="wolt", platform_id="v"),
        currency="ILS",
        fetched_at="2026-01-01T00:00:00.000Z",
        categories=[
            MenuCategory(
                id="c",
                name="Mains",
                dishes=[
                    Dish(
                        id="d",
                        name="Steak",
                        description="Grilled",
                        price=1.0,
                        options=list(options),
                    )
                ],
            )
        ],
    )


def test_the_mappable_entries_include_the_real_menu() -> None:
    names = [entry["name"] for entry in _ENTRIES]

    assert names[0] == _REAL
    assert "synthetic_required_and_paid" in names


def test_the_converter_is_registered_under_wolt() -> None:
    assert CONVERTERS["wolt"] is dish_inputs
    assert converter_for("wolt") is dish_inputs


@pytest.mark.parametrize("entry", _ENTRIES, ids=[e["name"] for e in _ENTRIES])
def test_every_dish_validates_in_menu_order(entry: dict[str, Any]) -> None:
    menu = _map(entry)
    pairs = [
        (category.name, dish)
        for category in menu.categories
        for dish in category.dishes
    ]

    results = dish_inputs(menu)

    assert [dish_id for dish_id, _ in results] == [dish.id for _, dish in pairs]
    for (category, dish), (_, result) in zip(pairs, results, strict=True):
        assert isinstance(result, KetonDishInput)
        assert result.category == category
        assert result.name == dish.name
        assert result.description == dish.description
        assert len(result.options) == len(dish.options)
        for group, option in zip(result.options, dish.options, strict=True):
            assert group.label == option.name
            assert group.required is option.required
            assert [value.name for value in group.values] == option.values
            assert option.paid is not None
            assert [value.paid for value in group.values] == option.paid


def test_the_real_menu_has_56_dishes_and_the_three_kinds_of_group() -> None:
    results = dish_inputs(_map(_ENTRIES[0]))
    groups = [
        group
        for _, result in results
        if isinstance(result, KetonDishInput)
        for group in result.options
    ]

    mandatory = [g for g in groups if g.required is True]
    optional = [g for g in groups if g.required is not True]
    all_paid = [g for g in optional if all(v.paid is True for v in g.values)]

    assert len(results) == 56
    assert len(groups) == 214
    assert len(mandatory) == 96
    assert len(all_paid) == 61
    assert len(optional) - len(all_paid) == 57


def test_a_missing_minimum_stays_null() -> None:
    entry = next(e for e in _ENTRIES if e["name"] == "synthetic_required_and_paid")
    results = dict(dish_inputs(_map(entry)))

    i3 = results["i3"]
    assert isinstance(i3, KetonDishInput)
    assert [g.required for g in i3.options] == [None]


def test_a_menu_cached_before_the_fields_converts_with_nulls() -> None:
    menu = _menu(
        DishOption.model_validate({"name": "Side", "values": ["Fries", "Salad"]}),
        DishOption(name="Sauce", values=[]),
    )

    [(dish_id, result)] = dish_inputs(menu)

    assert dish_id == "d"
    assert isinstance(result, KetonDishInput)
    assert [g.required for g in result.options] == [None, None]
    assert [[v.paid for v in g.values] for g in result.options] == [
        [None, None],
        [],
    ]


def test_a_paid_list_not_parallel_to_the_values_reads_as_unknown() -> None:
    option = DishOption.model_construct(
        name="Side", values=["Fries", "Salad"], required=True, paid=[True]
    )

    [(_, result)] = dish_inputs(_menu(option))

    assert isinstance(result, KetonDishInput)
    assert [v.paid for v in result.options[0].values] == [None, None]
    assert result.options[0].required is True


def test_a_blank_dish_is_invalid_and_never_raises() -> None:
    menu = _menu().model_copy(
        update={
            "categories": [
                MenuCategory.model_construct(
                    id="c",
                    name="   ",
                    dishes=_menu().categories[0].dishes,
                )
            ]
        }
    )

    [(_, result)] = dish_inputs(menu)

    assert isinstance(result, InvalidDishInput)
    assert result.errors == ("category: must hold a non-whitespace character",)


def test_an_empty_menu_has_no_inputs() -> None:
    menu = _map(_ENTRIES[0]).model_copy(update={"categories": []})

    assert dish_inputs(menu) == []
