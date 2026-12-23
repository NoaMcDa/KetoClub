import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/utils/known_places.dart';
import 'package:ketoclub/utils/map_filters.dart';

import '../fakes/fake_location_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_restaurant_map_service.dart';
import '../fakes/fake_settings_store.dart';

/// Tel Aviv and around.
const MapArea _area = MapArea(west: 34.7, south: 32, east: 34.9, north: 32.2);

/// A box inside [_area].
const MapArea _inner = MapArea(
  west: 34.75,
  south: 32.05,
  east: 34.85,
  north: 32.15,
);

/// A box well away from [_area].
const MapArea _elsewhere = MapArea(
  west: 35,
  south: 32.7,
  east: 35.1,
  north: 32.9,
);

/// A menu for [ref] with one dish.
Menu _menu(VenueRef ref) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'mains',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: 'Steak',
          description: '',
          price: 98,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// An analysis of [_menu].
MenuAnalysed _analysis() => MenuAnalysed(
  dishes: const <AnalysedDish>[
    AnalysedDish(
      dishId: 'd1',
      name: 'Steak',
      verdict: DishVerdict.orderAsIs,
      why: 'Protein.',
    ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '1'),
  analysedAt: DateTime.utc(2026, 12),
);

/// Lets every pending timer and microtask run.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  late FakeRestaurantMapService service;
  late FakeSettingsStore settings;
  late FakeLocationService location;
  late FakeMenuRepository repository;
  late RestaurantMapController controller;

  RestaurantMapController build({AppSettings initial = const AppSettings()}) {
    settings = FakeSettingsStore(initial: initial);
    return controller = RestaurantMapController(
      service,
      settings,
      location,
      repository,
      debounce: Duration.zero,
    );
  }

  setUp(() {
    service = FakeRestaurantMapService(
      restaurants: <Restaurant>[
        sampleRestaurant('a', name: 'Example grill', score: 8.6),
        sampleRestaurant('b', name: 'Pasta place', score: 3.4, green: 0),
        sampleRestaurant('c', name: 'Sushi bar', score: 6.4, latitude: 32.15),
        sampleRestaurant('far', latitude: 32.8, longitude: 35.05),
      ],
    );
    location = FakeLocationService();
    repository = FakeMenuRepository();
    build();
  });

  tearDown(() => controller.dispose());

  group('Judged by the chosen preferences (D64)', () {
    const dairyFree = <DietProfile>{DietProfile.dairyFree};

    setUp(() async {
      service.queueArea(
        RestaurantsFound(<Restaurant>[
          sampleRestaurant('keto', name: 'Best for keto', score: 9),
          sampleRestaurant(
            'few',
            name: 'Few',
            score: 8,
            fit: fitOf(dairyFree, suitable: 2, notSuitable: 8),
          ),
          sampleRestaurant(
            'most',
            name: 'Most',
            score: 2,
            fit: fitOf(dairyFree, suitable: 7, notSuitable: 3),
          ),
        ]),
      );
      controller.setArea(_area);
      await _settle();
    });

    List<String> shown() => <String>[
      for (final restaurant in controller.visible) restaurant.ref.platformId,
    ];

    test('orders by what suits, the unjudged last, with no request', () {
      expect(controller.preferences, {DietProfile.keto});
      expect(shown(), ['keto', 'few', 'most']);
      final asked = service.areaCalls.length;

      controller.judgeBy(dairyFree);

      expect(shown(), ['most', 'few', 'keto']);
      expect(service.areaCalls, hasLength(asked));

      controller.judgeBy({DietProfile.keto});
      expect(shown(), ['keto', 'few', 'most']);
    });

    test('the filters follow, and those about keto are turned off', () {
      controller
        ..setFilters(const MapFilters(minScore: 7, radiusKm: 5))
        ..judgeBy(dairyFree);
      expect(controller.filters, const MapFilters(radiusKm: 5));

      controller.setFilters(const MapFilters(minFit: 60));
      expect(shown(), ['most']);
      expect(
        controller.restaurantsUnder(const MapFilters(fitsMeOnly: true)),
        hasLength(2),
      );
    });

    test('a card the change hides closes; the same choice says nothing', () {
      controller
        ..judgeBy(dairyFree)
        ..setFilters(const MapFilters(fitsMeOnly: true))
        ..select(controller.visible.first);
      var told = 0;
      controller
        ..addListener(() => told++)
        ..judgeBy({DietProfile.dairyFree});
      expect(told, 0);

      controller.judgeBy({DietProfile.vegan});
      expect(told, 1);
      expect(controller.selected, isNull);
      expect(shown(), isEmpty);
    });
  });

  group('RestaurantMapController (issue #653)', () {
    test('reads the restaurants in the area the map shows', () async {
      // Act
      controller.setArea(_area);
      await _settle();

      // Assert
      expect(controller.phase, MapPhase.ready);
      expect(controller.restaurants.map((r) => r.ref.platformId), [
        'a',
        'b',
        'c',
      ]);
      expect(service.areaCalls.single.area, _area);
      expect(service.areaCalls.single.offset, 0);
    });

    test('settles on the last area of a quick run of moves', () async {
      // Arrange
      controller.dispose();
      build();
      final slow = RestaurantMapController(
        service,
        settings,
        location,
        repository,
        debounce: const Duration(milliseconds: 20),
      );
      addTearDown(slow.dispose);

      // Act
      slow.setArea(_elsewhere);
      expect(service.areaCalls, isEmpty);
      slow.setArea(_area);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      // Assert
      expect(service.areaCalls.map((c) => c.area), [_area]);
    });

    test('does not read again for an area inside a complete read', () async {
      // Arrange
      controller.setArea(_area);
      await _settle();

      // Act
      controller.setArea(_inner);
      await _settle();

      // Assert
      expect(service.areaCalls, hasLength(1));
    });

    test('reads again for an area outside the last one', () async {
      // Arrange
      controller.setArea(_area);
      await _settle();

      // Act
      controller.setArea(_elsewhere);
      await _settle();

      // Assert
      expect(service.areaCalls, hasLength(2));
      expect(controller.restaurants.single.ref.platformId, 'far');
    });

    test('follows next offsets, and stops after three pages', () async {
      // Arrange
      for (var page = 0; page < mapMaxPages; page++) {
        service.queueArea(
          RestaurantsFound(<Restaurant>[
            sampleRestaurant('p$page'),
          ], nextOffset: (page + 1) * 200),
        );
      }

      // Act
      controller.setArea(_area);
      await _settle();

      // Assert
      expect(service.areaCalls.map((c) => c.offset), [0, 200, 400]);
      expect(controller.restaurants, hasLength(3));
      expect(controller.truncated, isTrue);

      // Act: a truncated read is read again, even inside it.
      controller.setArea(_inner);
      await _settle();

      // Assert
      expect(service.areaCalls, hasLength(4));
      expect(controller.truncated, isFalse);
    });

    test('a failed read keeps its reason, and retry reads again', () async {
      // Arrange
      service.queueArea(
        const RestaurantMapFailed(RestaurantMapFailureReason.timeout),
      );

      // Act
      controller.setArea(_area);
      await _settle();

      // Assert
      expect(controller.phase, MapPhase.failed);
      expect(controller.failure, RestaurantMapFailureReason.timeout);

      // Act
      await controller.retry();

      // Assert
      expect(controller.phase, MapPhase.ready);
      expect(controller.failure, isNull);
      expect(controller.restaurants, hasLength(3));
    });

    test('retry with no area yet does nothing', () async {
      // Act
      await controller.retry();

      // Assert
      expect(service.areaCalls, isEmpty);
      expect(controller.phase, MapPhase.idle);
    });

    test('a read overtaken by another is dropped', () async {
      // Arrange
      final gate = Completer<void>();
      service.gate = gate.future;
      controller.setArea(_elsewhere);
      await _settle();
      service.gate = null;

      // Act: a second read finishes first; then the first one answers.
      await controller.retry();
      controller.setArea(_area);
      await _settle();
      gate.complete();
      await _settle();

      // Assert
      expect(controller.restaurants.map((r) => r.ref.platformId), [
        'a',
        'b',
        'c',
      ]);
    });

    test('with no backend sends nothing', () async {
      // Arrange
      controller.dispose();
      service = FakeRestaurantMapService(isConfigured: false);
      build();

      // Act
      controller.setArea(_area);
      await _settle();

      // Assert
      expect(controller.isConfigured, isFalse);
      expect(service.areaCalls, isEmpty);
      expect(controller.phase, MapPhase.idle);
    });
  });

  group('filters, search and selection (issue #654)', () {
    setUp(() async {
      controller.setArea(_area);
      await _settle();
    });

    test('a score floor hides the lower scores', () {
      // Act
      controller.setFilters(const MapFilters(minScore: 7));

      // Assert
      expect(controller.visible.map((r) => r.ref.platformId), ['a']);
      expect(controller.restaurantsUnder(MapFilters.none), hasLength(3));
    });

    test('order-as-is hides a place with no green dish', () {
      // Act
      controller.setFilters(const MapFilters(orderAsIsOnly: true));

      // Assert
      expect(controller.visible.map((r) => r.ref.platformId), ['a', 'c']);
    });

    test('the search matches every word against name, city and address', () {
      // Act
      controller.setQuery('grill tel');

      // Assert
      expect(controller.visible.map((r) => r.ref.platformId), ['a']);

      // Act
      controller.setQuery('  ');

      // Assert
      expect(controller.visible, hasLength(3));
    });

    test('a filter that hides the selected place drops the card', () {
      // Arrange
      controller.select(controller.restaurants[1]);
      expect(controller.selected, isNotNull);

      // Act
      controller.setFilters(const MapFilters(minScore: 5));

      // Assert
      expect(controller.selected, isNull);
    });

    test('a filter that keeps the selected place keeps the card', () {
      // Arrange
      final grill = controller.restaurants.first;
      // Act
      controller
        ..select(grill)
        ..setQuery('grill')
        ..resetFilters();

      // Assert
      expect(controller.selected, grill);
    });

    test('a new read keeps the selection while the place is in it', () async {
      // Arrange
      final grill = controller.restaurants.first;
      controller.select(grill);

      // Act
      await controller.retry();

      // Assert
      expect(controller.selected?.ref, grill.ref);

      // Act
      controller.setArea(_elsewhere);
      await _settle();

      // Assert
      expect(controller.selected, isNull);
    });

    test('switches between the map and the list', () {
      // Act
      var notified = 0;
      controller
        ..addListener(() => notified++)
        ..setView(MapView.list)
        ..setView(MapView.list);

      // Assert
      expect(controller.view, MapView.list);
      expect(notified, 1);
    });
  });

  group('where the map looks (D26, D28 on the map)', () {
    test('load restores a saved city and moves the map', () async {
      // Arrange
      controller.dispose();
      build(initial: const AppSettings(discoveryPlaceId: 'haifa'));

      // Act
      await controller.load();
      await controller.load();

      // Assert
      final haifa = knownPlaceById('haifa')!;
      expect(controller.chosenPlace, haifa);
      expect(controller.point, (
        latitude: haifa.latitude,
        longitude: haifa.longitude,
      ));
      expect(controller.moveGeneration, 1);
    });

    test('load restores a saved street', () async {
      // Arrange
      controller.dispose();
      const street = StreetPlace(
        label: 'Herzl 10',
        latitude: 32.06,
        longitude: 34.77,
      );
      build(initial: const AppSettings(discoveryStreet: street));

      // Act
      await controller.load();

      // Assert
      expect(controller.chosenStreet, street);
      expect(controller.point, (latitude: 32.06, longitude: 34.77));
    });

    test('load with nothing saved leaves the map where it is', () async {
      // Act
      await controller.load();

      // Assert
      expect(controller.point, isNull);
      expect(controller.moveGeneration, 0);
    });

    test('locate moves to the device and clears a saved city', () async {
      // Arrange
      controller.dispose();
      build(initial: const AppSettings(discoveryPlaceId: 'haifa'));
      await controller.load();

      // Act
      final result = await controller.locate();

      // Assert
      expect(result, isA<LocationFound>());
      expect(controller.isDevicePosition, isTrue);
      expect(controller.chosenPlace, isNull);
      expect(controller.point?.latitude, 32.0809);
      expect(controller.isLocating, isFalse);
      expect((await settings.read()).discoveryPlaceId, isNull);
    });

    test('a refused locate keeps the map where it was', () async {
      // Arrange
      location.result = const LocationDenied(permanently: false);

      // Act
      final result = await controller.locate();

      // Assert
      expect(result, isA<LocationDenied>());
      expect(controller.locationOutcome, result);
      expect(controller.point, isNull);
      expect(settings.writeCallCount, 0);
    });

    test('choosing a city saves it, and a street replaces it', () async {
      // Arrange
      final haifa = knownPlaceById('haifa')!;
      const street = StreetPlace(
        label: 'Herzl 10',
        latitude: 32.06,
        longitude: 34.77,
      );

      // Act
      await controller.choosePlace(haifa);

      // Assert
      expect(controller.chosenPlace, haifa);
      expect((await settings.read()).discoveryPlaceId, 'haifa');

      // Act
      await controller.chooseStreet(street);

      // Assert
      final saved = await settings.read();
      expect(controller.chosenStreet, street);
      expect(controller.chosenPlace, isNull);
      expect(saved.discoveryPlaceId, isNull);
      expect(saved.discoveryStreet, street);
      expect(controller.moveGeneration, 2);
    });

    test('measures the distance from the point', () async {
      // Arrange
      final grill = sampleRestaurant('a', latitude: 32.01, longitude: 34.8);
      expect(controller.distanceKmTo(grill), isNull);

      // Act
      await controller.chooseStreet(
        const StreetPlace(label: 'Here', latitude: 32, longitude: 34.8),
      );

      // Assert
      expect(controller.distanceKmTo(grill), closeTo(1.11, 0.01));
    });
  });

  group('opening the menu (issue #661)', () {
    test('keeps the stored menu and its analysis in the cache', () async {
      // Arrange
      final grill = sampleRestaurant('a');
      service.details[grill.ref] = RestaurantDetail(
        restaurant: grill,
        menu: _menu(grill.ref),
        analysis: _analysis(),
      );

      // Act
      final result = await controller.prepareMenu(grill);

      // Assert
      expect(result, isA<MenuReady>());
      final kept = await repository.cached(grill.ref);
      expect(kept?.menu, _menu(grill.ref));
      expect(kept?.analysis, _analysis());
      expect(repository.restoreCalls.single.pinned, isFalse);
    });

    test('a menu the device holds is opened with no read', () async {
      // Arrange
      final grill = sampleRestaurant('a');
      repository.seedCache(CachedMenu(menu: _menu(grill.ref)));

      // Act
      final result = await controller.prepareMenu(grill);

      // Assert
      expect(result, isA<MenuReady>());
      expect(service.reads, isEmpty);
      expect(repository.restoreCalls, isEmpty);
    });

    test('a stored menu sent under another reference is kept under the '
        "restaurant's own", () async {
      // Arrange
      final grill = sampleRestaurant('a');
      const other = VenueRef(source: MenuSource.scan, platformId: 'other');
      service.details[grill.ref] = RestaurantDetail(
        restaurant: grill,
        menu: _menu(other),
        analysis: null,
      );

      // Act
      await controller.prepareMenu(grill);

      // Assert
      expect((await repository.cached(grill.ref))?.menu.venueRef, grill.ref);
    });

    test(
      'a failed read, or a menu that did not read, is unavailable',
      () async {
        // Arrange
        final grill = sampleRestaurant('a');
        final bare = sampleRestaurant('b');
        service.details[bare.ref] = RestaurantDetail(
          restaurant: bare,
          menu: null,
          analysis: null,
        );

        // Act
        final missing = await controller.prepareMenu(grill);
        final unread = await controller.prepareMenu(bare);

        // Assert
        expect(
          (missing as MenuUnavailable).reason,
          RestaurantMapFailureReason.notFound,
        );
        expect(
          (unread as MenuUnavailable).reason,
          RestaurantMapFailureReason.badResponse,
        );
        expect(repository.restoreCalls, isEmpty);
      },
    );
  });
}
