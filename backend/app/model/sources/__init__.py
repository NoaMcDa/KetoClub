"""The converters from a ``Menu`` to Keton dish inputs, one per source (#544).

Each source issue (#516 Wolt, #545 10bis, #546 pasted text, #547 websites)
adds its converter to ``CONVERTERS`` under its ``MenuSourceName``. A source
with no converter gets ``None`` from ``converter_for``: its dishes are
answered by the rule engine (#536).
"""

from collections.abc import Callable

from app.keto.models import Menu
from app.model.dish_input import InvalidDishInput, KetonDishInput
from app.model.sources import tenbis, website, wolt
from app.model.sources.text import dish_inputs as text_dish_inputs

DishInputs = list[tuple[str, KetonDishInput | InvalidDishInput]]
"""Per dish, in menu order: its id and its validated input (or the errors)."""

CONVERTERS: dict[str, Callable[[Menu], DishInputs]] = {
    "tenbis": tenbis.dish_inputs,
    "scan": text_dish_inputs,
    "website": website.dish_inputs,
    "wolt": wolt.dish_inputs,
}
"""Source name (``menu.venue_ref.source``) to its converter."""


def converter_for(source: str) -> Callable[[Menu], DishInputs] | None:
    """The converter for ``source``, or ``None``: no adapter, rule engine."""
    return CONVERTERS.get(source)
