"""Keton's reasons and waiter lines (#523).

Keton predicts what is true of a dish (its *facts*), what to ask the kitchen
(its *flags*) and a rule code, but writes no text. :func:`keton_texts` turns
those into the ``why``, the waiter script lines and the hidden-carb texts of
one dish, from fixed bilingual templates.

* **Language** follows the dish, never a UI locale: the script is read aloud
  to a waiter in that restaurant. The dish is Hebrew when
  :func:`app.keto.rules.is_hebrew_dish` says so, the rule engine's own test
  (its name and description decide; its options only when both are empty,
  issue #279). The ``why`` is the exception (#601, D41): it is read by the
  user, so it is also given in every interface language
  (:attr:`KetonTexts.why_by_language`) and the app shows its own.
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

Copy: the wording is not typed here. Dart writes it once, in
``lib/utils/constants.dart`` (``ketonWaiterLinesEn`` and its siblings), and
this module reads it from ``vocabulary.json``'s ``keton`` section, the way
the rule engine reads its vocabulary (D25). Its status:

* :data:`WAITER_LINES`, :data:`HIDDEN_CARB_QUESTIONS` and
  :data:`FALLBACK_QUESTION` are approved by the owner (2026-12-01; the
  ``adjustable_drink`` line is treated as approved, to confirm).
* :data:`DRAFT_COPY` (the ``why`` sentences, the hidden-carb ``source``
  names, since #548 the sentences that name a dish's word, and the
  choose-options line of #525, the vocabulary's ``keton.draft``) is a
  copy the owner approved on 2026-12-08 (it was a draft; the names keep
  "draft" so the vocabulary's bytes do not change).

:func:`keton_texts` is pure: no I/O, no clock, no network. The packaged
vocabulary is read once, when this module is imported.
"""

from collections.abc import Iterable, Mapping
from dataclasses import dataclass
from types import MappingProxyType
from typing import Final, NamedTuple

from app.keto.language import reasons_by_language
from app.keto.models import Dish
from app.keto.rules import is_hebrew_dish
from app.keto.vocabulary import vocabulary


class Bilingual(NamedTuple):
    """One piece of copy in both languages."""

    he: str
    """The Hebrew text."""
    en: str
    """The English text."""

    def pick(self, *, hebrew: bool) -> str:
        """The text in the dish's language."""
        return self.he if hebrew else self.en

    def by_language(self) -> dict[str, str]:
        """The text in every interface language, keyed by language code
        (:func:`app.keto.language.reasons_by_language`, #601)."""
        return reasons_by_language(en=self.en, he=self.he)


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

# --- The copy, read from the vocabulary ----------------------------------------
#
# The wording is written once, in ``lib/utils/constants.dart`` (the ``keton*``
# constants), and reaches Python through ``vocabulary.json``'s ``keton``
# section (``app.keto.vocabulary.KetonTemplates``). Change it there, then
# regenerate the goldens.


def _bilingual(
    en: tuple[tuple[str, str], ...], he: tuple[tuple[str, str], ...], what: str
) -> Mapping[str, Bilingual]:
    """``en`` and ``he`` zipped by key, in their (shared) order."""
    if [key for key, _ in en] != [key for key, _ in he]:
        raise ValueError(f"{what}: the English and Hebrew keys differ")
    hebrew = dict(he)
    return MappingProxyType({key: Bilingual(hebrew[key], text) for key, text in en})


_KETON: Final = vocabulary().keton

# Approved by the owner (2026-12-01).

WAITER_LINES: Final[Mapping[str, Bilingual]] = _bilingual(
    _KETON.waiter_lines_en, _KETON.waiter_lines_he, "waiter lines"
)
"""The waiter line of each fact that has one, keyed by fact name. Approved."""

HIDDEN_CARB_QUESTIONS: Final[Mapping[str, Bilingual]] = _bilingual(
    _KETON.hidden_carb_questions_en,
    _KETON.hidden_carb_questions_he,
    "hidden-carb questions",
)
"""The hidden carb's ``waiterQuestion`` of each check flag. Approved."""

FALLBACK_QUESTION: Final = Bilingual(
    _KETON.fallback_question_he, _KETON.fallback_question_en
)
"""The question for a yellow with no line and no flag, and for an unsure
dish. Approved."""

# Approved by the owner on 2026-12-08 (the names still say draft).


@dataclass(frozen=True)
class DraftCopy:
    """The copy the owner approved on 2026-12-08, kept in one place."""

    why: Mapping[str, Bilingual]
    """The ``why`` of each rule code in :data:`RULE_CODES`, plus
    :data:`UNSURE`."""
    hidden_carb_source: Mapping[str, Bilingual]
    """The hidden carb's ``source`` of each check flag."""
    named_why: Mapping[str, Bilingual]
    """The sentence naming a dish's word, per fact or check flag it can
    explain, with a ``{words}`` slot (#548, :mod:`app.model.word_bank`)."""
    choose_options: Bilingual
    """The line naming a mandatory choice's keto values (#525), with
    :data:`CHOOSE_OPTIONS_PLACEHOLDER` where the values go."""


UNSURE: Final = _KETON.draft.unsure_key
"""The :data:`DRAFT_COPY` ``why`` key of an unsure dish."""

DRAFT_COPY: Final = DraftCopy(
    why=_bilingual(_KETON.draft.why_en, _KETON.draft.why_he, "why"),
    hidden_carb_source=_bilingual(
        _KETON.draft.hidden_carb_sources_en,
        _KETON.draft.hidden_carb_sources_he,
        "hidden-carb sources",
    ),
    named_why=_bilingual(
        _KETON.draft.named_why_en, _KETON.draft.named_why_he, "named why"
    ),
    choose_options=Bilingual(
        _KETON.draft.choose_options_he, _KETON.draft.choose_options_en
    ),
)
"""The draft ``why`` sentences, hidden-carb sources, naming sentences and
choose-options line. **Approved 2026-12-08.**"""

CHOOSE_OPTIONS_PLACEHOLDER: Final = _KETON.draft.choose_options_placeholder
"""Where the named values go in ``DRAFT_COPY.choose_options``."""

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
    """The text of one dish, in the dish's language but for
    :attr:`why_by_language`."""

    is_hebrew: bool
    """Whether the dish, and so every text here, is Hebrew."""
    why: str
    """The rule code's sentence, or the unsure sentence."""
    why_by_language: Mapping[str, str]
    """:attr:`why` in every interface language, keyed by language code
    (#601): the user reads the reason in the app's language."""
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
        why_by_language=MappingProxyType(DRAFT_COPY.why[why_key].by_language()),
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
