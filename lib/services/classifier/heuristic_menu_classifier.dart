/// The offline fallback engine (architecture.md §6.2).
///
/// A Dart port of the README's `analyze_dish`: it runs
/// [ClassificationRules.matchDish] over each dish (its name, description
/// and non-removal option text, [TextNormaliser.dishRulesText]) and turns
/// what it found into a
/// verdict, a `why`, and — for a modifiable dish — a waiter script. It
/// does no I/O, needs no key, and runs entirely on-device.
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/utils/classification_rules.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

/// The offline, rule-based [MenuClassifier] (architecture.md §6.2).
///
/// Of [ClassificationOptions], only the three dietary toggles (issue #56)
/// steer a verdict here: [ClassificationOptions.seedOilFree],
/// [ClassificationOptions.dairyFree] and
/// [ClassificationOptions.carnivoreOnly] each switch on one extra rule
/// (see [_dietarySentences]). Consent is not a rules concern. Nor is
/// [ClassificationOptions.netCarbLimitGrams] (issue #57): the vocabulary is
/// keyword-based and never estimates grams, so there is no numeric green
/// threshold here for the limit to move. The options are still recorded in
/// [MenuAnalysed.options], as the interface requires.
///
/// The app no longer switches any dietary rule on: the Settings toggles
/// were removed (owner's decision of 2026-12-07), so every caller passes
/// no constraint. The rules stay, unchanged, because the golden corpus
/// pins them to the backend's Python port (D25). Never throws.
///
/// A dish the vocabulary knows nothing about gets no verdict (D91): a food
/// one is named in [MenuAnalysed.unclassified], as Keton's composer does,
/// and a drink, an extra or a notice is in neither list.
///
/// This class does not know *why* it is running instead of Komeet's
/// server — that reason belongs to `RoutingMenuClassifier`, which calls
/// it, not to this class's constructor. A direct call therefore stamps
/// the honest default, [MenuAnalysisFailureReason.notConfigured] ("no
/// server was ever configured for this call"); the router re-stamps the
/// real reason afterwards with [MenuAnalysed.copyWithEngine].
@immutable
final class HeuristicMenuClassifier implements MenuClassifier {
  /// Creates a classifier that stamps results with [clock]'s time.
  const new({required this.clock});

  /// Supplies "now" for [MenuAnalysed.analysedAt] (architecture.md
  /// §18.4 — no real clock in tests).
  final Clock clock;

  @override
  Future<MenuAnalysis> classify(
    Menu menu, {
    ClassificationOptions options = const ClassificationOptions(),
  }) async {
    // Announced before any work, so a listener hears it in the same turn
    // the call starts (issue #65).
    options.onEngineStarted?.call(ClassifyingEngine.rules);
    final kinds = dishKindsOf(menu);
    final dishes = <AnalysedDish>[];
    final unclassified = <String>[];
    for (final category in menu.categories) {
      for (final dish in category.dishes) {
        final analysed = _analyse(dish, options, category: category.name);
        if (analysed != null) {
          dishes.add(analysed);
        } else if (kinds[dish.id] == DishKind.food) {
          unclassified.add(dish.name);
        }
      }
    }
    return MenuAnalysed(
      dishes: dishes,
      unclassified: unclassified,
      engine: const RulesEngine(
        reason: MenuAnalysisFailureReason.notConfigured,
      ),
      analysedAt: clock.now(),
      options: options.snapshot,
    );
  }

  /// Classifies one dish against the bilingual rule vocabulary, plus the
  /// dietary rules [options] switch on (issue #56).
  ///
  /// A red dish stays red with no script: no substitution rescues a
  /// non-keto base, whatever else it contains. Otherwise the carb
  /// sentences come first and each triggered dietary rule's sentence
  /// follows, so a green dish a rule catches becomes yellow and a yellow
  /// one gains the extra ask. A dish yellow only because of a dietary rule
  /// gets [dietaryRuleWhyEn]/[dietaryRuleWhyHe], since the carb-component
  /// `why` would not be true of it. Every reason is written in both
  /// languages ([AnalysedDish.whyByLanguage], issue #601); `why` is the
  /// dish's own.
  ///
  /// Null when the vocabulary found nothing in the dish, neither against it
  /// nor for it (D91). No option changes which dishes those are.
  AnalysedDish? _analyse(
    Dish dish,
    ClassificationOptions options, {
    required String category,
  }) {
    // The rules read the dish minus its removal options (issue #192), and
    // judge it as a whole dish rather than one flat string (issue #191):
    // see ClassificationRules.matchDish for the order of its steps.
    final text = TextNormaliser.dishRulesText(dish);
    // The script a waiter script is read in follows the dish's own
    // text, not the UI locale (architecture.md §12): a Hebrew menu
    // read by an English-UI user still gets a Hebrew script (issue #279).
    // The reason is written in both languages and shown in the UI's
    // (issue #601); `why` keeps the dish's.
    final isHebrew = ClassificationRules.isHebrewDish(dish);
    AnalysedDish judged(
      DishVerdict verdict, {
      required String en,
      required String he,
      String? modification,
    }) => AnalysedDish(
      dishId: dish.id,
      name: dish.name,
      verdict: verdict,
      why: isHebrew ? he : en,
      whyByLanguage: reasonsByLanguage(en: en, he: he),
      modification: modification,
    );
    var match = ClassificationRules.matchDish(dish);
    // A brand or a fruit under a beer or juice heading is that drink
    // (issue #474): the heading names the base the dish text does not.
    if (!match.isNonKeto) {
      final drinkBase = headingDrinkBase(category: category, dish: dish);
      if (drinkBase != null) {
        match = RuleMatch(
          isNonKeto: true,
          baseLabel: drinkBase,
          instructions: const <String>[],
        );
      }
    }

    if (match.isNonKeto) {
      // The base is named as the menu wrote it, in either language's
      // sentence (§12), as the option-base waiter sentence names it.
      final base = match.baseLabel ?? '';
      return judged(
        DishVerdict.nonKeto,
        en: redWhyEn.replaceAll('{base}', base),
        he: redWhyHe.replaceAll('{base}', base),
      );
    }

    if (match.instructions.isEmpty && !_recognised(dish, category: category)) {
      return null;
    }

    final dietary = _dietarySentences(text, options, isHebrew: isHebrew);
    if (match.instructions.isNotEmpty || dietary.isNotEmpty) {
      final modification = _joinInstructions([
        ...match.instructions,
        ...dietary,
      ]);
      return match.instructions.isNotEmpty
          ? judged(
              DishVerdict.modifiable,
              en: yellowWhyEn,
              he: yellowWhyHe,
              modification: modification,
            )
          : judged(
              DishVerdict.modifiable,
              en: dietaryRuleWhyEn,
              he: dietaryRuleWhyHe,
              modification: modification,
            );
    }

    return judged(DishVerdict.orderAsIs, en: greenWhyEn, he: greenWhyHe);
  }

  /// Whether the vocabulary knows what [dish] is: a drink by its own words
  /// ([recognisesDrink]), anything else by its food words. Those count for a
  /// drink too unless its heading says it is one: "ribs cooked in beer" and
  /// "shrimp cocktail" hold a drink word and are food.
  bool _recognised(Dish dish, {required String category}) {
    if (dishKindOf(category: category, dish: dish) == DishKind.drink) {
      if (recognisesDrink(category: category, dish: dish)) return true;
      if (categoryKindOf(category) == DishKind.drink) return false;
    }
    return ClassificationRules.recognises(dish);
  }

  /// The waiter sentence of every dietary rule [options] switches on
  /// whose triggers [text] names (issue #56), in the fixed order seed-oil,
  /// dairy, carnivore, each in the dish's language ([isHebrew]) exactly
  /// like the `why` strings: the script is read aloud in that restaurant
  /// (architecture.md §12).
  ///
  /// - Seed-oil free: frying or a named seed oil
  ///   ([ClassificationRules.mentionsSeedOil]) asks for olive oil, butter
  ///   or tallow.
  /// - Dairy-free: cheese, cream, butter, milk or yogurt not rescued by a
  ///   plant word ([ClassificationRules.mentionsDairy]) asks for no dairy.
  /// - Carnivore only: any vegetable, salad or other plant
  ///   ([ClassificationRules.mentionsPlant]) asks for only the meat, fish
  ///   or eggs.
  List<String> _dietarySentences(
    String text,
    ClassificationOptions options, {
    required bool isHebrew,
  }) {
    final sentences = <String>[];
    if (options.seedOilFree && ClassificationRules.mentionsSeedOil(text)) {
      sentences.add(
        isHebrew ? seedOilFreeModificationHe : seedOilFreeModificationEn,
      );
    }
    if (options.dairyFree && ClassificationRules.mentionsDairy(text)) {
      sentences.add(
        isHebrew ? dairyFreeModificationHe : dairyFreeModificationEn,
      );
    }
    if (options.carnivoreOnly && ClassificationRules.mentionsPlant(text)) {
      sentences.add(
        isHebrew ? carnivoreOnlyModificationHe : carnivoreOnlyModificationEn,
      );
    }
    return sentences;
  }

  /// Joins several waiter sentences into one script, one instruction per
  /// line.
  ///
  /// A newline is the waiter script's line separator whichever engine
  /// wrote it (architecture.md §6.3): `WaiterScriptWidget` splits on it
  /// and numbers each line, as `.design/WaiterCard.dc.html` draws them,
  /// and Keton's composer joins its lines the same way. A single
  /// space used to join them here, and README's templates carry no
  /// terminal punctuation ("Swap potato purée for green salad or steamed
  /// vegetables"), so two instructions rendered as one run-on line —
  /// "…steamed vegetables Ask to leave out carrots…" — found by the
  /// visual audit (`docs/VISUAL_AUDIT.md`).
  String _joinInstructions(List<String> instructions) =>
      instructions.join('\n');
}
