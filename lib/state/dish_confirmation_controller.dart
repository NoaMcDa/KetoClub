import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/dish_confirmation_client.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/storage/settings_store.dart';

/// The stored menu a confirmation of a dish on the menu at [ref] is
/// counted for (issue #656), or null when it can have none, which hides
/// the counts and the action.
///
/// Only a menu that is on KetoClub's map has counts: one opened from a
/// map pin, whose reference is the store's own key for its restaurant
/// (`place/<id>`, `refOfPin`), or one the person named after a [place]
/// and shared ([placeShared], issue #651), which the store keeps under
/// that place's [RestaurantPlace.storeKey]. A Wolt or 10bis menu never
/// goes to the store (D39), and a menu the person kept to themselves is
/// never named to the server: not even its counts are asked for.
VenueRef? confirmationTarget(
  VenueRef? ref, {
  RestaurantPlace? place,
  bool placeShared = false,
}) {
  if (ref == null || !isStorableSource(ref.source)) return null;
  if (ref.platformId.startsWith(RestaurantPlace.storeKeyPrefix)) return ref;
  if (place != null && placeShared && place.canGoOnMap) {
    return VenueRef(source: ref.source, platformId: place.storeKey);
  }
  return null;
}

/// The diners each dish of the open menu worked for, as KetoClub's backend
/// counts them, and the action that adds this diner to one (issue #656).
///
/// One controller per open menu. The menu screen tells it which stored
/// menu the open one is ([follow], with [confirmationTarget]); it reads
/// that menu's counts once, and keeps them in step with each confirmation
/// sent from here. With no target, or no backend ([canConfirm] false),
/// every count is 0 and nothing is sent. A read that fails leaves the
/// counts at 0 rather than saying so: a count is a hint, not something
/// the menu needs.
///
/// Never throws: the client promises not to.
final class DishConfirmationController extends ChangeNotifier {
  /// Creates a controller over [_client]. [_settings] keeps the last
  /// choice of the share switch (D54); with none, the switch starts on
  /// and nothing is remembered.
  new(this._client, [this._settings]);

  final DishConfirmationClient _client;
  final SettingsStore? _settings;

  VenueRef? _target;
  DishConfirmations _counts = DishConfirmations.none;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Notifies listeners unless this controller is disposed.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  /// The stored menu the counts are of, or null when there is none.
  VenueRef? get target => _target;

  /// Whether a dish of the open menu can be confirmed: the build has a
  /// backend and the menu is on the map.
  bool get canConfirm => _client.isConfigured && _target != null;

  /// How many diners confirmed any dish of the restaurant.
  int get restaurantDiners => _counts.diners;

  /// How many diners [row]'s dish worked for.
  int dinersFor(DishRow row) => _counts.dinersFor(row.category, row.dish.name);

  /// Whether "Share with other diners" starts on (D54, the owner's
  /// decision of 2026-12-16): on, until the person saves with it off; then
  /// the last choice saved.
  Future<bool> shareByDefault() async {
    final settings = _settings;
    if (settings == null) return true;
    return (await settings.read()).shareConfirmations;
  }

  /// Remembers [share] as the switch's start for the next dish.
  Future<void> rememberShare(bool share) async {
    final settings = _settings;
    if (settings == null) return;
    await settings.update(
      (latest) => latest.copyWith(shareConfirmations: share),
    );
  }

  /// Makes [target] the stored menu the counts are of, and reads its
  /// counts when it is a new one. The same [target] again does nothing;
  /// null clears the counts.
  Future<void> follow(VenueRef? target) async {
    if (target == _target) return;
    _target = target;
    _counts = DishConfirmations.none;
    notifyListeners();
    if (target == null || !_client.isConfigured) return;
    final result = await _client.read(target);
    if (_disposed || target != _target) return;
    if (result case DishConfirmationsRead(:final confirmations)) {
      _counts = confirmations;
      notifyListeners();
    }
  }

  /// Counts this diner for [row]'s dish, and moves the counts to the
  /// backend's answer. A repeat from this install changes nothing, and
  /// says so ([DishConfirmed.counted] false).
  Future<DishConfirmResult> confirm(DishRow row) async {
    final target = _target;
    if (target == null || !_client.isConfigured) {
      return const DishConfirmFailed(
        DishConfirmationFailureReason.notConfigured,
      );
    }
    final result = await _client.confirm(
      target,
      category: row.category,
      dishName: row.dish.name,
    );
    if (result is DishConfirmed && !_disposed && target == _target) {
      _counts = _counts.withDish(
        row.category,
        row.dish.name,
        dishDiners: result.dishDiners,
        restaurantDiners: result.restaurantDiners,
      );
      notifyListeners();
    }
    return result;
  }
}
