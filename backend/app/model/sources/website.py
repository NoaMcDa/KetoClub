"""Restaurant-website menus to Keton dish inputs (#547).

A website menu is the ``Menu`` that ``Located.to_menu`` in
``app/website/adapter.py`` builds, with ``venue_ref.source == "website"``.
Its dishes come from one of two readers, and neither changes here:

* schema.org JSON-LD (``categories_from`` in ``app/website/json_ld.py``):
  dish ids ``j1..jN``, the category is the ``MenuSection`` name, else the
  menu's name, else ``"Menu"``; the description is ``""`` when absent.
* the page's own text (``menu_text`` in ``app/website/locator.py``, then
  ``parse`` in ``app/keto/text_menu.py``): dish ids ``p1..pN``; dishes above
  the first heading sit under the vocabulary's ``website_category_name_he``
  or ``website_category_name_en`` placeholder, a name Keton never saw in
  training.

What a website cannot give is sent as such, never guessed: both readers
write ``options: []``, so a website dish normally has no option groups, and
if one ever had a group its ``required`` and every value's ``paid`` would be
``None`` ("the source does not know"). Every website dish is priced ``0``;
the dish input has no price field anyway.

A website whose menu is a PDF (``PdfLink``) is read by the scan reader
(``read_menu`` in ``app/services/scan.py``, D33, #506), stamped with the
website's ref and converted here like any other website menu: its dish ids
are ``v1..vN``, and dishes above the first heading sit under the
vocabulary's scanned placeholder name (``scanned_category_name_he`` or
``_en``). When that link yields nothing and the page's own text is used
instead (``PdfLink.fallback`` is ``Located``), the result is an ordinary
website menu too.

Pure: no web, HTTP or database import, and no model call.
"""

from __future__ import annotations

from typing import TYPE_CHECKING

from app.keto.models import Dish, Menu
from app.model.dish_input import validate

if TYPE_CHECKING:
    # ``app.model.sources`` imports this module to register it, so the
    # alias is read for type checking only, never at import time.
    from app.model.sources import DishInputs


def _raw(category: str, dish: Dish) -> dict[str, object]:
    """The dish as the Keton dish input's plain JSON, before validation."""
    return {
        "category": category,
        "name": dish.name,
        "description": dish.description,
        "options": [
            {
                "label": option.name,
                "required": None,
                "values": [{"name": value, "paid": None} for value in option.values],
            }
            for option in dish.options
        ],
    }


def dish_inputs(menu: Menu) -> DishInputs:
    """Every dish of ``menu``, in menu order, as its id and validated input.

    A dish that does not validate comes back as ``InvalidDishInput`` and the
    rest are unaffected. Never raises.
    """
    return [
        (dish.id, validate(_raw(category.name, dish)))
        for category in menu.categories
        for dish in category.dishes
    ]
