/// KetoClub Premium's gates (issue #664, architecture.md D53), as pure
/// decisions in one place.
///
/// Premium is history synced across devices, offline use and advanced
/// filters (owner's decision, 2026-12-13, #649). Everything else is free
/// and never gated here: the map, every menu and every scan (analysis must
/// cost nothing, #537), the waiter card, My places on the device, and
/// everything the community adds, which stays free forever as a public
/// promise. A tip (D51) unlocks nothing and is never asked for here.
///
/// **Only taking up a Premium feature is gated.** Turning a filter off,
/// stopping keeping a menu, or anything a person already has, is never
/// gated: a lapsed subscription takes away the next use, never what is
/// already on the screen or saved.
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/utils/map_filters.dart';

/// What Premium adds (issue #664): the three features the owner named, and
/// nothing else. A test pins this list, so a new gate is a deliberate
/// change; what is never gated (scans, the community) has no member here
/// and cannot be named.
enum PremiumFeature {
  /// History (liked restaurants, dishes that worked, usual orders, notes)
  /// backed up and synced across devices. Not built yet (#658): its gate,
  /// [PremiumGates.locksSync], waits for it.
  syncedHistory,

  /// Menus kept on the device past the cache window, to open offline:
  /// Recent's Keep pin.
  offlineUse,

  /// The map's filters in [premiumMapFilters].
  advancedFilters,
}

/// The map's filters Premium adds: "has dishes to order as-is" and the
/// menu's source. The lowest score and the distance stay free, as the
/// filters a person needs to find a keto meal nearby.
///
/// A default (issue #664 does not say which filters are "advanced"); the
/// one place to change it.
const Set<MapFilterKind> premiumMapFilters = <MapFilterKind>{
  MapFilterKind.orderAsIs,
  MapFilterKind.source,
};

/// Who is asking, for the decisions in [PremiumGates].
///
/// Only a build that sells Premium, for a person without it, is limited.
/// A build that sells nothing (every build until the owner turns Premium
/// on, D53) is the app as it was, with nothing gated.
@immutable
final class PremiumAccess {
  /// Creates the access for a build that [sellsPremium] and, when it does,
  /// whether [premium] is active.
  const new({required this.sellsPremium, required this.premium});

  /// No limit at all: a build that sells nothing, or a test.
  static const PremiumAccess unlimited = PremiumAccess(
    sellsPremium: false,
    premium: false,
  );

  /// Whether this build sells Premium.
  final bool sellsPremium;

  /// Whether Premium is active.
  final bool premium;

  /// Whether the free plan's limits apply.
  bool get limited => sellsPremium && !premium;

  @override
  bool operator ==(Object other) =>
      other is PremiumAccess &&
      other.sellsPremium == sellsPremium &&
      other.premium == premium;

  @override
  int get hashCode => Object.hash(sellsPremium, premium);

  @override
  String toString() => 'PremiumAccess(sells: $sellsPremium, premium: $premium)';
}

/// The free plan's gates (issue #664, D53), as pure decisions.
abstract final class PremiumGates {
  /// Whether [kind] is one of the filters Premium adds.
  static bool isPremiumFilter(MapFilterKind kind) =>
      premiumMapFilters.contains(kind);

  /// Whether going from the map filters [from] to [to] needs Premium: only
  /// when [to] turns on, or changes, a filter in [premiumMapFilters].
  /// Turning one off, and every change to a free filter, never does.
  static bool locksMapFilters(
    PremiumAccess access, {
    required MapFilters from,
    required MapFilters to,
  }) {
    if (!access.limited) return false;
    for (final kind in premiumMapFilters) {
      if (to.isOn(kind) && to.valueOf(kind) != from.valueOf(kind)) {
        return true;
      }
    }
    return false;
  }

  /// Whether keeping a menu on the device past the cache window, to open
  /// offline, needs Premium. Only starting to keep one does: a menu
  /// already [kept] can always be let go.
  static bool locksKeepingMenu(PremiumAccess access, {required bool kept}) =>
      access.limited && !kept;

  /// Whether syncing history across devices needs Premium: always, on the
  /// free plan. Nothing calls it yet; sync arrives with accounts (#658).
  static bool locksSync(PremiumAccess access) => access.limited;
}
