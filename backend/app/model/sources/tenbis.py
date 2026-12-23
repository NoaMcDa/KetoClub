"""A 10bis ``Menu`` as Keton dish inputs (#545).

Reads the ``Menu`` that ``map_tenbis_menu`` (``app/platforms/tenbis_menu.py``)
builds, never the raw payload. Per dish: its category's name, its name, its
description and its option groups (``DishOption.name`` as the label, each
value as a value name).

The mapper reads neither whether a group must be chosen nor whether a value
costs money, so every group is sent with ``required: null`` and every value
with ``paid: null``: "the source does not know", never a guess. The text
builder (#521) then writes the group with no mark, as training wrote 2,708
dishes whose options were unmarked.

The return type is ``DishInputs`` of ``app.model.sources``, spelled out here:
that package imports this module to register it, so importing it back would
be circular.
"""

from app.keto.models import Dish, Menu
from app.model.dish_input import InvalidDishInput, KetonDishInput, validate


def _raw_input(category: str, dish: Dish) -> dict[str, object]:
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


def dish_inputs(menu: Menu) -> list[tuple[str, KetonDishInput | InvalidDishInput]]:
    """Every dish of ``menu`` in menu order: its id and its validated input.

    Pure and never raises; a dish that does not validate comes back as an
    ``InvalidDishInput`` and goes to the rule engine.
    """
    return [
        (dish.id, validate(_raw_input(category.name, dish)))
        for category in menu.categories
        for dish in category.dishes
    ]
