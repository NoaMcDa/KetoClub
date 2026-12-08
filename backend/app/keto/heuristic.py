"""The rules (heuristic) classifier (architecture.md §6.2, D25, #324).

The Python twin of ``lib/services/classifier/heuristic_menu_classifier.dart``:
:func:`classify_heuristic` runs :func:`app.keto.rules.match_dish` over every
dish of a menu and turns each result into a verdict, a ``why`` and, for a
modifiable dish, a waiter script. The golden ``heuristic.json`` pins the
whole :class:`~app.keto.models.MenuAnalysed` it returns.

* **Language** of the script follows the dish's own text, not any UI
  locale: a dish whose name and description (its options only when it has
  neither, :func:`app.keto.rules.is_hebrew_dish`) hold a Hebrew character
  gets the Hebrew dietary sentences and ``why``. The reason is also written
  in every interface language (``why_by_language``, #601, D41), so the app
  shows it in its own; a red reason names the base as the menu wrote it.
* **Red** gets ``redWhy`` with ``{base}`` filled and no script. **Yellow**
  (carb sentences, dietary sentences, or both) gets ``yellowWhy`` when a
  carb sentence fired and ``dietaryRuleWhy`` otherwise, and a script of the
  carb sentences then the dietary ones, one per line. Everything else is
  **green** with ``greenWhy``.
* **Dietary rules** are switched on by the options' dietary constraints (a
  ``ClassificationOptions.seedOilFree`` is "the seed-oil constraint is in
  ``dietaryConstraints``") and run in the fixed order seed-oil, dairy,
  carnivore. ``netCarbLimitGrams`` changes nothing here: the vocabulary
  never estimates grams.
* The engine is ``rules`` with reason ``notConfigured`` (the router
  re-stamps the real reason), ``unclassified`` is always empty, the options
  snapshot is recorded as given, and ``schemaVersion`` keeps its default.

Pure: the caller supplies ``analysed_at`` (Dart's ``Clock.now()``, written
by ``DateTime.toIso8601String``), so nothing here reads the clock.
"""

from app.keto.dish_kind import heading_drink_base
from app.keto.language import reasons_by_language
from app.keto.models import (
    AnalysedDish,
    AnalysisOptionsSnapshot,
    Dish,
    Menu,
    MenuAnalysed,
    RulesEngine,
    Verdict,
)
from app.keto.normaliser import dish_rules_text
from app.keto.rules import (
    RuleMatch,
    is_hebrew_dish,
    match_dish,
    mentions_dairy,
    mentions_plant,
    mentions_seed_oil,
)
from app.keto.vocabulary import vocabulary


def classify_heuristic(
    menu: Menu, options_snapshot: AnalysisOptionsSnapshot, *, analysed_at: str
) -> MenuAnalysed:
    """``HeuristicMenuClassifier.classify(menu, options: ...)``.

    ``options_snapshot`` is the ``ClassificationOptions.snapshot`` the call
    ran under; ``analysed_at`` is the ISO-8601 timestamp to stamp.
    """
    return MenuAnalysed(
        dishes=[
            _analyse(dish, options_snapshot, category=category.name)
            for category in menu.categories
            for dish in category.dishes
        ],
        unclassified=[],
        engine=RulesEngine(reason="notConfigured"),
        analysed_at=analysed_at,
        options=options_snapshot,
    )


def _analyse(
    dish: Dish, options: AnalysisOptionsSnapshot, *, category: str
) -> AnalysedDish:
    templates = vocabulary().templates
    text = dish_rules_text(dish)
    # Dart ``_analyse``: the dish's own name and description decide the
    # language; option text only when they are empty (#279).
    is_hebrew = is_hebrew_dish(dish)

    def judged(
        verdict: Verdict, *, en: str, he: str, modification: str | None = None
    ) -> AnalysedDish:
        # Dart ``judged``: the reason in every interface language (#601),
        # ``why`` in the dish's own.
        return AnalysedDish(
            dish_id=dish.id,
            name=dish.name,
            verdict=verdict,
            why=he if is_hebrew else en,
            why_by_language=reasons_by_language(en=en, he=he),
            modification=modification,
        )

    found = match_dish(dish)
    # A brand or a fruit under a beer or juice heading is that drink
    # (issue #474).
    if not found.is_non_keto:
        drink_base = heading_drink_base(category=category, dish=dish)
        if drink_base is not None:
            found = RuleMatch(is_non_keto=True, base_label=drink_base)

    if found.is_non_keto:
        # The base is named as the menu wrote it, in either sentence (§12).
        base = found.base_label or ""
        return judged(
            "nonKeto",
            en=templates.red_why_en.replace("{base}", base),
            he=templates.red_why_he.replace("{base}", base),
        )

    dietary = _dietary_sentences(text, options, is_hebrew=is_hebrew)
    if found.instructions or dietary:
        modification = "\n".join([*found.instructions, *dietary])
        if found.instructions:
            return judged(
                "modifiable",
                en=templates.yellow_why_en,
                he=templates.yellow_why_he,
                modification=modification,
            )
        return judged(
            "modifiable",
            en=templates.dietary_rule_why_en,
            he=templates.dietary_rule_why_he,
            modification=modification,
        )

    return judged("orderAsIs", en=templates.green_why_en, he=templates.green_why_he)


def _dietary_sentences(
    text: str, options: AnalysisOptionsSnapshot, *, is_hebrew: bool
) -> list[str]:
    """The sentence of each dietary rule ``options`` switches on whose
    triggers ``text`` names: seed-oil, dairy, carnivore, in that order."""
    vocab = vocabulary()
    dietary = vocab.dietary
    templates = vocab.templates
    constraints = options.dietary_constraints
    sentences: list[str] = []
    if dietary.seed_oil_free_constraint in constraints and mentions_seed_oil(text):
        sentences.append(
            templates.seed_oil_free_modification_he
            if is_hebrew
            else templates.seed_oil_free_modification_en
        )
    if dietary.dairy_free_constraint in constraints and mentions_dairy(text):
        sentences.append(
            templates.dairy_free_modification_he
            if is_hebrew
            else templates.dairy_free_modification_en
        )
    if dietary.carnivore_only_constraint in constraints and mentions_plant(text):
        sentences.append(
            templates.carnivore_only_modification_he
            if is_hebrew
            else templates.carnivore_only_modification_en
        )
    return sentences
