"""Keton's word bank: the word in a dish that explains its verdict (#548).

Keton says *that* a dish is yellow or red and which facts and flags made it
so, but not *which word* of the dish did. This module looks for that word in
the dish's own text, from a hand-written bank (``word_bank.json`` beside this
file), so the reason can say "Comes with mashed potato" rather than "Comes
with a carb side".

**The bank.** One entry per word: ``word`` as menus write it, ``lang``
(``he`` or ``en``), ``explains`` (the facts and flags of :data:`EXPLAINABLE`
the word can stand for, written by hand) and an optional ``label`` (the form
shown, when it differs from ``word``). It is read and checked once, at
import: an unknown name, a blank word, a duplicate word in one language, a
word in the wrong script, or a word that both asserts a thing and asks about
it (see below) is a :class:`WordBankError`.

**Asserting and asking.** A fact *asserts* something about the dish ("a
schnitzel is coated"); a check flag only *raises a question* ("fried: ask
whether there is flour"). The bank keeps the two apart:

* an entry may not list a check flag together with the fact that flag asks
  about (:data:`QUESTION_OF`: ``check_coating`` with ``coated``,
  ``check_sugar_or_starch`` with ``sweet_or_starch_cooked_in``). A
  schnitzel is breaded by definition, so "schnitzel" lists ``coated`` and
  never ``check_coating``;
* a flag's question word is not named when the same text holds a word that
  asserts the answer (a "fried schnitzel" flagged ``check_coating`` names no
  word: the question would be silly).

**Matching** uses the rule engine's own two patterns and nothing else: a
Latin word is :func:`app.keto.patterns.latin_trigger_pattern` (ASCII word
boundaries, any case, a regular plural), a Hebrew word
:func:`app.keto.patterns.hebrew_trigger_pattern` (up to two prefix letters on
the left, strict on the right; no prefix for the vocabulary's
``noPrefixHebrewTriggers``). A match is skipped when the vocabulary's
``ketoQualifierGuards*`` entry for that word guards it ("אורז כרובית",
"zero cola") or when the word before it is an option-removal word ("בלי
פיתה", "no bun").

**Agreement** (:func:`named_words`). A word is named only for a fact or flag
Keton set on the dish, and only where :data:`RED_RULE_KEYS` and
:data:`YELLOW_KEYS` allow: a green dish and an unsure dish never get one. The
name and description are searched for every key; the options too only for
:data:`OPTION_TEXT_KEYS`. Where two bank matches overlap the longer wins,
whatever it explains ("פירורי לחם" is breadcrumbs, not bread). Words in the
dish's own language are preferred: a word of the other language is named
only when none of the dish's language is found (a Hebrew dish called
"Caribbean pizza" names "פיצה" once, not "פיצה, pizza"). At most
:data:`MAX_WORDS` labels are returned, in text order, with no duplicate.

:func:`named_why` turns the words into the ``why`` (the sentences are copy
approved on 2026-12-08 from ``constants.dart``, :data:`app.model.templates.DRAFT_COPY`).

The bank is read on the server only. It has no Dart twin and is not part of
the golden corpus; changing it needs no golden regeneration. Pure: no I/O
after import, no clock, no network.
"""

import json
import re
from collections.abc import Iterable, Mapping
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final

from app.keto.dart_text import utf16_len
from app.keto.models import Dish
from app.keto.normaliser import (
    contains_hebrew,
    dish_core_text,
    dish_rules_text,
    normalise,
)
from app.keto.patterns import hebrew_trigger_pattern, latin_trigger_pattern
from app.keto.rules import is_guarded, is_hebrew_dish
from app.keto.vocabulary import GuardWords, vocabulary
from app.model import templates

BANK_PATH: Final = Path(__file__).with_name("word_bank.json")
"""The packaged bank."""

ASSERTING: Final[tuple[str, ...]] = (
    "carb_body",
    "coated",
    "sweet_or_starch_cooked_in",
    "in_bread",
    "fixed_carb_side",
    "carb_choice",
    "carb_base_or_topping",
    "sweet_sauce_separable",
    "adjustable_drink",
)
"""The facts a word can explain: each asserts something about the dish."""

ASKING: Final[tuple[str, ...]] = (
    "check_binder",
    "check_coating",
    "check_sugar_or_starch",
)
"""The check flags a word can explain: each only raises a question."""

EXPLAINABLE: Final[tuple[str, ...]] = (*ASSERTING, *ASKING)
"""Every name an entry's ``explains`` may hold, in the order a word that
explains several keys is attributed to them."""

QUESTION_OF: Final[Mapping[str, str]] = {
    "check_coating": "coated",
    "check_sugar_or_starch": "sweet_or_starch_cooked_in",
}
"""Each check flag that asks about a fact, and that fact."""

OPTION_TEXT_KEYS: Final = frozenset({"carb_choice", "sweet_sauce_separable"})
"""The keys searched in the options too: they are about what the diner picks."""

RED_RULE_KEYS: Final[Mapping[str, frozenset[str]]] = {
    "R1": frozenset({"carb_body"}),
    "R2": frozenset({"coated"}),
    "R3": frozenset({"sweet_or_starch_cooked_in"}),
    "R4": frozenset({"in_bread"}),
    "R5": frozenset({"carb_body"}),
    "R6": frozenset(),
}
"""The keys a red dish's word may be named for, by rule code."""

YELLOW_KEYS: Final = frozenset(
    {
        "in_bread",
        "fixed_carb_side",
        "carb_choice",
        "carb_base_or_topping",
        "sweet_sauce_separable",
        "adjustable_drink",
        *ASKING,
    }
)
"""The keys a yellow dish's word may be named for."""

TEMPLATE_KEYS: Final[Mapping[str, frozenset[str]]] = {
    "R1": frozenset({"carb_body"}),
    "R2": frozenset({"coated"}),
    "R3": frozenset({"sweet_or_starch_cooked_in"}),
    "R4": frozenset({"in_bread"}),
    "R5": frozenset({"carb_body"}),
    "Y1": frozenset({"fixed_carb_side", "carb_choice"}),
    "Y2": frozenset({"in_bread"}),
    "Y3": frozenset({"carb_base_or_topping", "sweet_sauce_separable"}),
    "Y4": frozenset({"adjustable_drink"}),
    "Y6": frozenset(ASKING),
}
"""The keys each rule code's template sentence is about. When a named word
explains one of them, the named sentence says the same thing more exactly
and replaces the template; otherwise it follows it."""

MAX_WORDS: Final = 2
"""The most words one ``why`` names."""

SINGLE_WORD_KEYS: Final = frozenset({"carb_body"})
"""Keys named with one word only: a dish is based on one thing, and the
second carb word of a pizza or a hummus plate is a topping or a side
("Based on pizza", not "Based on pizza, pineapple")."""

WORD_SEPARATOR: Final = ", "
"""Between two words of one sentence."""

SENTENCE_SEPARATOR: Final = ". "
"""Between two sentences of one ``why``."""

MAX_WHY_UNITS: Final = 300
"""The longest named ``why``, in UTF-16 units: past it the template sentence
stands alone. The vocabulary's ``caps.maxWhyLength``, which a test pins it
equal to."""


class WordBankError(ValueError):
    """The bank file is malformed."""


@dataclass(frozen=True)
class BankEntry:
    """One checked, compiled bank word."""

    word: str
    """The word as menus write it."""
    lang: str
    """``he`` or ``en``."""
    explains: frozenset[str]
    """The facts and flags it can stand for."""
    label: str
    """The form shown to the user."""
    normalised: str
    """``word`` through :func:`app.keto.normaliser.normalise`."""
    pattern: re.Pattern[str]
    """The rule engine's pattern for it."""


@dataclass(frozen=True)
class NamedWord:
    """One word found in a dish, and the key it is named for."""

    label: str
    """The form shown to the user."""
    key: str
    """The fact or flag it explains on this dish."""
    start: int
    """Where it starts in the searched text."""


def _entry(raw: Any, where: str, no_prefix: frozenset[str]) -> BankEntry:
    if not isinstance(raw, dict):
        raise WordBankError(f"{where}: not an object")
    unknown_fields = set(raw) - {"word", "lang", "explains", "label"}
    if unknown_fields:
        raise WordBankError(f"{where}: unknown fields {sorted(unknown_fields)}")
    word = raw.get("word")
    if not isinstance(word, str) or not normalise(word):
        raise WordBankError(f"{where}: blank or missing word")
    lang = raw.get("lang")
    if lang not in ("he", "en"):
        raise WordBankError(f"{where} {word!r}: lang must be he or en, not {lang!r}")
    if contains_hebrew(word) != (lang == "he"):
        raise WordBankError(f"{where} {word!r}: the word is not in {lang}")
    explains = raw.get("explains")
    if not isinstance(explains, list) or not explains:
        raise WordBankError(f"{where} {word!r}: explains must be a non-empty list")
    names = set(explains)
    if len(names) != len(explains):
        raise WordBankError(f"{where} {word!r}: a name is listed twice")
    unknown = names - set(EXPLAINABLE)
    if unknown:
        raise WordBankError(f"{where} {word!r}: unknown names {sorted(unknown)}")
    for flag, fact in QUESTION_OF.items():
        if {flag, fact} <= names:
            raise WordBankError(
                f"{where} {word!r}: lists both {fact} (asserts) and {flag} (asks)"
            )
    label = raw.get("label", word)
    if not isinstance(label, str) or not label.strip():
        raise WordBankError(f"{where} {word!r}: blank label")
    normalised = normalise(word)
    pattern = (
        hebrew_trigger_pattern(normalised, allow_prefix=normalised not in no_prefix)
        if lang == "he"
        else latin_trigger_pattern(normalised, allow_plural=True)
    )
    return BankEntry(
        word=word,
        lang=lang,
        explains=frozenset(names),
        label=label.strip(),
        normalised=normalised,
        pattern=pattern,
    )


def parse_bank(raw: Any) -> tuple[BankEntry, ...]:
    """Check and compile a parsed bank file. Raises :class:`WordBankError`."""
    if not isinstance(raw, list):
        raise WordBankError("the bank must be a list of entries")
    no_prefix = frozenset(
        normalise(word) for word in vocabulary().no_prefix_hebrew_triggers
    )
    entries: list[BankEntry] = []
    seen: set[tuple[str, str]] = set()
    for index, item in enumerate(raw):
        entry = _entry(item, f"entry {index}", no_prefix)
        key = (entry.normalised, entry.lang)
        if key in seen:
            raise WordBankError(f"entry {index} {entry.word!r}: a duplicate")
        seen.add(key)
        entries.append(entry)
    return tuple(entries)


BANK: Final = parse_bank(json.loads(BANK_PATH.read_text(encoding="utf-8")))
"""The packaged bank, checked and compiled at import."""


def _guards() -> Mapping[str, GuardWords]:
    vocab = vocabulary()
    guards: dict[str, GuardWords] = {}
    for table in (vocab.keto_qualifier_guards_en, vocab.keto_qualifier_guards_he):
        for key, guard in table.items():
            guards[normalise(key)] = guard
    return guards


_GUARDS: Final = _guards()
_REMOVAL_WORDS: Final = frozenset(
    normalise(word)
    for word in (
        *vocabulary().option_removal_words_en,
        *vocabulary().option_removal_words_he,
    )
)


def _is_removed(text: str, start: int) -> bool:
    before = text[:start].split()
    return bool(before) and before[-1] in _REMOVAL_WORDS


def _matches(entry: BankEntry, text: str) -> Iterable[tuple[int, int]]:
    for found in entry.pattern.finditer(text):
        start, end = found.span()
        if is_guarded(text, start, end, _GUARDS.get(entry.normalised)):
            continue
        if _is_removed(text, start):
            continue
        yield start, end


def allowed_keys(
    *,
    colour: str,
    rule_code: str,
    facts: Iterable[str],
    flags: Iterable[str],
    unsure: bool,
) -> frozenset[str]:
    """The keys a word may be named for on this dish (the agreement table).

    ``colour`` is Keton's own colour (``orderAsIs``, ``modifiable``,
    ``nonKeto``), ``rule_code`` the code whose sentence the ``why`` takes.
    """
    if unsure or colour not in ("modifiable", "nonKeto"):
        return frozenset()
    own = frozenset(facts) | frozenset(flags)
    if colour == "nonKeto":
        return RED_RULE_KEYS.get(rule_code, frozenset()) & own
    return YELLOW_KEYS & own


def named_words(
    dish: Dish,
    *,
    colour: str,
    rule_code: str,
    facts: Iterable[str],
    flags: Iterable[str],
    unsure: bool,
) -> tuple[NamedWord, ...]:
    """Up to :data:`MAX_WORDS` bank words of ``dish`` that explain its
    verdict, in text order; empty when none agrees with Keton."""
    keys = allowed_keys(
        colour=colour, rule_code=rule_code, facts=facts, flags=flags, unsure=unsure
    )
    if not keys:
        return ()
    core_end = len(dish_core_text(dish))
    # The rules text starts with the core text, so one scan serves both: a
    # match that ends inside the core is in the name or description.
    text = dish_rules_text(dish)
    found = [
        (start, end, entry) for entry in BANK for start, end in _matches(entry, text)
    ]

    def found_for(key: str) -> list[tuple[int, int, BankEntry]]:
        in_options = key in OPTION_TEXT_KEYS
        return [
            match
            for match in found
            if key in match[2].explains and (in_options or match[1] <= core_end)
        ]

    def outranked(start: int, end: int) -> bool:
        # A longer bank match over the same text wins, whatever it explains:
        # "פירורי לחם" is not "לחם".
        return any(s < end and start < e and e - s > end - start for s, e, _ in found)

    spans: dict[tuple[int, int], tuple[str, BankEntry]] = {}
    for key in EXPLAINABLE:
        if key not in keys:
            continue
        asserted = QUESTION_OF.get(key)
        if asserted is not None and found_for(asserted):
            continue
        for start, end, entry in found_for(key):
            if not outranked(start, end):
                spans.setdefault((start, end), (key, entry))

    hebrew = is_hebrew_dish(dish)
    own_language = "he" if hebrew else "en"
    if any(entry.lang == own_language for _, entry in spans.values()):
        spans = {
            span: value
            for span, value in spans.items()
            if value[1].lang == own_language
        }

    named: list[NamedWord] = []
    for (start, _), (key, entry) in sorted(spans.items()):
        if any(word.label == entry.label for word in named):
            continue
        if key in SINGLE_WORD_KEYS and any(word.key == key for word in named):
            continue
        named.append(NamedWord(label=entry.label, key=key, start=start))
        if len(named) == MAX_WORDS:
            break
    return tuple(named)


def named_why(
    template_why: str, words: Iterable[NamedWord], *, rule_code: str, hebrew: bool
) -> str:
    """The ``why`` that names ``words``.

    One sentence per key, in the order its first word appears, each from
    :data:`app.model.templates.DRAFT_COPY`'s ``named_why`` with the key's
    words joined by :data:`WORD_SEPARATOR`. When a word explains a key the
    template sentence is about (:data:`TEMPLATE_KEYS`), the sentences replace
    the template; otherwise they follow it. With no word, or when the result
    would pass :data:`MAX_WHY_UNITS`, the template alone.
    """
    by_key: dict[str, list[str]] = {}
    for word in words:
        by_key.setdefault(word.key, []).append(word.label)
    if not by_key:
        return template_why
    sentences = [
        templates.DRAFT_COPY.named_why[key]
        .pick(hebrew=hebrew)
        .replace("{words}", WORD_SEPARATOR.join(labels))
        for key, labels in by_key.items()
    ]
    if not set(by_key) & TEMPLATE_KEYS.get(rule_code, frozenset()):
        sentences.insert(0, template_why)
    why = SENTENCE_SEPARATOR.join(sentences)
    return template_why if utf16_len(why) > MAX_WHY_UNITS else why
