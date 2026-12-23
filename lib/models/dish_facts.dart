/// What is true of a menu's dishes whatever the diner eats (D64): the fact
/// record a dietary preference is a rule over (`utils/diet_rules.dart`).
///
/// The record is `backend/app/facts/dish_facts.schema.json`, and
/// [DishFacts.tryFrom] keeps every rule of `backend/app/facts/record.py`,
/// which is the source of truth: a record the server would refuse reads as
/// null here, never as a verdict. Five keys are the server's own and not in
/// the schema (D78, D80): they may be missing, and what this build does not
/// know in them is skipped.
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/keton_tree.dart';

export 'package:ketoclub/models/keton_tree.dart'
    show CarbFact, CarbFlag, DishItemType;

/// One of the fourteen ingredient groups a record gives a role to.
///
/// The order is the backend's (`app.facts.names.Group`): it is the order in
/// which a verdict names the groups responsible.
enum FactGroup {
  /// Milk and everything made of it, butter and ghee included.
  dairy('dairy'),

  /// Wheat, barley, rye, and what usually holds them.
  gluten('gluten'),

  /// Any grain, whole or refined.
  grains('grains'),

  /// White flour, white rice and what is made of them.
  refinedGrain('refined_grain'),

  /// Beans, lentils, chickpeas, soy, peanuts.
  legumes('legumes'),

  /// Meat and poultry.
  meat('meat'),

  /// Fish and seafood, shellfish included.
  fishSeafood('fish_seafood'),

  /// Shrimp, squid, mussels and other shellfish.
  shellfish('shellfish'),

  /// Eggs.
  egg('egg'),

  /// Honey, which is never recorded under [addedSugar].
  honey('honey'),

  /// Sugar or syrup that somebody added.
  addedSugar('added_sugar'),

  /// Deep-fried food.
  deepFried('deep_fried'),

  /// Sausage, bacon, cured meat.
  processedMeat('processed_meat'),

  /// Gelatin.
  gelatin('gelatin');

  /// Creates a group sent as [wire].
  new(this.wire);

  /// The name on the wire.
  final String wire;
}

/// The role a group plays in a dish, from the weakest presence to the
/// strongest. The order is read: [strongerThan].
enum FactRole {
  /// The dish has none of the group.
  none('none'),

  /// The dish may have it: nobody wrote so.
  possible('possible'),

  /// The dish has it, and can be served without it.
  removable('removable'),

  /// The dish cannot be made without it.
  core('core');

  /// Creates a role sent as [wire].
  new(this.wire);

  /// The name on the wire.
  final String wire;

  /// Whether this role is a stronger presence than [other].
  bool strongerThan(FactRole other) => index > other.index;
}

/// How much protein one portion gives: a level, never a number.
enum ProteinLevel {
  /// Little protein.
  low('low'),

  /// Some protein.
  medium('medium'),

  /// A dish built around protein.
  high('high'),

  /// The menu does not say enough.
  unknown('unknown');

  /// Creates a level sent as [wire].
  new(this.wire);

  /// The name on the wire.
  final String wire;
}

/// How much carbohydrate stays in a dish once everything removable is taken
/// away: a level, never a number.
enum CarbLoad {
  /// Next to none.
  trace('trace'),

  /// One moderate component.
  moderate('moderate'),

  /// The dish is a carbohydrate.
  high('high'),

  /// The menu does not say enough.
  unknown('unknown');

  /// Creates a load sent as [wire].
  new(this.wire);

  /// The name on the wire.
  final String wire;
}

/// Which dairy is in a dish, from none to the heaviest.
enum DairyKind {
  /// No dairy.
  none('none'),

  /// Ghee.
  clarified('clarified'),

  /// Butter.
  butter('butter'),

  /// Hard cheese, mozzarella, or dairy the menu calls lactose-free.
  lowLactose('low_lactose'),

  /// Any other dairy.
  other('other');

  /// Creates a kind sent as [wire].
  new(this.wire);

  /// The name on the wire.
  final String wire;
}

/// Which added sugar is in a dish.
enum SugarKind {
  /// No added sugar.
  none('none'),

  /// Date syrup or maple syrup, and nothing else.
  syrup('syrup'),

  /// Any other added sugar.
  other('other');

  /// Creates a kind sent as [wire].
  new(this.wire);

  /// The name on the wire.
  final String wire;
}

/// What the bread around a dish is to it (D80). The server says it.
enum DishBread {
  /// No bread, or bread that is simply left off.
  none('none'),

  /// A sandwich, a wrap, a taco: without its bread there is no dish.
  isTheDish('is_the_dish'),

  /// A filling sold in a pita or a laffa: ask for it on a plate.
  askForPlate('ask_for_plate');

  /// Creates a value sent as [wire].
  new(this.wire);

  /// The name on the wire.
  final String wire;
}

/// The most characters one group's evidence may hold.
const int maxEvidenceLength = 60;

/// Each (narrower, wider) pair: whatever is in the narrower group is in the
/// wider one too, so the narrower role is never the stronger of the two.
const _subsets = <(FactGroup, FactGroup)>[
  (FactGroup.refinedGrain, FactGroup.grains),
  (FactGroup.processedMeat, FactGroup.meat),
  (FactGroup.shellfish, FactGroup.fishSeafood),
];

/// Keton's codes for a dish it finds no carbohydrate to change in.
const _ketonSeesNothing = <String>{'G1', 'G2', 'G3', 'Y6'};

/// The keys a record may hold; any other refuses it.
const _keys = <String>{
  'item_type',
  'groups',
  'evidence',
  'option_exists',
  'dairy_kind',
  'sugar_kind',
  'protein_level',
  'carb_load',
  'carb_facts',
  'carb_flags',
  'also_possible',
  'also_dairy_kind',
  'potato',
  'bread',
  'ruled_out',
};

/// Text the backend calls blank: Python's `str.strip` leaves nothing of it.
/// Dart's `trim` differs from it on five characters.
final RegExp _blank = RegExp(
  r'^[\t-\r\x1c-\x20\x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]*$',
);

/// The member of [values] whose name on the wire is [raw], or null.
T? _named<T extends Enum>(
  List<T> values,
  String Function(T value) wire,
  Object? raw,
) {
  for (final value in values) {
    if (wire(value) == raw) return value;
  }
  return null;
}

/// [raw] as a set of [values] by name on the wire, or null when it is not a
/// list, or names one twice, or names one that is not there.
Set<T>? _namedSet<T extends Enum>(
  List<T> values,
  String Function(T value) wire,
  Object? raw,
) {
  if (raw is! List<Object?>) return null;
  final found = <T>{};
  for (final item in raw) {
    final value = _named(values, wire, item);
    if (value == null || !found.add(value)) return null;
  }
  return Set<T>.unmodifiable(found);
}

/// The role of every one of the fourteen groups in [raw], or null when one
/// is missing, unknown, or has no known role.
Map<FactGroup, FactRole>? _tryGroups(Object? raw) {
  if (raw is! Map<String, Object?>) return null;
  if (raw.length != FactGroup.values.length) return null;
  final groups = <FactGroup, FactRole>{};
  for (final group in FactGroup.values) {
    final role = _named(FactRole.values, (role) => role.wire, raw[group.wire]);
    if (role == null) return null;
    groups[group] = role;
  }
  return Map<FactGroup, FactRole>.unmodifiable(groups);
}

/// The dish's own words by group in [raw], or null when one is blank, too
/// long or not a string, or its group is unknown.
Map<FactGroup, String>? _tryEvidence(Object? raw) {
  if (raw is! Map<String, Object?>) return null;
  final evidence = <FactGroup, String>{};
  for (final MapEntry(:key, value: words) in raw.entries) {
    final group = _named(FactGroup.values, (group) => group.wire, key);
    if (group == null || words is! String) return null;
    // Characters, as the backend counts them, not UTF-16 code units.
    if (words.runes.length > maxEvidenceLength) return null;
    if (_blank.hasMatch(words)) return null;
    evidence[group] = words;
  }
  return Map<FactGroup, String>.unmodifiable(evidence);
}

/// The groups in [raw] that the dish writes, by [groups]: a second place
/// may hide only what a first one has. Anything else is skipped.
Set<FactGroup> _alsoPossible(Object? raw, Map<FactGroup, FactRole> groups) =>
    Set<FactGroup>.unmodifiable(<FactGroup>{
      if (raw is List<Object?>)
        for (final group in FactGroup.values)
          if (raw.contains(group.wire) &&
              (groups[group] == FactRole.removable ||
                  groups[group] == FactRole.core))
            group,
    });

/// The groups in [raw] that the dish has none of, by [groups]: the menu's
/// mark is about those alone. Anything else is skipped.
Set<FactGroup> _ruledOut(Object? raw, Map<FactGroup, FactRole> groups) =>
    Set<FactGroup>.unmodifiable(<FactGroup>{
      if (raw is List<Object?>)
        for (final group in FactGroup.values)
          if (raw.contains(group.wire) && groups[group] == FactRole.none) group,
    });

/// What [raw] says of the bread, or none where the rest of the record says
/// otherwise: the hint and the question must never contradict the verdict.
DishBread _bread(
  Object? raw,
  Map<FactGroup, FactRole> groups,
  Set<CarbFact> carbFacts,
) {
  final bread = _named(DishBread.values, (bread) => bread.wire, raw);
  final builtIn =
      groups[FactGroup.grains] == FactRole.core &&
      !carbFacts.contains(CarbFact.ketoCore);
  return switch (bread) {
    _ when !carbFacts.contains(CarbFact.inBread) => DishBread.none,
    DishBread.isTheDish when !builtIn => DishBread.none,
    _ => bread ?? DishBread.none,
  };
}

/// The diet-neutral facts of one menu dish.
///
/// Immutable value type; round-trips through [toJson]/[tryFrom]. Only
/// [tryFrom] checks that the facts agree with each other: the rules in
/// `utils/diet_rules.dart` trust them.
@immutable
final class DishFacts {
  /// Creates the facts of one dish. A group [groups] does not name is
  /// [FactRole.none].
  const new({
    required this.itemType,
    required this.groups,
    required this.proteinLevel,
    required this.carbLoad,
    required this.carbFacts,
    required this.carbFlags,
    this.evidence = const <FactGroup, String>{},
    this.optionExists = const <FactGroup>{},
    this.dairyKind = DairyKind.none,
    this.sugarKind = SugarKind.none,
    this.alsoPossible = const <FactGroup>{},
    this.alsoDairyKind = DairyKind.none,
    this.potato = false,
    this.bread = DishBread.none,
    this.ruledOut = const <FactGroup>{},
  });

  /// Reads one record of `dish_facts.schema.json`.
  ///
  /// Returns null, and never throws, for any record the backend's
  /// `validate` refuses: a missing or unknown key, group, name or role, or
  /// facts that contradict each other. A refused dish is shown as unread,
  /// which is better than a wrong verdict. `evidence`, `option_exists`,
  /// `dairy_kind` and `sugar_kind` may be left out, but not null. The
  /// server's own five keys never refuse a record.
  static DishFacts? tryFrom(Map<String, Object?> json) {
    if (!json.keys.every(_keys.contains)) return null;
    final itemType = _named(
      DishItemType.values,
      (type) => type.wire,
      json['item_type'],
    );
    final groups = _tryGroups(json['groups']);
    final proteinLevel = _named(
      ProteinLevel.values,
      (level) => level.wire,
      json['protein_level'],
    );
    final carbLoad = _named(
      CarbLoad.values,
      (load) => load.wire,
      json['carb_load'],
    );
    final carbFacts = _namedSet(
      CarbFact.values,
      (fact) => fact.wire,
      json['carb_facts'],
    );
    final carbFlags = _namedSet(
      CarbFlag.values,
      (flag) => flag.wire,
      json['carb_flags'],
    );
    final evidence = json.containsKey('evidence')
        ? _tryEvidence(json['evidence'])
        : const <FactGroup, String>{};
    final optionExists = json.containsKey('option_exists')
        ? _namedSet(
            FactGroup.values,
            (group) => group.wire,
            json['option_exists'],
          )
        : const <FactGroup>{};
    final dairyKind = json.containsKey('dairy_kind')
        ? _named(DairyKind.values, (kind) => kind.wire, json['dairy_kind'])
        : DairyKind.none;
    final sugarKind = json.containsKey('sugar_kind')
        ? _named(SugarKind.values, (kind) => kind.wire, json['sugar_kind'])
        : SugarKind.none;
    if (itemType == null ||
        groups == null ||
        proteinLevel == null ||
        carbLoad == null ||
        carbFacts == null ||
        carbFlags == null ||
        evidence == null ||
        optionExists == null ||
        dairyKind == null ||
        sugarKind == null) {
      return null;
    }
    final alsoPossible = _alsoPossible(json['also_possible'], groups);
    final alsoDairy = _named(
      DairyKind.values,
      (kind) => kind.wire,
      json['also_dairy_kind'],
    );
    final facts = DishFacts(
      itemType: itemType,
      groups: groups,
      proteinLevel: proteinLevel,
      carbLoad: carbLoad,
      carbFacts: carbFacts,
      carbFlags: carbFlags,
      evidence: evidence,
      optionExists: optionExists,
      dairyKind: dairyKind,
      sugarKind: sugarKind,
      alsoPossible: alsoPossible,
      // Dairy of a kind nobody named is the kind everyone avoids.
      alsoDairyKind: !alsoPossible.contains(FactGroup.dairy)
          ? DairyKind.none
          : alsoDairy == null || alsoDairy == DairyKind.none
          ? DairyKind.other
          : alsoDairy,
      potato: json['potato'] == true,
      bread: _bread(json['bread'], groups, carbFacts),
      ruledOut: itemType == DishItemType.notADish
          ? const <FactGroup>{}
          : _ruledOut(json['ruled_out'], groups),
    );
    return facts._agrees ? facts : null;
  }

  /// What kind of menu line this is.
  final DishItemType itemType;

  /// The role of each ingredient group; read it with [roleOf]. Callers
  /// must not mutate the map passed to the constructor, nor any set or map
  /// below.
  final Map<FactGroup, FactRole> groups;

  /// How much protein one portion gives.
  final ProteinLevel proteinLevel;

  /// How much carbohydrate stays once everything removable is taken away.
  final CarbLoad carbLoad;

  /// Keton's carb facts that are true of the dish.
  final Set<CarbFact> carbFacts;

  /// Keton's flags that are raised for the dish.
  final Set<CarbFlag> carbFlags;

  /// The dish's own words that show a group, where the extractor gave
  /// them, in the menu's language.
  final Map<FactGroup, String> evidence;

  /// The [FactRole.removable] groups the menu itself lets the diner avoid.
  final Set<FactGroup> optionExists;

  /// Which dairy is in the dish.
  final DairyKind dairyKind;

  /// Which added sugar is in the dish.
  final SugarKind sugarKind;

  /// The groups the dish writes in one part that such a dish usually hides
  /// in another part too: the flour of a falafel mix, in a pita.
  final Set<FactGroup> alsoPossible;

  /// Which dairy hides there, when [alsoPossible] names dairy.
  final DairyKind alsoDairyKind;

  /// Whether the dish's words name a potato, which is in no group.
  final bool potato;

  /// What the bread around the dish is to it.
  final DishBread bread;

  /// The groups that the menu's own mark says are not in a dish it says
  /// little else about: a vegan soup of the day.
  final Set<FactGroup> ruledOut;

  /// The role [group] plays in the dish.
  FactRole roleOf(FactGroup group) => groups[group] ?? FactRole.none;

  /// Whether the facts agree with each other: the rules of `record.py`
  /// beyond the schema.
  bool get _agrees {
    // Evidence is given only for a group in the dish, and a way round only
    // for a removable one.
    if (evidence.keys.any((group) => roleOf(group) == FactRole.none)) {
      return false;
    }
    if (optionExists.any((group) => roleOf(group) != FactRole.removable)) {
      return false;
    }
    // A kind is given exactly when its group is in the dish.
    final hasDairy = roleOf(FactGroup.dairy) != FactRole.none;
    final hasSugar = roleOf(FactGroup.addedSugar) != FactRole.none;
    if ((dairyKind != DairyKind.none) != hasDairy) return false;
    if ((sugarKind != SugarKind.none) != hasSugar) return false;
    for (final (narrow, wide) in _subsets) {
      if (roleOf(narrow).strongerThan(roleOf(wide))) return false;
    }
    if (!ketonTagsAgree(itemType, carbFacts, carbFlags)) return false;
    if (itemType == DishItemType.notADish) {
      return FactGroup.values.every((g) => roleOf(g) == FactRole.none) &&
          proteinLevel == ProteinLevel.unknown &&
          carbLoad == CarbLoad.unknown;
    }
    return _carbsAgree;
  }

  /// Whether [carbLoad] and the two sweetener groups agree with Keton's
  /// tree (`carb_consistency` in `record.py`), which is what keeps low carb
  /// from ever being stricter than keto.
  bool get _carbsAgree {
    final (:label, :rule) = ketonDecision(itemType, carbFacts, carbFlags);
    final refused = label == KetonLabel.nonKeto;
    final solid = carbLoad == CarbLoad.moderate || carbLoad == CarbLoad.high;
    if (!solid &&
        (carbFacts.contains(CarbFact.carbBody) ||
            carbFacts.contains(CarbFact.coated))) {
      return false;
    }
    if (carbLoad == CarbLoad.high && !refused) return false;
    if (carbLoad == CarbLoad.unknown && label == KetonLabel.orderAsIs) {
      return false;
    }
    final sweet = {roleOf(FactGroup.addedSugar), roleOf(FactGroup.honey)};
    if (sweet.contains(FactRole.core) && !refused) return false;
    if (sweet.contains(FactRole.removable) &&
        _ketonSeesNothing.contains(rule)) {
      return false;
    }
    return !carbFacts.contains(CarbFact.sweetSauceSeparable) ||
        sweet.any((role) => role != FactRole.none);
  }

  /// Writes a record [tryFrom] can read back, every key of the schema
  /// included, the server's own where they say something, and every list in
  /// its enum's order.
  Map<String, Object?> toJson() => <String, Object?>{
    'item_type': itemType.wire,
    'groups': <String, Object?>{
      for (final group in FactGroup.values) group.wire: roleOf(group).wire,
    },
    'evidence': <String, Object?>{
      for (final MapEntry(:key, :value) in evidence.entries) key.wire: value,
    },
    'option_exists': <String>[
      for (final group in FactGroup.values)
        if (optionExists.contains(group)) group.wire,
    ],
    'dairy_kind': dairyKind.wire,
    'sugar_kind': sugarKind.wire,
    'protein_level': proteinLevel.wire,
    'carb_load': carbLoad.wire,
    'carb_facts': <String>[
      for (final fact in CarbFact.values)
        if (carbFacts.contains(fact)) fact.wire,
    ],
    'carb_flags': <String>[
      for (final flag in CarbFlag.values)
        if (carbFlags.contains(flag)) flag.wire,
    ],
    if (alsoPossible.isNotEmpty)
      'also_possible': <String>[
        for (final group in FactGroup.values)
          if (alsoPossible.contains(group)) group.wire,
      ],
    if (alsoDairyKind != DairyKind.none) 'also_dairy_kind': alsoDairyKind.wire,
    if (potato) 'potato': true,
    if (bread != DishBread.none) 'bread': bread.wire,
    if (ruledOut.isNotEmpty)
      'ruled_out': <String>[
        for (final group in FactGroup.values)
          if (ruledOut.contains(group)) group.wire,
      ],
  };

  @override
  bool operator ==(Object other) =>
      other is DishFacts &&
      other.itemType == itemType &&
      FactGroup.values.every((g) => other.roleOf(g) == roleOf(g)) &&
      other.proteinLevel == proteinLevel &&
      other.carbLoad == carbLoad &&
      setEquals(other.carbFacts, carbFacts) &&
      setEquals(other.carbFlags, carbFlags) &&
      mapEquals(other.evidence, evidence) &&
      setEquals(other.optionExists, optionExists) &&
      other.dairyKind == dairyKind &&
      other.sugarKind == sugarKind &&
      setEquals(other.alsoPossible, alsoPossible) &&
      other.alsoDairyKind == alsoDairyKind &&
      other.potato == potato &&
      other.bread == bread &&
      setEquals(other.ruledOut, ruledOut);

  @override
  int get hashCode => Object.hash(
    itemType,
    Object.hashAll(FactGroup.values.map(roleOf)),
    proteinLevel,
    carbLoad,
    Object.hashAllUnordered(carbFacts),
    Object.hashAllUnordered(carbFlags),
    Object.hashAllUnordered(evidence.values),
    Object.hashAllUnordered(optionExists),
    dairyKind,
    sugarKind,
    Object.hashAllUnordered(alsoPossible),
    alsoDairyKind,
    potato,
    bread,
    Object.hashAllUnordered(ruledOut),
  );

  @override
  String toString() =>
      'DishFacts(${itemType.wire}, carbs: ${carbLoad.wire}, '
      'protein: ${proteinLevel.wire})';
}

/// The facts of a whole menu, as the facts route answers them and as they
/// are kept with the menu.
///
/// Immutable value type; round-trips through [toJson]/[tryFrom].
@immutable
final class MenuFacts {
  /// Creates the facts [model] read from a menu: a record for each dish of
  /// [dishes], by dish id, and none for each of [unread].
  const new({
    required this.model,
    required this.dishes,
    this.unread = const <String>[],
    this.schemaVersion = currentSchemaVersion,
  });

  /// The version of the fact record this build reads: version 3 of
  /// `dish_facts.schema.json`. Facts of another version read as none.
  static const int currentSchemaVersion = 3;

  /// Reads the `facts` object of the reply, or one written by [toJson].
  ///
  /// Returns null for another `schemaVersion` or any shape mismatch, and
  /// never throws. A dish whose record [DishFacts.tryFrom] refuses joins
  /// [unread] and costs nobody else their facts; so does a dish named in
  /// both places.
  static MenuFacts? tryFrom(Map<String, Object?> json) {
    if (json['schemaVersion'] != currentSchemaVersion) return null;
    final model = json['model'];
    final rawDishes = json['dishes'];
    final rawUnread = json['unread'];
    if (model is! String || model.isEmpty) return null;
    if (rawDishes is! Map<String, Object?>) return null;
    if (rawUnread is! List<Object?>) return null;
    final unread = <String>{};
    for (final id in rawUnread) {
      if (id is! String) return null;
      unread.add(id);
    }
    final dishes = <String, DishFacts>{};
    for (final MapEntry(key: id, value: raw) in rawDishes.entries) {
      if (unread.contains(id)) continue;
      final facts = raw is Map<String, Object?> ? DishFacts.tryFrom(raw) : null;
      if (facts == null) {
        unread.add(id);
      } else {
        dishes[id] = facts;
      }
    }
    return MenuFacts(
      model: model,
      dishes: Map<String, DishFacts>.unmodifiable(dishes),
      unread: List<String>.unmodifiable(unread),
    );
  }

  /// The version of the record these facts follow.
  final int schemaVersion;

  /// The id of the extractor that read the menu. Never empty.
  final String model;

  /// The facts of each dish that was read, by dish id. Callers must not
  /// mutate the map passed to the constructor.
  final Map<String, DishFacts> dishes;

  /// The ids of the dishes with no facts: shown to the user, never
  /// dropped. Callers must not mutate the list passed to the constructor.
  final List<String> unread;

  /// Writes a form [tryFrom] can read back.
  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': schemaVersion,
    'model': model,
    'dishes': <String, Object?>{
      for (final MapEntry(:key, :value) in dishes.entries) key: value.toJson(),
    },
    'unread': unread,
  };

  @override
  bool operator ==(Object other) =>
      other is MenuFacts &&
      other.schemaVersion == schemaVersion &&
      other.model == model &&
      mapEquals(other.dishes, dishes) &&
      listEquals(other.unread, unread);

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    model,
    Object.hashAllUnordered(dishes.keys),
    Object.hashAllUnordered(dishes.values),
    Object.hashAll(unread),
  );

  @override
  String toString() =>
      'MenuFacts($model, ${dishes.length} dishes, ${unread.length} unread)';
}
