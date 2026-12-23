import 'dart:async';

import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';

/// A [MenuFactsService] that answers [result] and records what it was
/// asked.
class FakeMenuFactsService implements MenuFactsService {
  /// Creates a service that answers [result], for any choice but keto alone.
  new([this.result = const MenuFactsFailed(MenuFactsFailureReason.offline)]);

  /// Set to answer keto alone too (D82).
  @override
  bool answersKeto = false;

  /// The next answers.
  MenuFactsResult result;

  /// Holds the answer back until completed.
  Completer<void>? gate;

  /// Each call's menu and consent.
  final List<({Menu menu, bool consentGiven})> calls =
      <({Menu menu, bool consentGiven})>[];

  @override
  Future<MenuFactsResult> factsOf(
    Menu menu, {
    required bool consentGiven,
  }) async {
    calls.add((menu: menu, consentGiven: consentGiven));
    await gate?.future;
    return result;
  }
}

/// The facts of a dish that holds [groups] and nothing else.
DishFacts dishFacts({
  Map<FactGroup, FactRole> groups = const <FactGroup, FactRole>{},
  Map<FactGroup, String> evidence = const <FactGroup, String>{},
  Set<FactGroup> optionExists = const <FactGroup>{},
  DishItemType itemType = DishItemType.dish,
  DairyKind? dairyKind,
  SugarKind? sugarKind,
  ProteinLevel proteinLevel = ProteinLevel.high,
  CarbLoad carbLoad = CarbLoad.trace,
  Set<CarbFact> carbFacts = const <CarbFact>{CarbFact.ketoCore},
  Set<CarbFlag> carbFlags = const <CarbFlag>{},
  Set<FactGroup> alsoPossible = const <FactGroup>{},
  DairyKind alsoDairyKind = DairyKind.none,
  bool potato = false,
  DishBread bread = DishBread.none,
  Set<FactGroup> ruledOut = const <FactGroup>{},
}) => DishFacts(
  itemType: itemType,
  groups: <FactGroup, FactRole>{
    for (final group in FactGroup.values) group: groups[group] ?? FactRole.none,
  },
  evidence: evidence,
  optionExists: optionExists,
  dairyKind:
      dairyKind ??
      (groups.containsKey(FactGroup.dairy) ? DairyKind.other : DairyKind.none),
  sugarKind:
      sugarKind ??
      (groups.containsKey(FactGroup.addedSugar)
          ? SugarKind.other
          : SugarKind.none),
  proteinLevel: proteinLevel,
  carbLoad: carbLoad,
  carbFacts: carbFacts,
  carbFlags: carbFlags,
  alsoPossible: alsoPossible,
  alsoDairyKind: alsoDairyKind,
  bread: bread,
  ruledOut: ruledOut,
  potato: potato,
);

/// The facts of a menu with [dishes] read, by id.
MenuFacts menuFacts(
  Map<String, DishFacts> dishes, {
  List<String> unread = const <String>[],
}) => MenuFacts(model: 'test-reader', dishes: dishes, unread: unread);
