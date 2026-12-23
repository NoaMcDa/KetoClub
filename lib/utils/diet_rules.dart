/// The dietary preferences as rules over a dish's facts (D64): facts and a
/// preference in, a verdict out, on the phone and with no request.
///
/// A port of `backend/app/facts/profiles.py`, which is the source of truth;
/// `docs/DIET_PROFILES.md` is the specification. Python exports its answers
/// to `test/fixtures/diet/diet_rules.json` and
/// `test/utils/diet_rules_parity_test.dart` replays them here.
///
/// The rule codes: `N1` not a dish; keto's own (`G1` to `R7`,
/// `models/keton_tree.dart`); low carb's `LS0`, `LM1` to `LM3`, `LX1` to
/// `LX3`; an avoidance's `S0`, `M1` to `M3`, `X1`, `X2`; high protein's
/// `P0` to `P4`.
///
/// `delivery` is delivery mode everywhere below: nobody can be asked for a
/// change, so one the menu does not offer refuses the dish.
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/keton_tree.dart';

/// What a preference says of a dish, from the best to the worst. The order
/// is read: a combined verdict is the worst one.
enum DietVerdict {
  /// Order it as it is.
  suitable('suitable'),

  /// Suitable with a change, or after a question.
  modifiable('modifiable'),

  /// Not suitable, whatever is changed.
  notSuitable('notSuitable'),

  /// Not food, so no preference judges it.
  notADish('notADish');

  /// Creates a verdict the backend calls [wire].
  new(this.wire);

  /// The backend's name for it.
  final String wire;

  /// Whether the dish is refused; a refused dish has no notes.
  bool get _refuses => index >= DietVerdict.notSuitable.index;
}

/// A remark that goes with a verdict and never changes it: a food the
/// published versions of a diet disagree on, or a soft caution.
enum DietNote {
  /// Some low-carb guides avoid legumes.
  lowCarbLegumes('low_carb_legumes'),

  /// The only dairy is butter or ghee, and it may be left out.
  dairyCookingFat('dairy_cooking_fat'),

  /// Paleo versions differ on butter.
  paleoButter('paleo_butter'),

  /// Paleo versions differ on honey.
  paleoHoney('paleo_honey'),

  /// Paleo versions differ on date syrup and maple syrup.
  paleoSyrup('paleo_syrup'),

  /// Paleo versions differ on processed meat.
  paleoProcessedMeat('paleo_processed_meat'),

  /// Paleo versions differ on potatoes.
  paleoPotato('paleo_potato'),

  /// The cheese has a little lactose, which lactose-free accepts.
  lowLactose('low_lactose');

  /// Creates a note the backend calls [wire].
  new(this.wire);

  /// The backend's name for it.
  final String wire;
}

/// What one preference says of one dish.
@immutable
final class DietAnswer {
  /// Creates the answer [verdict] of [profile], decided by [rule].
  const new({
    required this.profile,
    required this.verdict,
    required this.rule,
    this.groups = const <FactGroup>[],
    this.notes = const <DietNote>[],
  });

  /// The preference that was asked.
  final DietProfile profile;

  /// Its verdict.
  final DietVerdict verdict;

  /// The rule code that decided it.
  final String rule;

  /// The ingredient groups responsible, in [FactGroup]'s order. Empty for
  /// a suitable dish and for the rules the groups do not decide.
  final List<FactGroup> groups;

  /// The remarks that go with it, in [DietNote]'s order. Empty for a dish
  /// the preference refuses.
  final List<DietNote> notes;

  @override
  bool operator ==(Object other) =>
      other is DietAnswer &&
      other.profile == profile &&
      other.verdict == verdict &&
      other.rule == rule &&
      listEquals(other.groups, groups) &&
      listEquals(other.notes, notes);

  @override
  int get hashCode => Object.hash(
    profile,
    verdict,
    rule,
    Object.hashAll(groups),
    Object.hashAll(notes),
  );

  @override
  String toString() => 'DietAnswer(${profile.wire}, ${verdict.wire}, $rule)';
}

/// What several preferences chosen together say of one dish.
@immutable
final class CombinedDietAnswer {
  /// Creates the combined answer [verdict], decided by [profile]'s [rule].
  const new({
    required this.verdict,
    required this.rule,
    required this.profile,
    required this.groups,
    required this.byProfile,
    required this.goals,
    this.notes = const <DietNote>[],
  });

  /// The worst verdict among the preferences that count.
  final DietVerdict verdict;

  /// The rule code of [profile].
  final String rule;

  /// The first preference, in [DietProfile]'s order, with that verdict.
  final DietProfile profile;

  /// The groups responsible in every counting preference with that verdict.
  final List<FactGroup> groups;

  /// Every chosen preference's own answer, in [DietProfile]'s order.
  final List<DietAnswer> byProfile;

  /// The answers of the chosen goals (high protein): a badge beside the
  /// verdict, which they never make worse.
  final List<DietAnswer> goals;

  /// The notes of every chosen preference; empty when the dish is refused.
  final List<DietNote> notes;

  @override
  bool operator ==(Object other) =>
      other is CombinedDietAnswer &&
      other.verdict == verdict &&
      other.rule == rule &&
      other.profile == profile &&
      listEquals(other.groups, groups) &&
      listEquals(other.byProfile, byProfile) &&
      listEquals(other.goals, goals) &&
      listEquals(other.notes, notes);

  @override
  int get hashCode => Object.hash(
    verdict,
    rule,
    profile,
    Object.hashAll(groups),
    Object.hashAll(byProfile),
    Object.hashAll(goals),
    Object.hashAll(notes),
  );

  @override
  String toString() =>
      'CombinedDietAnswer(${verdict.wire}, $rule, ${profile.wire})';
}

/// What kind of thing to say to the waiter.
enum DietActionKind {
  /// Leave the group out.
  without('without'),

  /// Pick the menu's own option without the group.
  choose('choose'),

  /// Ask whether the dish holds the group.
  ask('ask'),

  /// Ask what the dish holds.
  askContents('ask_contents'),

  /// Ask whether there is one on a plate, without its pita (D80).
  askForPlate('ask_for_plate'),

  /// Low carb: without the bread.
  withoutBread('without_bread'),

  /// Low carb: swap the starchy side.
  swapSide('swap_side'),

  /// Low carb: without the starchy base or topping.
  withoutTopping('without_topping');

  /// Creates a kind the backend calls [wire].
  new(this.wire);

  /// The backend's name for it.
  final String wire;
}

/// One thing to say to the waiter, before any wording is chosen.
@immutable
final class DietWaiterAction {
  /// Creates an action of [kind], about [group] when it names one.
  const new(this.kind, {this.group, this.evidence = ''});

  /// What to say.
  final DietActionKind kind;

  /// The group it is about, or null for an action that names none.
  final FactGroup? group;

  /// The dish's own words for the group, or empty when none were given.
  final String evidence;

  @override
  bool operator ==(Object other) =>
      other is DietWaiterAction &&
      other.kind == kind &&
      other.group == group &&
      other.evidence == evidence;

  @override
  int get hashCode => Object.hash(kind, group, evidence);

  @override
  String toString() => 'DietWaiterAction(${kind.wire}, ${group?.wire})';
}

/// The two groups that are sugar somebody added.
const _sweeteners = <FactGroup>{FactGroup.addedSugar, FactGroup.honey};

/// Keton's facts for a starch the diner can drop, swap or halve, each with
/// what low carb says to the waiter, in that order.
const _starchActions = <(DietActionKind, Set<CarbFact>)>[
  (DietActionKind.withoutBread, {CarbFact.inBread}),
  (DietActionKind.swapSide, {CarbFact.fixedCarbSide, CarbFact.carbChoice}),
  (DietActionKind.withoutTopping, {CarbFact.carbBaseOrTopping}),
];

/// The groups that the bread around a filling belongs to.
const Set<FactGroup> breadGroups = <FactGroup>{
  FactGroup.gluten,
  FactGroup.grains,
  FactGroup.refinedGrain,
};

/// The groups [profile] avoids in this dish, or null for the preferences
/// that are not an avoidance.
Set<FactGroup>? _avoidSet(DishFacts facts, DietProfile profile) =>
    _avoided(profile, facts.dairyKind, facts.sugarKind);

/// The groups [profile] avoids that the dish writes in one part and usually
/// hides in another. A sugar that is only usual is of the kind everyone who
/// avoids added sugar avoids.
Set<FactGroup> _alsoHidden(DishFacts facts, DietProfile profile) =>
    (_avoided(profile, facts.alsoDairyKind, SugarKind.other) ?? const {})
        .intersection(facts.alsoPossible);

/// The groups [profile] avoids where the dairy is [dairy] and the added
/// sugar is [sugar], or null for the preferences that are not an avoidance.
///
/// Lactose-free and paleo accept some kinds of dairy, and paleo accepts
/// date syrup and maple syrup, so those two groups depend on their kind.
Set<FactGroup>? _avoided(
  DietProfile profile,
  DairyKind dairy,
  SugarKind sugar,
) => switch (profile) {
  DietProfile.keto || DietProfile.lowCarb || DietProfile.highProtein => null,
  DietProfile.noAddedSugar => _sweeteners,
  DietProfile.dairyFree => const {FactGroup.dairy},
  DietProfile.lactoseFree => {if (dairy == DairyKind.other) FactGroup.dairy},
  DietProfile.glutenFree => const {FactGroup.gluten},
  DietProfile.vegetarian => const {
    FactGroup.meat,
    FactGroup.fishSeafood,
    FactGroup.gelatin,
  },
  DietProfile.pescatarian => const {FactGroup.meat},
  DietProfile.noShellfish => const {FactGroup.shellfish},
  DietProfile.vegan => const {
    FactGroup.meat,
    FactGroup.fishSeafood,
    FactGroup.egg,
    FactGroup.dairy,
    FactGroup.honey,
    FactGroup.gelatin,
  },
  DietProfile.paleo => {
    FactGroup.grains,
    FactGroup.legumes,
    if (sugar == SugarKind.other) FactGroup.addedSugar,
    if (dairy == DairyKind.lowLactose || dairy == DairyKind.other)
      FactGroup.dairy,
  },
  DietProfile.wholeFood => const {
    FactGroup.refinedGrain,
    FactGroup.addedSugar,
    FactGroup.deepFried,
    FactGroup.processedMeat,
  },
};

/// A verdict, its rule code and the groups responsible.
typedef _Decision = (DietVerdict, String, List<FactGroup>);

/// The members of [groups] whose role in the dish is one of [roles].
List<FactGroup> _having(
  DishFacts facts,
  Set<FactGroup> groups,
  Set<FactRole> roles,
) => <FactGroup>[
  for (final group in FactGroup.values)
    if (groups.contains(group) && roles.contains(facts.roleOf(group))) group,
];

_Decision _keto(DishFacts facts, {required bool delivery}) {
  final (:label, :rule) = ketonDecision(
    facts.itemType,
    facts.carbFacts,
    facts.carbFlags,
    delivery: delivery,
  );
  final verdict = switch (label) {
    KetonLabel.orderAsIs => DietVerdict.suitable,
    KetonLabel.modifiable => DietVerdict.modifiable,
    KetonLabel.nonKeto => DietVerdict.notSuitable,
    KetonLabel.notADish => DietVerdict.notADish,
  };
  return (verdict, rule, const []);
}

/// Low carb: what stays in the dish, sugar first, then what can go.
_Decision _lowCarb(DishFacts facts, {required bool delivery}) {
  if (facts.carbLoad == CarbLoad.high) {
    return (DietVerdict.notSuitable, 'LX1', const []);
  }
  final cookedIn = _having(facts, _sweeteners, const {FactRole.core});
  if (cookedIn.isNotEmpty) return (DietVerdict.notSuitable, 'LX2', cookedIn);
  final sweet = _having(facts, _sweeteners, const {FactRole.removable});
  if (facts.carbFacts.contains(CarbFact.missingInfo)) {
    return (DietVerdict.modifiable, 'LM3', sweet);
  }
  final starch = _starchActions.any(
    (action) => action.$2.any(facts.carbFacts.contains),
  );
  if (sweet.isNotEmpty || starch) {
    final offered = facts.carbFacts.contains(CarbFact.ketoOptionExists);
    final stuck = _withNoOption(facts, sweet);
    if (delivery && !offered && (stuck.isNotEmpty || starch)) {
      return (DietVerdict.notSuitable, 'LX3', stuck);
    }
    return (DietVerdict.modifiable, sweet.isNotEmpty ? 'LM1' : 'LM2', sweet);
  }
  if (facts.carbLoad == CarbLoad.unknown) {
    return (DietVerdict.modifiable, 'LM3', const []);
  }
  return (DietVerdict.suitable, 'LS0', const []);
}

_Decision _highProtein(DishFacts facts) {
  // A drink or a dip is not where a meal's protein comes from.
  final judged =
      facts.itemType != DishItemType.drink &&
      facts.itemType != DishItemType.dip;
  return switch (facts.proteinLevel) {
    ProteinLevel.high => (DietVerdict.suitable, 'P1', const []),
    _ when !judged => (DietVerdict.suitable, 'P0', const []),
    ProteinLevel.medium => (DietVerdict.modifiable, 'P2', const []),
    ProteinLevel.low => (DietVerdict.notSuitable, 'P3', const []),
    ProteinLevel.unknown => (DietVerdict.modifiable, 'P4', const []),
  };
}

_Decision _avoidance(
  DishFacts facts,
  DietProfile profile,
  Set<FactGroup> avoid, {
  required bool delivery,
}) {
  final core = _having(facts, avoid, const {FactRole.core});
  if (core.isNotEmpty) return (DietVerdict.notSuitable, 'X1', core);
  final removable = _having(facts, avoid, const {FactRole.removable});
  final stuck = _withNoOption(facts, removable);
  if (delivery && stuck.isNotEmpty) {
    return (DietVerdict.notSuitable, 'X2', stuck);
  }
  final hidden = _alsoHidden(facts, profile);
  final asked = _having(facts, avoid, const {FactRole.possible});
  final soft = <FactGroup>[
    for (final group in FactGroup.values)
      if (removable.contains(group) ||
          asked.contains(group) ||
          hidden.contains(group))
        group,
  ];
  if (soft.isNotEmpty) {
    return (DietVerdict.modifiable, removable.isEmpty ? 'M2' : 'M1', soft);
  }
  // The menu says too little of the dish, unless its own mark rules out all
  // that is avoided: a vegan soup of the day.
  final every = _avoided(profile, DairyKind.other, SugarKind.other)!;
  if (facts.carbFacts.contains(CarbFact.missingInfo) &&
      !facts.ruledOut.containsAll(every)) {
    return (DietVerdict.modifiable, 'M3', const []);
  }
  return (DietVerdict.suitable, 'S0', const []);
}

/// The members of [groups] the menu offers no way round.
List<FactGroup> _withNoOption(DishFacts facts, List<FactGroup> groups) =>
    <FactGroup>[
      for (final group in groups)
        if (!facts.optionExists.contains(group)) group,
    ];

/// Whether the menu's own words say it: a milk "ללא לקטוז" needs no note
/// that it has a little.
bool _speaksOfLactose(String words) =>
    words.contains('לקטוז') || words.toLowerCase().contains('lactose');

/// The notes [profile] adds to a dish it does not refuse, in [DietNote]'s
/// order.
List<DietNote> _notes(DishFacts facts, DietProfile profile) {
  final dairy = facts.roleOf(FactGroup.dairy);
  return switch (profile) {
    DietProfile.lowCarb => [
      if (facts.roleOf(FactGroup.legumes) == FactRole.core &&
          facts.carbLoad == CarbLoad.moderate)
        DietNote.lowCarbLegumes,
    ],
    DietProfile.dairyFree => [
      if ((dairy == FactRole.possible || dairy == FactRole.removable) &&
          (facts.dairyKind == DairyKind.clarified ||
              facts.dairyKind == DairyKind.butter))
        DietNote.dairyCookingFat,
    ],
    DietProfile.paleo => [
      if (dairy != FactRole.none && facts.dairyKind == DairyKind.butter)
        DietNote.paleoButter,
      if (facts.roleOf(FactGroup.honey) != FactRole.none) DietNote.paleoHoney,
      if (facts.sugarKind == SugarKind.syrup) DietNote.paleoSyrup,
      if (facts.roleOf(FactGroup.processedMeat) != FactRole.none)
        DietNote.paleoProcessedMeat,
      if (facts.potato) DietNote.paleoPotato,
    ],
    DietProfile.lactoseFree => [
      if ((dairy == FactRole.removable || dairy == FactRole.core) &&
          facts.dairyKind == DairyKind.lowLactose &&
          !_speaksOfLactose(facts.evidence[FactGroup.dairy] ?? ''))
        DietNote.lowLactose,
    ],
    _ => const [],
  };
}

/// What [profile] says of the dish with these [facts].
DietAnswer dietVerdict(
  DishFacts facts,
  DietProfile profile, {
  bool delivery = false,
}) {
  if (facts.itemType == DishItemType.notADish) {
    return DietAnswer(
      profile: profile,
      verdict: DietVerdict.notADish,
      rule: 'N1',
    );
  }
  final avoid = _avoidSet(facts, profile);
  final (verdict, rule, groups) = switch (profile) {
    _ when avoid != null => _avoidance(
      facts,
      profile,
      avoid,
      delivery: delivery,
    ),
    DietProfile.keto => _keto(facts, delivery: delivery),
    DietProfile.lowCarb => _lowCarb(facts, delivery: delivery),
    _ => _highProtein(facts),
  };
  return DietAnswer(
    profile: profile,
    verdict: verdict,
    rule: rule,
    groups: List<FactGroup>.unmodifiable(groups),
    notes: verdict._refuses
        ? const []
        : List<DietNote>.unmodifiable(_notes(facts, profile)),
  );
}

/// What the chosen [profiles] say of the dish together: the worst verdict.
///
/// A goal ([goalDietProfiles]) counts toward it only when nothing else is
/// chosen. Throws an [ArgumentError] when [profiles] is empty: the setting
/// that holds them never is.
CombinedDietAnswer combinedDietVerdict(
  DishFacts facts,
  Iterable<DietProfile> profiles, {
  bool delivery = false,
}) {
  final wanted = profiles.toSet();
  if (wanted.isEmpty) {
    throw ArgumentError.value(profiles, 'profiles', 'no profile chosen');
  }
  final answers = <DietAnswer>[
    for (final profile in DietProfile.values)
      if (wanted.contains(profile))
        dietVerdict(facts, profile, delivery: delivery),
  ];
  final goals = <DietAnswer>[
    for (final answer in answers)
      if (goalDietProfiles.contains(answer.profile)) answer,
  ];
  // A goal alone is its own verdict.
  final counting = goals.length == answers.length
      ? goals
      : <DietAnswer>[
          for (final answer in answers)
            if (!goalDietProfiles.contains(answer.profile)) answer,
        ];
  // The first of the worst: the order of the preferences decides a tie.
  final worst = counting.reduce(
    (a, b) => b.verdict.index > a.verdict.index ? b : a,
  );
  final responsible = <FactGroup>{
    for (final answer in counting)
      if (answer.verdict == worst.verdict) ...answer.groups,
  };
  final noted = <DietNote>{for (final answer in answers) ...answer.notes};
  return CombinedDietAnswer(
    verdict: worst.verdict,
    rule: worst.rule,
    profile: worst.profile,
    groups: List<FactGroup>.unmodifiable(
      FactGroup.values.where(responsible.contains),
    ),
    byProfile: List<DietAnswer>.unmodifiable(answers),
    goals: List<DietAnswer>.unmodifiable(goals),
    notes: worst.verdict._refuses
        ? const []
        : List<DietNote>.unmodifiable(DietNote.values.where(noted.contains)),
  );
}

/// Whether [answer] refuses the dish because its bread is the dish, and for
/// nothing else the facts show: a similar salad or plate may then fit, which
/// the app says (D80).
///
/// A breaded filling has flour of its own, so there only low carb, which
/// accepts a coating, is refused for the bread alone.
bool onlyTheBread(DishFacts facts, DietAnswer answer) {
  if (answer.verdict != DietVerdict.notSuitable ||
      facts.bread != DishBread.isTheDish) {
    return false;
  }
  final cookedIn =
      facts.carbFacts.contains(CarbFact.carbBody) ||
      facts.carbFacts.contains(CarbFact.sweetOrStarchCookedIn);
  if (answer.profile == DietProfile.lowCarb) {
    return !cookedIn &&
        _having(facts, _sweeteners, const {FactRole.core}).isEmpty;
  }
  if (facts.carbFacts.contains(CarbFact.coated)) return false;
  if (answer.profile == DietProfile.keto) return !cookedIn;
  return answer.groups.isNotEmpty && breadGroups.containsAll(answer.groups);
}

/// What to say to the waiter for the [answer] an avoidance or low carb gave
/// on the dish with these [facts], in the order the waiter should hear it.
///
/// An avoidance gives one action per group responsible, and a question
/// after the change for a group that may also hide elsewhere in the dish.
/// Low carb gives the sweet sauce first, then one action per starch that can
/// go. A dish the menu says too little about ends with
/// [DietActionKind.askContents], after what its text does state. Empty unless
/// the verdict is [DietVerdict.modifiable], and always for keto and high
/// protein: keto's lines are Keton's own and high protein's one line is
/// fixed.
List<DietWaiterAction> dietWaiterActions(DishFacts facts, DietAnswer answer) {
  if (answer.verdict != DietVerdict.modifiable) return const [];
  final profile = answer.profile;
  if (profile == DietProfile.keto || profile == DietProfile.highProtein) {
    return const [];
  }
  final written = _avoidSet(facts, profile);
  final hidden = _alsoHidden(facts, profile);
  final askForPlate = facts.bread == DishBread.askForPlate;
  return <DietWaiterAction>[
    for (final group in answer.groups) ...[
      if (written == null || written.contains(group))
        DietWaiterAction(
          switch (facts.roleOf(group)) {
            FactRole.possible => DietActionKind.ask,
            _ when facts.optionExists.contains(group) => DietActionKind.choose,
            _ when askForPlate && breadGroups.contains(group) =>
              DietActionKind.askForPlate,
            _ => DietActionKind.without,
          },
          group: group,
          evidence: facts.evidence[group] ?? '',
        ),
      if (hidden.contains(group))
        DietWaiterAction(DietActionKind.ask, group: group),
    ],
    if (profile == DietProfile.lowCarb)
      for (final (kind, named) in _starchActions)
        if (named.any(facts.carbFacts.contains))
          DietWaiterAction(
            askForPlate && kind == DietActionKind.withoutBread
                ? DietActionKind.askForPlate
                : kind,
          ),
    if (answer.rule == 'LM3' || facts.carbFacts.contains(CarbFact.missingInfo))
      const DietWaiterAction(DietActionKind.askContents),
  ];
}
