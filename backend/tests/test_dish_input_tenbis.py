"""10bis menus as Keton dish inputs (#545).

Replays every mappable entry of ``fixtures/golden/tenbis_menu.json`` through
``map_tenbis_menu`` and the 10bis converter. Of those entries,
``tenbis_19156_menu.json`` is a real recording (Hebrew, trimmed to 38
dishes; #468, ``test/fixtures/README.md``) and ``synthetic_ids_and_slugs`` is
synthetic: a hand-built payload with no recorded counterpart. The real
payload carries ``isForced`` per group and ``price`` per value, but the
mapper reads neither, so the converter sends ``required`` and ``paid`` as
``None`` throughout.
"""

import copy
import json
from pathlib import Path
from typing import Any

import pytest

from app.keto.models import Menu, VenueRef
from app.model.dish_input import InvalidDishInput, KetonDishInput
from app.model.sources import CONVERTERS, converter_for
from app.model.sources.tenbis import dish_inputs
from app.platforms.tenbis_menu import map_tenbis_menu

_GOLDEN = Path(__file__).parent / "fixtures" / "golden" / "tenbis_menu.json"
_ENTRIES: list[dict[str, Any]] = [
    entry
    for entry in json.loads(_GOLDEN.read_text(encoding="utf-8"))
    if entry["menu"] is not None
]
_REAL = "tenbis_19156_menu.json"
_SYNTHETIC = "synthetic_ids_and_slugs"


def _map(entry: dict[str, Any], raw: object | None = None) -> Menu:
    menu = map_tenbis_menu(
        entry["raw"] if raw is None else raw,
        ref=VenueRef.model_validate(entry["ref"]),
        fetched_at=entry["fetchedAt"],
    )
    assert menu is not None
    return menu


def test_the_mappable_entries_are_the_real_one_and_one_synthetic() -> None:
    assert [entry["name"] for entry in _ENTRIES] == [_REAL, _SYNTHETIC]


def test_the_converter_is_registered_under_tenbis() -> None:
    assert CONVERTERS["tenbis"] is dish_inputs
    assert converter_for("tenbis") is dish_inputs


@pytest.mark.parametrize("entry", _ENTRIES, ids=[e["name"] for e in _ENTRIES])
def test_every_dish_validates_in_menu_order(entry: dict[str, Any]) -> None:
    menu = _map(entry)
    pairs = [
        (category.name, dish)
        for category in menu.categories
        for dish in category.dishes
    ]

    results = dish_inputs(menu)

    assert len(pairs) > 0
    assert [dish_id for dish_id, _ in results] == [dish.id for _, dish in pairs]
    for (category, dish), (_, result) in zip(pairs, results, strict=True):
        assert isinstance(result, KetonDishInput)
        assert result.category == category
        assert result.name == dish.name
        assert result.description == dish.description
        assert [group.label for group in result.options] == [
            option.name for option in dish.options
        ]
        for group, option in zip(result.options, dish.options, strict=True):
            assert group.required is None
            assert [value.name for value in group.values] == option.values
            assert all(value.paid is None for value in group.values)


def test_the_real_menu_has_options_to_check() -> None:
    menu = _map(_ENTRIES[0])

    groups = [option for dish in menu.all_dishes() for option in dish.options]

    assert len(groups) > 0
    assert any(option.values for option in groups)


def test_a_blank_dish_name_is_invalid_and_the_rest_stay_valid() -> None:
    entry = _ENTRIES[0]
    raw = copy.deepcopy(entry["raw"])
    raw["Data"]["categoriesList"][0]["dishList"][0]["dishName"] = "   "
    menu = _map(entry, raw)

    results = dish_inputs(menu)

    first, *rest = results
    assert first[0] == menu.all_dishes()[0].id
    assert isinstance(first[1], InvalidDishInput)
    assert first[1].errors == ("name: must hold a non-whitespace character",)
    assert len(rest) == len(menu.all_dishes()) - 1
    assert all(isinstance(result, KetonDishInput) for _, result in rest)


def test_an_empty_menu_has_no_inputs() -> None:
    menu = _map(_ENTRIES[0]).model_copy(update={"categories": []})

    assert dish_inputs(menu) == []
