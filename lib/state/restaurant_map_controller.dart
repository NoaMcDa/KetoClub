import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/utils/geo.dart';
import 'package:ketoclub/utils/known_places.dart';
import 'package:ketoclub/utils/map_filters.dart';

/// Where the map's restaurants stand (issue #653).
enum MapPhase {
  /// Nothing asked yet: the map has not reported its area.
  idle,

  /// The area's restaurants are on their way.
  loading,

  /// The area's restaurants arrived, possibly none.
  ready,

  /// The area's restaurants could not be read; see
  /// [RestaurantMapController.failure].
  failed,
}

/// How the map's restaurants are shown (issue #653): pins on the map, or
/// the same restaurants as a list.
enum MapView {
  /// Pins on a map.
  map,

  /// A list of cards.
  list,
}

/// The most pages of restaurants one area reads: 3 pages of
/// [restaurantsPageLimit], 600 restaurants. Past that the map says to
/// zoom in.
const int mapMaxPages = 3;

/// Where the map opens when no place was chosen: Israel's middle, shown
/// whole, so every restaurant ever added is in view.
const MapPoint mapDefaultCentre = (latitude: 31.6, longitude: 34.95);

/// The zoom the map opens at with no chosen place: all of Israel.
const double mapDefaultZoom = 7;

/// The zoom the map moves to on a chosen place or the device's position:
/// a neighbourhood.
const double mapPlaceZoom = 14;

/// What opening a restaurant's menu came to (issue #653): its menu is in
/// the device's cache and may be opened, or it could not be put there.
@immutable
sealed class MenuPreparation {
  /// Subclasses only.
  const new();
}

/// The restaurant's menu is in the device's cache: open its route.
@immutable
final class MenuReady extends MenuPreparation {
  /// Creates the answer.
  const new();
}

/// The restaurant's menu could not be had, for [reason].
@immutable
final class MenuUnavailable extends MenuPreparation {
  /// Creates the failure for [reason].
  const new(this.reason);

  /// Why; [RestaurantMapFailureReason.badResponse] also stands for a
  /// stored menu this build cannot read.
  final RestaurantMapFailureReason reason;
}

/// Puts [detail]'s stored menu, with its analysis, into [repository]'s
/// cache unless the device already holds a menu for it, so the menu
/// screen opens it as it opens any menu: from the cache, with no fetch
/// and no new analysis when the stored one still applies (issue #653).
///
/// A menu the device already holds is kept, analysis and all: it is the
/// person's own. The stored menu is kept with the time it was read, so a
/// website's goes stale on the device's usual clock and is read again
/// then, while a scan's, which has nowhere to be read again from, is
/// served however old (`CachedMenuRepository`). Answers
/// [MenuUnavailable] when the stored menu does not read. Never throws.
Future<MenuPreparation> keepStoredMenu(
  MenuRepository repository,
  RestaurantDetail detail,
) async {
  final menu = detail.menu;
  if (menu == null) {
    return const MenuUnavailable(RestaurantMapFailureReason.badResponse);
  }
  final ref = detail.restaurant.ref;
  if (await repository.cached(ref) != null) return const MenuReady();
  // Kept under the restaurant's own reference, the one the menu route
  // opens, whatever reference the stored menu was sent with.
  final kept = menu.venueRef == ref
      ? menu
      : Menu(
          venueRef: ref,
          currency: menu.currency,
          fetchedAt: menu.fetchedAt,
          categories: menu.categories,
          venueName: menu.venueName,
        );
  await repository.restore(CachedMenu(menu: kept, analysis: detail.analysis));
  return const MenuReady();
}

/// The map tab's state (issues #653, #654): the restaurants KetoClub's
/// backend keeps in the area the map shows, the filters over them, the
/// name typed in the search field, the selected pin, Map or List, and the
/// chosen point the distance filter measures from.
///
/// Lives as long as the app, as Explore's controller does (issue #233),
/// so switching tabs keeps the area, the filters, the search and the
/// view.
///
/// **Reading costs nothing.** The score and the counts arrive with each
/// restaurant from the stored analysis; nothing is classified to show a
/// pin. Filters and the name search run on the device over the area's
/// restaurants, so the pins, the list and the filter sheet's count agree
/// and change with no request.
///
/// **The chosen place is Explore's.** A city or a street chosen here is
/// saved as `AppSettings.discoveryPlaceId` or `discoveryStreet`, written
/// together as `VenueSearchController` writes them, and the first [load]
/// restores it.
final class RestaurantMapController extends ChangeNotifier {
  /// Creates the controller over a restaurant map service, reading and
  /// saving the chosen place through a settings store, the device's
  /// position through a location service, and keeping an opened
  /// restaurant's menu in a menu repository. An area reported within
  /// [debounce] of the last is read once, when the map rests.
  new(
    this._service,
    this._settings,
    this._location,
    this._repository, {
    this.debounce = const Duration(milliseconds: 350),
  });

  /// How long the map must rest before its area is read.
  final Duration debounce;

  final RestaurantMapService _service;
  final SettingsStore _settings;
  final LocationService _location;
  final MenuRepository _repository;

  MapPhase _phase = MapPhase.idle;
  RestaurantMapFailureReason? _failure;
  List<Restaurant> _restaurants = const <Restaurant>[];
  bool _truncated = false;
  MapArea? _area;
  MapArea? _loadedArea;
  MapFilters _filters = MapFilters.none;
  String _query = '';
  Restaurant? _selected;
  MapView _view = MapView.map;
  MapPoint? _point;
  KnownPlace? _place;
  StreetPlace? _street;
  bool _deviceChosen = false;
  LocationResult? _locationOutcome;
  bool _locating = false;
  int _moveGeneration = 0;
  bool _loaded = false;
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;

  /// Whether this build has a store of restaurants at all. Without one the
  /// map shows no pins and says how the first restaurant gets there.
  bool get isConfigured => _service.isConfigured;

  /// Where the area's restaurants stand.
  MapPhase get phase => _phase;

  /// Why the last read failed, or null.
  RestaurantMapFailureReason? get failure => _failure;

  /// Every restaurant the area answered, before filters and search.
  List<Restaurant> get restaurants => _restaurants;

  /// Whether the area held more restaurants than [mapMaxPages] pages, so
  /// some are not shown until the map is zoomed in.
  bool get truncated => _truncated;

  /// The filters on (issue #654).
  MapFilters get filters => _filters;

  /// The name typed in the map's search field.
  String get query => _query;

  /// The restaurant whose card shows, or null.
  Restaurant? get selected => _selected;

  /// Map or List.
  MapView get view => _view;

  /// The point the distance filter measures from: the chosen place, the
  /// chosen street or the device's position; null when none is chosen.
  MapPoint? get point => _point;

  /// The city looked around, or null.
  KnownPlace? get chosenPlace => _place;

  /// The street looked around, or null.
  StreetPlace? get chosenStreet => _street;

  /// Whether [point] is the device's own position.
  bool get isDevicePosition => _deviceChosen;

  /// What the last [locate] answered, or null before any.
  LocationResult? get locationOutcome => _locationOutcome;

  /// Whether a [locate] is waiting for the device.
  bool get isLocating => _locating;

  /// Goes up by one each time the map should move to [point]: a chosen
  /// place, a street, the device's position or a restored choice.
  int get moveGeneration => _moveGeneration;

  /// The restaurants shown: [restaurants] under [filters] and [query], in
  /// the backend's order, best score first.
  List<Restaurant> get visible => restaurantsUnder(_filters);

  /// The restaurants [filters] would show with the current [query]: what
  /// the filter sheet's button counts before the filters are applied.
  List<Restaurant> restaurantsUnder(MapFilters filters) {
    final words = _queryWords(_query);
    return <Restaurant>[
      for (final restaurant in _restaurants)
        if (filters.passes(restaurant, from: _point) &&
            _matches(restaurant, words))
          restaurant,
    ];
  }

  /// How far [restaurant] is from [point], in kilometres, or null with no
  /// point.
  double? distanceKmTo(Restaurant restaurant) {
    final from = _point;
    if (from == null) return null;
    return distanceKm(
      from.latitude,
      from.longitude,
      restaurant.latitude,
      restaurant.longitude,
    );
  }

  /// On the first call only, restores the place or street saved by an
  /// earlier launch (or by Explore) as [point], and asks the map to move
  /// there. Later calls do nothing. Never asks for the device's position.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final settings = await _settings.read();
    if (_disposed || _point != null) return;
    final savedId = settings.discoveryPlaceId;
    final place = savedId == null ? null : knownPlaceById(savedId);
    final street = settings.discoveryStreet;
    if (place != null) {
      _place = place;
      _point = (latitude: place.latitude, longitude: place.longitude);
    } else if (street != null) {
      _street = street;
      _point = (latitude: street.latitude, longitude: street.longitude);
    } else {
      return;
    }
    _moveGeneration++;
    _notify();
  }

  /// The map shows [area] now. Its restaurants are read once the map has
  /// rested for the debounce, unless the restaurants already read cover it
  /// whole. With no store, nothing is sent.
  void setArea(MapArea area) {
    _area = area;
    if (!isConfigured) return;
    final loaded = _loadedArea;
    if (loaded != null &&
        !_truncated &&
        _phase == MapPhase.ready &&
        _covers(loaded, area)) {
      return;
    }
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(_read(area)));
  }

  /// Reads the current area again: the failure notice's Retry.
  Future<void> retry() async {
    final area = _area;
    if (area == null) return;
    _timer?.cancel();
    await _read(area);
  }

  /// Sets [filters], closing the card of a restaurant they hide.
  void setFilters(MapFilters filters) {
    if (filters == _filters) return;
    _filters = filters;
    _dropHiddenSelection();
    _notify();
  }

  /// Turns every filter off (issue #654's Reset).
  void resetFilters() => setFilters(MapFilters.none);

  /// Sets the search text, closing the card of a restaurant it hides.
  void setQuery(String query) {
    if (query == _query) return;
    _query = query;
    _dropHiddenSelection();
    _notify();
  }

  /// Shows [restaurant]'s card, or none with null.
  void select(Restaurant? restaurant) {
    if (restaurant == _selected) return;
    _selected = restaurant;
    _notify();
  }

  /// Switches between Map and List, keeping everything else.
  void setView(MapView view) {
    if (view == _view) return;
    _view = view;
    _notify();
  }

  /// Asks the device where it is and, when it answers, makes that the
  /// [point] and moves the map there, forgetting a saved place or street
  /// (as Explore's locate does, D26). A refusal or a failure changes
  /// nothing but [locationOutcome]. Completes with the device's answer.
  Future<LocationResult> locate() async {
    _locating = true;
    _notify();
    final result = await _location.current();
    if (_disposed) return result;
    _locating = false;
    _locationOutcome = result;
    if (result case LocationFound(:final latitude, :final longitude)) {
      _point = (latitude: latitude, longitude: longitude);
      _place = null;
      _street = null;
      _deviceChosen = true;
      _moveGeneration++;
      _dropHiddenSelection();
      _notify();
      await _saveChoice();
      return result;
    }
    _notify();
    return result;
  }

  /// Looks around [place]: it becomes the [point], the map moves there,
  /// and it is saved for the next launch.
  Future<void> choosePlace(KnownPlace place) async {
    _place = place;
    _street = null;
    _deviceChosen = false;
    _locationOutcome = null;
    _point = (latitude: place.latitude, longitude: place.longitude);
    _moveGeneration++;
    _dropHiddenSelection();
    _notify();
    await _saveChoice(placeId: place.id);
  }

  /// Looks around [street], as [choosePlace] does for a city.
  Future<void> chooseStreet(StreetPlace street) async {
    _place = null;
    _street = street;
    _deviceChosen = false;
    _locationOutcome = null;
    _point = (latitude: street.latitude, longitude: street.longitude);
    _moveGeneration++;
    _dropHiddenSelection();
    _notify();
    await _saveChoice(street: street);
  }

  /// Makes [restaurant]'s stored menu ready to open (issue #653): at once
  /// when the device already holds a menu for it, else read from the
  /// backend with its analysis and kept in the device's cache
  /// ([keepStoredMenu]). Never throws.
  Future<MenuPreparation> prepareMenu(Restaurant restaurant) async {
    if (await _repository.cached(restaurant.ref) != null) {
      return const MenuReady();
    }
    final result = await _service.read(restaurant.ref);
    return switch (result) {
      RestaurantRead(:final detail) => await keepStoredMenu(
        _repository,
        detail,
      ),
      RestaurantMapFailed(:final reason) => MenuUnavailable(reason),
    };
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }

  /// Reads [area]'s restaurants, up to [mapMaxPages] pages.
  Future<void> _read(MapArea area) async {
    final generation = ++_generation;
    _phase = MapPhase.loading;
    _failure = null;
    _notify();
    final found = <Restaurant>[];
    var truncated = false;
    int? offset = 0;
    for (var page = 0; offset != null; page++) {
      if (page == mapMaxPages) {
        truncated = true;
        break;
      }
      final result = await _service.inArea(area, offset: offset);
      if (_isStale(generation)) return;
      switch (result) {
        case RestaurantsFound(:final restaurants, :final nextOffset):
          found.addAll(restaurants);
          offset = nextOffset;
        case RestaurantMapFailed(:final reason):
          _phase = MapPhase.failed;
          _failure = reason;
          _notify();
          return;
      }
    }
    _restaurants = List<Restaurant>.unmodifiable(found);
    _truncated = truncated;
    _loadedArea = area;
    _phase = MapPhase.ready;
    final selected = _selected;
    if (selected != null) {
      // The same restaurant, as this read answers it, or none when the
      // map moved away from it.
      _selected = _restaurants.where((r) => r.ref == selected.ref).firstOrNull;
    }
    _dropHiddenSelection();
    _notify();
  }

  /// Saves the chosen point as Explore saves it: [placeId] or [street],
  /// at most one, clearing the other (D26, D28).
  Future<void> _saveChoice({String? placeId, StreetPlace? street}) async {
    final settings = await _settings.read();
    if (settings.discoveryPlaceId == placeId &&
        settings.discoveryStreet == street) {
      return;
    }
    await _settings.update(
      (latest) =>
          latest.copyWith(discoveryPlaceId: placeId, discoveryStreet: street),
    );
  }

  /// Closes the card when the selected restaurant is no longer shown.
  void _dropHiddenSelection() {
    final selected = _selected;
    if (selected == null) return;
    if (!visible.any((r) => r.ref == selected.ref)) _selected = null;
  }

  bool _isStale(int generation) => _disposed || generation != _generation;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Whether [outer] holds [inner] whole.
  static bool _covers(MapArea outer, MapArea inner) =>
      inner.west >= outer.west &&
      inner.east <= outer.east &&
      inner.south >= outer.south &&
      inner.north <= outer.north;

  /// The lower-cased words of [query].
  static List<String> _queryWords(String query) => query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList(growable: false);

  /// Whether every one of [words] is in [restaurant]'s name, city or
  /// address.
  static bool _matches(Restaurant restaurant, List<String> words) {
    if (words.isEmpty) return true;
    final text = [
      restaurant.name,
      restaurant.city,
      restaurant.address,
    ].whereType<String>().join(' ').toLowerCase();
    return words.every(text.contains);
  }
}
