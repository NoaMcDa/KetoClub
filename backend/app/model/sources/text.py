"""Pasted text to Keton dish inputs (#546).

A pasted menu is a ``Menu`` built by ``TextMenuSource.parse`` on the device
(then sent to ``POST /v1/classify``) or by ``app.keto.text_menu.parse`` on the
server (``POST /v1/text-menu``). Its source name is ``scan`` (D18, D23).

What pasted text cannot give is sent as it is, never guessed:

* ``options`` is empty: a pasted line has no option groups. Should a dish
  carry one anyway, ``required`` and ``paid`` are ``None`` (unknown).
* A dish above the first heading sits in the placeholder category the
  caller named (``"Pasted menu"`` by default, or the Scan screen's localised
  ``sourceScanned``), and that name is sent unchanged.

A scanned menu (photographs or a PDF) has the same source name and goes
through this converter too: since D33 (#507) the menu ``POST /v1/scan``
reads from the pages (dishes above the first heading under the
vocabulary's scanned placeholder name), and such a menu analysed again
through ``/v1/classify``; see #546's open point. The function is pure and
never raises.
"""

from typing import TYPE_CHECKING

from app.keto.models import Dish, Menu
from app.model.dish_input import validate

if TYPE_CHECKING:  # the registry imports this module: no runtime cycle
    from app.model.sources import DishInputs


def _raw(category: str, dish: Dish) -> dict[str, object]:
    """``dish`` in the Keton dish input's shape, before validation."""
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


def dish_inputs(menu: Menu) -> "DishInputs":
    """Every dish of ``menu``, in menu order, with its validated input."""
    return [
        (dish.id, validate(_raw(category.name, dish)))
        for category in menu.categories
        for dish in category.dishes
    ]
