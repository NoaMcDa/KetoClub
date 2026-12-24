import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/utils/known_places.dart';
import 'package:ketoclub/utils/map_cells.dart';
import 'package:ketoclub/utils/map_filters.dart';

import '../fakes/fake_location_service.dart';
import '../fakes/fake_map_tile_service.dart';
import '../fakes/fake_menu_facts_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_restaurant_map_service.dart';
import '../fakes/fake_settings_store.dart';

/// A few streets of Tel Aviv: two 5-character cells, `sv8wr` and its
/// northern neighbour `sv8wx`.
const MapArea _streets = MapArea(
  west: 34.77,
  south: 32.07,
  east: 34.79,
  north: 32.09,
);

/// Somewhere else in Tel Aviv's 4-character cell.
const MapArea _nextStreets = MapArea(
  west: 34.7,
  south: 32.12,
  east: 34.71,
  north: 32.13,
);

/// All of Israel.
const MapArea _country = MapArea(
  west: 34.2,
  south: 29.4,
  east: 35.9,
  north: 33.4,
);

/// Lets every pending timer and microtask run.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  late FakeRestaurantMapService service;
  late FakeMapTileService tiles;
  late FakeMenuRepository repository;
  late RestaurantMapController controller;

  RestaurantMapController build() => controller = RestaurantMapController(
    service,
    FakeSettingsStore(),
    FakeLocationService(),
    repository,
    debounce: Duration.zero,
    tiles: tiles,
  );

  setUp(() {
    service = FakeRestaurantMapService(
      restaurants: <Restaurant>[sampleRestaurant('bbox', name: 'From bbox')],
    );
    tiles = FakeMapTileService(
      heldPins: <TilePin>[
        samplePin('place_1', name: 'Grill', score: 8.6),
        samplePin('place_2', name: 'Pasta', score: 3.4, green: 0),
        samplePin('place_3', name: 'Unscored', score: null),
        samplePin('place_4', name: 'Sushi', score: 6.4, latitude: 32.085),
        samplePin('place_far', latitude: 32.8, longitude: 35.05),
      ],
      heldClusters: const <MapCluster>[
        MapCluster(cell: 'sv8wr', count: 3, latitude: 32.07, longitude: 34.78),
        MapCluster(cell: 'sv8wx', count: 1, latitude: 32.085, longitude: 34.78),
      ],
    );
    repository = FakeMenuRepository();
    build();
  });

  tearDown(() => controller.dispose());

  group('RestaurantMapController with tiles (D48)', () {
    test('reads the pins of the cells in view, best score first', () async {
      // Act
      controller.setArea(_streets, zoom: 15);
      await _settle();

      // Assert
      expect(controller.usesTiles, isTrue);
      expect(controller.phase, MapPhase.ready);
      expect(controller.showsClusters, isFalse);
      expect(tiles.pinCalls.toSet(), {'sv8wr', 'sv8wx'});
      expect(controller.restaurants.map((r) => r.name), [
        'Grill',
        'Sushi',
        'Pasta',
        'Unscored',
      ]);
      expect(service.areaCalls, isEmpty);
    });

    test('a change this device made reads the same streets again (issue '
        '#830)', () async {
      // Arrange
      controller.setArea(_streets, zoom: 15);
      await _settle();
      tiles.heldPins = [samplePin('place_new', name: 'Just shared')];

      // Act: resting on the same streets reads nothing.
      controller.setArea(_streets, zoom: 15);
      await _settle();
      expect(controller.restaurants, hasLength(4));
      await controller.readAfterChange();

      // Assert
      expect(controller.restaurants.map((r) => r.name), ['Just shared']);
    });

    test('asks at most a dozen cells', () async {
      // Act
      controller.setArea(_country, zoom: 14);
      await _settle();

      // Assert
      expect(tiles.pinCalls, isEmpty);
      expect(tiles.clusterCalls.length, lessThanOrEqualTo(mapMaxCells));
      expect(controller.truncated, isTrue);
    });

    test('filters run on the device over the pins of every cell', () async {
      // Arrange
      controller.setArea(_streets, zoom: 15);
      await _settle();

      // Act
      controller.setFilters(const MapFilters(minScore: 5, orderAsIsOnly: true));

      // Assert
      expect(controller.visible.map((r) => r.name), ['Grill', 'Sushi']);
      expect(tiles.pinCalls, hasLength(2));
    });

    test('a pin of a cell asked twice is one restaurant', () async {
      // Arrange
      tiles.heldPins = [samplePin('place_1'), samplePin('place_1')];

      // Act
      controller.setArea(_streets, zoom: 15);
      await _settle();

      // Assert
      expect(controller.restaurants, hasLength(1));
    });

    test('at zoom 11 shows count bubbles and no pins', () async {
      // Arrange
      controller.setArea(_streets, zoom: 15);
      await _settle();
      controller.select(controller.restaurants.first);

      // Act
      controller.setArea(_streets, zoom: 11);
      await _settle();

      // Assert
      expect(controller.showsClusters, isTrue);
      expect(tiles.clusterCalls, ['sv8w']);
      expect(controller.clusters, hasLength(2));
      expect(controller.clusterTotal, 4);
      expect(controller.restaurants, isEmpty);
      expect(controller.selected, isNull);
    });

    test('a move within the same cells asks nothing more', () async {
      // Arrange
      controller.setArea(_streets, zoom: 11);
      await _settle();

      // Act
      controller.setArea(_nextStreets, zoom: 10.5);
      await _settle();

      // Assert
      expect(tiles.clusterCalls, ['sv8w']);
    });

    test('a quick run of moves reads only where the map rests', () async {
      // Arrange
      controller.dispose();
      controller =
          RestaurantMapController(
              service,
              FakeSettingsStore(),
              FakeLocationService(),
              repository,
              debounce: const Duration(milliseconds: 20),
              tiles: tiles,
            )
            // Act
            ..setArea(_country, zoom: 7)
            ..setArea(_streets, zoom: 15);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      // Assert
      expect(tiles.clusterCalls, isEmpty);
      expect(tiles.pinCalls.toSet(), {'sv8wr', 'sv8wx'});
    });

    test('an answer for a view the map has left is dropped', () async {
      // Arrange
      final gate = Completer<void>();
      tiles.gate = gate.future;
      controller.setArea(_streets, zoom: 15);
      await _settle();
      tiles.gate = null;
      controller.setArea(_streets, zoom: 11);
      await _settle();

      // Act
      gate.complete();
      await _settle();

      // Assert
      expect(controller.showsClusters, isTrue);
      expect(controller.restaurants, isEmpty);
    });

    test('a failed cell shows the others with the failure and Retry', () async {
      // Arrange
      tiles.failures['sv8wx'] = const MapTileFailed(
        MapTileFailureReason.rateLimited,
        statusCode: 429,
      );

      // Act
      controller.setArea(_streets, zoom: 15);
      await _settle();

      // Assert
      expect(controller.phase, MapPhase.failed);
      expect(controller.failure, RestaurantMapFailureReason.rateLimited);
      expect(controller.restaurants.map((r) => r.name), contains('Grill'));

      // Act: the server answers again.
      tiles.failures.clear();
      await controller.retry();

      // Assert
      expect(controller.phase, MapPhase.ready);
      expect(controller.restaurants.map((r) => r.name), contains('Sushi'));
    });

    test('a failed view is read again when the map reports it again', () async {
      // Arrange
      tiles.failAll = const MapTileFailed(MapTileFailureReason.timeout);
      controller.setArea(_streets, zoom: 11);
      await _settle();
      tiles.failAll = null;

      // Act
      controller.setArea(_streets, zoom: 11);
      await _settle();

      // Assert
      expect(controller.phase, MapPhase.ready);
      expect(tiles.clusterCalls, ['sv8w', 'sv8w']);
    });

    for (final (reason, expected) in [
      (
        MapTileFailureReason.notConfigured,
        RestaurantMapFailureReason.notConfigured,
      ),
      (MapTileFailureReason.timeout, RestaurantMapFailureReason.timeout),
      (
        MapTileFailureReason.backendUnreachable,
        RestaurantMapFailureReason.backendUnreachable,
      ),
      (
        MapTileFailureReason.rateLimited,
        RestaurantMapFailureReason.rateLimited,
      ),
      (
        MapTileFailureReason.badResponse,
        RestaurantMapFailureReason.badResponse,
      ),
    ]) {
      test('a tile ${reason.name} reads as the map ${expected.name}', () async {
        // Arrange
        tiles.failAll = MapTileFailed(reason);

        // Act
        controller.setArea(_streets, zoom: 11);
        await _settle();

        // Assert
        expect(controller.failure, expected);
      });
    }

    test('an older backend (404) is read by area from then on', () async {
      // Arrange
      tiles.failAll = const MapTileFailed(
        MapTileFailureReason.routeMissing,
        statusCode: 404,
      );

      // Act
      controller.setArea(_streets, zoom: 15);
      await _settle();

      // Assert
      expect(controller.usesTiles, isFalse);
      expect(controller.phase, MapPhase.ready);
      expect(service.areaCalls.single.area, _streets);
      expect(controller.restaurants.single.name, 'From bbox');

      // Act: the next view goes straight to the area route.
      controller.setArea(_country, zoom: 7);
      await _settle();
      await controller.retry();

      // Assert
      expect(tiles.pinCalls, hasLength(2));
      expect(tiles.clusterCalls, isEmpty);
      expect(service.areaCalls, hasLength(3));
    });

    test('a 404 for count bubbles falls back too', () async {
      // Arrange
      tiles.failAll = const MapTileFailed(MapTileFailureReason.routeMissing);

      // Act
      controller.setArea(_streets, zoom: 9);
      await _settle();

      // Assert
      expect(controller.showsClusters, isFalse);
      expect(controller.clusters, isEmpty);
      expect(service.areaCalls, hasLength(1));
    });

    test('Retry reads the same cells again', () async {
      // Arrange
      controller.setArea(_streets, zoom: 11);
      await _settle();

      // Act
      await controller.retry();

      // Assert
      expect(tiles.clusterCalls, ['sv8w', 'sv8w']);
    });

    test(
      "opening a pin keeps its stored menu under the pin's address",
      () async {
        // Arrange
        controller.setArea(_streets, zoom: 15);
        await _settle();
        final pin = controller.restaurants.first;
        const stored = VenueRef(source: MenuSource.scan, platformId: 'fp');
        service.details[pin.ref] = RestaurantDetail(
          restaurant: sampleRestaurant('fp'),
          menu: Menu(
            venueRef: stored,
            currency: 'ILS',
            fetchedAt: DateTime.utc(2026, 12),
            categories: const <MenuCategory>[],
          ),
          analysis: null,
        );

        // Act
        final result = await controller.prepareMenu(pin);

        // Assert
        expect(result, isA<MenuReady>());
        expect(service.reads.single, pin.ref);
        expect((await repository.cached(pin.ref))?.menu.venueRef, pin.ref);
      },
    );

    test('a build with tiles and no restaurants service is configured', () {
      // Arrange
      controller.dispose();
      service = FakeRestaurantMapService(isConfigured: false);
      build();

      // Act and assert
      expect(controller.isConfigured, isTrue);
    });

    test(
      'with no tiles service the map reads whole areas, as before',
      () async {
        // Arrange
        controller.dispose();
        tiles = FakeMapTileService(isConfigured: false);
        build();

        // Act
        controller.setArea(_streets, zoom: 11);
        await _settle();

        // Assert
        expect(controller.usesTiles, isFalse);
        expect(tiles.pinCalls, isEmpty);
        expect(tiles.clusterCalls, isEmpty);
        expect(service.areaCalls, hasLength(1));
      },
    );
  });

  group('The file saved with the app (D72)', () {
    late FakeMapTileService file;
    late Completer<void> server;

    List<String?> names() =>
        controller.restaurants.map((restaurant) => restaurant.name).toList();

    setUp(() {
      // The file knows a restaurant that has since been removed, and not
      // the server's new one.
      file = FakeMapTileService(
        heldPins: <TilePin>[
          samplePin('place_1', name: 'Grill', score: 8.6),
          samplePin('place_old', name: 'Removed', score: 5),
          samplePin('place_4', name: 'Sushi', score: 6.4, latitude: 32.085),
        ],
        heldClusters: const <MapCluster>[
          MapCluster(cell: 'sv8wr', count: 2, latitude: 32, longitude: 34.78),
        ],
      );
      server = Completer<void>();
      tiles = FakeMapTileService(
        heldPins: <TilePin>[
          samplePin('place_1', name: 'Grill', score: 8.6),
          samplePin('place_new', name: 'Added', score: 7),
          samplePin('place_4', name: 'Sushi', score: 6.4, latitude: 32.085),
        ],
      )..gate = server.future;
      controller = RestaurantMapController(
        service,
        FakeSettingsStore(),
        FakeLocationService(),
        repository,
        debounce: Duration.zero,
        tiles: tiles,
        savedTiles: file,
      );
    });

    test("shows at once, until the server's answer replaces it", () async {
      // Act
      controller.setArea(_streets, zoom: 15);
      await _settle();

      // Assert
      expect(controller.phase, MapPhase.loading);
      expect(names(), ['Grill', 'Sushi', 'Removed']);

      // Act
      server.complete();
      await _settle();

      // Assert
      expect(controller.phase, MapPhase.ready);
      expect(names(), ['Grill', 'Added', 'Sushi']);
      expect(controller.showsSaved, isFalse);
    });

    test('stays when the server cannot be reached, with the reason', () async {
      // Arrange
      tiles.failAll = const MapTileFailed(
        MapTileFailureReason.backendUnreachable,
      );
      server.complete();

      // Act
      controller.setArea(_streets, zoom: 15);
      await _settle();

      // Assert
      expect(names(), ['Grill', 'Sushi', 'Removed']);
      expect(controller.phase, MapPhase.failed);
      expect(controller.failure, RestaurantMapFailureReason.backendUnreachable);
      expect(controller.showsSaved, isTrue);
    });

    test('stays only for the cells the server did not answer', () async {
      // Arrange
      tiles.failures['sv8wx'] = const MapTileFailed(
        MapTileFailureReason.timeout,
      );
      server.complete();

      // Act
      controller.setArea(_streets, zoom: 15);
      await _settle();

      // Assert
      expect(names(), ['Grill', 'Added', 'Sushi']);
      expect(controller.showsSaved, isTrue);
    });

    test('never comes back for a cell the server answered', () async {
      // Arrange
      server.complete();
      controller.setArea(_streets, zoom: 15);
      await _settle();
      tiles.failAll = const MapTileFailed(MapTileFailureReason.timeout);

      // Act
      await controller.retry();

      // Assert
      expect(names(), ['Grill', 'Added', 'Sushi']);
    });

    test('shows its counts when zoomed out', () async {
      // Act
      controller.setArea(_streets, zoom: 11);
      await _settle();

      // Assert
      expect(controller.showsClusters, isTrue);
      expect(controller.clusterTotal, 2);
    });

    test(
      'with nothing in it, the map waits for the server as before',
      () async {
        // Arrange
        file
          ..heldPins = const <TilePin>[]
          ..failAll = const MapTileFailed(MapTileFailureReason.badResponse);
        tiles.failAll = const MapTileFailed(MapTileFailureReason.timeout);

        // Act
        controller.setArea(_streets, zoom: 15);
        await _settle();
        expect(names(), isEmpty);
        server.complete();
        await _settle();

        // Assert
        expect(controller.failure, RestaurantMapFailureReason.timeout);
        expect(controller.showsSaved, isFalse);
      },
    );
  });

  group('From the bubbles to the restaurants (issue #782)', () {
    test('moves to them and reads their pins at once', () async {
      // Arrange
      const region = MapArea(west: 34.3, south: 31.7, east: 35.2, north: 32.5);
      controller.setArea(region, zoom: 9);
      await _settle();
      expect(controller.clusterTotal, 4);
      expect(controller.viewpoint?.zoom, 9);
      final moves = controller.moveGeneration;

      // Act
      controller.showRestaurants();
      await _settle();

      // Assert
      expect(controller.showsClusters, isFalse);
      expect(controller.moveGeneration, moves + 1);
      expect(controller.viewpoint!.zoom, greaterThan(mapClusterMaxZoom));
      expect(controller.viewpoint!.centre.longitude, closeTo(34.78, 0.01));
      expect(controller.restaurants.map((r) => r.name), contains('Grill'));
    });

    test('stays where it is with no bubble to go to', () async {
      // Arrange
      controller.setArea(_streets, zoom: 15);
      await _settle();
      final moves = controller.moveGeneration;
      final viewpoint = controller.viewpoint;

      // Act
      controller.showRestaurants();

      // Assert
      expect(controller.moveGeneration, moves);
      expect(controller.viewpoint, viewpoint);
    });

    test('remembers where the map was left', () async {
      // Act
      controller.setArea(_streets, zoom: 15);

      // Assert
      final viewpoint = controller.viewpoint!;
      expect(viewpoint.zoom, 15);
      expect(viewpoint.centre.latitude, closeTo(32.08, 0.0001));
      expect(viewpoint.centre.longitude, closeTo(34.78, 1e-9));
      expect(controller.moveGeneration, 0);
    });
  });

  test('a place chosen from the List fills it, with no map to ask', () async {
    // Arrange: a phone showing the List has no map to report its area.
    controller.setArea(
      const MapArea(west: 34.95, south: 32.75, east: 35.05, north: 32.85),
      zoom: 14,
    );
    await _settle();
    expect(controller.restaurants.map((r) => r.name), isNot(contains('Grill')));
    controller.setView(MapView.list);

    // Act
    await controller.choosePlace(knownPlaceById('tel-aviv')!);
    await _settle();

    // Assert
    expect(controller.restaurants.map((r) => r.name), contains('Grill'));
  });

  group('A menu judged on this device (issue #779)', () {
    const vegan = <DietProfile>{DietProfile.vegan};
    late FakeMenuFactsService facts;

    /// The stored menu of `place_1`, as opening it from its pin keeps it.
    Menu keptMenu({MenuSource source = MenuSource.scan}) => Menu(
      venueRef: VenueRef(source: source, platformId: 'place/1'),
      currency: 'ILS',
      fetchedAt: DateTime.utc(2026, 12),
      categories: <MenuCategory>[
        MenuCategory(
          id: 'c',
          name: 'עיקריות',
          dishes: <Dish>[
            for (final id in ['a', 'b'])
              Dish(
                id: id,
                name: 'מנה $id',
                description: '',
                price: 0,
                options: const <DishOption>[],
              ),
          ],
        ),
      ],
    );

    int? percentOf(String name) => controller.restaurants
        .firstWhere((restaurant) => restaurant.name == name)
        .fit
        ?.countsFor(controller.preferences)
        .percent;

    setUp(() async {
      controller.dispose();
      facts = FakeMenuFactsService(
        MenuFactsRead(
          menuFacts({
            'a': dishFacts(),
            'b': dishFacts(groups: {FactGroup.meat: FactRole.core}),
          }),
        ),
      );
      tiles.heldPins = <TilePin>[
        samplePin('place_1', name: 'Grill'),
        TilePin(
          id: 'place_2',
          name: 'Pasta',
          latitude: 32.08,
          longitude: 34.78,
          green: 0,
          source: PinSource.scan,
          fit: fitOf(vegan, suitable: 1, notSuitable: 4),
        ),
      ];
      controller =
          RestaurantMapController(
              service,
              FakeSettingsStore(),
              FakeLocationService(),
              repository,
              debounce: Duration.zero,
              tiles: tiles,
              facts: facts,
            )
            ..judgeBy(vegan)
            ..setArea(_streets, zoom: 15);
      await _settle();
    });

    test('shows on its pin once it is, with no request', () async {
      // Arrange
      expect(percentOf('Grill'), isNull);
      expect(controller.restaurants.first.name, 'Pasta');
      controller.select(controller.restaurants.last);
      final asked = tiles.pinCalls.length;

      // Act
      repository.seedCache(CachedMenu(menu: keptMenu()));
      await controller.refreshJudgedHere();

      // Assert: its number, its place in the order, and the open card.
      expect(percentOf('Grill'), 50);
      expect(controller.restaurants.first.name, 'Grill');
      expect(controller.selected?.fit?.countsFor(vegan).suitable, 1);
      expect(facts.calls.map((call) => call.consentGiven), everyElement(false));
      expect(tiles.pinCalls, hasLength(asked));
      expect(service.reads, isEmpty);
    });

    test("is shown over the server's own tally, and under either source the "
        "place's menu is kept by", () async {
      // Arrange
      final menu = keptMenu(source: MenuSource.website);
      repository.seedCache(
        CachedMenu(
          menu: Menu(
            venueRef: const VenueRef(
              source: MenuSource.website,
              platformId: 'place/2',
            ),
            currency: menu.currency,
            fetchedAt: menu.fetchedAt,
            categories: menu.categories,
          ),
        ),
      );
      expect(percentOf('Pasta'), 20);

      // Act
      await controller.refreshJudgedHere();

      // Assert
      expect(percentOf('Pasta'), 50);
    });

    test('follows a change of preferences, and is there in the next '
        'area read', () async {
      // Arrange
      repository.seedCache(CachedMenu(menu: keptMenu()));
      await controller.refreshJudgedHere();

      // Act
      controller.judgeBy({DietProfile.dairyFree});

      // Assert
      expect(percentOf('Grill'), 100);

      // Act
      controller.setArea(_nextStreets, zoom: 15);
      await _settle();
      controller.setArea(_streets, zoom: 15);
      await _settle();

      // Assert
      expect(percentOf('Grill'), 100);
    });

    test('the open card follows a change back to keto alone', () async {
      // Arrange
      repository.seedCache(CachedMenu(menu: keptMenu()));
      await controller.refreshJudgedHere();
      controller.select(
        controller.restaurants.firstWhere((r) => r.name == 'Grill'),
      );

      // Act
      controller.judgeBy({DietProfile.keto});

      // Assert
      expect(controller.selected, isNotNull);
      expect(
        controller.selected,
        same(controller.restaurants.firstWhere((r) => r.name == 'Grill')),
      );
    });

    test('is not read under keto alone, and is once another preference '
        'is chosen', () async {
      // Arrange
      repository.seedCache(CachedMenu(menu: keptMenu()));
      controller.judgeBy({DietProfile.keto});
      await _settle();
      facts.calls.clear();

      // Act
      await controller.refreshJudgedHere();

      // Assert
      expect(facts.calls, isEmpty);
      expect(controller.restaurants.first.score, 7.5);

      // Act
      controller.judgeBy(vegan);
      await _settle();

      // Assert
      expect(percentOf('Grill'), 50);
    });
  });
}
