"""A Wolt ``Menu`` as Keton dish inputs (#516).

Reads the ``Menu`` that ``map_wolt_menu`` (``app/platforms/wolt_menu.py``)
builds, never the raw payload. Per dish: its category's name, its name, its
description and its option groups, with ``DishOption.name`` as the label.

Wolt is the one source that knows both facts the training marks were built
from, and the mapper carries them on ``DishOption`` (#516):

* ``required`` is copied as it is. The mapper writes ``True`` or ``False``
  when the dish's ``multi_choice_config.total_range.min`` is a number and
  ``None`` when it is missing or malformed. ``None`` is kept, never turned
  into ``False``: the dish input's ``null`` means "the source does not say",
  and the text builder (#521) writes a ``null`` group unmarked, exactly as
  training read a missing ``min`` as 0. So the text is the same either way,
  and the input stays honest.
* ``paid`` is per value, from ``DishOption.paid[i]``. When the list is
  ``None`` (a ``Menu`` cached before #516) or not parallel to ``values``,
  every value of that group gets ``paid: None``.

The return type is ``DishInputs`` of ``app.model.sources``, read for type
checking only: that package imports this module to register it, so
importing it back at run time would be circular.

Pure: no web, HTTP or database import, and no model call. Never raises.
"""

from __future__ import annotations

from typing import TYPE_CHECKING

from app.keto.models import Dish, DishOption, Menu
from app.model.dish_input import validate

if TYPE_CHECKING:
    # ``app.model.sources`` imports this module to register it, so the
    # alias is read for type checking only, never at import time.
    from app.model.sources import DishInputs


def _paid(option: DishOption) -> list[bool | None]:
    """``option.paid`` per value, or ``None`` per value when unknown."""
    if option.paid is None or len(option.paid) != len(option.values):
        return [None] * len(option.values)
    return list(option.paid)


def _raw(category: str, dish: Dish) -> dict[str, object]:
    """The dish as the Keton dish input's plain JSON, before validation."""
    return {
        "category": category,
        "name": dish.name,
        "description": dish.description,
        "options": [
            {
                "label": option.name,
                "required": option.required,
                "values": [
                    {"name": value, "paid": paid}
                    for value, paid in zip(option.values, _paid(option), strict=True)
                ],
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
