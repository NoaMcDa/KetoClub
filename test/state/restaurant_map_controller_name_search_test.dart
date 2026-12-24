import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/restaurant/map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/utils/map_filters.dart';

import '../fakes/fake_location_service.dart';
import '../fakes/fake_map_name_search.dart';
import '../fakes/fake_map_tile_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_restaurant_map_service.dart';
import '../fakes/fake_settings_store.dart';

/// A few streets of Tel Aviv, in cells `sv8wr` and `sv8wx`.
const MapArea _streets = MapArea(
  west: 34.77,
  south: 32.07,
  east: 34.79,
  north: 32.09,
);

/// All of Israel, drawn as count bubbles.
const MapArea _country = MapArea(
  west: 34.2,
  south: 29.4,
  east: 35.9,
  north: 33.4,
);

/// Lets every pending timer and microtask run.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  final near = samplePin('place_near', name: 'Grill here');

  /// In a cell read for [_streets], and past the edge of the screen.
  final beside = samplePin(
    'place_beside',
    name: 'Grill beside',
    latitude: 32.095,
  );
  final far = samplePin(
    'place_far',
    name: 'Grill far away',
    latitude: 32.8,
    longitude: 34.99,
    score: 3.4,
    green: 0,
  );

  late FakeMapTileService tiles;
  late FakeMapNameSearch search;
  late RestaurantMapController controller;

  RestaurantMapController build({Duration debounce = Duration.zero}) =>
      RestaurantMapController(
        FakeRestaurantMapService(),
        FakeSettingsStore(),
        FakeLocationService(),
        FakeMenuRepository(),
        debounce: debounce,
        tiles: tiles,
        nameSearch: search,
      );

  setUp(() {
    tiles = FakeMapTileService(heldPins: <TilePin>[near, beside, far]);
    search = FakeMapNameSearch(answer: MapNamesFound([near, beside, far]));
    controller = build();
  });

  tearDown(() => controller.dispose());

  /// The map open on [_streets], with [typed] searched and answered.
  Future<void> searchHere(String typed) async {
    controller.setArea(_streets, zoom: 15);
    await _settle();
    controller.setQuery(typed);
    await _settle();
  }

  Iterable<String?> elsewhere() => controller.elsewhere.map((r) => r.name);

  group('The whole map searched by name (D101)', () {
    test('a name finds the restaurants that are not on the screen', () async {
      await searchHere('grill');

      expect(search.calls, ['grill']);
      expect(controller.nameSearchPhase, MapNameSearchPhase.found);
      expect(controller.visible.map((r) => r.name), contains('Grill here'));
      expect(elsewhere(), ['Grill beside', 'Grill far away']);
    });

    test('the List shows every one of the cells read, so those are not '
        'elsewhere', () async {
      await searchHere('grill');

      controller.setView(MapView.list);

      expect(elsewhere(), ['Grill far away']);
    });

    test('while the map shows count bubbles, all of them are listed', () async {
      controller.setArea(_country, zoom: 7);
      await _settle();
      controller.setQuery('grill');
      await _settle();

      expect(controller.showsClusters, isTrue);
      expect(controller.elsewhere, hasLength(3));
    });

    test('nothing is sent for one letter, and once for a word typed at '
        'one go', () async {
      controller.dispose();
      controller = build(debounce: const Duration(milliseconds: 20))
        ..setQuery('g');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(search.calls, isEmpty);
      expect(controller.nameSearchPhase, MapNameSearchPhase.idle);

      for (final typed in ['gr', 'gri', 'gril', 'grill', 'Grill ']) {
        controller.setQuery(typed);
        expect(controller.nameSearchPhase, MapNameSearchPhase.searching);
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(search.calls, ['Grill']);
    });

    test("the keyboard's search key does not wait", () async {
      controller.dispose();
      controller = build(debounce: const Duration(minutes: 1))
        ..setQuery('grill');

      await controller.searchNow();
      expect(search.calls, ['grill']);

      await controller.searchNow();
      expect(search.calls, ['grill'], reason: 'it is answered already');
    });

    test('an answer for what is no longer typed is dropped', () async {
      final gate = Completer<void>();
      search
        ..gate = gate.future
        ..answers['pasta'] = const MapNamesFound([]);
      await searchHere('grill');
      controller.setQuery('pasta');
      await _settle();

      gate.complete();
      await _settle();

      expect(search.calls, ['grill', 'pasta']);
      expect(controller.elsewhere, isEmpty);
      expect(controller.nameSearchPhase, MapNameSearchPhase.found);
    });

    test('what was found stays while a longer name is searched', () async {
      await searchHere('grill');
      search.gate = Completer<void>().future;

      controller.setQuery('grill far');

      expect(controller.nameSearchPhase, MapNameSearchPhase.searching);
      expect(elsewhere(), ['Grill far away']);
    });

    test('an emptied field ends the search', () async {
      await searchHere('grill');

      controller.setQuery('');

      expect(controller.nameSearchPhase, MapNameSearchPhase.idle);
      expect(controller.elsewhere, isEmpty);
    });

    test('a failure is told apart, and Retry asks again', () async {
      search.answer = const MapNamesFailed(MapTileFailureReason.timeout);
      await searchHere('grill');
      expect(controller.nameSearchPhase, MapNameSearchPhase.failed);
      expect(controller.nameSearchFailure, RestaurantMapFailureReason.timeout);

      search.answer = MapNamesFound([far]);
      await controller.searchNow();

      expect(controller.nameSearchFailure, isNull);
      expect(elsewhere(), ['Grill far away']);
    });

    test("the saved file's restaurants are said to be saved", () async {
      search.answer = MapNamesFound(
        [far],
        more: true,
        serverFailure: MapTileFailureReason.backendUnreachable,
      );
      await searchHere('grill');

      expect(controller.nameSearchIsSaved, isTrue);
      expect(controller.moreElsewhere, isTrue);
      expect(
        controller.nameSearchFailure,
        RestaurantMapFailureReason.backendUnreachable,
      );
    });

    test('a server older than the search is not asked again', () async {
      search.answer = const MapNamesFailed(MapTileFailureReason.routeMissing);
      await searchHere('grill');
      expect(controller.searchesWholeMap, isFalse);
      expect(controller.nameSearchPhase, MapNameSearchPhase.idle);

      controller.setQuery('pasta');
      await _settle();

      expect(search.calls, ['grill']);
    });

    test('with no server a name filters the area and nothing more', () async {
      controller.dispose();
      search = FakeMapNameSearch(isConfigured: false);
      controller = build();

      await searchHere('grill');

      expect(search.calls, isEmpty);
      expect(controller.searchesWholeMap, isFalse);
      expect(controller.nameSearchPhase, MapNameSearchPhase.idle);
      expect(controller.visible, hasLength(2));
    });
  });

  group('Going to a restaurant found (D101)', () {
    Restaurant farAway() =>
        controller.elsewhere.firstWhere((r) => r.name == 'Grill far away');

    test('moves the map there, shows its card and ends the search', () async {
      await searchHere('grill');
      final moves = controller.moveGeneration;

      controller.showFound(farAway());

      expect(controller.moveGeneration, moves + 1);
      expect(controller.viewpoint, (
        centre: (latitude: 32.8, longitude: 34.99),
        zoom: mapPlaceZoom,
      ));
      expect(controller.selected?.name, 'Grill far away');
      expect(controller.query, isEmpty);
      expect(controller.nameSearchPhase, MapNameSearchPhase.idle);

      await _settle();
      expect(controller.restaurants.map((r) => r.name), ['Grill far away']);
      expect(controller.selected?.name, 'Grill far away');
    });

    test('leaves the List for the map', () async {
      controller.setView(MapView.list);
      await searchHere('grill');

      controller.showFound(farAway());

      expect(controller.view, MapView.map);
    });

    test('turns off filters that would hide it, and keeps others', () async {
      await searchHere('grill');
      controller
        ..setFilters(const MapFilters(minScore: 8))
        ..showFound(farAway());
      expect(controller.filters.isEmpty, isTrue);

      controller
        ..setQuery('grill')
        ..setFilters(const MapFilters(source: MenuSource.scan));
      await _settle();
      controller.showFound(controller.elsewhere.first);

      expect(controller.filters.activeCount, 1);
    });

    test('a read of the old area that ends late does not close the '
        'card', () async {
      await searchHere('grill');
      final gate = Completer<void>();
      tiles.gate = gate.future;
      unawaited(controller.retry());
      controller.showFound(farAway());

      gate.complete();
      await _settle();

      expect(controller.selected?.name, 'Grill far away');
    });

    test('the card stays when the area does not hold it yet, or cannot be '
        'read, and closes when the map moves away', () async {
      await searchHere('grill');
      tiles.heldPins = [near];
      controller.showFound(farAway());
      await _settle();
      expect(controller.restaurants, isEmpty);
      expect(controller.selected?.name, 'Grill far away');

      controller.setArea(_streets, zoom: 15);
      await _settle();

      expect(controller.selected, isNull);
    });
  });
}
