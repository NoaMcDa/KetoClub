import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/restaurant/map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/kept_menu_fit.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/geo.dart';
import 'package:ketoclub/utils/known_places.dart';
import 'package:ketoclub/utils/map_cells.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/utils/mercator.dart';
import 'package:ketoclub/utils/restaurant_name_search.dart';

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

/// Where the search of the whole map for the name typed stands (D101).
enum MapNameSearchPhase {
  /// Nothing to search: no name, one too short, or a build without it.
  idle,

  /// The name is typed, and its restaurants are on their way.
  searching,

  /// They arrived, possibly none.
  found,

  /// They could not be read; see
  /// [RestaurantMapController.nameSearchFailure].
  failed,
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

/// Where the map opens with no chosen place when it reads tiles (D48):
/// Tel Aviv, the launch city (#649). All of Israel would touch far more
/// than [mapMaxCells] cells, so the map would show only the dozen nearest
/// its middle, which miss Tel Aviv.
const MapPoint mapTilesDefaultCentre = (latitude: 32.08, longitude: 34.78);

/// The zoom the map opens at with no chosen place when it reads tiles
/// (D48, D100): the middle of the city, close enough that each restaurant is
/// a pin of its own, from a handful of cells.
const double mapTilesDefaultZoom = mapPlaceZoom;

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
/// screen opens it with no second read, however old the menu is (issue
/// #934), and with no new analysis when the stored one still applies
/// (issue #653; [MenuRepository.keepRead]).
///
/// The menu is kept under [as] when given (the reference the map opened
/// it by, which for a map tile's pin may differ from the one the backend
/// answers, D48), else under the restaurant's own.
///
/// A menu the device already holds is kept, analysis and all: it is the
/// person's own. The stored menu is kept with the time it was read, so it
/// goes stale on the device's usual clock and is read again then, from the
/// store for a menu keyed by its place (`StoredMenuAdapter`, issue #736).
/// Answers [MenuUnavailable] when the stored menu does not read. Never
/// throws.
Future<MenuPreparation> keepStoredMenu(
  MenuRepository repository,
  RestaurantDetail detail, {
  VenueRef? as,
}) async {
  // Kept under the restaurant's own reference, the one the menu route
  // opens, whatever reference the stored menu was sent with.
  final ref = as ?? detail.restaurant.ref;
  final kept = detail.menuAs(ref);
  if (kept == null) {
    return const MenuUnavailable(RestaurantMapFailureReason.badResponse);
  }
  if (await repository.cached(ref) != null) return const MenuReady();
  await repository.keepRead(
    MenuFetched(
      menu: kept,
      analysis: detail.analysis,
      storedName: detail.restaurant.name,
    ),
  );
  return const MenuReady();
}

/// The map tab's state (issues #653, #654): the restaurants Komeet's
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
/// **A name is searched on the whole map too** (D101). What the area does
/// not show of it comes from the server a moment after the typing stops
/// ([elsewhere]), and [showFound] goes there.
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
  ///
  /// With a configured [tiles] service the map reads its pins cell by cell
  /// (D48) and [_service] serves only a restaurant's own read, and the
  /// area as a whole once the tiles routes answer 404 (an older backend).
  ///
  /// [savedTiles] is the file shipped with the web app (D72): its
  /// restaurants show until the server has answered for a cell, and stay
  /// when it cannot.
  ///
  /// [nameSearch] finds a typed name among every restaurant on the map
  /// (D101); without it the name only filters the area's restaurants.
  ///
  /// [facts] is asked only for what the device keeps of a menu it judged
  /// itself ([refreshJudgedHere]); nothing is sent for it.
  new(
    this._service,
    this._settings,
    this._location,
    this._repository, {
    this.debounce = const Duration(milliseconds: 350),
    MapTileService tiles = const NoMapTileService(),
    MapTileService savedTiles = const NoMapTileService(),
    MapNameSearch nameSearch = const NoMapNameSearch(),
    MenuFactsService facts = const NoMenuFactsService(),
  })
    // The fields are private and the parameters are not, so initializing
    // formals are not available.
    // ignore: prefer_initializing_formals
    : _tiles = tiles,
       // As above.
       // ignore: prefer_initializing_formals
       _savedTiles = savedTiles,
       // As above.
       // ignore: prefer_initializing_formals
       _nameSearch = nameSearch,
       // As above.
       // ignore: prefer_initializing_formals
       _facts = facts;

  /// How long the map must rest before its area is read, and the typing
  /// before a name is searched.
  final Duration debounce;

  final MapTileService _tiles;
  final MapTileService _savedTiles;
  final MapNameSearch _nameSearch;
  final MenuFactsService _facts;
  final RestaurantMapService _service;
  final SettingsStore _settings;
  final LocationService _location;
  final MenuRepository _repository;

  MapPhase _phase = MapPhase.idle;
  RestaurantMapFailureReason? _failure;

  /// What the last read answered, in its own order; [_restaurants] is the
  /// same ones in the order shown.
  List<Restaurant> _found = const <Restaurant>[];

  /// How the menus of [_found] judged on this device suit each preference
  /// (issue #779): shown over the server's own tally, since it is what the
  /// menu screen shows.
  Map<VenueRef, MenuFit> _judgedHere = const <VenueRef, MenuFit>{};
  List<Restaurant> _restaurants = const <Restaurant>[];
  Set<DietProfile> _preferences = AppSettings.defaultDietProfiles;
  bool _truncated = false;
  MapArea? _area;
  MapArea? _loadedArea;
  MapFilters _filters = MapFilters.none;
  NameQuery _query = NameQuery('');
  MapNameSearchPhase _searchPhase = MapNameSearchPhase.idle;
  MapTileFailureReason? _searchFailure;
  List<Restaurant> _foundByName = const <Restaurant>[];
  bool _moreByName = false;
  bool _searchMissing = false;
  Timer? _searchTimer;
  int _searchGeneration = 0;

  /// The restaurant [showFound] went to: its card stays while the map shows
  /// where it is, though the area's read may not hold it.
  VenueRef? _wentTo;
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
  double? _zoom;
  MapViewpoint? _viewpoint;
  bool _tilesMissing = false;
  MapCellPlan? _plan;
  bool _showsClusters = false;
  List<MapCluster> _clusters = const <MapCluster>[];
  bool _showsSaved = false;

  /// What the server last answered for each cell since the app started, a
  /// [PinTile] or a [ClusterTile]: it stands in place of the saved file's
  /// cell, so a restaurant the server no longer has does not come back.
  final Map<String, Object> _answered = <String, Object>{};

  /// Whether this build has a store of restaurants at all. Without one the
  /// map shows no pins and says how the first restaurant gets there.
  bool get isConfigured => _service.isConfigured || _tiles.isConfigured;

  /// Whether the map reads its restaurants cell by cell (D48): a tiles
  /// service is configured and has not answered that its routes are
  /// missing.
  bool get usesTiles => _tiles.isConfigured && !_tilesMissing;

  /// Whether the map shows count bubbles ([clusters]) rather than pins:
  /// the last read was zoomed out (D48). [restaurants] is empty then.
  bool get showsClusters => _showsClusters;

  /// The count bubbles of the last zoomed-out read, or none.
  List<MapCluster> get clusters => _clusters;

  /// How many restaurants the [clusters] hold together.
  int get clusterTotal =>
      _clusters.fold<int>(0, (total, cluster) => total + cluster.count);

  /// Where the area's restaurants stand.
  MapPhase get phase => _phase;

  /// Why the last read failed, or null.
  RestaurantMapFailureReason? get failure => _failure;

  /// Whether some of what shows is the saved file's (D72), because the
  /// server could not answer for it: it may be out of date. True only with
  /// a [failure].
  bool get showsSaved => _showsSaved;

  /// Every restaurant the area answered, before filters and search.
  List<Restaurant> get restaurants => _restaurants;

  /// Whether the area held more restaurants than [mapMaxPages] pages, so
  /// some are not shown until the map is zoomed in.
  bool get truncated => _truncated;

  /// The filters on (issue #654).
  MapFilters get filters => _filters;

  /// The dietary preferences the restaurants are judged by (D64); keto
  /// alone until [judgeBy] says otherwise.
  Set<DietProfile> get preferences => _preferences;

  /// The name typed in the map's search field.
  String get query => _query.typed;

  /// Whether a name is searched on the whole map (D101): there is a server,
  /// and it is not older than the search.
  bool get searchesWholeMap =>
      isConfigured && _nameSearch.isConfigured && !_searchMissing;

  /// Where the search of the whole map for [query] stands.
  MapNameSearchPhase get nameSearchPhase => _searchPhase;

  /// Why the server did not answer the search, or null: with
  /// [MapNameSearchPhase.failed] nothing was searched, and with
  /// [nameSearchIsSaved] the saved file was. Null too for a server older
  /// than the search, which is no failure to speak of.
  RestaurantMapFailureReason? get nameSearchFailure {
    final reason = _searchFailure;
    return reason == null || reason == MapTileFailureReason.routeMissing
        ? null
        : _restaurantReason(reason);
  }

  /// Whether [elsewhere] is from the file saved with the app (D72), since
  /// the server did not answer: it may be out of date.
  bool get nameSearchIsSaved =>
      _searchPhase == MapNameSearchPhase.found && _searchFailure != null;

  /// Whether more restaurants match [query] than the search answered.
  bool get moreElsewhere => _moreByName;

  /// The restaurants named [query] that the map does not show where it is
  /// now: elsewhere, behind a count bubble, or hidden by [filters]. Best
  /// match first. While a longer name is searched, those already found that
  /// still match.
  List<Restaurant> get elsewhere {
    if (_foundByName.isEmpty) return const <Restaurant>[];
    final area = _area;
    final shown = <VenueRef>{
      for (final restaurant in visible)
        if (_view == MapView.list || area == null || _isIn(area, restaurant))
          restaurant.ref,
    };
    return <Restaurant>[
      for (final restaurant in _foundByName)
        if (!shown.contains(restaurant.ref)) restaurant,
    ];
  }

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

  /// Where the map looks, or null before it has shown anything: where it
  /// last was, or where [moveGeneration] asks it to go. The map is not
  /// there while a phone shows the List or another tab, so it opens again
  /// here.
  MapViewpoint? get viewpoint => _viewpoint;

  /// Goes up by one each time the map should move to [viewpoint]: a chosen
  /// place, a street, the device's position, a restored choice, or the
  /// restaurants behind the count bubbles ([showRestaurants]).
  int get moveGeneration => _moveGeneration;

  /// The restaurants shown: [restaurants] under [filters] and [query], in
  /// the backend's order, best score first; or, under [preferences] other
  /// than keto alone, the largest share of dishes that suit them first.
  List<Restaurant> get visible => restaurantsUnder(_filters);

  /// The restaurants [filters] would show with the current [query].
  List<Restaurant> restaurantsUnder(MapFilters filters) {
    return <Restaurant>[
      for (final restaurant in _restaurants)
        if (filters.passes(
              restaurant,
              from: _point,
              preferences: _preferences,
            ) &&
            _matches(restaurant))
          restaurant,
    ];
  }

  /// How many restaurants [filters] hide for one reason alone (issue
  /// #780): nobody has judged their dishes by [preferences]. They may well
  /// suit the person, so the map says so rather than that none match.
  int uncheckedUnder(MapFilters filters) =>
      restaurantsUnder(filters.copyWith(showUnchecked: true)).length -
      restaurantsUnder(filters).length;

  /// How many restaurants [filters] would show, for the filter sheet's
  /// button; null when that is not known (issue #783): while the map shows
  /// count bubbles, which hold no restaurant to filter, before the area
  /// has answered, and when all it could show are places nobody has
  /// checked ([uncheckedUnder]).
  int? countUnder(MapFilters filters) {
    if (_phase != MapPhase.ready || _showsClusters) return null;
    final count = restaurantsUnder(filters).length;
    return count == 0 && uncheckedUnder(filters) > 0 ? null : count;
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
    _lookAtPoint();
    _notify();
  }

  /// The map shows [area] now, at [zoom] when the caller knows it. Its
  /// restaurants are read once the map has rested for the debounce, unless
  /// those already read cover it: the same cells when reading tiles
  /// ([MapCellPlan]), else an area holding it whole. With no store,
  /// nothing is sent.
  void setArea(MapArea area, {double? zoom}) {
    _area = area;
    _zoom = zoom;
    if (zoom != null) {
      _viewpoint = (
        centre: (
          latitude: mercatorLatitude(
            (mercatorY(area.south) + mercatorY(area.north)) / 2,
          ),
          longitude: (area.west + area.east) / 2,
        ),
        zoom: zoom,
      );
    }
    if (!isConfigured) return;
    if (usesTiles) {
      final plan = MapCellPlan.of(area, zoom: zoom);
      _timer?.cancel();
      if (_phase != MapPhase.failed && plan.sameCellsAs(_plan)) return;
      _timer = Timer(debounce, () => unawaited(_readTiles(plan)));
      return;
    }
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

  /// Moves the map from its count bubbles ([showsClusters]) to where most
  /// of their restaurants are, close enough for pins, so that the List
  /// fills (issue #782). Reads them at once, since a phone showing the List
  /// has no map to report the new area. Does nothing with no bubble.
  void showRestaurants() {
    final area = _area;
    if (area == null || _clusters.isEmpty) return;
    final closeUp = closeUpOf(
      _clusters,
      area: area,
      zoom: _zoom ?? mapClusterMaxZoom,
    );
    _viewpoint = closeUp.viewpoint;
    _moveGeneration++;
    _area = closeUp.area;
    _zoom = closeUp.viewpoint.zoom;
    unawaited(retry());
  }

  /// Moves the map to [point], as close as a neighbourhood. While the List
  /// is showing, a phone has no map to report the new area, so it is read
  /// here.
  void _lookAtPoint() {
    final point = _point;
    if (point != null) _lookAt(point, readHere: _view == MapView.list);
  }

  /// Moves the map to [point], as close as a neighbourhood, and reads the
  /// area it will show at once with [readHere]; else the map reports it.
  void _lookAt(MapPoint point, {bool readHere = true}) {
    _viewpoint = (centre: point, zoom: mapPlaceZoom);
    _moveGeneration++;
    final area = _area;
    if (area == null || !readHere) return;
    _area = areaAround(
      point,
      area: area,
      zoom: _zoom ?? mapPlaceZoom,
      at: mapPlaceZoom,
    );
    _zoom = mapPlaceZoom;
    unawaited(retry());
  }

  /// Reads the current area again: the failure notice's Retry.
  Future<void> retry() async {
    final area = _area;
    if (area == null) return;
    _timer?.cancel();
    if (usesTiles) {
      await _readTiles(MapCellPlan.of(area, zoom: _zoom));
      return;
    }
    await _read(area);
  }

  /// Reads the current area again because this device has just changed the
  /// map: a menu shared, or an item approved in the review queue (issue
  /// #830). A cell the device read moments ago is asked too, so the new
  /// restaurant is there when the person looks for it.
  Future<void> readAfterChange() async {
    if (_tiles case final RecheckableMapTiles tiles) tiles.recheck();
    await retry();
  }

  /// Sets [filters], closing the card of a restaurant they hide.
  void setFilters(MapFilters filters) {
    if (filters == _filters) return;
    _filters = filters;
    _dropHiddenSelection();
    _notify();
  }

  /// Judges the restaurants by [preferences] (D64), with no request: their
  /// numbers, their order and the filters about them change at once. A
  /// filter that means nothing under them is turned off
  /// ([MapFilters.suitedTo]).
  void judgeBy(Set<DietProfile> preferences) {
    if (setEquals(preferences, _preferences)) return;
    _preferences = preferences;
    _filters = _filters.suitedTo(preferences);
    _show(_found);
    // The open card too: its numbers are the new choice's.
    _reselect();
    _notify();
    unawaited(refreshJudgedHere());
  }

  /// Reads again which of the restaurants shown have a menu this device
  /// judged itself (issue #779), and shows its numbers on their pins,
  /// cards and rows: called when the map is back on screen, since a menu
  /// opened meanwhile may have been judged. Reads the device alone, and
  /// under keto alone not even that, unless facts answer it too (D82).
  Future<void> refreshJudgedHere() async {
    final found = _found;
    final judged = await _readJudgedHere(found);
    // A read that ended meanwhile looked for itself.
    if (_disposed || !identical(found, _found)) return;
    if (mapEquals(judged, _judgedHere)) return;
    _judgedHere = judged;
    _show(_found);
    _reselect();
    _notify();
  }

  /// How the menus of [restaurants] that this device judged suit each
  /// preference; none under keto alone while its score is the server's.
  Future<Map<VenueRef, MenuFit>> _readJudgedHere(
    List<Restaurant> restaurants,
  ) async {
    final judged = <VenueRef, MenuFit>{};
    if (!needsDishFacts(_preferences) && !_facts.answersKeto) return judged;
    for (final restaurant in restaurants) {
      final fit = await keptMenuFit(_repository, _facts, restaurant.ref);
      if (fit != null) judged[restaurant.ref] = fit;
    }
    return judged;
  }

  /// Turns every filter off (issue #654's Reset).
  void resetFilters() => setFilters(MapFilters.none);

  /// Sets the search text, closing the card of a restaurant it hides. The
  /// whole map is searched for it once the typing rests for [debounce]
  /// (D101).
  void setQuery(String query) {
    if (query == _query.typed) return;
    final before = _query;
    _query = NameQuery(query);
    // Another space or capital letter searches for nothing new.
    if (!listEquals(before.words, _query.words)) _planNameSearch();
    _dropHiddenSelection();
    _notify();
  }

  /// Searches the whole map for [query] at once: the keyboard's search
  /// key, and Retry after a failure. Does nothing once it is answered.
  Future<void> searchNow() async {
    if (_searchPhase == MapNameSearchPhase.failed) {
      _planNameSearch();
      _notify();
    }
    if (!(_searchTimer?.isActive ?? false)) return;
    _searchTimer?.cancel();
    await _searchNames(_searchGeneration);
  }

  /// Goes to [restaurant], one of [elsewhere]: the map moves there, as
  /// close as a neighbourhood, and shows its card. The search is over, so
  /// [query] is empty again, and filters that would hide it are turned off.
  void showFound(Restaurant restaurant) {
    final shown = _asShown(restaurant);
    _query = NameQuery('');
    _planNameSearch();
    if (!_filters.passes(shown, from: _point, preferences: _preferences)) {
      _filters = MapFilters.none;
    }
    _selected = shown;
    _wentTo = shown.ref;
    _view = MapView.map;
    _lookAt((latitude: shown.latitude, longitude: shown.longitude));
    _notify();
  }

  /// Gets ready to search the whole map for [query], or for nothing when it
  /// is too short. What was found before stays while it still matches.
  void _planNameSearch() {
    _searchTimer?.cancel();
    final generation = ++_searchGeneration;
    _searchFailure = null;
    _moreByName = false;
    if (!searchesWholeMap || !_query.canSearchMap) {
      _searchPhase = MapNameSearchPhase.idle;
      _foundByName = const <Restaurant>[];
      return;
    }
    _searchPhase = MapNameSearchPhase.searching;
    _foundByName = <Restaurant>[
      for (final restaurant in _foundByName)
        if (_query.matches(restaurant.name ?? '')) restaurant,
    ];
    _searchTimer = Timer(debounce, () => unawaited(_searchNames(generation)));
  }

  Future<void> _searchNames(int generation) async {
    final result = await _nameSearch.search(_query.typed.trim());
    if (_disposed || generation != _searchGeneration) return;
    switch (result) {
      case MapNamesFound(:final pins, :final more, :final serverFailure):
        _searchPhase = MapNameSearchPhase.found;
        _foundByName = <Restaurant>[for (final pin in pins) pin.toRestaurant()];
        _moreByName = more;
        _searchFailure = serverFailure;
      case MapNamesFailed(reason: MapTileFailureReason.routeMissing):
        // An older server: a name only filters the area, as it did there.
        _searchMissing = true;
        _searchPhase = MapNameSearchPhase.idle;
        _foundByName = const <Restaurant>[];
      case MapNamesFailed(:final reason):
        _searchPhase = MapNameSearchPhase.failed;
        _foundByName = const <Restaurant>[];
        _searchFailure = reason;
    }
    _notify();
  }

  /// Shows [restaurant]'s card, or none with null.
  void select(Restaurant? restaurant) {
    if (restaurant == _selected) return;
    _selected = restaurant;
    _wentTo = null;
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
      _lookAtPoint();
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
    _lookAtPoint();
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
    _lookAtPoint();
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
        as: restaurant.ref,
      ),
      RestaurantMapFailed(:final reason) => MenuUnavailable(reason),
    };
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _searchTimer?.cancel();
    super.dispose();
  }

  /// Reads [area]'s restaurants, up to [mapMaxPages] pages.
  Future<void> _read(MapArea area) async {
    final generation = ++_generation;
    _phase = MapPhase.loading;
    _failure = null;
    _showsSaved = false;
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
    final judged = await _readJudgedHere(found);
    if (_isStale(generation)) return;
    _judgedHere = judged;
    _show(found);
    _clusters = const <MapCluster>[];
    _showsClusters = false;
    _truncated = truncated;
    _loadedArea = area;
    _phase = MapPhase.ready;
    _reselect();
    _notify();
  }

  /// Reads the cells [plan] names (D48), all at once: the pins of each,
  /// put together into one list best score first, or the count bubbles of
  /// each. Until they are all in, a cell the server has not answered for
  /// shows what is saved of it ([_showSaved], D72). A cell that fails keeps
  /// that, or leaves the others shown, with the failure's notice and Retry.
  /// When the tiles routes answer 404 (a backend older than them), reads
  /// the area from the restaurants route instead, from then on.
  Future<void> _readTiles(MapCellPlan plan) async {
    var generation = ++_generation;
    _plan = plan;
    _phase = MapPhase.loading;
    _failure = null;
    _showsSaved = false;
    _notify();
    final tiles = <String, Object>{};
    final failures = <String, MapTileFailureReason>{};
    final reads = Future.wait(<Future<void>>[
      for (final cell in plan.cells)
        _readCell(_tiles, plan, cell).then((read) {
          final (:tile, :failure) = read;
          if (tile != null) tiles[cell] = _answered[cell] = tile;
          if (failure != null) failures[cell] = failure;
        }),
    ]);
    if (_savedTiles.isConfigured) {
      unawaited(_showSaved(plan, tiles, generation));
    }
    await reads;
    if (_isStale(generation)) return;
    // Every cell has answered: a late [_showSaved] must not show.
    generation = ++_generation;
    if (failures.containsValue(MapTileFailureReason.routeMissing)) {
      _tilesMissing = true;
      _plan = null;
      final area = _area;
      if (area != null) await _read(area);
      return;
    }
    final saved = await _savedFor(plan, failures.keys);
    if (_isStale(generation)) return;
    if (!await _showCells(plan, {...saved, ...tiles}, generation)) return;
    final failure = plan.cells
        .map((cell) => failures[cell])
        .nonNulls
        .firstOrNull;
    _phase = failure == null ? MapPhase.ready : MapPhase.failed;
    _failure = failure == null ? null : _restaurantReason(failure);
    _showsSaved = saved.isNotEmpty;
    _notify();
  }

  /// What [from] holds of [cell]: a [ClusterTile] or a [PinTile], as
  /// [plan] reads it, or why not.
  static Future<({Object? tile, MapTileFailureReason? failure})> _readCell(
    MapTileService from,
    MapCellPlan plan,
    String cell,
  ) async {
    if (plan.clusters) {
      return switch (await from.clusters(cell)) {
        ClusterTileRead(:final tile) => (tile: tile, failure: null),
        MapTileFailed(:final reason) => (tile: null, failure: reason),
      };
    }
    return switch (await from.pins(cell)) {
      PinTileRead(:final tile) => (tile: tile, failure: null),
      MapTileFailed(:final reason) => (tile: null, failure: reason),
    };
  }

  /// What is saved of [cells], by cell (D72): the server's last answer
  /// since the app started, else the saved file's. Empty with no file.
  Future<Map<String, Object>> _savedFor(
    MapCellPlan plan,
    Iterable<String> cells,
  ) async {
    if (!_savedTiles.isConfigured) return const <String, Object>{};
    final saved = <String, Object>{};
    await Future.wait(<Future<void>>[
      for (final cell in cells)
        () async {
          final tile =
              _answered[cell] ??
              (await _readCell(_savedTiles, plan, cell)).tile;
          if (tile != null) saved[cell] = tile;
        }(),
    ]);
    return saved;
  }

  /// Shows what is saved of [plan]'s cells while the server is asked, with
  /// what it has answered so far, [tiles], in place of the saved.
  Future<void> _showSaved(
    MapCellPlan plan,
    Map<String, Object> tiles,
    int generation,
  ) async {
    final saved = await _savedFor(plan, plan.cells);
    if (saved.isEmpty || _isStale(generation)) return;
    if (await _showCells(plan, {...saved, ...tiles}, generation)) _notify();
  }

  /// Holds [tiles], by cell, as what [plan] shows. False, with nothing
  /// changed, when [generation] is over.
  Future<bool> _showCells(
    MapCellPlan plan,
    Map<String, Object> tiles,
    int generation,
  ) async {
    final restaurants = <VenueRef, Restaurant>{};
    final clusters = <String, MapCluster>{};
    // In the plan's order, whichever cell answered first.
    for (final cell in plan.cells) {
      switch (tiles[cell]) {
        case PinTile(:final pins):
          for (final pin in pins) {
            final restaurant = pin.toRestaurant();
            restaurants[restaurant.ref] = restaurant;
          }
        case ClusterTile(clusters: final held):
          for (final cluster in held) {
            clusters[cluster.cell] = cluster;
          }
      }
    }
    final found = restaurants.values.toList()..sort(_byScore);
    final judged = await _readJudgedHere(found);
    if (_isStale(generation)) return false;
    _judgedHere = judged;
    _show(found);
    _clusters = List<MapCluster>.unmodifiable(clusters.values);
    _showsClusters = plan.clusters;
    _truncated = plan.truncated;
    _loadedArea = null;
    _reselect();
    return true;
  }

  /// Holds [found] as what the last read answered, in the order shown,
  /// with this device's own numbers where it has them ([_judgedHere]).
  void _show(List<Restaurant> found) {
    _found = identical(found, _found)
        ? found
        : List<Restaurant>.unmodifiable(found);
    if (!needsDishFacts(_preferences)) {
      _restaurants = _facts.answersKeto
          ? List<Restaurant>.unmodifiable(
              <Restaurant>[for (final restaurant in found) _asShown(restaurant)]
                ..sort(_byScore),
            )
          : _found;
      return;
    }
    final ranked =
        <({int? percent, Restaurant restaurant})>[
          for (final restaurant in found.map(_withOwnFit))
            (
              percent: restaurant.fit?.countsFor(_preferences).percent,
              restaurant: restaurant,
            ),
        ]..sort((a, b) {
          final byFit = (b.percent ?? -1).compareTo(a.percent ?? -1);
          return byFit != 0
              ? byFit
              : (a.restaurant.name ?? '').compareTo(b.restaurant.name ?? '');
        });
    _restaurants = List<Restaurant>.unmodifiable(<Restaurant>[
      for (final entry in ranked) entry.restaurant,
    ]);
  }

  /// [restaurant] with this device's own numbers when it has them.
  Restaurant _withOwnFit(Restaurant restaurant) {
    final own = _judgedHere[restaurant.ref];
    return own == null ? restaurant : restaurant.withFit(own);
  }

  /// Keeps the selected restaurant as the last read answers it, or none
  /// when the map moved away from it or shows count bubbles. One the search
  /// went to stays as it was found, as long as the map shows its place.
  void _reselect() {
    final selected = _selected;
    if (selected != null) {
      _selected =
          _restaurants.where((r) => r.ref == selected.ref).firstOrNull ??
          (_stillAt(selected) ? _asShown(selected) : null);
    }
    _dropHiddenSelection();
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
    if (visible.any((r) => r.ref == selected.ref)) return;
    if (_stillAt(selected) &&
        _matches(selected) &&
        _filters.passes(selected, from: _point, preferences: _preferences)) {
      return;
    }
    _selected = null;
  }

  /// Whether the search went to [restaurant] ([showFound]) and the map
  /// shows its place still.
  bool _stillAt(Restaurant restaurant) {
    final area = _area;
    return restaurant.ref == _wentTo &&
        (area == null || _isIn(area, restaurant));
  }

  /// [restaurant] with the numbers it shows under [preferences].
  Restaurant _asShown(Restaurant restaurant) {
    if (needsDishFacts(_preferences)) return _withOwnFit(restaurant);
    return _facts.answersKeto
        ? withKetoFromFacts(restaurant, _judgedHere[restaurant.ref])
        : restaurant;
  }

  bool _isStale(int generation) => _disposed || generation != _generation;

  /// Best score first, a restaurant with none last, then by name: the
  /// restaurants route's order, for pins put together from several cells.
  static int _byScore(Restaurant a, Restaurant b) {
    final sa = a.score;
    final sb = b.score;
    if (sa != sb) {
      if (sa == null) return 1;
      if (sb == null) return -1;
      return sb.compareTo(sa);
    }
    return (a.name ?? '').compareTo(b.name ?? '');
  }

  /// The map's own failure for a tile's [reason]; the notice and its copy
  /// are the restaurants route's (§10: one sentence per reason).
  static RestaurantMapFailureReason _restaurantReason(
    MapTileFailureReason reason,
  ) => switch (reason) {
    MapTileFailureReason.notConfigured =>
      RestaurantMapFailureReason.notConfigured,
    MapTileFailureReason.timeout => RestaurantMapFailureReason.timeout,
    MapTileFailureReason.backendUnreachable ||
    // Never shown: a missing route turns the map to the restaurants route.
    MapTileFailureReason.routeMissing =>
      RestaurantMapFailureReason.backendUnreachable,
    MapTileFailureReason.rateLimited => RestaurantMapFailureReason.rateLimited,
    MapTileFailureReason.badResponse => RestaurantMapFailureReason.badResponse,
  };

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Whether [outer] holds [inner] whole.
  static bool _covers(MapArea outer, MapArea inner) =>
      inner.west >= outer.west &&
      inner.east <= outer.east &&
      inner.south >= outer.south &&
      inner.north <= outer.north;

  /// Whether every word of [query] is in [restaurant]'s name, city or
  /// address.
  bool _matches(Restaurant restaurant) =>
      _query.words.isEmpty ||
      _query.matches(
        <String?>[
          restaurant.name,
          restaurant.city,
          restaurant.address,
        ].nonNulls.join(' '),
      );

  /// Whether [area] holds [restaurant].
  static bool _isIn(MapArea area, Restaurant restaurant) =>
      restaurant.longitude >= area.west &&
      restaurant.longitude <= area.east &&
      restaurant.latitude >= area.south &&
      restaurant.latitude <= area.north;
}
