"""The keto vocabulary, read from ``vocabulary.json`` (architecture.md D25).

``vocabulary.json`` beside this module is a byte-for-byte copy of the golden
``tests/fixtures/golden/vocabulary.json``, which the Dart exporter
(``tool/golden/golden_export.dart``) writes from ``lib/utils/constants.dart``
and the private values it reads back from the Dart code. A test asserts the
two files are identical, so the Python port can never drift from the Dart
vocabulary without that test failing.

:func:`vocabulary` parses the file once (cached) into frozen dataclasses with
typed accessors. Every list is a ``tuple`` and every map a read-only
``Mapping``, so nothing downstream can mutate the shared value.

**Key order.** The golden files sort every object's keys, so a ``Mapping``
here iterates in sorted (UTF-16 code unit) order, not the Dart
``constants.dart`` insertion order. Where that order matters to the rule
engine the exporter wrote an ordered list of pairs instead
(``carbModifiersEn``/``carbModifiersHe``), kept here as a tuple of pairs.
"""

import json
from collections.abc import Mapping
from dataclasses import dataclass
from functools import cache
from pathlib import Path
from types import MappingProxyType
from typing import Any, Final

VOCABULARY_PATH: Final = Path(__file__).with_name("vocabulary.json")
"""The packaged copy of the golden vocabulary."""


# --- typed readers --------------------------------------------------------------


def _obj(value: Any, where: str) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise ValueError(f"{where}: expected an object")
    return value


def _str(value: Any, where: str) -> str:
    if not isinstance(value, str):
        raise ValueError(f"{where}: expected a string")
    return value


def _int(value: Any, where: str) -> int:
    if not isinstance(value, int) or isinstance(value, bool):
        raise ValueError(f"{where}: expected an integer")
    return value


def _float(value: Any, where: str) -> float:
    if not isinstance(value, int | float) or isinstance(value, bool):
        raise ValueError(f"{where}: expected a number")
    return float(value)


def _bool(value: Any, where: str) -> bool:
    if not isinstance(value, bool):
        raise ValueError(f"{where}: expected a boolean")
    return value


def _strs(value: Any, where: str) -> tuple[str, ...]:
    if not isinstance(value, list):
        raise ValueError(f"{where}: expected a list")
    return tuple(_str(item, f"{where}[]") for item in value)


def _str_map(value: Any, where: str) -> Mapping[str, str]:
    raw = _obj(value, where)
    return MappingProxyType(
        {key: _str(item, f"{where}.{key}") for key, item in raw.items()}
    )


def _strs_map(value: Any, where: str) -> Mapping[str, tuple[str, ...]]:
    raw = _obj(value, where)
    return MappingProxyType(
        {key: _strs(item, f"{where}.{key}") for key, item in raw.items()}
    )


def _pairs(value: Any, where: str) -> tuple[tuple[str, str], ...]:
    if not isinstance(value, list):
        raise ValueError(f"{where}: expected a list of pairs")
    pairs: list[tuple[str, str]] = []
    for item in value:
        if not isinstance(item, list) or len(item) != 2:
            raise ValueError(f"{where}: expected a [key, value] pair")
        pairs.append((_str(item[0], where), _str(item[1], where)))
    return tuple(pairs)


# --- the sections -----------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class GuardWords:
    """Dart ``GuardWords``: words that, within two words of a trigger,
    rescue it (``before`` the trigger or ``after`` it)."""

    before: tuple[str, ...]
    after: tuple[str, ...]


def _guards(value: Any, where: str) -> Mapping[str, GuardWords]:
    raw = _obj(value, where)
    return MappingProxyType(
        {
            key: GuardWords(
                before=_strs(_obj(item, where)["before"], f"{where}.{key}.before"),
                after=_strs(_obj(item, where)["after"], f"{where}.{key}.after"),
            )
            for key, item in raw.items()
        }
    )


@dataclass(frozen=True, slots=True)
class HebrewPrefixAllowed:
    """Which ``dish_kind`` vocabularies match Hebrew with the permissive
    prefix (private to ``utils/dish_kind.dart``)."""

    drink_categories: bool
    extra_categories: bool
    food_categories: bool
    notice: bool
    notice_lines: bool
    drink_names: bool
    drink_name_guards: bool
    extra_names: bool
    plain_drink_names: bool
    drink_headings: bool
    drink_heading_guards: bool


@dataclass(frozen=True, slots=True)
class DishKindWords:
    """The D21 dish-kind vocabularies (``constants.dart``)."""

    drink_category_words_en: tuple[str, ...]
    drink_category_words_he: tuple[str, ...]
    extra_category_words_en: tuple[str, ...]
    extra_category_words_he: tuple[str, ...]
    food_category_words_en: tuple[str, ...]
    food_category_words_he: tuple[str, ...]
    notice_category_words_en: tuple[str, ...]
    notice_category_words_he: tuple[str, ...]
    notice_line_words_en: tuple[str, ...]
    notice_line_words_he: tuple[str, ...]
    yellow_drink_triggers_en: tuple[str, ...]
    yellow_drink_triggers_he: tuple[str, ...]
    plain_drink_words_en: tuple[str, ...]
    plain_drink_words_he: tuple[str, ...]
    mixed_drink_words: tuple[str, ...]
    wine_heading_words: tuple[str, ...]
    drink_name_triggers_en: tuple[str, ...]
    drink_name_triggers_he: tuple[str, ...]
    drink_name_guard_words_en: tuple[str, ...]
    drink_name_guard_words_he: tuple[str, ...]
    extra_name_words_en: tuple[str, ...]
    extra_name_words_he: tuple[str, ...]
    drink_heading_bases_en: Mapping[str, str]
    drink_heading_bases_he: Mapping[str, str]
    drink_heading_guard_words_en: tuple[str, ...]
    drink_heading_guard_words_he: tuple[str, ...]
    hebrew_prefix_allowed: HebrewPrefixAllowed


@dataclass(frozen=True, slots=True)
class Templates:
    """The heuristic's bilingual ``why``/modification templates."""

    green_why_en: str
    green_why_he: str
    yellow_why_en: str
    yellow_why_he: str
    red_why_en: str
    red_why_he: str
    dietary_rule_why_en: str
    dietary_rule_why_he: str
    seed_oil_free_modification_en: str
    seed_oil_free_modification_he: str
    dairy_free_modification_en: str
    dairy_free_modification_he: str
    carnivore_only_modification_en: str
    carnivore_only_modification_he: str
    option_base_modification_en: str
    option_base_modification_he: str


@dataclass(frozen=True, slots=True)
class KetonDraft:
    """Keton's copy the owner approved on 2026-12-08 (was a draft, #523): the ``why``
    sentences, the hidden-carb ``source`` names and the choose-options line
    (#525)."""

    unsure_key: str
    """The ``why`` key of an unsure dish."""
    why_en: tuple[tuple[str, str], ...]
    """``(rule code or unsure key, sentence)``, English."""
    why_he: tuple[tuple[str, str], ...]
    """``(rule code or unsure key, sentence)``, Hebrew."""
    hidden_carb_sources_en: tuple[tuple[str, str], ...]
    """``(check flag, source)``, English."""
    hidden_carb_sources_he: tuple[tuple[str, str], ...]
    """``(check flag, source)``, Hebrew."""
    named_why_en: tuple[tuple[str, str], ...]
    """``(fact or check flag, sentence naming {words})``, English (#548)."""
    named_why_he: tuple[tuple[str, str], ...]
    """``(fact or check flag, sentence naming {words})``, Hebrew (#548)."""
    choose_options_placeholder: str
    """The placeholder the named values replace in the choose-options line."""
    choose_options_en: str
    """The line naming a mandatory choice's keto values (#525), English."""
    choose_options_he: str
    """The line naming a mandatory choice's keto values (#525), Hebrew."""


@dataclass(frozen=True, slots=True)
class KetonTemplates:
    """Keton's reasons and waiter lines (``constants.dart``'s ``keton*``,
    #523). Each table is ordered ``(key, text)`` pairs in the Dart order,
    which is the order the lines are shown in."""

    waiter_lines_en: tuple[tuple[str, str], ...]
    """``(fact, waiter line)``, English. Approved."""
    waiter_lines_he: tuple[tuple[str, str], ...]
    """``(fact, waiter line)``, Hebrew. Approved."""
    hidden_carb_questions_en: tuple[tuple[str, str], ...]
    """``(check flag, waiter question)``, English. Approved."""
    hidden_carb_questions_he: tuple[tuple[str, str], ...]
    """``(check flag, waiter question)``, Hebrew. Approved."""
    fallback_question_en: str
    """The fallback question, English. Approved."""
    fallback_question_he: str
    """The fallback question, Hebrew. Approved."""
    draft: KetonDraft
    """The copy approved on 2026-12-08 (the section keeps its name)."""


@dataclass(frozen=True, slots=True)
class DietaryConstraints:
    """The constraints the three dietary toggles record (``constants.dart``,
    issue #56): each toggle's identity in a request's options, which the rule
    engine looks for (:func:`app.keto.heuristic.classify_heuristic`)."""

    seed_oil_free_constraint: str
    dairy_free_constraint: str
    carnivore_only_constraint: str


@dataclass(frozen=True, slots=True)
class Caps:
    """Numeric limits (``constants.dart`` and
    ``MenuAnalysed.currentSchemaVersion``)."""

    max_analysed_dishes: int
    max_why_length: int
    max_modification_length: int
    default_net_carb_limit_grams: int
    min_net_carb_limit_grams: int
    max_net_carb_limit_grams: int
    analysis_schema_version: int
    max_scan_pages: int
    max_scan_page_bytes: int


@dataclass(frozen=True, slots=True)
class ScannedConstants:
    """The shape the page reader builds a scanned menu in (D33)."""

    scanned_category_id: str
    scanned_category_name_en: str
    scanned_category_name_he: str
    scanned_dish_id_prefix: str
    scanned_menu_currency: str


@dataclass(frozen=True, slots=True)
class RegexSource:
    """A Dart ``RegExp`` as its source text and flags."""

    pattern: str
    case_sensitive: bool
    unicode: bool


@dataclass(frozen=True, slots=True)
class PastedConstants:
    """The pasted-menu reader's constants (D18)."""

    pasted_header_max_words: int
    pasted_price_suffix: RegexSource
    pasted_inline_price: RegexSource
    """A price in a line's middle (``pastedInlinePrice``, R5)."""
    section_names_en: tuple[str, ...]
    section_names_he: tuple[str, ...]
    menu_title_words: tuple[str, ...]
    section_names_by_dish_he: Mapping[str, str]
    """A plural section name that is also a dish's name, with the singular
    its dishes are called by (``sectionNamesByDishHe``, #621)."""
    heading_wrap_marks: str
    heading_wrap_single_marks: str
    heading_wrap_min_run: int
    serving_line_words: tuple[str, ...]
    """The words a line about how a dish is served starts with
    (``servingLineWords``, #629)."""


@dataclass(frozen=True, slots=True)
class WebsiteConstants:
    """The website-menu locator's constants (D19)."""

    website_category_name_en: str
    website_category_name_he: str
    menu_words: tuple[str, ...]
    language_codes: tuple[str, ...]
    """The codes a link's language mark is read from (#716)."""
    language_names: tuple[tuple[str, str], ...]
    """A language's names, in the order tried, each with its code (#716)."""
    language_parameters: tuple[str, ...]
    """The query parameters naming a page's language (#716)."""
    image_extensions: tuple[str, ...]
    """The endings of an image's address, never a menu page (#716)."""
    non_menu_document_words: tuple[str, ...]
    """Words naming a document that is never a menu, in a link's text or
    address: an accessibility statement, terms, a privacy policy (#717)."""
    min_priced_lines: int
    dish_name_max_words: int
    dish_description_max_chars: int
    rating_max: int
    js_only_text_chars: int
    js_only_noscript_text_chars: int
    platform_hosts: tuple[str, ...]
    """The delivery and reservation platforms the reader never fetches (#603)."""


@dataclass(frozen=True, slots=True)
class KetoScoreWeights:
    """The keto score's yellow weights, read back from the Dart formula."""

    yellow: float
    hidden_carb_yellow: float


@dataclass(frozen=True, slots=True)
class HebrewPatternExample:
    """``hebrewTriggerPattern``'s source text for one trigger, three ways."""

    trigger: str
    with_prefix: str
    without_prefix: str
    with_inflection: str


@dataclass(frozen=True, slots=True)
class LatinPatternExample:
    """``latinTriggerPattern``'s source text and flags for one trigger."""

    trigger: str
    pattern: str
    with_plural: str
    case_sensitive: bool
    unicode: bool


@dataclass(frozen=True, slots=True)
class Vocabulary:
    """Every value in ``vocabulary.json``, typed."""

    carb_modifiers_en: tuple[tuple[str, str], ...]
    carb_modifiers_he: tuple[tuple[str, str], ...]
    carb_modifier_counterparts_en: Mapping[str, str]
    """Each English trigger's Hebrew counterpart trigger (issue #279)."""
    carb_modifier_counterparts_he: Mapping[str, str]
    """Each Hebrew trigger's English counterpart trigger (issue #279)."""
    non_keto_drink_bases_en: tuple[str, ...]
    non_keto_drink_bases_he: tuple[str, ...]
    dough_bases_en: tuple[str, ...]
    dough_bases_he: tuple[str, ...]
    choice_bases_en: tuple[str, ...]
    choice_bases_he: tuple[str, ...]
    choice_group_words_en: tuple[str, ...]
    choice_group_words_he: tuple[str, ...]
    non_keto_bases_en: tuple[str, ...]
    non_keto_bases_he: tuple[str, ...]
    non_keto_base_labels_en: Mapping[str, str]
    non_keto_base_labels_he: Mapping[str, str]
    carb_only_base_labels: Mapping[str, str]
    carb_only_eligible_triggers: tuple[str, ...]
    carb_only_bread_triggers: tuple[str, ...]
    carb_only_qualifiers_en: tuple[str, ...]
    carb_only_qualifiers_he: tuple[str, ...]
    carb_only_toppings_en: tuple[str, ...]
    carb_only_toppings_he: tuple[str, ...]
    filling_protein_triggers_en: tuple[str, ...]
    filling_protein_triggers_he: tuple[str, ...]
    known_food_words_en: tuple[str, ...]
    known_food_words_he: tuple[str, ...]
    seed_oil_triggers_en: tuple[str, ...]
    seed_oil_triggers_he: tuple[str, ...]
    dairy_triggers_en: tuple[str, ...]
    dairy_triggers_he: tuple[str, ...]
    plant_triggers_en: tuple[str, ...]
    plant_triggers_he: tuple[str, ...]
    trigger_suppresses: Mapping[str, tuple[str, ...]]
    keto_qualifier_guards_en: Mapping[str, GuardWords]
    keto_qualifier_guards_he: Mapping[str, GuardWords]
    keto_substitute_name_words_en: Mapping[str, tuple[str, ...]]
    keto_substitute_name_words_he: Mapping[str, tuple[str, ...]]
    dairy_guards_en: Mapping[str, GuardWords]
    dairy_guards_he: Mapping[str, GuardWords]
    option_removal_words_en: tuple[str, ...]
    option_removal_words_he: tuple[str, ...]
    option_add_on_group_words_en: tuple[str, ...]
    option_add_on_group_words_he: tuple[str, ...]
    no_prefix_hebrew_triggers: tuple[str, ...]
    reason_languages: tuple[str, ...]
    """The interface languages every reason is written in, the keys of
    ``AnalysedDish.why_by_language`` (``reasonLanguages``, #601, D41)."""
    hebrew_trigger_pattern_example: HebrewPatternExample
    latin_trigger_pattern_example: LatinPatternExample
    dish_kinds: DishKindWords
    templates: Templates
    keton: KetonTemplates
    dietary: DietaryConstraints
    caps: Caps
    scanned: ScannedConstants
    pasted: PastedConstants
    website: WebsiteConstants
    keto_score_weights: KetoScoreWeights


def parse_vocabulary(raw: Any) -> Vocabulary:
    """The :class:`Vocabulary` in ``raw``, the decoded ``vocabulary.json``.

    Raises ``ValueError`` (or ``KeyError``) when a key is missing or has the
    wrong type: the file is checked in, so that is a build error.
    """
    root = _obj(raw, "vocabulary")
    kinds = _obj(root["dishKinds"], "dishKinds")
    prefix = _obj(kinds["hebrewPrefixAllowed"], "hebrewPrefixAllowed")
    templates = _obj(root["templates"], "templates")
    keton = _obj(root["keton"], "keton")
    keton_draft = _obj(keton["draft"], "keton.draft")
    dietary = _obj(root["dietary"], "dietary")
    caps = _obj(root["caps"], "caps")
    scanned = _obj(root["scanned"], "scanned")
    pasted = _obj(root["pasted"], "pasted")
    suffix = _obj(pasted["pastedPriceSuffix"], "pastedPriceSuffix")
    inline = _obj(pasted["pastedInlinePrice"], "pastedInlinePrice")
    website = _obj(root["website"], "website")
    weights = _obj(root["ketoScoreWeights"], "ketoScoreWeights")
    he_example = _obj(root["hebrewTriggerPatternExample"], "hebrewExample")
    latin_example = _obj(root["latinTriggerPatternExample"], "latinExample")

    def strs(key: str) -> tuple[str, ...]:
        return _strs(root[key], key)

    def kind_strs(key: str) -> tuple[str, ...]:
        return _strs(kinds[key], f"dishKinds.{key}")

    def template(key: str) -> str:
        return _str(templates[key], f"templates.{key}")

    def dietary_text(key: str) -> str:
        return _str(dietary[key], f"dietary.{key}")

    def cap(key: str) -> int:
        return _int(caps[key], f"caps.{key}")

    return Vocabulary(
        carb_modifiers_en=_pairs(root["carbModifiersEn"], "carbModifiersEn"),
        carb_modifiers_he=_pairs(root["carbModifiersHe"], "carbModifiersHe"),
        carb_modifier_counterparts_en=_str_map(
            root["carbModifierCounterpartsEn"], "carbModifierCounterpartsEn"
        ),
        carb_modifier_counterparts_he=_str_map(
            root["carbModifierCounterpartsHe"], "carbModifierCounterpartsHe"
        ),
        non_keto_drink_bases_en=strs("nonKetoDrinkBasesEn"),
        non_keto_drink_bases_he=strs("nonKetoDrinkBasesHe"),
        dough_bases_en=strs("doughBasesEn"),
        dough_bases_he=strs("doughBasesHe"),
        choice_bases_en=strs("choiceBasesEn"),
        choice_bases_he=strs("choiceBasesHe"),
        choice_group_words_en=strs("choiceGroupWordsEn"),
        choice_group_words_he=strs("choiceGroupWordsHe"),
        non_keto_bases_en=strs("nonKetoBasesEn"),
        non_keto_bases_he=strs("nonKetoBasesHe"),
        non_keto_base_labels_en=_str_map(root["nonKetoBaseLabelsEn"], "labelsEn"),
        non_keto_base_labels_he=_str_map(root["nonKetoBaseLabelsHe"], "labelsHe"),
        carb_only_base_labels=_str_map(root["carbOnlyBaseLabels"], "carbOnlyLabels"),
        carb_only_eligible_triggers=strs("carbOnlyEligibleTriggers"),
        carb_only_bread_triggers=strs("carbOnlyBreadTriggers"),
        carb_only_qualifiers_en=strs("carbOnlyQualifiersEn"),
        carb_only_qualifiers_he=strs("carbOnlyQualifiersHe"),
        carb_only_toppings_en=strs("carbOnlyToppingsEn"),
        carb_only_toppings_he=strs("carbOnlyToppingsHe"),
        filling_protein_triggers_en=strs("fillingProteinTriggersEn"),
        filling_protein_triggers_he=strs("fillingProteinTriggersHe"),
        known_food_words_en=strs("knownFoodWordsEn"),
        known_food_words_he=strs("knownFoodWordsHe"),
        seed_oil_triggers_en=strs("seedOilTriggersEn"),
        seed_oil_triggers_he=strs("seedOilTriggersHe"),
        dairy_triggers_en=strs("dairyTriggersEn"),
        dairy_triggers_he=strs("dairyTriggersHe"),
        plant_triggers_en=strs("plantTriggersEn"),
        plant_triggers_he=strs("plantTriggersHe"),
        trigger_suppresses=_strs_map(root["triggerSuppresses"], "triggerSuppresses"),
        keto_qualifier_guards_en=_guards(root["ketoQualifierGuardsEn"], "kqgEn"),
        keto_qualifier_guards_he=_guards(root["ketoQualifierGuardsHe"], "kqgHe"),
        keto_substitute_name_words_en=_strs_map(
            root["ketoSubstituteNameWordsEn"], "ketoSubstituteNameWordsEn"
        ),
        keto_substitute_name_words_he=_strs_map(
            root["ketoSubstituteNameWordsHe"], "ketoSubstituteNameWordsHe"
        ),
        dairy_guards_en=_guards(root["dairyGuardsEn"], "dairyGuardsEn"),
        dairy_guards_he=_guards(root["dairyGuardsHe"], "dairyGuardsHe"),
        option_removal_words_en=strs("optionRemovalWordsEn"),
        option_removal_words_he=strs("optionRemovalWordsHe"),
        option_add_on_group_words_en=strs("optionAddOnGroupWordsEn"),
        option_add_on_group_words_he=strs("optionAddOnGroupWordsHe"),
        no_prefix_hebrew_triggers=strs("noPrefixHebrewTriggers"),
        reason_languages=strs("reasonLanguages"),
        hebrew_trigger_pattern_example=HebrewPatternExample(
            trigger=_str(he_example["trigger"], "trigger"),
            with_prefix=_str(he_example["withPrefix"], "withPrefix"),
            without_prefix=_str(he_example["withoutPrefix"], "withoutPrefix"),
            with_inflection=_str(he_example["withInflection"], "withInflection"),
        ),
        latin_trigger_pattern_example=LatinPatternExample(
            trigger=_str(latin_example["trigger"], "trigger"),
            pattern=_str(latin_example["pattern"], "pattern"),
            with_plural=_str(latin_example["withPlural"], "withPlural"),
            case_sensitive=_bool(latin_example["caseSensitive"], "caseSensitive"),
            unicode=_bool(latin_example["unicode"], "unicode"),
        ),
        dish_kinds=DishKindWords(
            drink_category_words_en=kind_strs("drinkCategoryWordsEn"),
            drink_category_words_he=kind_strs("drinkCategoryWordsHe"),
            extra_category_words_en=kind_strs("extraCategoryWordsEn"),
            extra_category_words_he=kind_strs("extraCategoryWordsHe"),
            food_category_words_en=kind_strs("foodCategoryWordsEn"),
            food_category_words_he=kind_strs("foodCategoryWordsHe"),
            notice_category_words_en=kind_strs("noticeCategoryWordsEn"),
            notice_category_words_he=kind_strs("noticeCategoryWordsHe"),
            notice_line_words_en=kind_strs("noticeLineWordsEn"),
            notice_line_words_he=kind_strs("noticeLineWordsHe"),
            yellow_drink_triggers_en=kind_strs("yellowDrinkTriggersEn"),
            yellow_drink_triggers_he=kind_strs("yellowDrinkTriggersHe"),
            plain_drink_words_en=kind_strs("plainDrinkWordsEn"),
            plain_drink_words_he=kind_strs("plainDrinkWordsHe"),
            mixed_drink_words=kind_strs("mixedDrinkWords"),
            wine_heading_words=kind_strs("wineHeadingWords"),
            drink_name_triggers_en=kind_strs("drinkNameTriggersEn"),
            drink_name_triggers_he=kind_strs("drinkNameTriggersHe"),
            drink_name_guard_words_en=kind_strs("drinkNameGuardWordsEn"),
            drink_name_guard_words_he=kind_strs("drinkNameGuardWordsHe"),
            extra_name_words_en=kind_strs("extraNameWordsEn"),
            extra_name_words_he=kind_strs("extraNameWordsHe"),
            drink_heading_bases_en=_str_map(
                kinds["drinkHeadingBasesEn"], "drinkHeadingBasesEn"
            ),
            drink_heading_bases_he=_str_map(
                kinds["drinkHeadingBasesHe"], "drinkHeadingBasesHe"
            ),
            drink_heading_guard_words_en=kind_strs("drinkHeadingGuardWordsEn"),
            drink_heading_guard_words_he=kind_strs("drinkHeadingGuardWordsHe"),
            hebrew_prefix_allowed=HebrewPrefixAllowed(
                drink_categories=_bool(prefix["drinkCategories"], "drinkCategories"),
                extra_categories=_bool(prefix["extraCategories"], "extraCategories"),
                food_categories=_bool(prefix["foodCategories"], "foodCategories"),
                notice=_bool(prefix["notice"], "notice"),
                notice_lines=_bool(prefix["noticeLines"], "noticeLines"),
                drink_names=_bool(prefix["drinkNames"], "drinkNames"),
                drink_name_guards=_bool(prefix["drinkNameGuards"], "drinkNameGuards"),
                extra_names=_bool(prefix["extraNames"], "extraNames"),
                plain_drink_names=_bool(prefix["plainDrinkNames"], "plainDrinkNames"),
                drink_headings=_bool(prefix["drinkHeadings"], "drinkHeadings"),
                drink_heading_guards=_bool(
                    prefix["drinkHeadingGuards"], "drinkHeadingGuards"
                ),
            ),
        ),
        templates=Templates(
            green_why_en=template("greenWhyEn"),
            green_why_he=template("greenWhyHe"),
            yellow_why_en=template("yellowWhyEn"),
            yellow_why_he=template("yellowWhyHe"),
            red_why_en=template("redWhyEn"),
            red_why_he=template("redWhyHe"),
            dietary_rule_why_en=template("dietaryRuleWhyEn"),
            dietary_rule_why_he=template("dietaryRuleWhyHe"),
            seed_oil_free_modification_en=template("seedOilFreeModificationEn"),
            seed_oil_free_modification_he=template("seedOilFreeModificationHe"),
            dairy_free_modification_en=template("dairyFreeModificationEn"),
            dairy_free_modification_he=template("dairyFreeModificationHe"),
            carnivore_only_modification_en=template("carnivoreOnlyModificationEn"),
            carnivore_only_modification_he=template("carnivoreOnlyModificationHe"),
            option_base_modification_en=template("optionBaseModificationEn"),
            option_base_modification_he=template("optionBaseModificationHe"),
        ),
        keton=KetonTemplates(
            waiter_lines_en=_pairs(keton["waiterLinesEn"], "keton.waiterLinesEn"),
            waiter_lines_he=_pairs(keton["waiterLinesHe"], "keton.waiterLinesHe"),
            hidden_carb_questions_en=_pairs(
                keton["hiddenCarbQuestionsEn"], "keton.hiddenCarbQuestionsEn"
            ),
            hidden_carb_questions_he=_pairs(
                keton["hiddenCarbQuestionsHe"], "keton.hiddenCarbQuestionsHe"
            ),
            fallback_question_en=_str(
                keton["fallbackQuestionEn"], "keton.fallbackQuestionEn"
            ),
            fallback_question_he=_str(
                keton["fallbackQuestionHe"], "keton.fallbackQuestionHe"
            ),
            draft=KetonDraft(
                unsure_key=_str(keton_draft["unsureKey"], "keton.draft.unsureKey"),
                why_en=_pairs(keton_draft["whyEn"], "keton.draft.whyEn"),
                why_he=_pairs(keton_draft["whyHe"], "keton.draft.whyHe"),
                hidden_carb_sources_en=_pairs(
                    keton_draft["hiddenCarbSourcesEn"],
                    "keton.draft.hiddenCarbSourcesEn",
                ),
                hidden_carb_sources_he=_pairs(
                    keton_draft["hiddenCarbSourcesHe"],
                    "keton.draft.hiddenCarbSourcesHe",
                ),
                named_why_en=_pairs(
                    keton_draft["namedWhyEn"], "keton.draft.namedWhyEn"
                ),
                named_why_he=_pairs(
                    keton_draft["namedWhyHe"], "keton.draft.namedWhyHe"
                ),
                choose_options_placeholder=_str(
                    keton_draft["chooseOptionsPlaceholder"],
                    "keton.draft.chooseOptionsPlaceholder",
                ),
                choose_options_en=_str(
                    keton_draft["chooseOptionsEn"], "keton.draft.chooseOptionsEn"
                ),
                choose_options_he=_str(
                    keton_draft["chooseOptionsHe"], "keton.draft.chooseOptionsHe"
                ),
            ),
        ),
        dietary=DietaryConstraints(
            seed_oil_free_constraint=dietary_text("seedOilFreeConstraint"),
            dairy_free_constraint=dietary_text("dairyFreeConstraint"),
            carnivore_only_constraint=dietary_text("carnivoreOnlyConstraint"),
        ),
        caps=Caps(
            max_analysed_dishes=cap("maxAnalysedDishes"),
            max_why_length=cap("maxWhyLength"),
            max_modification_length=cap("maxModificationLength"),
            default_net_carb_limit_grams=cap("defaultNetCarbLimitGrams"),
            min_net_carb_limit_grams=cap("minNetCarbLimitGrams"),
            max_net_carb_limit_grams=cap("maxNetCarbLimitGrams"),
            analysis_schema_version=cap("analysisSchemaVersion"),
            max_scan_pages=cap("maxScanPages"),
            max_scan_page_bytes=cap("maxScanPageBytes"),
        ),
        scanned=ScannedConstants(
            scanned_category_id=_str(scanned["scannedCategoryId"], "id"),
            scanned_category_name_en=_str(scanned["scannedCategoryNameEn"], "en"),
            scanned_category_name_he=_str(scanned["scannedCategoryNameHe"], "he"),
            scanned_dish_id_prefix=_str(scanned["scannedDishIdPrefix"], "prefix"),
            scanned_menu_currency=_str(scanned["scannedMenuCurrency"], "currency"),
        ),
        pasted=PastedConstants(
            pasted_header_max_words=_int(
                pasted["pastedHeaderMaxWords"], "pastedHeaderMaxWords"
            ),
            pasted_price_suffix=RegexSource(
                pattern=_str(suffix["pattern"], "pattern"),
                case_sensitive=_bool(suffix["caseSensitive"], "caseSensitive"),
                unicode=_bool(suffix["unicode"], "unicode"),
            ),
            pasted_inline_price=RegexSource(
                pattern=_str(inline["pattern"], "pattern"),
                case_sensitive=_bool(inline["caseSensitive"], "caseSensitive"),
                unicode=_bool(inline["unicode"], "unicode"),
            ),
            section_names_en=_strs(pasted["sectionNamesEn"], "sectionNamesEn"),
            section_names_he=_strs(pasted["sectionNamesHe"], "sectionNamesHe"),
            menu_title_words=_strs(pasted["menuTitleWords"], "menuTitleWords"),
            section_names_by_dish_he=_str_map(
                pasted["sectionNamesByDishHe"], "sectionNamesByDishHe"
            ),
            heading_wrap_marks=_str(pasted["headingWrapMarks"], "headingWrapMarks"),
            heading_wrap_single_marks=_str(
                pasted["headingWrapSingleMarks"], "headingWrapSingleMarks"
            ),
            heading_wrap_min_run=_int(pasted["headingWrapMinRun"], "headingWrapMinRun"),
            serving_line_words=_strs(pasted["servingLineWords"], "servingLineWords"),
        ),
        website=WebsiteConstants(
            website_category_name_en=_str(website["websiteCategoryNameEn"], "en"),
            website_category_name_he=_str(website["websiteCategoryNameHe"], "he"),
            menu_words=_strs(website["menuWords"], "menuWords"),
            language_codes=_strs(website["languageCodes"], "languageCodes"),
            language_names=_pairs(website["languageNames"], "languageNames"),
            language_parameters=_strs(
                website["languageParameters"], "languageParameters"
            ),
            image_extensions=_strs(website["imageExtensions"], "imageExtensions"),
            non_menu_document_words=_strs(
                website["nonMenuDocumentWords"], "nonMenuDocumentWords"
            ),
            min_priced_lines=_int(website["minPricedLines"], "minPricedLines"),
            dish_name_max_words=_int(website["dishNameMaxWords"], "dishNameMaxWords"),
            dish_description_max_chars=_int(
                website["dishDescriptionMaxChars"], "dishDescriptionMaxChars"
            ),
            rating_max=_int(website["ratingMax"], "ratingMax"),
            js_only_text_chars=_int(website["jsOnlyTextChars"], "jsOnlyTextChars"),
            js_only_noscript_text_chars=_int(
                website["jsOnlyNoscriptTextChars"], "jsOnlyNoscriptTextChars"
            ),
            platform_hosts=_strs(website["platformHosts"], "platformHosts"),
        ),
        keto_score_weights=KetoScoreWeights(
            yellow=_float(weights["yellow"], "yellow"),
            hidden_carb_yellow=_float(weights["hiddenCarbYellow"], "hiddenCarbYellow"),
        ),
    )


@cache
def vocabulary() -> Vocabulary:
    """The packaged vocabulary, parsed once and shared."""
    return parse_vocabulary(json.loads(VOCABULARY_PATH.read_text(encoding="utf-8")))
