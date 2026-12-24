/// Where a menu's facts come from (D64): what each dish holds, read once,
/// so the phone can judge it under any preference.
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';

/// How asking for a menu's facts ended.
@immutable
sealed class MenuFactsResult {
  /// Subclasses only.
  const new();
}

/// The menu's facts.
final class MenuFactsRead extends MenuFactsResult {
  /// Creates the result.
  const new(this.facts);

  /// A record for each dish that was read, and the ids of the others.
  final MenuFacts facts;
}

/// No facts, and why.
final class MenuFactsFailed extends MenuFactsResult {
  /// Creates the result.
  const new(this.reason, {this.againOn});

  /// What stood in the way.
  final MenuFactsFailureReason reason;

  /// The day new menus can be opened again, where the backend named one
  /// ([MenuFactsFailureReason.passSpent]).
  final DateTime? againOn;
}

/// Reads the facts of a whole menu.
abstract interface class MenuFactsService {
  /// Whether keto chosen alone is answered from these facts too, as the
  /// other preferences are (D82). True where facts can be asked for: a build
  /// with a backend that names who reads the dishes. Where false, and for a
  /// menu whose facts could not be read, the classifier answers keto.
  bool get answersKeto;

  /// The facts of [menu]. Never throws.
  ///
  /// With [consentGiven] false nothing leaves the device: facts already
  /// kept there are answered, and anything else is
  /// [MenuFactsFailureReason.consentWithheld].
  Future<MenuFactsResult> factsOf(Menu menu, {required bool consentGiven});
}

/// A [MenuFactsService] that has none and sends nothing: a build that does
/// not offer the preferences, and the default everywhere.
final class NoMenuFactsService implements MenuFactsService {
  /// Creates the service.
  const new();

  @override
  bool get answersKeto => false;

  @override
  Future<MenuFactsResult> factsOf(
    Menu menu, {
    required bool consentGiven,
  }) async => const MenuFactsFailed(MenuFactsFailureReason.notConfigured);
}

/// Whether [facts] speak of exactly the dishes of [menu], each one either
/// read or named as unread.
bool factsCover(MenuFacts facts, Menu menu) {
  final ids = <String>{for (final dish in menu.allDishes) dish.id};
  final known = <String>{...facts.dishes.keys, ...facts.unread};
  return setEquals(ids, known);
}
