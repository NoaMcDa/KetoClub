"""Website menus to Keton dish inputs (#547), over the synthetic golden pages.

Every entry of ``fixtures/golden/website.json`` is read with ``read_page``;
each page that yields a menu, directly or as the fallback of a menu-page or
PDF link, is converted and every dish must validate. No page is fetched.

A page that links to a PDF is not converted on its own: the PDF goes to the
scan path, which has no reader until #505-#507 (#557). Only the page's own
text, when the PDF link carries one as its ``fallback``, becomes a website
menu here.
"""

import json
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from app.keto.models import Dish, DishOption, Menu, MenuCategory, VenueRef
from app.model.dish_input import InvalidDishInput, KetonDishInput
from app.model.sources import CONVERTERS, converter_for
from app.model.sources.website import dish_inputs
from app.website.adapter import Located, NeedsFetch, PdfLink, read_page

_GOLDEN = Path(__file__).parent / "fixtures" / "golden" / "website.json"
_ENTRIES: list[dict[str, Any]] = json.loads(_GOLDEN.read_text(encoding="utf-8"))
_NOW = datetime(2026, 1, 1, tzinfo=UTC)


def _located(entry: dict[str, Any]) -> Located | None:
    reading = read_page(entry["html"], entry["baseUrl"], now=_NOW)
    if isinstance(reading, Located):
        return reading
    if isinstance(reading, NeedsFetch | PdfLink) and isinstance(
        reading.fallback, Located
    ):
        return reading.fallback
    return None


def _menu(located: Located, base_url: str) -> Menu:
    ref = VenueRef(source="website", platform_id=base_url)
    return located.to_menu(ref, now=_NOW)


def test_the_converter_is_registered_under_website() -> None:
    assert CONVERTERS["website"] is dish_inputs
    assert converter_for("website") is dish_inputs


def test_every_located_golden_dish_is_a_valid_keton_dish_input() -> None:
    json_ld_pages = 0
    text_pages = 0
    for entry in _ENTRIES:
        located = _located(entry)
        if located is None:
            continue
        menu = _menu(located, entry["baseUrl"])
        dishes = [
            (category.name, dish)
            for category in menu.categories
            for dish in category.dishes
        ]
        results = dish_inputs(menu)

        assert [dish_id for dish_id, _ in results] == [d.id for _, d in dishes]
        for (category, dish), (_, result) in zip(dishes, results, strict=True):
            assert isinstance(result, KetonDishInput), entry["name"]
            assert result.category == category
            assert result.name == dish.name
            assert result.description == dish.description
            assert result.options == []

        ids = [dish_id for dish_id, _ in results]
        if ids and all(dish_id.startswith("j") for dish_id in ids):
            json_ld_pages += 1
        if ids and all(dish_id.startswith("p") for dish_id in ids):
            text_pages += 1

    assert json_ld_pages >= 1
    assert text_pages >= 1


def test_a_pdf_link_alone_yields_no_website_menu() -> None:
    page = '<a href="https://files.example/Menu.PDF">Menu</a>'
    reading = read_page(page, "https://c.example/", now=_NOW)
    assert isinstance(reading, PdfLink)
    assert reading.fallback is None
    assert _located({"html": page, "baseUrl": "https://c.example/"}) is None


def _dish(dish_id: str, name: str, options: list[DishOption] | None = None) -> Dish:
    return Dish(id=dish_id, name=name, price=0, options=options or [])


def test_a_blank_name_is_invalid_and_the_other_dishes_stay_valid() -> None:
    menu = Menu(
        venue_ref=VenueRef(source="website", platform_id="https://c.example/"),
        currency="ILS",
        fetched_at="2026-01-01T00:00:00.000Z",
        categories=[
            MenuCategory(
                id="c1",
                name="Menu",
                dishes=[_dish("p1", "Steak"), _dish("p2", "   "), _dish("p3", "Soup")],
            )
        ],
    )
    results = dish_inputs(menu)
    assert [dish_id for dish_id, _ in results] == ["p1", "p2", "p3"]
    assert isinstance(results[0][1], KetonDishInput)
    assert results[1][1] == InvalidDishInput(
        errors=("name: must hold a non-whitespace character",)
    )
    assert isinstance(results[2][1], KetonDishInput)


def test_an_option_group_is_sent_with_unknown_required_and_paid() -> None:
    option = DishOption(name="Side", values=["Salad", "Fries"])
    menu = Menu(
        venue_ref=VenueRef(source="website", platform_id="https://c.example/"),
        currency="ILS",
        fetched_at="2026-01-01T00:00:00.000Z",
        categories=[
            MenuCategory(id="c1", name="Mains", dishes=[_dish("j1", "Steak", [option])])
        ],
    )
    [(dish_id, result)] = dish_inputs(menu)
    assert dish_id == "j1"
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
