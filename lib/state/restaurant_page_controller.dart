import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/state/kept_menu_fit.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';

/// The restaurant page's state (the read-only part of issue #661): one
/// restaurant from the map with its stored menu and analysis, read once
/// per [load], and the step that puts its menu where the menu screen
/// opens it.
///
/// Holds nothing written by diners: tips, ratings, likes and
/// confirmations need a community backend that does not exist yet.
final class RestaurantPageController extends ChangeNotifier {
  /// Creates the controller reading through a restaurant map service and
  /// keeping the opened menu in a menu repository.
  /// The optional facts service is asked only for what the device keeps of
  /// a menu it judged itself ([judgedHere]).
  new(
    this._service,
    this._repository, [
    this._facts = const NoMenuFactsService(),
  ]);

  final RestaurantMapService _service;
  final MenuRepository _repository;
  final MenuFactsService _facts;

  VenueRef? _ref;
  RestaurantDetail? _detail;
  RestaurantMapFailureReason? _failure;
  MenuFit? _judgedHere;
  bool _loading = false;
  int _generation = 0;
  bool _disposed = false;

  /// The restaurant asked for, or null before [load].
  VenueRef? get ref => _ref;

  /// The restaurant with its menu and analysis, or null while loading or
  /// after a failure.
  RestaurantDetail? get detail => _detail;

  /// Why the last [load] failed, or null.
  RestaurantMapFailureReason? get failure => _failure;

  /// Whether a [load] is in flight.
  bool get isLoading => _loading;

  /// How the restaurant's dishes suit each preference as this device
  /// judged them itself (issue #779), or null when it did not. The page
  /// shows it over the server's own tally, since it is what the menu
  /// screen shows.
  MenuFit? get judgedHere => _judgedHere;

  /// [restaurant] with the keto score this page shows: from its dishes'
  /// facts where they answer keto too (D82), else its own.
  Restaurant scored(Restaurant restaurant) => _facts.answersKeto
      ? withKetoFromFacts(restaurant, _judgedHere)
      : restaurant;

  /// Reads [judgedHere] again: called when the page is back on screen,
  /// since its menu may have been opened and judged meanwhile. Reads the
  /// device alone. Does nothing before [load].
  Future<void> refreshJudgedHere() async {
    final ref = _ref;
    if (ref == null) return;
    final fit = await keptMenuFit(_repository, _facts, ref);
    if (_disposed || ref != _ref || fit == _judgedHere) return;
    _judgedHere = fit;
    _notify();
  }

  /// Reads [ref] from the backend. Never throws.
  Future<void> load(VenueRef ref) async {
    final generation = ++_generation;
    _loading = true;
    _failure = null;
    _detail = null;
    if (ref != _ref) _judgedHere = null;
    _ref = ref;
    _notify();
    unawaited(refreshJudgedHere());
    final result = await _service.read(ref);
    if (_disposed || generation != _generation) return;
    _loading = false;
    switch (result) {
      case RestaurantRead(:final detail):
        _detail = detail;
      case RestaurantMapFailed(:final reason):
        _failure = reason;
    }
    _notify();
  }

  /// Reads the same restaurant again: the failure notice's Retry.
  Future<void> retry() async {
    final ref = _ref;
    if (ref != null) await load(ref);
  }

  /// Puts the loaded menu in the device's cache so the menu screen opens
  /// it ([keepStoredMenu]); [MenuUnavailable] before a load succeeded.
  Future<MenuPreparation> prepareMenu() async {
    final detail = _detail;
    if (detail == null) {
      return MenuUnavailable(
        _failure ?? RestaurantMapFailureReason.badResponse,
      );
    }
    return await keepStoredMenu(_repository, detail);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
