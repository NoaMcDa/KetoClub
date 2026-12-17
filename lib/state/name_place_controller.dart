import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';

/// What naming a menu's restaurant came to (issue #651): the answer of
/// `MenuController.namePlace`.
///
/// Not constructed directly; use [PlaceNamedOnDevice], [PlaceNamedAndShared],
/// [PlaceSentForReview] or [PlaceShareFailed].
@immutable
sealed class PlaceNamingOutcome {
  /// Subclasses only.
  const new();
}

/// Why a named menu was kept on the device and not shared (issue #651).
/// Each has its own copy; none is collapsed into another (architecture.md
/// §10).
enum PlaceKeptReason {
  /// The user left "Share this menu with everyone" unticked.
  notShared,

  /// Analysis by KetoClub's server is off in Settings, which keeps every
  /// menu on the device (D24, D42).
  consentOff,

  /// The menu is in a language no engine answers yet (D40), and such a
  /// menu is never stored.
  languageNotServed,

  /// The place lies outside the area KetoClub's map covers
  /// ([RestaurantPlace.canGoOnMap]).
  outsideMap,

  /// This build has no menu store to share with.
  noStore,

  /// Nobody is signed in: only a signed-in account shares a menu with
  /// everyone (architecture.md D62), so the menu stays on the device.
  signedOut,
}

/// The menu is named after the place on this device only, for [reason].
@immutable
final class PlaceNamedOnDevice extends PlaceNamingOutcome {
  /// Creates the outcome for [reason].
  const new(this.reason);

  /// Why the menu was not shared.
  final PlaceKeptReason reason;

  @override
  bool operator ==(Object other) =>
      other is PlaceNamedOnDevice && other.reason == reason;

  @override
  int get hashCode => Object.hash(PlaceNamedOnDevice, reason);

  @override
  String toString() => 'PlaceNamedOnDevice(${reason.name})';
}

/// The menu is named and the store took it at the place; [created] is
/// false when the place already had a menu, which this one replaced.
@immutable
final class PlaceNamedAndShared extends PlaceNamingOutcome {
  /// Creates the outcome.
  const new({required this.created});

  /// Whether the store had no menu of the place before.
  final bool created;

  @override
  bool operator ==(Object other) =>
      other is PlaceNamedAndShared && other.created == created;

  @override
  int get hashCode => Object.hash(PlaceNamedAndShared, created);

  @override
  String toString() => 'PlaceNamedAndShared(created: $created)';
}

/// The menu is named and sent, but the place already has a menu on the map,
/// so this one waits for KetoClub's review (architecture.md D62): the menu
/// on the map stays until the owner approves it.
@immutable
final class PlaceSentForReview extends PlaceNamingOutcome {
  /// Creates the outcome.
  const new();

  @override
  bool operator ==(Object other) => other is PlaceSentForReview;

  @override
  int get hashCode => (PlaceSentForReview).hashCode;

  @override
  String toString() => 'PlaceSentForReview()';
}

/// The menu is named on the device, but the upload did not land, for
/// [reason]; sending it again may.
@immutable
final class PlaceShareFailed extends PlaceNamingOutcome {
  /// Creates the outcome for [reason].
  const new(this.reason);

  /// Why the upload did not land.
  final MenuStoreFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is PlaceShareFailed && other.reason == reason;

  @override
  int get hashCode => Object.hash(PlaceShareFailed, reason);

  @override
  String toString() => 'PlaceShareFailed(${reason.name})';
}

/// Names the open menu's restaurant [place] and shares it when [share]:
/// `MenuController.namePlace`, handed to [NamePlaceController] so it
/// needs no other controller.
typedef PlaceNamer = Future<PlaceNamingOutcome> Function(
  RestaurantPlace place, {
  required bool share,
});

/// The services the "Which restaurant is this?" step searches and checks
/// with (issue #651), bundled so the menu screen takes one argument.
@immutable
final class NamePlaceServices {
  /// Bundles [restaurantSearch], [streetSearch] (null offers no way to
  /// add a place by hand) and [menuStore]; [streetSearchThroughBackend]
  /// says whether a street search asks KetoClub's server first.
  const new({
    required this.restaurantSearch,
    required this.menuStore,
    this.streetSearch,
    this.streetSearchThroughBackend = false,
  });

  /// Whether a street search goes to KetoClub's server before Photon,
  /// which its caption names.
  final bool streetSearchThroughBackend;

  /// Finds restaurants by name.
  final RestaurantSearchService restaurantSearch;

  /// Finds streets, for a place added by hand; null when there is none.
  final PlaceSearchService? streetSearch;

  /// Says whether a place already has a menu on the map.
  final MenuStoreClient menuStore;
}

/// How the step is looking for the place (issue #651).
enum NamePlaceMode {
  /// Searching the list of restaurants by name.
  search,

  /// Adding a place by hand: a name and a street.
  byHand,
}

/// Where a search the step runs stands.
enum NamePlaceSearchStatus {
  /// Nothing has been searched yet.
  idle,

  /// A search is on its way.
  searching,

  /// The last search answered, possibly with nothing.
  done,

  /// The last search failed; the reason is beside it.
  failed,
}

/// Whether the chosen place already has a menu on the map (issue #651).
enum ExistingMenuStatus {
  /// Not known: no place is chosen, or the check could not answer.
  unknown,

  /// The check is on its way.
  checking,

  /// The place has a menu on the map; the new one will replace it.
  onMap,

  /// The place has no menu on the map yet.
  notOnMap,
}

/// The state of the "Which restaurant is this?" step (issue #651): the
/// restaurant search, the place picked from it or added by hand, whether
/// that place already has a menu on the map, and the share tick.
///
/// **Nothing is sent while the user types** (architecture.md D28): a
/// search runs only from [searchRestaurants] or [searchStreets], each the
/// screen's answer to an explicit action, and the map is checked only
/// when a place is picked. Never throws: every service behind it answers
/// a sealed result.
final class NamePlaceController extends ChangeNotifier {
  /// Creates the step for a menu from [source] through `services`, naming
  /// through `namer`.
  ///
  /// [canShare] says whether this menu can go on the map at all; when
  /// false the share tick starts and stays off. [initialPlace] is the
  /// place the menu already has, shown picked, with [initialShared] as
  /// the tick.
  new({
    required this._services,
    required this.source,
    required this._namer,
    required this.canShare,
    RestaurantPlace? initialPlace,
    bool initialShared = true,
  }) : _selected = initialPlace,
       _share = canShare && initialShared;

  final NamePlaceServices _services;
  final PlaceNamer _namer;

  /// Where the menu came from; the store keeps a menu of a place per
  /// source.
  final MenuSource source;

  /// Whether this menu can be shared at all.
  final bool canShare;

  bool _disposed = false;
  int _searchGeneration = 0;
  int _streetGeneration = 0;
  int _lookupGeneration = 0;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  /// Whether a place can be added by hand: a street search is available.
  bool get canAddByHand => _services.streetSearch != null;

  /// How the step is looking for the place.
  NamePlaceMode get mode => _mode;
  NamePlaceMode _mode = NamePlaceMode.search;

  /// Where the restaurant search stands.
  NamePlaceSearchStatus get searchStatus => _searchStatus;
  NamePlaceSearchStatus _searchStatus = NamePlaceSearchStatus.idle;

  /// The query the last restaurant search was made with, trimmed.
  String? get searchedQuery => _searchedQuery;
  String? _searchedQuery;

  /// The places the last restaurant search found.
  List<RestaurantPlace> get results => _results;
  List<RestaurantPlace> _results = const <RestaurantPlace>[];

  /// Why the last restaurant search failed, when it did.
  PlaceSearchFailureReason? get searchFailure => _searchFailure;
  PlaceSearchFailureReason? _searchFailure;

  /// The place picked from the list (or the menu's own place, before any
  /// other is picked).
  RestaurantPlace? get selected => _selected;
  RestaurantPlace? _selected;

  /// Where the street search for a place added by hand stands.
  NamePlaceSearchStatus get streetStatus => _streetStatus;
  NamePlaceSearchStatus _streetStatus = NamePlaceSearchStatus.idle;

  /// The query the last street search was made with, trimmed.
  String? get searchedStreetQuery => _searchedStreetQuery;
  String? _searchedStreetQuery;

  /// The streets the last street search found.
  List<StreetPlace> get streets => _streets;
  List<StreetPlace> _streets = const <StreetPlace>[];

  /// Why the last street search failed, when it did.
  PlaceSearchFailureReason? get streetFailure => _streetFailure;
  PlaceSearchFailureReason? _streetFailure;

  /// The street picked for a place added by hand.
  StreetPlace? get selectedStreet => _selectedStreet;
  StreetPlace? _selectedStreet;

  /// The name typed for a place added by hand.
  String get handName => _handName;
  String _handName = '';

  /// Whether the chosen place already has a menu on the map.
  ExistingMenuStatus get existing => _existing;
  ExistingMenuStatus _existing = ExistingMenuStatus.unknown;

  /// When the menu on the map was last sent, when [existing] is
  /// [ExistingMenuStatus.onMap].
  DateTime? get existingSince => _existingSince;
  DateTime? _existingSince;

  /// Whether the menu is to be shared with everyone.
  bool get share => _share;
  bool _share;

  /// Whether the naming is being saved and sent.
  bool get isSubmitting => _submitting;
  bool _submitting = false;

  /// Why the last share did not land, while the step is still open.
  MenuStoreFailureReason? get shareFailure => _shareFailure;
  MenuStoreFailureReason? _shareFailure;

  /// The place the step would name the menu after: the one picked from
  /// the list, or in [NamePlaceMode.byHand] the typed name at the picked
  /// street; null while there is none.
  RestaurantPlace? get chosen {
    if (_mode == NamePlaceMode.search) return _selected;
    final street = _selectedStreet;
    if (_handName.trim().isEmpty || street == null) return null;
    return RestaurantPlace.byHand(name: _handName, street: street);
  }

  /// Whether [submit] would do anything now.
  bool get canSubmit => chosen != null && !_submitting;

  /// Searches for restaurants named [query], the UI in [language]; the
  /// screen calls it from an explicit action only. Clears the picked
  /// place. A query too short to send finds nothing, with no request.
  Future<void> searchRestaurants(
    String query, {
    required String language,
  }) async {
    final generation = ++_searchGeneration;
    _searchedQuery = query.trim();
    _searchStatus = NamePlaceSearchStatus.searching;
    _searchFailure = null;
    _results = const <RestaurantPlace>[];
    _choose(null);
    notifyListeners();
    final result = await _services.restaurantSearch.search(
      query,
      language: language,
    );
    if (_disposed || generation != _searchGeneration) return;
    switch (result) {
      case RestaurantPlacesFound(:final places):
        _results = places;
        _searchStatus = NamePlaceSearchStatus.done;
      case RestaurantSearchFailed(:final reason):
        _searchFailure = reason;
        _searchStatus = NamePlaceSearchStatus.failed;
    }
    notifyListeners();
  }

  /// Picks [place] from the list, and checks whether it already has a
  /// menu on the map.
  void select(RestaurantPlace place) {
    if (_selected == place && _mode == NamePlaceMode.search) return;
    _mode = NamePlaceMode.search;
    _choose(place);
    notifyListeners();
  }

  /// Turns to adding the place by hand, its name starting as [name] when
  /// none was typed there yet.
  void startByHand({String? name}) {
    if (!canAddByHand) return;
    _mode = NamePlaceMode.byHand;
    if (_handName.trim().isEmpty && name != null) _handName = name.trim();
    _choose(null);
    notifyListeners();
  }

  /// Back from adding by hand to the list of places.
  void backToSearch() {
    if (_mode == NamePlaceMode.search) return;
    _mode = NamePlaceMode.search;
    _choose(null);
    notifyListeners();
  }

  /// The name typed for a place added by hand. Sends nothing: what the
  /// map was asked about a by-hand place is forgotten, since its id
  /// carries the name.
  void setHandName(String name) {
    if (name == _handName) return;
    _handName = name;
    _clearExisting();
    notifyListeners();
  }

  /// Searches for streets matching [query], the UI in [language], for a
  /// place added by hand; from an explicit action only. Clears the picked
  /// street.
  Future<void> searchStreets(String query, {required String language}) async {
    final streetSearch = _services.streetSearch;
    if (streetSearch == null) return;
    final generation = ++_streetGeneration;
    _searchedStreetQuery = query.trim();
    _streetStatus = NamePlaceSearchStatus.searching;
    _streetFailure = null;
    _streets = const <StreetPlace>[];
    _selectedStreet = null;
    _clearExisting();
    notifyListeners();
    final result = await streetSearch.search(query, language: language);
    if (_disposed || generation != _streetGeneration) return;
    switch (result) {
      case PlacesFound(:final places):
        _streets = places;
        _streetStatus = NamePlaceSearchStatus.done;
      case PlaceSearchFailed(:final reason):
        _streetFailure = reason;
        _streetStatus = NamePlaceSearchStatus.failed;
    }
    notifyListeners();
  }

  /// Picks [street] for a place added by hand, and checks whether that
  /// place, under the name typed now, already has a menu on the map.
  void selectStreet(StreetPlace street) {
    if (_mode != NamePlaceMode.byHand) return;
    _selectedStreet = street;
    _shareFailure = null;
    _lookUp(chosen);
    notifyListeners();
  }

  /// Ticks or unticks "Share this menu with everyone"; a no-op when the
  /// menu cannot be shared.
  void setShare({required bool share}) {
    final next = canShare && share;
    if (next == _share) return;
    _share = next;
    notifyListeners();
  }

  /// Names the menu after [chosen], shared when [share]; returns what
  /// that came to, or null when there was nothing to do. A failed share
  /// stays on the step as [shareFailure], so it can be sent again.
  Future<PlaceNamingOutcome?> submit() async {
    final place = chosen;
    if (place == null || _submitting) return null;
    _submitting = true;
    _shareFailure = null;
    notifyListeners();
    final outcome = await _namer(place, share: _share);
    _submitting = false;
    if (outcome is PlaceShareFailed) _shareFailure = outcome.reason;
    notifyListeners();
    return outcome;
  }

  /// Makes [place] the picked one and checks it against the map.
  void _choose(RestaurantPlace? place) {
    _selected = place;
    if (place == null) _selectedStreet = null;
    _shareFailure = null;
    _lookUp(place);
  }

  void _clearExisting() {
    _lookupGeneration++;
    _existing = ExistingMenuStatus.unknown;
    _existingSince = null;
  }

  /// Asks the store whether [place] has a menu on the map, when it can;
  /// the answer lands only while [place] is still the chosen one.
  void _lookUp(RestaurantPlace? place) {
    _clearExisting();
    final store = _services.menuStore;
    if (place == null || !store.isConfigured || !place.canGoOnMap) return;
    final generation = _lookupGeneration;
    _existing = ExistingMenuStatus.checking;
    unawaited(_settleLookup(store.lookup(source, place), generation));
  }

  /// Puts the answer of a lookup started as [generation] in place, unless
  /// another place was chosen since.
  Future<void> _settleLookup(
    Future<StoredMenuLookup> pending,
    int generation,
  ) async {
    final found = await pending;
    if (_disposed || generation != _lookupGeneration) return;
    switch (found) {
      case StoredMenuFound(:final lastSeenAt):
        _existing = ExistingMenuStatus.onMap;
        _existingSince = lastSeenAt;
      case StoredMenuAbsent():
        _existing = ExistingMenuStatus.notOnMap;
      case StoredMenuLookupFailed():
        _existing = ExistingMenuStatus.unknown;
    }
    notifyListeners();
  }
}
