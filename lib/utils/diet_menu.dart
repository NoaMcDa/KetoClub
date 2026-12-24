/// A menu judged by the preferences a person chose (D64): the dishes'
/// facts and the choice in, verdicts and their reasons out, with no
/// request.
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/utils/classification_rules.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/diet_rules.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/utils/no_changes.dart';

/// The share of a menu, in percent, that suits the person at which its
/// number is green rather than amber, on the menu and on its pin.
const int dietFitGreenFloor = 60;

/// The share under which the number is red: few dishes there suit them.
const int dietFitAmberFloor = 40;

/// Whether [profiles] need the dishes' facts: any choice but keto alone,
/// which the classifier can answer without them. A menu judged by any other
/// choice is shown in its own terms, never with the keto score.
bool needsDishFacts(Set<DietProfile> profiles) =>
    !setEquals(profiles, const <DietProfile>{DietProfile.keto});

/// The preferences that are about carbs, which is all the drinks guide
/// knows of a drink (#791).
const Set<DietProfile> carbDietProfiles = <DietProfile>{
  DietProfile.keto,
  DietProfile.lowCarb,
};

/// One thing about a dish that decided its verdict, shown on its card.
@immutable
sealed class DietReason {
  /// Subclasses only.
  const new();
}

/// The dish holds, or may hold, an ingredient group a preference avoids.
final class IngredientReason extends DietReason {
  /// Creates the reason.
  const new(this.group, {this.evidence = '', this.possible = false});

  /// The group.
  final FactGroup group;

  /// The menu's own words for it, or empty when it gave none.
  final String evidence;

  /// Whether the menu does not say so, and it has to be asked.
  final bool possible;

  @override
  bool operator ==(Object other) =>
      other is IngredientReason &&
      other.group == group &&
      other.evidence == evidence &&
      other.possible == possible;

  @override
  int get hashCode => Object.hash(group, evidence, possible);

  @override
  String toString() => 'IngredientReason(${group.wire}, $evidence, $possible)';
}

/// The dish holds too many carbs for low carb.
final class CarbsReason extends DietReason {
  /// Creates the reason.
  const new();
}

/// What Keton's rule [code] says of the dish, for keto.
final class KetoReason extends DietReason {
  /// Creates the reason.
  const new(this.code);

  /// The rule code, a key of `ketonWhyEn`.
  final String code;

  @override
  bool operator ==(Object other) => other is KetoReason && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => 'KetoReason($code)';
}

/// How much protein the dish has, for high protein.
final class ProteinReason extends DietReason {
  /// Creates the reason.
  const new(this.level);

  /// The level that fell short.
  final ProteinLevel level;

  @override
  bool operator ==(Object other) =>
      other is ProteinReason && other.level == level;

  @override
  int get hashCode => level.hashCode;

  @override
  String toString() => 'ProteinReason(${level.wire})';
}

/// The menu says too little about the dish to judge it.
final class UnknownContentsReason extends DietReason {
  /// Creates the reason.
  const new();
}

/// What the card of one dish shows beside its verdict.
@immutable
final class DietDishReport {
  /// Creates the report.
  const new({
    this.reasons = const <DietReason>[],
    this.notes = const <DietNote>[],
    this.askFirst = false,
    this.highProtein = false,
    this.dairyWords = '',
    this.breadIsTheDish = false,
  });

  /// Why the dish is not simply suitable, the first preference's reasons
  /// first; empty for a suitable dish.
  final List<DietReason> reasons;

  /// Remarks that do not change the verdict.
  final List<DietNote> notes;

  /// Whether the dish suits only if the waiter's answer is the right one:
  /// there is nothing to change, or the menu makes no changes, or it says
  /// too little about the dish.
  final bool askFirst;

  /// Whether to say the dish is high in protein: the person chose high
  /// protein among other preferences, and it is.
  final bool highProtein;

  /// The menu's own words for the dish's dairy, which
  /// [DietNote.lowLactose] names; empty when it gave none.
  final String dairyWords;

  /// Whether the dish is refused for its bread alone, as a sandwich is: the
  /// card then says to look for a similar salad or plate (D80).
  final bool breadIsTheDish;
}

/// A menu's verdicts under one choice of preferences.
@immutable
final class DietMenuReport {
  /// Creates the report.
  const new({required this.analysis, required this.byDish});

  /// The verdicts in the shape the rest of the app reads, stamped
  /// [FactsEngine] and so never stored or uploaded.
  final MenuAnalysed analysis;

  /// What to show beside each verdict, by dish id.
  final Map<String, DietDishReport> byDish;
}

/// Judges every dish of [menu] by [profiles], from [facts].
///
/// A dish with no facts is unclassified; so is one that [facts] say is not
/// a dish, when the menu lists it as food (Keton's rule for the same), and
/// a suitable one that may have been misread ([Dish.unsure], D107).
DietMenuReport judgeByPreferences(
  Menu menu,
  MenuFacts facts,
  Set<DietProfile> profiles,
) {
  final kinds = dishKindsOf(menu);
  final unchangeable = dishesWithNoChanges(menu);
  final dishes = <AnalysedDish>[];
  final unclassified = <String>[];
  final byDish = <String, DietDishReport>{};
  for (final dish in menu.allDishes) {
    final record = facts.dishes[dish.id];
    if (record == null) {
      unclassified.add(dish.name);
      continue;
    }
    final answer = combinedDietVerdict(record, profiles);
    final verdict = switch (answer.verdict) {
      DietVerdict.suitable => DishVerdict.orderAsIs,
      DietVerdict.modifiable => DishVerdict.modifiable,
      DietVerdict.notSuitable => DishVerdict.nonKeto,
      DietVerdict.notADish => null,
    };
    if (verdict == null) {
      if (kinds[dish.id] == DishKind.food) unclassified.add(dish.name);
      continue;
    }
    if (dish.unsure && verdict == DishVerdict.orderAsIs) {
      unclassified.add(dish.name);
      continue;
    }
    final deciding = _deciding(answer);
    final lines = <_WaiterLine>[
      if (verdict == DishVerdict.modifiable)
        for (final one in deciding)
          ...unchangeable.contains(dish.id)
              ? _questionLines(record, one)
              : _waiterLines(record, one),
    ];
    // Two preferences can ask for the same thing; it is said once.
    final hebrew = ClassificationRules.isHebrewDish(dish);
    final script = <String>{
      for (final line in _saidOnce(lines, record, dish))
        if (hebrew) line.he else line.en,
    };
    dishes.add(
      AnalysedDish(
        dishId: dish.id,
        name: dish.name,
        verdict: verdict,
        why: '',
        modification: script.isEmpty ? null : script.join('\n'),
      ),
    );
    byDish[dish.id] = DietDishReport(
      reasons: verdict == DishVerdict.orderAsIs
          ? const <DietReason>[]
          : List<DietReason>.unmodifiable(<DietReason>{
              for (final one in deciding) ..._reasonsOf(record, one),
            }),
      notes: answer.notes,
      askFirst:
          lines.isNotEmpty &&
          (lines.every((line) => line.isQuestion) ||
              lines.any((line) => line.he == _askContents.he)),
      highProtein:
          answer.goals.length < answer.byProfile.length &&
          answer.goals.any((goal) => goal.rule == 'P1'),
      dairyWords: record.evidence[FactGroup.dairy] ?? '',
      breadIsTheDish:
          verdict == DishVerdict.nonKeto &&
          deciding.every((one) => onlyTheBread(record, one)),
    );
  }
  return DietMenuReport(
    analysis: MenuAnalysed(
      dishes: dishes,
      unclassified: unclassified,
      engine: FactsEngine(model: facts.model),
      analysedAt: menu.fetchedAt,
      schemaVersion: MenuAnalysed.currentSchemaVersion,
    ),
    byDish: Map<String, DietDishReport>.unmodifiable(byDish),
  );
}

/// What every preference says of [menu]'s dishes, from [facts]: the tally
/// a map pin carries (`menu_fit` in `backend/app/facts/fit.py`), made on
/// this device from a menu it read itself (issue #779).
///
/// Counts the dishes the menu screen's tiles count, food alone (D21), so
/// [MenuFit.countsFor] answers what [judgeByPreferences] shows there under
/// any choice, a dish that may have been misread apart (D107). Null when no
/// food dish was read.
MenuFit? menuFitOf(Menu menu, MenuFacts facts) {
  final kinds = dishKindsOf(menu);
  return MenuFit.tally([
    for (final dish in menu.allDishes)
      if (facts.dishes[dish.id] case final DishFacts record
          when !dish.unsure &&
              record.itemType != DishItemType.notADish &&
              (kinds[dish.id] ?? DishKind.food).countsTowardScore)
        _answersOf(record),
  ]);
}

({Set<DietProfile> suits, Set<DietProfile> refuses}) _answersOf(
  DishFacts facts,
) {
  final verdicts = <DietProfile, DietVerdict>{
    for (final profile in DietProfile.values)
      profile: dietVerdict(facts, profile).verdict,
  };
  Set<DietProfile> saying(DietVerdict verdict) => <DietProfile>{
    for (final MapEntry(:key, :value) in verdicts.entries)
      if (value == verdict) key,
  };
  return (
    suits: saying(DietVerdict.suitable),
    refuses: saying(DietVerdict.notSuitable),
  );
}

/// The answers that gave [answer] its verdict. A goal is one of them only
/// when nothing else was chosen.
List<DietAnswer> _deciding(CombinedDietAnswer answer) {
  final goalsAlone = answer.goals.length == answer.byProfile.length;
  return <DietAnswer>[
    for (final one in answer.byProfile)
      if (one.verdict == answer.verdict &&
          (goalsAlone || !goalDietProfiles.contains(one.profile)))
        one,
  ];
}

/// Why [answer] is not simply suitable.
List<DietReason> _reasonsOf(DishFacts facts, DietAnswer answer) {
  if (answer.profile == DietProfile.keto) {
    return <DietReason>[KetoReason(answer.rule)];
  }
  if (answer.profile == DietProfile.highProtein) {
    return <DietReason>[ProteinReason(facts.proteinLevel)];
  }
  final actions = dietWaiterActions(facts, answer);
  final asksContents = actions.any(
    (action) => action.kind == DietActionKind.askContents,
  );
  // Low carb decided by starch, and not by sugar alone.
  final isStarch =
      answer.profile == DietProfile.lowCarb &&
      (answer.groups.isEmpty && !asksContents ||
          actions.any((action) => _starchKinds.contains(action.kind)));
  return <DietReason>[
    if (isStarch) const CarbsReason(),
    if (actions.isEmpty)
      for (final group in answer.groups)
        IngredientReason(group, evidence: facts.evidence[group] ?? ''),
    // What is written, and what may hide, each a reason of its own.
    for (final action in actions)
      if (action.group case final FactGroup group)
        IngredientReason(
          group,
          evidence: action.evidence,
          possible: action.kind == DietActionKind.ask,
        ),
    if (asksContents) const UnknownContentsReason(),
  ];
}

const Set<DietActionKind> _starchKinds = <DietActionKind>{
  DietActionKind.askForPlate,
  DietActionKind.withoutBread,
  DietActionKind.swapSide,
  DietActionKind.withoutTopping,
};

/// What a waiter line speaks of when it does not name the food.
enum _About { bread, plate, topping, side, sweetSauce }

/// One line to say to the waiter, in both of the languages a menu can be
/// in.
class _WaiterLine {
  const new({
    required this.en,
    required this.he,
    this.isQuestion = false,
    this.about,
    this.leavesOut,
    this.words = '',
  });

  final String en;
  final String he;

  /// Whether it asks about the dish instead of changing it.
  final bool isQuestion;

  /// What a general line is about; null for any other.
  final _About? about;

  /// The group whose food the line leaves out, when it does.
  final FactGroup? leavesOut;

  /// The menu's words for that food, or empty.
  final String words;
}

/// The words of a bread around or under the food.
final RegExp _bread = RegExp(
  "לחמני|לחמית|לחם|פיתה|פיתות|לאפה|באגט|בגט|בייגל|בריוש|חלה|טוסט|ג'בט|פוקצ"
  r'|טורטי|\b(?:buns?|breads?|pitas?|laffa|baguettes?|bagels?|brioche'
  r'|challah|toast|ciabatta|focaccia|tortillas?|rolls?)\b',
  caseSensitive: false,
);

/// Crumbs in a coating or on top, which are not that bread.
final RegExp _crumbs = RegExp(
  'פירורי לחם|bread ?crumbs?',
  caseSensitive: false,
);

/// A starch that holds no grain, so no line about grains names it.
final RegExp _potato = RegExp(
  "תפוח(?:י)? ?אדמה|תפו[\"״]א|פירה|בטטה|צ[׳']יפס|potato|mash|fries|chips",
  caseSensitive: false,
);

/// The groups whose food can be the starch under or over a dish.
const Set<FactGroup> _starches = {...breadGroups, FactGroup.legumes};

/// [lines] without the general ones that say again what a line naming the
/// food says: "without the bread" beside "without the bun".
///
/// Only a general line is ever left out, so no food goes unnamed.
List<_WaiterLine> _saidOnce(
  List<_WaiterLine> lines,
  DishFacts facts,
  Dish dish,
) {
  final named = lines.where((line) => line.words.isNotEmpty);
  final grains = named.where((line) => breadGroups.contains(line.leavesOut));
  // With bread, a side or another starch in the dish too, the grain named
  // may not be all of it.
  final toppingIsGrain =
      !facts.carbFacts.contains(CarbFact.inBread) &&
      !facts.carbFacts.contains(CarbFact.fixedCarbSide) &&
      _starches.every((group) {
        final words = facts.evidence[group] ?? '';
        return words.isEmpty ||
            // What the dish is made of is not a topping: tofu, a bean stew.
            facts.roleOf(group) == FactRole.core ||
            named.any((line) => line.words.contains(words));
      }) &&
      !facts.potato &&
      !_potato.hasMatch('${dish.name} ${dish.description}');
  final said = <_About>{
    if (lines.any((line) => line.about == _About.plate) ||
        grains.any(
          (line) => _bread.hasMatch(line.words.replaceAll(_crumbs, '')),
        ))
      _About.bread,
    if (toppingIsGrain && grains.isNotEmpty) _About.topping,
    if (named.any(
      (line) =>
          line.leavesOut == FactGroup.addedSugar ||
          line.leavesOut == FactGroup.honey,
    ))
      _About.sweetSauce,
  };
  // Keto and low carb each have their own words for a side and a topping:
  // the first of the two is enough.
  bool isNew(_About? about) =>
      about == null || about == _About.plate || said.add(about);
  return <_WaiterLine>[
    for (final line in lines)
      if (isNew(line.about)) line,
  ];
}

const _WaiterLine _askForPlate = _WaiterLine(
  en: dietAskForPlateEn,
  he: dietAskForPlateHe,
  isQuestion: true,
  about: _About.plate,
);

const _WaiterLine _askContents = _WaiterLine(
  en: dietAskContentsEn,
  he: dietAskContentsHe,
  isQuestion: true,
);

/// What [answer]'s preference has to say to the waiter about a dish it
/// would accept with a change. Never empty for such a dish.
List<_WaiterLine> _waiterLines(DishFacts facts, DietAnswer answer) =>
    switch (answer.profile) {
      DietProfile.keto => _ketoLines(facts),
      DietProfile.highProtein when answer.rule == 'P2' => const [
        _WaiterLine(en: dietMoreProteinEn, he: dietMoreProteinHe),
      ],
      DietProfile.highProtein => [_askContents],
      _ => [
        for (final action in dietWaiterActions(facts, answer))
          _actionLine(facts, action),
      ],
    };

/// What Keton's general lines are about, by their fact.
final Map<String, _About> _ketoAbout = <String, _About>{
  CarbFact.inBread.wire: _About.bread,
  CarbFact.fixedCarbSide.wire: _About.side,
  CarbFact.carbBaseOrTopping.wire: _About.topping,
  CarbFact.sweetSauceSeparable.wire: _About.sweetSauce,
};

/// Keton's own lines: one for each fact that has one, one question for each
/// check, or the general question when there is neither.
List<_WaiterLine> _ketoLines(DishFacts facts) {
  final carbFacts = <String>{for (final fact in facts.carbFacts) fact.wire};
  final carbFlags = <String>{for (final flag in facts.carbFlags) flag.wire};
  final lines = <_WaiterLine>[
    for (final MapEntry(:key, value: en) in ketonWaiterLinesEn.entries)
      // Said as the preferences beside keto say it, so it is said once.
      if (key == CarbFact.missingInfo.wire && carbFacts.contains(key))
        _askContents
      else if (key == CarbFact.inBread.wire &&
          facts.bread == DishBread.askForPlate)
        _askForPlate
      else if (carbFacts.contains(key))
        _WaiterLine(
          en: en,
          he: ketonWaiterLinesHe[key]!,
          about: _ketoAbout[key],
        ),
    for (final MapEntry(:key, value: en) in ketonHiddenCarbQuestionsEn.entries)
      if (carbFlags.contains(key))
        _WaiterLine(
          en: en,
          he: ketonHiddenCarbQuestionsHe[key]!,
          isQuestion: true,
        ),
  ];
  if (lines.isNotEmpty) return lines;
  return const [
    _WaiterLine(
      en: ketonFallbackQuestionEn,
      he: ketonFallbackQuestionHe,
      isQuestion: true,
    ),
  ];
}

/// Whether the menu's offer for [group] is the dish without its bread, and
/// not another bread: a gluten-free bun is still a grain.
bool _offersPlate(DishFacts facts, FactGroup? group) =>
    breadGroups.contains(group) &&
    facts.carbFacts.contains(CarbFact.inBread) &&
    facts.bread != DishBread.isTheDish &&
    (facts.roleOf(FactGroup.grains) == FactRole.none ||
        facts.optionExists.contains(FactGroup.grains));

/// Where the menu's words for a group are when it has none of its own: words
/// that show several of these are written once, under the first
/// (`backend/app/facts_model/prompt.md`, `evidence`).
const Map<FactGroup, List<FactGroup>> _wordsUnder = {
  FactGroup.grains: [FactGroup.gluten],
  FactGroup.refinedGrain: [FactGroup.gluten, FactGroup.grains],
  FactGroup.processedMeat: [FactGroup.meat],
  FactGroup.shellfish: [FactGroup.fishSeafood],
};

/// The menu's words for what [action] is about, or empty.
String _wordsOf(DishFacts facts, DietWaiterAction action) {
  final group = action.group;
  if (group == null) return action.evidence;
  // In another role it is another food: sausage in a beef burger.
  final shared = <String>[
    for (final other in _wordsUnder[group] ?? const <FactGroup>[])
      if (facts.roleOf(other) == facts.roleOf(group))
        if (facts.evidence[other] case final String words when words.isNotEmpty)
          words,
  ];
  if (shared.isEmpty) return action.evidence;
  if (action.evidence.isEmpty) return shared.first;
  // All gluten is a grain, so a bun beside corn is named with it.
  return group == FactGroup.grains && !action.evidence.contains(shared.first)
      ? '${shared.first}, ${action.evidence}'
      : action.evidence;
}

/// [template] with the dish's own words for what [action] is about, which
/// are in the menu's language already, or else the group's name.
String _filled(
  String template,
  DishFacts facts,
  DietWaiterAction action,
  Map<String, String> names,
) {
  final words = _wordsOf(facts, action);
  return template.replaceFirst(
    dietEvidencePlaceholder,
    words.isEmpty ? names[action.group?.wire]! : words,
  );
}

_WaiterLine _actionLine(DishFacts facts, DietWaiterAction action) {
  final key = action.group?.wire;
  String fill(String template, Map<String, String> names) =>
      _filled(template, facts, action, names);
  return switch (action.kind) {
    DietActionKind.without => _WaiterLine(
      en: fill(dietWithoutEn, dietGroupNamesEn),
      he: fill(dietWithoutHe, dietGroupNamesHe),
      leavesOut: action.group,
      words: _wordsOf(facts, action),
    ),
    DietActionKind.choose when _offersPlate(facts, action.group) =>
      const _WaiterLine(
        en: dietChoosePlateEn,
        he: dietChoosePlateHe,
        about: _About.plate,
      ),
    DietActionKind.choose => _WaiterLine(
      en: fill(dietChooseEn, dietGroupNamesEn),
      he: fill(dietChooseHe, dietGroupNamesHe),
    ),
    DietActionKind.ask => _WaiterLine(
      en: dietGroupQuestionsEn[key]!,
      he: dietGroupQuestionsHe[key]!,
      isQuestion: true,
    ),
    DietActionKind.askContents => _askContents,
    DietActionKind.askForPlate => _askForPlate,
    DietActionKind.withoutBread => _WaiterLine(
      en: ketonWaiterLinesEn[CarbFact.inBread.wire]!,
      he: ketonWaiterLinesHe[CarbFact.inBread.wire]!,
      about: _About.bread,
    ),
    DietActionKind.swapSide => const _WaiterLine(
      en: dietSwapSideEn,
      he: dietSwapSideHe,
      about: _About.side,
    ),
    DietActionKind.withoutTopping => const _WaiterLine(
      en: dietWithoutToppingEn,
      he: dietWithoutToppingHe,
      about: _About.topping,
    ),
  };
}

// --- A menu that makes no changes (D78) -----------------------------------

const _WaiterLine _mayBeOnPlate = _WaiterLine(
  en: dietMayBeOnPlateEn,
  he: dietMayBeOnPlateHe,
  isQuestion: true,
  about: _About.bread,
);
const _WaiterLine _maySwapSide = _WaiterLine(
  en: dietMaySwapSideEn,
  he: dietMaySwapSideHe,
  isQuestion: true,
  about: _About.side,
);
const _WaiterLine _mayBeWithoutTopping = _WaiterLine(
  en: dietMayBeWithoutToppingEn,
  he: dietMayBeWithoutToppingHe,
  isQuestion: true,
  about: _About.topping,
);

/// What Keton's line for each carb fact becomes, in its lines' order.
const Map<CarbFact, _WaiterLine> _ketoQuestions = <CarbFact, _WaiterLine>{
  CarbFact.inBread: _mayBeOnPlate,
  CarbFact.fixedCarbSide: _maySwapSide,
  CarbFact.carbChoice: _maySwapSide,
  CarbFact.carbBaseOrTopping: _mayBeWithoutTopping,
  CarbFact.sweetSauceSeparable: _WaiterLine(
    en: dietMayBeWithoutSauceEn,
    he: dietMayBeWithoutSauceHe,
    isQuestion: true,
    about: _About.sweetSauce,
  ),
  CarbFact.adjustableDrink: _WaiterLine(
    en: dietMayAdjustDrinkEn,
    he: dietMayAdjustDrinkHe,
    isQuestion: true,
  ),
};

/// [_waiterLines] for a dish that the menu says cannot be changed: every
/// change is asked for.
List<_WaiterLine> _questionLines(DishFacts facts, DietAnswer answer) {
  _WaiterLine asked(_WaiterLine line) => line.isQuestion
      ? line
      : _WaiterLine(en: line.en, he: line.he, isQuestion: true);
  return switch (answer.profile) {
    DietProfile.keto => [
      for (final MapEntry(key: fact, value: line) in _ketoQuestions.entries)
        if (facts.carbFacts.contains(fact))
          if (fact != CarbFact.inBread || facts.bread != DishBread.askForPlate)
            line,
      ..._ketoLines(facts).where((line) => line.isQuestion),
    ],
    // High protein's one line is a question already.
    DietProfile.highProtein => _waiterLines(facts, answer).map(asked).toList(),
    _ => [
      for (final action in dietWaiterActions(facts, answer))
        _actionQuestion(facts, action),
    ],
  };
}

_WaiterLine _actionQuestion(DishFacts facts, DietWaiterAction action) {
  return switch (action.kind) {
    DietActionKind.choose when _offersPlate(facts, action.group) =>
      _mayBeOnPlate,
    DietActionKind.without || DietActionKind.choose => _WaiterLine(
      en: _filled(dietMayBeWithoutEn, facts, action, dietGroupNamesEn),
      he: _filled(dietMayBeWithoutHe, facts, action, dietGroupNamesHe),
      isQuestion: true,
      leavesOut: action.group,
      words: _wordsOf(facts, action),
    ),
    DietActionKind.withoutBread => _mayBeOnPlate,
    DietActionKind.swapSide => _maySwapSide,
    DietActionKind.withoutTopping => _mayBeWithoutTopping,
    DietActionKind.ask ||
    DietActionKind.askForPlate ||
    DietActionKind.askContents => _actionLine(facts, action),
  };
}
