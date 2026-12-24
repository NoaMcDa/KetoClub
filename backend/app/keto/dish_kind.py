"""What a menu line is: food, a drink, an extra or a notice (D21).

The Python twin of ``lib/utils/dish_kind.dart`` (architecture.md D21, D25).
Only food counts toward the keto score and the verdict counts
(:mod:`app.keto.score`); every kind is still classified and listed. The kind
is computed, never stored. Evidence is read in order — the category heading
first, the dish name second, never the description — and on doubt the
answer is food.
"""

import re
from collections.abc import Sequence
from dataclasses import dataclass
from enum import StrEnum
from functools import cache

from app.keto.dart_text import dart_trim
from app.keto.models import Dish, Menu
from app.keto.normaliser import normalise
from app.keto.patterns import hebrew_trigger_pattern, latin_trigger_pattern
from app.keto.vocabulary import vocabulary


class DishKind(StrEnum):
    """Dart ``DishKind``; the value is the Dart enum ``name``."""

    FOOD = "food"
    DRINK = "drink"
    EXTRA = "extra"
    NOTICE = "notice"

    @property
    def counts_toward_score(self) -> bool:
        """Dart ``countsTowardScore``: true for :attr:`FOOD` only."""
        return self is DishKind.FOOD


@dataclass(frozen=True, slots=True)
class _WordList:
    """One compiled vocabulary list (Dart ``_Vocabulary``)."""

    patterns: tuple[re.Pattern[str], ...]

    @classmethod
    def of(
        cls, en: Sequence[str], he: Sequence[str], *, allow_hebrew_prefix: bool
    ) -> "_WordList":
        return cls(
            tuple(latin_trigger_pattern(normalise(word)) for word in en)
            + tuple(
                hebrew_trigger_pattern(
                    normalise(word), allow_prefix=allow_hebrew_prefix
                )
                for word in he
            )
        )

    def matches(self, normalised: str) -> bool:
        return any(pattern.search(normalised) for pattern in self.patterns)


@dataclass(frozen=True, slots=True)
class _Lists:
    drink_categories: _WordList
    extra_categories: _WordList
    food_categories: _WordList
    notices: _WordList
    notice_lines: _WordList
    drink_names: _WordList
    drink_name_guards: _WordList
    extra_names: _WordList
    plain_drink_names: _WordList
    mixed_drinks: _WordList
    wine_headings: _WordList
    drink_heading_guards: _WordList
    drink_heading_bases: tuple[tuple[re.Pattern[str], str], ...]


@cache
def _lists() -> _Lists:
    words = vocabulary().dish_kinds
    prefix = words.hebrew_prefix_allowed
    return _Lists(
        drink_categories=_WordList.of(
            words.drink_category_words_en,
            words.drink_category_words_he,
            allow_hebrew_prefix=prefix.drink_categories,
        ),
        extra_categories=_WordList.of(
            words.extra_category_words_en,
            words.extra_category_words_he,
            allow_hebrew_prefix=prefix.extra_categories,
        ),
        food_categories=_WordList.of(
            words.food_category_words_en,
            words.food_category_words_he,
            allow_hebrew_prefix=prefix.food_categories,
        ),
        notices=_WordList.of(
            words.notice_category_words_en,
            words.notice_category_words_he,
            allow_hebrew_prefix=prefix.notice,
        ),
        notice_lines=_WordList.of(
            words.notice_line_words_en,
            words.notice_line_words_he,
            allow_hebrew_prefix=prefix.notice_lines,
        ),
        drink_names=_WordList.of(
            words.drink_name_triggers_en,
            words.drink_name_triggers_he,
            allow_hebrew_prefix=prefix.drink_names,
        ),
        drink_name_guards=_WordList.of(
            words.drink_name_guard_words_en,
            words.drink_name_guard_words_he,
            allow_hebrew_prefix=prefix.drink_name_guards,
        ),
        extra_names=_WordList.of(
            words.extra_name_words_en,
            words.extra_name_words_he,
            allow_hebrew_prefix=prefix.extra_names,
        ),
        plain_drink_names=_WordList.of(
            words.plain_drink_words_en,
            words.plain_drink_words_he,
            allow_hebrew_prefix=prefix.plain_drink_names,
        ),
        mixed_drinks=_WordList.of(
            words.mixed_drink_words, words.mixed_drink_words, allow_hebrew_prefix=True
        ),
        wine_headings=_WordList.of(
            words.wine_heading_words,
            words.wine_heading_words,
            allow_hebrew_prefix=False,
        ),
        drink_heading_guards=_WordList.of(
            words.drink_heading_guard_words_en,
            words.drink_heading_guard_words_he,
            allow_hebrew_prefix=prefix.drink_heading_guards,
        ),
        drink_heading_bases=(
            *(
                (latin_trigger_pattern(normalise(word)), label)
                for word, label in words.drink_heading_bases_en.items()
            ),
            *(
                (
                    hebrew_trigger_pattern(
                        normalise(word), allow_prefix=prefix.drink_headings
                    ),
                    label,
                )
                for word, label in words.drink_heading_bases_he.items()
            ),
        ),
    )


def category_kind_of(category_name: str) -> DishKind:
    """Dart ``categoryKindOf``: the kind a heading alone implies, or food.

    A notice word wins; then a food word vetoes (the heading decides
    nothing); then a drink word, then an extras word.
    """
    heading = normalise(category_name)
    if not heading:
        return DishKind.FOOD
    lists = _lists()
    if lists.notices.matches(heading):
        return DishKind.NOTICE
    if lists.food_categories.matches(heading):
        return DishKind.FOOD
    if lists.drink_categories.matches(heading):
        return DishKind.DRINK
    if lists.extra_categories.matches(heading):
        return DishKind.EXTRA
    return DishKind.FOOD


def is_notice_line(text: str) -> bool:
    """Dart ``isNoticeLine`` (#620): whether ``text``, a line of a menu,
    speaks about the whole menu rather than naming something to order
    (``noticeLineWords``: ``Prices include VAT``, ``שירות 12% לא כלול``).
    The one test :func:`dish_kind_of` and the paste reader share. A line
    holding a phone number is one too (#631)."""
    return holds_venue_details(text) or _lists().notice_lines.matches(normalise(text))


_PHONE_NUMBER = re.compile(
    r"(?<![0-9])(?:\+972[- ]?|0)[0-9]{1,2}[- ]?[0-9]{3}[- ]?[0-9]{4}(?![0-9])"
)
"""Dart ``_phoneNumber``: an Israeli phone number (#631)."""


def holds_phone_number(text: str) -> bool:
    """Dart ``holdsPhoneNumber`` (#631): whether ``text`` holds a phone
    number, which no dish's name does."""
    return _PHONE_NUMBER.search(text) is not None


_WS = "[\t\n\v\f\r    -     　﻿]"
"""One Dart ``\\s`` character (ECMAScript whitespace)."""
_NOT_WS = "[^\t\n\v\f\r    -     　﻿]"
"""One Dart ``\\S`` character."""

_OPENING_HOURS = re.compile(
    rf"^(?:(?:פתוח|פתוחה|פתוחים|open){_WS}+)?"
    rf"(?:(?:בימים|ימים|ימי|יום|daily){_WS}+)?"
    rf"(?:(?:מ|from){_WS}*-?{_WS}*)?"
    rf"(?:[0-9]{{1,2}}:[0-9]{{2}}(?![0-9])"
    rf"|[א-וש][\x27׳]{_WS}*[-–—]{_WS}*[א-וש][\x27׳]"
    rf"|[א-וש][\x27׳]{_WS}+[0-9]{{1,2}}:[0-9]{{2}}"
    rf"|(?:sun|mon|tue|wed|thu|fri|sat)[a-z]*\.?{_WS}*[-–—]{_WS}*"
    rf"(?:sun|mon|tue|wed|thu|fri|sat)[a-z]*)",
    re.IGNORECASE | re.ASCII,
)
"""Dart ``_openingHours`` (R5): a line of opening hours, from its start."""

_STREET_ADDRESS = re.compile(
    rf"^(?:(?:רחוב|שדרות){_WS}+|(?:רח|שד)[\x27׳.]{_WS}*){_NOT_WS}+"
    rf"(?:{_WS}+{_NOT_WS}+){{0,3}}?{_WS}+[0-9]{{1,4}}(?![0-9])"
    rf"|^[0-9]{{1,4}}{_WS}+[a-z]+(?:{_WS}+[a-z]+){{0,2}}{_WS}+"
    r"(?:st|street|ave|avenue|rd|road|blvd|boulevard)\b",
    re.IGNORECASE | re.ASCII,
)
"""Dart ``_streetAddress`` (R5): a street address, from the line's start."""


def holds_venue_details(text: str) -> bool:
    """Dart ``holdsVenueDetails`` (#631, R5): whether ``text`` holds a phone
    number, opening hours or a street address, so it is a notice."""
    trimmed = dart_trim(text)
    return (
        holds_phone_number(trimmed)
        or _OPENING_HOURS.search(trimmed) is not None
        or _STREET_ADDRESS.search(trimmed) is not None
    )


def dish_kind_of(*, category: str, dish: Dish) -> DishKind:
    """Dart ``dishKindOf``: the heading decides when it can; otherwise the
    dish *name* (never the description): a notice word at a price of zero is
    a notice, a drink word with no ingredient guard is a drink, anything
    else is food. A line about the whole menu (``noticeLineWords``,
    #613) at a price of zero is a notice under any heading but a notice
    one, which already makes it one."""
    from_heading = category_kind_of(category)
    if from_heading is DishKind.NOTICE:
        return from_heading
    name = normalise(dish.name)
    lists = _lists()
    if dish.price == 0 and (
        lists.notice_lines.matches(name) or holds_venue_details(dish.name)
    ):
        return DishKind.NOTICE
    if from_heading is not DishKind.FOOD:
        return from_heading
    if not name:
        return DishKind.FOOD
    if dish.price == 0 and lists.notices.matches(name):
        return DishKind.NOTICE
    if lists.extra_names.matches(name):
        return DishKind.EXTRA
    if lists.drink_names.matches(name) and not lists.drink_name_guards.matches(name):
        return DishKind.DRINK
    return DishKind.FOOD


def heading_drink_base(*, category: str, dish: Dish) -> str | None:
    """Dart ``headingDrinkBase``: the red base a drink takes from a beer,
    juice or shake heading (issue #474), or ``None`` for anything that is
    not a drink, a plain drink, a guarded name or another heading."""
    if dish_kind_of(category=category, dish=dish) is not DishKind.DRINK:
        return None
    heading = normalise(category)
    name = normalise(dish.name)
    lists = _lists()
    if lists.plain_drink_names.matches(name) or lists.drink_heading_guards.matches(
        name
    ):
        return None
    for pattern, label in lists.drink_heading_bases:
        if pattern.search(heading):
            return label
    return None


def recognises_drink(*, category: str, dish: Dish) -> bool:
    """Dart ``recognisesDrink`` (D89): whether the vocabulary knows what the
    drink ``dish`` is, by a plain drink word in its name or a wine heading. A
    cocktail can be anything."""
    name = normalise(dish.name)
    lists = _lists()
    if lists.mixed_drinks.matches(name):
        return False
    return (
        lists.plain_drink_names.matches(name)
        or lists.drink_heading_guards.matches(name)
        or lists.wine_headings.matches(normalise(category))
    )


def dish_kinds_of(menu: Menu) -> dict[str, DishKind]:
    """Dart ``dishKindsOf``: every dish's kind by dish id, in menu order. A
    dish id listed under two categories takes the first one's heading."""
    kinds: dict[str, DishKind] = {}
    for category in menu.categories:
        for dish in category.dishes:
            if dish.id not in kinds:
                kinds[dish.id] = dish_kind_of(category=category.name, dish=dish)
    return kinds
