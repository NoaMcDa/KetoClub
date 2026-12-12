"""The text Keton reads for one dish (#521).

Keton was trained on four Hebrew-labelled lines per dish, and a served model
loses accuracy silently when its input differs from the training text, even
by one space or one invisible character. :func:`dish_text` rebuilds that text
byte for byte from a :class:`~app.model.dish_input.KetonDishInput`, its only
input. It reproduces two functions of the training code in ``ml/tags/``:

* ``step8_data.py::text_of``: the four lines
  ``קטגוריה: …\\nמנה: …\\nתיאור: …\\nאפשרויות: …``, each field collapsed
  with ``" ".join(s.split())``. An empty field keeps its label and one space.
  The labels are Hebrew whatever the menu's language.
* ``step1_items.py::groups_of`` and ``text(gs, marked=True)``: the options
  text. Values with a blank name are dropped, then groups left with no
  value; each group is written ``{mark}{label}: {value}, {value}``, groups
  are joined by ``"; "``; the joined text loses U+202A to U+202E, U+2066 to
  U+2069, U+200E and U+200F (``step1_items.py::clean``) and is collapsed.

The mark of a group is ``[בחירת חובה] `` when ``required`` is true, else
``[תוספת אופציונלית בתשלום] `` when every remaining value has ``paid`` true,
else nothing. ``None`` is never a mark, exactly as training treated a missing
minimum and a missing price.

Only the options text is cleaned of direction marks: training never cleaned
the category, name or description, so they keep them. Collapsing uses
Python's own ``str.split()``, as training did, not Dart's whitespace set
(``app.keto.text_menu``). Changing any of this is a new
:data:`TEXT_FORMAT_VERSION` and a retrain.

Pure: no I/O, no clock, no network; never raises.
"""

from typing import Final

from app.model.dish_input import KetonDishInput, KetonOptionGroup

TEXT_FORMAT_VERSION: Final = "1"
"""The text format :func:`dish_text` writes; the model card names it (#515),
and the runtime refuses a card that names another (#551).

Version ``"1"`` is the full text of ``step8_data.py::text_of`` with marked
options, the ``text`` column of the training rows. The variant without the
paid optional groups (``strip_paid``, the ``text_strip`` column read by
``train_tags.py --mix-strip``) is not this version: serving it would be a
version of its own.
"""

MANDATORY_MARK: Final = "[בחירת חובה]"
"""The mark of a group the diner must choose from (``step1_items.MUST``)."""

PAID_MARK: Final = "[תוספת אופציונלית בתשלום]"
"""The mark of an optional group whose every value costs money
(``step1_items.PAID``)."""

_INVISIBLE: Final = {
    code: None
    for code in (
        *range(0x202A, 0x202E + 1),
        *range(0x2066, 0x2069 + 1),
        0x200E,
        0x200F,
    )
}
"""The direction controls ``step1_items.clean`` removes, as a
``str.translate`` table."""


def _collapse(text: str) -> str:
    """``text`` with every run of Python whitespace made one space, trimmed."""
    return " ".join(text.split())


def _group_text(group: KetonOptionGroup) -> str | None:
    """One group as ``{mark}{label}: {values}``, or ``None`` when no value
    has a non-blank name."""
    values = [value for value in group.values if value.name.strip()]
    if not values:
        return None
    mark = ""
    if group.required is True:
        mark = MANDATORY_MARK + " "
    elif all(value.paid is True for value in values):
        mark = PAID_MARK + " "
    return f"{mark}{group.label}: {', '.join(value.name for value in values)}"


def options_text(dish: KetonDishInput) -> str:
    """The options line's text, as ``step1_items.text(gs, marked=True)``."""
    parts = [
        text
        for text in (_group_text(group) for group in dish.options)
        if text is not None
    ]
    return _collapse("; ".join(parts).translate(_INVISIBLE))


def dish_text(dish: KetonDishInput) -> str:
    """The four-line text Keton reads for ``dish``, byte-identical to the
    training text (``step8_data.py::text_of``)."""
    return (
        f"קטגוריה: {_collapse(dish.category)}\n"
        f"מנה: {_collapse(dish.name)}\n"
        f"תיאור: {_collapse(dish.description)}\n"
        f"אפשרויות: {_collapse(options_text(dish))}"
    )
