"""Keton's reasons and waiter lines (#523).

Keton predicts what is true of a dish (its *facts*), what to ask the kitchen
(its *flags*) and a rule code, but writes no text. :func:`keton_texts` turns
those into the ``why``, the waiter script lines and the hidden-carb texts of
one dish, from fixed bilingual templates.

* **Language** follows the dish, never a UI locale: the script is read aloud
  to a waiter in that restaurant. The dish is Hebrew when
  :func:`app.keto.rules.is_hebrew_dish` says so, the rule engine's own test
  (its name and description decide; its options only when both are empty,
  issue #279).
* **Script lines** follow :data:`SCRIPT_FACT_ORDER`, once each. The facts
  with no line (``keto_core``, ``carb_body``, ``coated``,
  ``sweet_or_starch_cooked_in``, ``keto_option_exists``) add nothing.
* **Hidden carbs** follow :data:`CHECK_FLAG_ORDER`. ``small_portion`` and
  ``gray_keto`` add nothing.
* **``why``** is the rule code's sentence, or the unsure sentence for an
  unsure dish.

The fact, flag and rule-code names are those of the training code
(``ml/tags/derive.py``: ``FACTS``, ``FLAGS`` and ``derive``'s restaurant
mode). An unknown name raises :class:`ValueError` rather than being dropped,
so a renamed fact cannot silently lose its waiter line.

Copy status:

* :data:`WAITER_LINES`, :data:`HIDDEN_CARB_QUESTIONS` and
  :data:`FALLBACK_QUESTION` are approved by the owner (2026-12-01; the
  ``adjustable_drink`` line is treated as approved, to confirm).
* :data:`DRAFT_COPY` (the ``why`` sentences and the hidden-carb ``source``
  names) is a **draft the owner has not approved**. Change it there.

Pure: no I/O, no clock, no network.
"""

from collections.abc import Iterable, Mapping
from dataclasses import dataclass
from typing import Final, NamedTuple

from app.keto.models import Dish
from app.keto.rules import is_hebrew_dish


class Bilingual(NamedTuple):
    """One piece of copy in both languages."""

    he: str
    """The Hebrew text."""
    en: str
    """The English text."""

    def pick(self, *, hebrew: bool) -> str:
        """The text in the dish's language."""
        return self.he if hebrew else self.en


FACTS: Final[tuple[str, ...]] = (
    "keto_core",
    "carb_body",
    "coated",
    "sweet_or_starch_cooked_in",
    "in_bread",
    "fixed_carb_side",
    "carb_choice",
    "carb_base_or_topping",
    "sweet_sauce_separable",
    "adjustable_drink",
    "keto_option_exists",
    "missing_info",
)
"""Every fact name Keton predicts, as ``FACTS`` in ``ml/tags/derive.py``."""

FLAGS: Final[tuple[str, ...]] = (
    "check_binder",
    "check_coating",
    "check_sugar_or_starch",
    "small_portion",
    "gray_keto",
)
"""Every flag name Keton predicts, as ``FLAGS`` in ``ml/tags/derive.py``."""

RULE_CODES: Final[tuple[str, ...]] = (
    "G1",
    "G2",
    "G3",
    "Y1",
    "Y2",
    "Y3",
    "Y4",
    "Y5",
    "Y6",
    "R1",
    "R2",
    "R3",
    "R4",
    "R5",
    "R6",
)
"""The rule codes of restaurant mode that carry a ``why``. ``N1`` (not a
dish) has none: such an item is never given a verdict."""

UNSURE: Final = "unsure"
"""The :data:`DRAFT_COPY` ``why`` key of an unsure dish."""

# --- Approved by the owner (2026-12-01): copy character for character. -------

WAITER_LINES: Final[Mapping[str, Bilingual]] = {
    "in_bread": Bilingual("בלי הלחם, בצלחת", "Without the bread, on a plate"),
    "fixed_carb_side": Bilingual(
        "להחליף את התוספת באופציה קיטוגנית", "Swap the side for a ketogenic option"
    ),
    "carb_choice": Bilingual(
        "לבחור את האפשרות בלי פחמימה", "Choose the option without carbs"
    ),
    "carb_base_or_topping": Bilingual(
        "בלי המצע / בלי התוספת מעל", "Without the base / without the topping"
    ),
    "sweet_sauce_separable": Bilingual(
        "בלי הרוטב המתוק, או רוטב בצד",
        "Without the sweet sauce, or sauce on the side",
    ),
    "adjustable_drink": Bilingual(
        "עם שמנת או חלב שקדים לא ממותק, בלי סוכר",
        "With cream or unsweetened almond milk, no sugar",
    ),
    "missing_info": Bilingual("לברר מה המנה מכילה", "Ask what the dish contains"),
}
"""The waiter line of each fact that has one, keyed by fact name. Approved."""

HIDDEN_CARB_QUESTIONS: Final[Mapping[str, Bilingual]] = {
    "check_binder": Bilingual(
        "לשאול אם יש פירורי לחם או עמילן בבשר",
        "Ask whether the meat has breadcrumbs or starch",
    ),
    "check_coating": Bilingual(
        "לוודא שהטיגון בלי קמח או בלילה",
        "Check that it is fried without flour or batter",
    ),
    "check_sugar_or_starch": Bilingual(
        "לשאול אם יש סוכר, עמילן או תפוח אדמה",
        "Ask whether it has sugar, starch or potato",
    ),
}
"""The hidden carb's ``waiterQuestion`` of each check flag. Approved."""

FALLBACK_QUESTION: Final = Bilingual(
    "לשאול את המטבח אם יש במנה פחמימות נסתרות",
    "Ask the kitchen whether the dish has hidden carbs",
)
"""The question for a yellow with no line and no flag, and for an unsure
dish. Approved."""

# --- DRAFT: not approved by the owner. Change the wording here. --------------


@dataclass(frozen=True)
class DraftCopy:
    """The copy the owner has not approved yet, kept in one place."""

    why: Mapping[str, Bilingual]
    """The ``why`` of each rule code in :data:`RULE_CODES`, plus
    :data:`UNSURE`."""
    hidden_carb_source: Mapping[str, Bilingual]
    """The hidden carb's ``source`` of each check flag."""


DRAFT_COPY: Final = DraftCopy(
    why={
        "G1": Bilingual("מנה קיטוגנית כמו שהיא", "Keto as served"),
        "G2": Bilingual("מטבל קיטוגני", "A keto dip"),
        "G3": Bilingual("משקה בלי סוכר", "A drink without sugar"),
        "Y1": Bilingual("מגיעה עם תוספת פחמימתית", "Comes with a carb side"),
        "Y2": Bilingual("מוגשת בתוך לחם", "Served in bread"),
        "Y3": Bilingual(
            "יש מצע, תוספת מעל או רוטב מתוק שאפשר להוריד",
            "Has a base, a topping or a sweet sauce that can be left off",
        ),
        "Y4": Bilingual("משקה שאפשר להתאים", "A drink that can be adjusted"),
        "Y5": Bilingual("חסר מידע על המנה", "Not enough information about the dish"),
        "Y6": Bilingual("יש פרט לברר עם המטבח", "One detail to check with the kitchen"),
        "R1": Bilingual("המנה עצמה פחמימה", "The dish itself is a carb"),
        "R2": Bilingual("מצופה בציפוי פחמימתי", "Has a carb coating"),
        "R3": Bilingual("מבושלת עם סוכר או עמילן", "Cooked with sugar or starch"),
        "R4": Bilingual("בתוך לחם, בלי עיקר קיטוגני", "In bread, with no keto core"),
        "R5": Bilingual("מטבל פחמימתי", "A carb dip"),
        "R6": Bilingual("ארוחה משולבת בלי עיקר קיטוגני", "A combo with no keto core"),
        UNSURE: Bilingual("לא בטוח שהמנה קיטוגנית", "Not sure this dish is keto"),
    },
    hidden_carb_source={
        "check_binder": Bilingual("חומר מקשר בבשר", "Binder in the meat"),
        "check_coating": Bilingual("ציפוי של קמח או בלילה", "Flour or batter coating"),
        "check_sugar_or_starch": Bilingual(
            "סוכר, עמילן או תפוח אדמה", "Sugar, starch or potato"
        ),
    },
)
"""The draft ``why`` sentences and hidden-carb sources. **Not approved.**"""

# --- Selection ----------------------------------------------------------------

SCRIPT_FACT_ORDER: Final[tuple[str, ...]] = tuple(WAITER_LINES)
"""The fixed order of the script lines: ``in_bread``, ``fixed_carb_side``,
``carb_choice``, ``carb_base_or_topping``, ``sweet_sauce_separable``,
``adjustable_drink``, ``missing_info``."""

CHECK_FLAG_ORDER: Final[tuple[str, ...]] = tuple(HIDDEN_CARB_QUESTIONS)
"""The fixed order of the hidden carbs: ``check_binder``, ``check_coating``,
``check_sugar_or_starch``."""


@dataclass(frozen=True)
class HiddenCarbText:
    """The two texts of one hidden carb, both non-blank."""

    source: str
    """What may hide the carb (draft copy)."""
    waiter_question: str
    """What to ask the waiter (approved copy)."""


@dataclass(frozen=True)
class KetonTexts:
    """The text of one dish, all in the dish's language."""

    is_hebrew: bool
    """Whether the dish, and so every text here, is Hebrew."""
    why: str
    """The rule code's sentence, or the unsure sentence."""
    script_lines: tuple[str, ...]
    """The waiter lines of the dish's facts, in :data:`SCRIPT_FACT_ORDER`;
    empty when no fact has a line. Joined with ``\\n`` they are a
    ``modification``."""
    hidden_carbs: tuple[HiddenCarbText, ...]
    """One per check flag, in :data:`CHECK_FLAG_ORDER`."""
    fallback_question: str
    """:data:`FALLBACK_QUESTION` in the dish's language."""


def _checked(names: Iterable[str], known: tuple[str, ...], what: str) -> set[str]:
    given = set(names)
    unknown = given - set(known)
    if unknown:
        raise ValueError(f"unknown {what}: {sorted(unknown)}")
    return given


def keton_texts(
    dish: Dish,
    *,
    rule_code: str,
    facts: Iterable[str],
    flags: Iterable[str],
    unsure: bool,
) -> KetonTexts:
    """The ``why``, script lines and hidden-carb texts of ``dish``.

    ``facts`` and ``flags`` are the names over their thresholds. Raises
    :class:`ValueError` for a fact or flag outside :data:`FACTS` or
    :data:`FLAGS`, and for a ``rule_code`` outside :data:`RULE_CODES`
    unless the dish is ``unsure`` (an unsure dish's ``why`` never reads
    the code).
    """
    given_facts = _checked(facts, FACTS, "fact")
    given_flags = _checked(flags, FLAGS, "flag")
    if not unsure and rule_code not in RULE_CODES:
        raise ValueError(f"no why for rule code {rule_code!r}")

    hebrew = is_hebrew_dish(dish)
    why_key = UNSURE if unsure else rule_code
    return KetonTexts(
        is_hebrew=hebrew,
        why=DRAFT_COPY.why[why_key].pick(hebrew=hebrew),
        script_lines=tuple(
            WAITER_LINES[fact].pick(hebrew=hebrew)
            for fact in SCRIPT_FACT_ORDER
            if fact in given_facts
        ),
        hidden_carbs=tuple(
            HiddenCarbText(
                source=DRAFT_COPY.hidden_carb_source[flag].pick(hebrew=hebrew),
                waiter_question=HIDDEN_CARB_QUESTIONS[flag].pick(hebrew=hebrew),
            )
            for flag in CHECK_FLAG_ORDER
            if flag in given_flags
        ),
        fallback_question=FALLBACK_QUESTION.pick(hebrew=hebrew),
    )
