"""The language a menu is written in, by the script of its dishes (D40, #579).

A port of the Dart ``lib/utils/menu_language.dart``; the golden
``menu_language.json`` pins the two together (D25). It only *reads* the
language: which engine answers each one is decided in one place,
``app.services.classify.engine_plan``.

Each dish id is counted once, with the kind its first listing gives it
(:func:`app.keto.dish_kind.dish_kinds_of`); a notice line is never counted,
nor a dish with no letter in its name or description. Only
food dishes are counted when any food dish has a letter (a Hebrew bar menu
lists its cocktails by their English names); with none, every dish but a
notice line is. A menu is ``en`` when its Latin-only dishes are more than
``ENGLISH_SHARE_THRESHOLD`` of the counted ones, ``other`` when its dishes
with no Hebrew letter (Latin and any other script, issue #632) are,
``unknown`` when none was counted, and ``he`` otherwise. A menu with a
Hebrew part of its own (#725: its Hebrew dishes at least
``HEBREW_PART_SHARE`` of the counted ones and at least
``HEBREW_PART_MIN_DISHES``) is ``he`` too, and :func:`served_part` sets its
other dishes aside from the engines. A category
heading is never read: a pasted menu's first heading is named in the UI's
language.

It also names the languages a dish's *reason* is written in (D41, #601):
:func:`reasons_by_language`, the Dart ``reasonsByLanguage``. A reason
follows the app's interface language, not the menu's, so both engines write
it in every one of :data:`REASON_LANGUAGES` and the app shows the one it is
displayed in; the waiter lines stay in the menu's language.
"""

import re
from dataclasses import dataclass
from typing import Final, Literal

import regex

from app.keto.dish_kind import DishKind, dish_kinds_of
from app.keto.models import Dish, Menu
from app.keto.normaliser import contains_hebrew
from app.keto.vocabulary import vocabulary

REASON_LANGUAGES: Final = vocabulary().reason_languages
"""``reasonLanguages``: the interface languages every reason is written in,
in the order both engines write them, from the golden vocabulary (``en``,
``he``)."""


def reasons_by_language(*, en: str, he: str) -> dict[str, str]:
    """``reasonsByLanguage``: ``en`` and ``he``, one reason in each interface
    language, keyed by :data:`REASON_LANGUAGES` in its order: an
    ``AnalysedDish.why_by_language``. Raises :class:`KeyError` if the
    vocabulary ever names a language with no text here."""
    by_language = {"en": en, "he": he}
    return {language: by_language[language] for language in REASON_LANGUAGES}


MenuLanguage = Literal["he", "en", "unknown", "other"]
"""The Dart ``MenuLanguage`` names."""

ENGLISH_SHARE_THRESHOLD: Final = 0.5
"""``englishShareThreshold``: the share of counted dishes that must be
written in Latin script only for the menu to be ``en`` (a strict majority;
a tie stays ``he``)."""

HEBREW_PART_SHARE: Final = 0.4
"""``hebrewPartShare``: the least share of the counted dishes a menu's Hebrew
dishes must be for it to have a Hebrew part of its own (#725). A menu
printed in Hebrew and then in English sits near half; an English menu naming
a dish or two in Hebrew sits far lower."""

HEBREW_PART_MIN_DISHES: Final = 3
"""``hebrewPartMinDishes``: the fewest Hebrew dishes that make a Hebrew part
of their own (#725)."""

_LATIN_LETTER: Final = re.compile("[A-Za-zÀ-ÖØ-öø-ɏ]")
"""``_latinLetter``: ASCII, Latin-1 Supplement without × and ÷, and Latin
Extended-A and -B."""

_LETTER: Final = regex.compile(r"\p{L}")
"""``_letter``: a letter of any script (Cyrillic, Arabic, Greek)."""

_Script = Literal["hebrew", "latin", "other", "none"]


def _script_of(dish: Dish) -> _Script:
    text = f"{dish.name} {dish.description}"
    if contains_hebrew(text):
        return "hebrew"
    if _LATIN_LETTER.search(text):
        return "latin"
    if _LETTER.search(text):
        return "other"
    return "none"


@dataclass(frozen=True, slots=True)
class MenuScriptTally:
    """``MenuScriptTally``: the Hebrew, Latin and other-script dishes
    counted, and whether only food dishes were."""

    hebrew: int
    latin: int
    food_only: bool
    other_script: int = 0

    @property
    def language(self) -> MenuLanguage:
        """``MenuScriptTally.language``: ``he`` also for a :attr:`bilingual`
        menu (#725)."""
        counted = self.hebrew + self.latin + self.other_script
        if counted == 0:
            return "unknown"
        share = ENGLISH_SHARE_THRESHOLD * counted
        if self.latin + self.other_script <= share or self.bilingual:
            return "he"
        return "en" if self.latin > share else "other"

    @property
    def bilingual(self) -> bool:
        """``MenuScriptTally.bilingual``: a Hebrew part of its own beside a
        larger part in other scripts (#725). More than
        :data:`ENGLISH_SHARE_THRESHOLD` of the counted dishes have no Hebrew
        letter, yet the Hebrew ones are at least :data:`HEBREW_PART_SHARE`
        of them and at least :data:`HEBREW_PART_MIN_DISHES`. Only that part
        goes to an engine (:func:`served_part`)."""
        counted = self.hebrew + self.latin + self.other_script
        if counted == 0:
            return False
        if self.latin + self.other_script <= ENGLISH_SHARE_THRESHOLD * counted:
            return False
        return (
            self.hebrew >= HEBREW_PART_MIN_DISHES
            and self.hebrew >= HEBREW_PART_SHARE * counted
        )


def menu_script_tally(menu: Menu) -> MenuScriptTally:
    """``menuScriptTally``: ``menu``'s dishes counted by script."""
    kinds = dish_kinds_of(menu)
    seen: set[str] = set()
    food_hebrew = food_latin = food_other = 0
    all_hebrew = all_latin = all_other = 0
    for dish in menu.all_dishes():
        if dish.id in seen:
            continue
        seen.add(dish.id)
        kind = kinds.get(dish.id, DishKind.FOOD)
        if kind is DishKind.NOTICE:
            continue
        script = _script_of(dish)
        if script == "hebrew":
            all_hebrew += 1
            if kind is DishKind.FOOD:
                food_hebrew += 1
        elif script == "latin":
            all_latin += 1
            if kind is DishKind.FOOD:
                food_latin += 1
        elif script == "other":
            all_other += 1
            if kind is DishKind.FOOD:
                food_other += 1
    if food_hebrew + food_latin + food_other > 0:
        return MenuScriptTally(
            hebrew=food_hebrew,
            latin=food_latin,
            food_only=True,
            other_script=food_other,
        )
    return MenuScriptTally(
        hebrew=all_hebrew, latin=all_latin, food_only=False, other_script=all_other
    )


def menu_language(menu: Menu) -> MenuLanguage:
    """``menuLanguageOf``: the language ``menu`` is written in. Pure."""
    return menu_script_tally(menu).language


@dataclass(frozen=True, slots=True)
class ServedPart:
    """``ServedMenuPart``: the part of a menu an engine answers, and the
    names of the dishes set aside from it, in menu order (#725)."""

    menu: Menu
    withheld: tuple[str, ...]


def served_part(menu: Menu) -> ServedPart:
    """``servedPartOf``: ``menu`` split into the part an engine answers and
    the names of the dishes it leaves unclassified (#725, D40). Pure.

    For a :attr:`MenuScriptTally.bilingual` menu, every dish but a notice
    line whose name and description have letters and no Hebrew one is
    withheld (decided by each dish id's first listing): its English copies,
    its drinks named in English, any dish in another script. Each listing of
    a withheld dish is taken out and its name kept, and a category left with
    no dish is dropped. Any other menu is ``menu`` itself, nothing withheld.
    """
    if not menu_script_tally(menu).bilingual:
        return ServedPart(menu, ())
    kinds = dish_kinds_of(menu)
    seen: set[str] = set()
    withheld_ids: set[str] = set()
    for dish in menu.all_dishes():
        if dish.id in seen:
            continue
        seen.add(dish.id)
        if kinds.get(dish.id, DishKind.FOOD) is DishKind.NOTICE:
            continue
        if _script_of(dish) in ("latin", "other"):
            withheld_ids.add(dish.id)
    withheld: list[str] = []
    categories = []
    for category in menu.categories:
        kept = []
        for dish in category.dishes:
            if dish.id in withheld_ids:
                withheld.append(dish.name)
            else:
                kept.append(dish)
        if kept:
            categories.append(category.model_copy(update={"dishes": kept}))
    return ServedPart(
        menu.model_copy(update={"categories": categories}), tuple(withheld)
    )
