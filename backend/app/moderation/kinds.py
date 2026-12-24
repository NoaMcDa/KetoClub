"""What each kind of contribution may hold (#660, #662).

:func:`clean_content` checks a contribution's content against its kind's
rules and answers the cleaned copy, or raises :class:`ContentProblem` with
the reason the route answers as a 422. The operator's edit goes through the
same rules as a diner's submission, so an edit can never store what a
submission could not.

The kinds a signed-in diner suggests (#662):

* ``waiterLine``: a better line to say to the waiter for one dish of a
  restaurant on the map: ``{"dish_id", "dish_name", "text"}``. Approved, it
  is shown to everyone on the restaurant's page.
* ``outdatedMenu``: the restaurant's menu is out of date:
  ``{"note"}`` (may be empty). Approved, the restaurant's page says so
  until a newer menu is uploaded.
* ``placeCorrection``: the restaurant's name, address or city is wrong:
  ``{"name", "address", "city"}``, at least one given. Approved, it is
  applied to every stored menu of the restaurant.
* ``newRestaurant``: a restaurant that should be on the map, with no
  restaurant to attach it to: ``{"name", "address", "city", "link",
  "note"}``, a name required. Approved, it waits for the owner to add its
  menu: the map holds no restaurant without one.

A kind with no rules here cannot be suggested or edited: a restaurant's
report holds only what the map showed when it was reported.
"""

import unicodedata
from collections.abc import Callable, Mapping
from typing import Any, Final
from urllib.parse import urlsplit

from app.moderation.contributions import REPORT_KINDS

WAITER_LINE: Final = "waiterLine"
OUTDATED_MENU: Final = "outdatedMenu"
PLACE_CORRECTION: Final = "placeCorrection"
NEW_RESTAURANT: Final = "newRestaurant"

SUGGESTION_KINDS: Final = (WAITER_LINE, OUTDATED_MENU, PLACE_CORRECTION, NEW_RESTAURANT)
"""What a signed-in diner may suggest (#662), in the order the app offers
them."""

NEEDS_RESTAURANT: Final = frozenset({WAITER_LINE, OUTDATED_MENU, PLACE_CORRECTION})
"""The kinds that are about a restaurant already on the map."""

TEXT_MIN_LENGTH: Final = 5
TEXT_MAX_LENGTH: Final = 300
NAME_MAX_LENGTH: Final = 120
CITY_MAX_LENGTH: Final = 80
DISH_ID_MAX_LENGTH: Final = 120
DISH_NAME_MAX_LENGTH: Final = 200
LINK_MAX_LENGTH: Final = 500


class ContentProblem(Exception):
    """The content breaks its kind's rules; ``reason`` names how."""

    def __init__(self, reason: str) -> None:
        super().__init__(reason)
        self.reason = reason


ContentRule = Callable[[Mapping[str, Any]], dict[str, Any]]


def clean_text(value: str) -> str:
    """``value`` as Unicode NFC, runs of white space made one space, trimmed;
    :class:`ContentProblem` ``controlCharacters`` when it hides any."""
    text = unicodedata.normalize("NFC", value)
    if any(
        unicodedata.category(character) == "Cc" and not character.isspace()
        for character in text
    ):
        raise ContentProblem("controlCharacters")
    return " ".join(text.split())


def _fields(content: Mapping[str, Any], allowed: frozenset[str]) -> dict[str, str]:
    """``content``'s fields as cleaned text (:func:`clean_text`).
    ``unknownField`` for a field the kind does not take, ``notText`` for a
    value that is not a string (or null, read as empty)."""
    cleaned: dict[str, str] = {}
    for key, value in content.items():
        if key not in allowed:
            raise ContentProblem("unknownField")
        if value is None:
            value = ""
        if not isinstance(value, str):
            raise ContentProblem("notText")
        cleaned[key] = clean_text(value)
    return cleaned


def _capped(fields: Mapping[str, str], limits: Mapping[str, int]) -> None:
    for key, limit in limits.items():
        if len(fields.get(key, "")) > limit:
            raise ContentProblem("fieldTooLong")


def _waiter_line(content: Mapping[str, Any]) -> dict[str, Any]:
    fields = _fields(content, frozenset({"dish_id", "dish_name", "text"}))
    if not fields.get("dish_id") or not fields.get("dish_name"):
        raise ContentProblem("dishRequired")
    text = fields.get("text", "")
    if len(text) < TEXT_MIN_LENGTH:
        raise ContentProblem("textTooShort")
    if len(text) > TEXT_MAX_LENGTH:
        raise ContentProblem("textTooLong")
    _capped(fields, {"dish_id": DISH_ID_MAX_LENGTH, "dish_name": DISH_NAME_MAX_LENGTH})
    return {
        "dish_id": fields["dish_id"],
        "dish_name": fields["dish_name"],
        "text": text,
    }


def _outdated_menu(content: Mapping[str, Any]) -> dict[str, Any]:
    fields = _fields(content, frozenset({"note"}))
    _capped(fields, {"note": TEXT_MAX_LENGTH})
    return {"note": fields.get("note", "")}


def _place_correction(content: Mapping[str, Any]) -> dict[str, Any]:
    fields = _fields(content, frozenset({"name", "address", "city"}))
    _capped(
        fields,
        {"name": NAME_MAX_LENGTH, "address": NAME_MAX_LENGTH, "city": CITY_MAX_LENGTH},
    )
    given = {key: value for key, value in fields.items() if value}
    if not given:
        raise ContentProblem("nothingToChange")
    return given


def _link(text: str) -> str:
    """``text`` when it is an https address with a host, else
    ``linkInvalid``; empty stays empty."""
    if not text:
        return ""
    if len(text) > LINK_MAX_LENGTH:
        raise ContentProblem("fieldTooLong")
    try:
        parts = urlsplit(text)
    except ValueError:
        raise ContentProblem("linkInvalid") from None
    if parts.scheme.lower() != "https" or not parts.hostname or " " in text:
        raise ContentProblem("linkInvalid")
    return text


def _new_restaurant(content: Mapping[str, Any]) -> dict[str, Any]:
    fields = _fields(content, frozenset({"name", "address", "city", "link", "note"}))
    if not fields.get("name"):
        raise ContentProblem("nameRequired")
    _capped(
        fields,
        {
            "name": NAME_MAX_LENGTH,
            "address": NAME_MAX_LENGTH,
            "city": CITY_MAX_LENGTH,
            "note": TEXT_MAX_LENGTH,
        },
    )
    return {
        "name": fields["name"],
        "address": fields.get("address", ""),
        "city": fields.get("city", ""),
        "link": _link(fields.get("link", "")),
        "note": fields.get("note", ""),
    }


RULES: Final[dict[str, ContentRule]] = {
    WAITER_LINE: _waiter_line,
    OUTDATED_MENU: _outdated_menu,
    PLACE_CORRECTION: _place_correction,
    NEW_RESTAURANT: _new_restaurant,
}
"""Each suggestion kind's rule; a report has none."""

NOT_EDITABLE: Final = REPORT_KINDS


def is_editable(kind: str) -> bool:
    """Whether the operator may edit a contribution of ``kind``."""
    return kind in RULES and kind not in NOT_EDITABLE


def clean_content(kind: str, content: Mapping[str, Any]) -> dict[str, Any]:
    """``content`` cleaned by ``kind``'s rule; :class:`ContentProblem`
    ``notEditable`` for a kind with none."""
    rule = RULES.get(kind)
    if rule is None or kind in NOT_EDITABLE:
        raise ContentProblem("notEditable")
    return rule(content)
