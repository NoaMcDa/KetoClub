import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/stored_menu_adapter.dart';
import 'package:ketoclub/services/menu/unread_platform_adapter.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';

import '../../fakes/fake_clock.dart';
import '../../fakes/fake_connectivity.dart';
import '../../fakes/fake_menu_cache.dart';
import '../../fakes/fake_platform_menu_adapter.dart';
import '../../fakes/fake_restaurant_map_service.dart';
import 'platform_menu_adapter_contract.dart';

/// A seeded restaurant's website menu, opened from its pin (D48, D49).
const VenueRef _website = VenueRef(
  source: MenuSource.website,
  platformId: 'place/overture:0b5e1c',
);

/// A scanned restaurant's menu, opened from its pin.
const VenueRef _scan = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/osm:node/42',
);

/// A website menu the user pasted: its reference is the site's address.
const VenueRef _site = VenueRef(
  source: MenuSource.website,
  platformId: 'https://example-grill.co.il/menu',
);

/// A pasted menu: its reference is its content's fingerprint.
const VenueRef _pasted = VenueRef(
  source: MenuSource.scan,
  platformId: 'ab12cd',
);

/// "Now" for the repository's freshness rule.
final DateTime _now = DateTime.utc(2026, 12, 16, 12);

/// A menu of one dish named [dish], addressed [ref], read at [fetchedAt].
Menu _menu(
  VenueRef ref, {
  String dish = 'סטייק אנטריקוט',
  DateTime? fetchedAt,
  String? venueName,
}) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: fetchedAt ?? DateTime.utc(2026, 12, 2),
  venueName: venueName,
  categories: <MenuCategory>[
    MenuCategory(
      id: 'mains',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: dish,
          description: '',
          price: 0,
          options: const <DishOption>[],
        ),
      ],
    ),
  ],
);

/// Keton's analysis of the one dish.
MenuAnalysed _analysis() => MenuAnalysed(
  dishes: const <AnalysedDish>[
    AnalysedDish(
      dishId: 'd1',
      name: 'סטייק אנטריקוט',
      verdict: DishVerdict.orderAsIs,
      why: 'Protein from the grill.',
    ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '1'),
  analysedAt: DateTime.utc(2026, 12),
  schemaVersion: MenuAnalysed.currentSchemaVersion,
);

/// The restaurant read's answer for [ref]: [menu] (sent under its own
/// reference) and [analysis].
RestaurantDetail _detail(
  VenueRef ref, {
  required Menu? menu,
  MenuAnalysed? analysis,
}) => RestaurantDetail(
  restaurant: sampleRestaurant(
    ref.platformId,
    name: 'Example grill',
    source: ref.source,
  ),
  menu: menu,
  analysis: analysis,
);

void main() {
  runPlatformMenuAdapterContract(
    'StoredMenuAdapter (website)',
    () => StoredMenuAdapter(MenuSource.website, FakeRestaurantMapService()),
    refItHandles: _website,
    refItRejects: _site,
  );

  runPlatformMenuAdapterContract(
    'StoredMenuAdapter (scan)',
    () => StoredMenuAdapter(MenuSource.scan, FakeRestaurantMapService()),
    refItHandles: _scan,
    refItRejects: _pasted,
  );

  group('StoredMenuAdapter (issues #736, #738)', () {
    test('handles only a place-keyed menu of its own source', () {
      // Arrange
      final restaurants = FakeRestaurantMapService();
      final adapters = storedMenuAdapters(restaurants);

      // Assert: one per store source, each of its source's place keys.
      expect(adapters.map((adapter) => adapter.source), <MenuSource>[
        MenuSource.scan,
        MenuSource.website,
      ]);
      final scan = adapters.first;
      final website = adapters.last;
      expect(scan.canHandle(_scan), isTrue);
      expect(scan.canHandle(_website), isFalse);
      expect(scan.canHandle(_pasted), isFalse);
      expect(website.canHandle(_website), isTrue);
      expect(website.canHandle(_scan), isFalse);
      expect(website.canHandle(_site), isFalse);
      expect(
        website.canHandle(
          const VenueRef(source: MenuSource.wolt, platformId: 'place/x'),
        ),
        isFalse,
      );
    });

    test('a reference it does not handle is unsupported, and nothing is '
        'read', () async {
      // Arrange
      final restaurants = FakeRestaurantMapService();
      final adapter = StoredMenuAdapter(MenuSource.website, restaurants);

      // Act
      final result = await adapter.fetch(_site);

      // Assert
      expect(
        result,
        const MenuFetchFailed(reason: MenuFetchFailureReason.unsupportedSource),
      );
      expect(restaurants.reads, isEmpty);
    });

    test('reads the stored menu by its place key and answers it under that '
        'key, with the stored analysis', () async {
      // Arrange: the store sent the menu under the website's own address.
      final restaurants = FakeRestaurantMapService();
      final analysis = _analysis();
      restaurants.details[_website] = _detail(
        _website,
        menu: _menu(_site),
        analysis: analysis,
      );
      final adapter = StoredMenuAdapter(MenuSource.website, restaurants);

      // Act
      final result = await adapter.fetch(_website);

      // Assert: the reading's own time is kept.
      expect(restaurants.reads, [_website]);
      expect(result, isA<MenuFetched>());
      final fetched = result as MenuFetched;
      expect(fetched.menu.venueRef, _website);
      expect(fetched.menu.fetchedAt, DateTime.utc(2026, 12, 2));
      expect(fetched.menu.categories, _menu(_site).categories);
      expect(fetched.analysis, analysis);
      expect(fetched.fromCache, isFalse);
      expect(fetched.staleReason, isNull);
    });

    test("answers the store's name for the restaurant beside the menu, "
        'which names it nothing (issue #738)', () async {
      // Arrange
      final restaurants = FakeRestaurantMapService();
      restaurants.details[_scan] = _detail(_scan, menu: _menu(_pasted));
      final adapter = StoredMenuAdapter(MenuSource.scan, restaurants);

      // Act
      final result = await adapter.fetch(_scan);

      // Assert: the menu stays as stored; the name rides beside it.
      expect((result as MenuFetched).storedName, 'Example grill');
      expect(result.menu.venueName, isNull);
    });

    test('a restaurant the store keeps with no name gives none', () async {
      // Arrange
      final restaurants = FakeRestaurantMapService();
      final stored = _detail(_website, menu: _menu(_site));
      restaurants.details[_website] = RestaurantDetail(
        restaurant: Restaurant(
          ref: _website,
          latitude: stored.restaurant.latitude,
          longitude: stored.restaurant.longitude,
          dishCount: 1,
          lastSeenAt: stored.restaurant.lastSeenAt,
        ),
        menu: stored.menu,
        analysis: null,
      );
      final adapter = StoredMenuAdapter(MenuSource.website, restaurants);

      // Act
      final result = await adapter.fetch(_website);

      // Assert
      expect((result as MenuFetched).storedName, isNull);
    });

    test('a stored menu with no analysis answers none', () async {
      // Arrange
      final restaurants = FakeRestaurantMapService();
      restaurants.details[_scan] = _detail(_scan, menu: _menu(_pasted));
      final adapter = StoredMenuAdapter(MenuSource.scan, restaurants);

      // Act
      final result = await adapter.fetch(_scan);

      // Assert
      expect((result as MenuFetched).analysis, isNull);
      expect(result.menu.venueRef, _scan);
    });

    test(
      'a stored menu this build cannot read is placeMenuUnreadable',
      () async {
        // Arrange
        final restaurants = FakeRestaurantMapService();
        restaurants.details[_website] = _detail(_website, menu: null);
        final adapter = StoredMenuAdapter(MenuSource.website, restaurants);

        // Act
        final result = await adapter.fetch(_website);

        // Assert
        expect(
          result,
          const MenuFetchFailed(
            reason: MenuFetchFailureReason.placeMenuUnreadable,
          ),
        );
      },
    );

    const cases = <(RestaurantMapFailed, MenuFetchFailureReason, String)>[
      (
        RestaurantMapFailed(RestaurantMapFailureReason.notConfigured),
        MenuFetchFailureReason.placeMenuNoServer,
        'no backend in this build',
      ),
      (
        RestaurantMapFailed(
          RestaurantMapFailureReason.notFound,
          statusCode: 404,
        ),
        MenuFetchFailureReason.placeMenuNotFound,
        'no such restaurant in the store',
      ),
      (
        RestaurantMapFailed(RestaurantMapFailureReason.timeout),
        MenuFetchFailureReason.backendUnreachable,
        'a timeout',
      ),
      (
        RestaurantMapFailed(RestaurantMapFailureReason.backendUnreachable),
        MenuFetchFailureReason.backendUnreachable,
        'no answer',
      ),
      (
        RestaurantMapFailed(
          RestaurantMapFailureReason.rateLimited,
          statusCode: 429,
        ),
        MenuFetchFailureReason.backendRateLimited,
        "this install's budget",
      ),
      (
        RestaurantMapFailed(
          RestaurantMapFailureReason.badResponse,
          statusCode: 503,
        ),
        MenuFetchFailureReason.backendUnavailable,
        'a server error',
      ),
      (
        RestaurantMapFailed(
          RestaurantMapFailureReason.badResponse,
          statusCode: 422,
        ),
        MenuFetchFailureReason.placeMenuUnreadable,
        'a refused request',
      ),
      (
        RestaurantMapFailed(
          RestaurantMapFailureReason.badResponse,
          statusCode: 200,
        ),
        MenuFetchFailureReason.placeMenuUnreadable,
        'a body of another shape',
      ),
    ];
    for (final (failure, expected, what) in cases) {
      test('$what (${failure.reason.name}) is ${expected.name}', () async {
        // Arrange
        final restaurants = FakeRestaurantMapService()..readFailure = failure;
        final adapter = StoredMenuAdapter(
          MenuSource.website,
          restaurants,
          connectivity: FakeConnectivity(),
        );

        // Act
        final result = await adapter.fetch(_website);

        // Assert
        expect(
          result,
          MenuFetchFailed(reason: expected, statusCode: failure.statusCode),
        );
      });
    }

    for (final reason in <RestaurantMapFailureReason>[
      RestaurantMapFailureReason.timeout,
      RestaurantMapFailureReason.backendUnreachable,
    ]) {
      test('no answer (${reason.name}) on a device that looks offline is '
          'offline (issue #637)', () async {
        // Arrange
        final restaurants = FakeRestaurantMapService()
          ..readFailure = RestaurantMapFailed(reason);
        final adapter = StoredMenuAdapter(
          MenuSource.scan,
          restaurants,
          connectivity: FakeConnectivity(online: false),
        );

        // Act
        final result = await adapter.fetch(_scan);

        // Assert
        expect(
          result,
          const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
        );
      });
    }

    test('every restaurant read failure reads as its own menu reason', () {
      // Assert: a new read failure must be placed here deliberately; the
      // switch has no default.
      expect(RestaurantMapFailureReason.values, hasLength(6));
    });
  });

  group('behind the repository (issues #736, #738)', () {
    /// The repository `di.dart` builds: the stored-menu adapters first,
    /// then a website reader that must never see a place key.
    ({CachedMenuRepository repository, FakePlatformMenuAdapter website}) wired(
      FakeRestaurantMapService restaurants,
      FakeMenuCache cache,
    ) {
      final website = FakePlatformMenuAdapter(source: MenuSource.website);
      return (
        repository: CachedMenuRepository(
          adapters: <PlatformMenuAdapter>[
            ...storedMenuAdapters(restaurants),
            const UnreadPlatformAdapter(MenuSource.wolt),
            website,
          ],
          cache: cache,
          clock: FakeClock(_now),
        ),
        website: website,
      );
    }

    test('an expired website pin menu is read again from the store, not '
        'from a website', () async {
      // Arrange: the device's copy is days old; the store has a newer one.
      final cache = FakeMenuCache();
      await cache.write(
        CachedMenu(menu: _menu(_website, fetchedAt: DateTime.utc(2026, 12))),
      );
      final restaurants = FakeRestaurantMapService();
      final analysis = _analysis();
      restaurants.details[_website] = _detail(
        _website,
        menu: _menu(
          _site,
          dish: 'סלמון',
          fetchedAt: DateTime.utc(2026, 12, 15),
        ),
        analysis: analysis,
      );
      final (:repository, :website) = wired(restaurants, cache);

      // Act
      final result = await repository.load(_website);

      // Assert: the store's menu, fresh, kept with its analysis.
      expect(restaurants.reads, [_website]);
      expect(website.fetchCalls, isEmpty);
      final fetched = result as MenuFetched;
      expect(fetched.fromCache, isFalse);
      expect(fetched.staleReason, isNull);
      expect(fetched.menu.allDishes.single.name, 'סלמון');
      expect(fetched.analysis, analysis);
      final kept = await cache.read(_website);
      expect(kept!.menu.allDishes.single.name, 'סלמון');
      expect(kept.analysis, analysis);
    });

    test('an expired pin menu the store cannot give is shown as kept, with '
        "the store's own reason", () async {
      // Arrange
      final cache = FakeMenuCache();
      await cache.write(
        CachedMenu(menu: _menu(_website, fetchedAt: DateTime.utc(2026, 12))),
      );
      final restaurants = FakeRestaurantMapService()
        ..readFailure = const RestaurantMapFailed(
          RestaurantMapFailureReason.notFound,
        );
      final (:repository, :website) = wired(restaurants, cache);

      // Act
      final result = await repository.load(_website);

      // Assert: never unsupportedSource, the website reader's answer.
      expect(website.fetchCalls, isEmpty);
      expect(
        result,
        MenuFetched(
          menu: _menu(_website, fetchedAt: DateTime.utc(2026, 12)),
          fromCache: true,
          staleReason: MenuFetchFailureReason.placeMenuNotFound,
        ),
      );
    });

    for (final pin in <VenueRef>[_website, _scan]) {
      test('a ${pin.source.name} pin menu a device never opened (a shared '
          "link) is read from the store, named by the store's name, and "
          'kept (issue #738)', () async {
        // Arrange: nothing on the device.
        final cache = FakeMenuCache();
        final restaurants = FakeRestaurantMapService();
        final analysis = _analysis();
        restaurants.details[pin] = _detail(
          pin,
          menu: _menu(pin.source == MenuSource.scan ? _pasted : _site),
          analysis: analysis,
        );
        final (:repository, :website) = wired(restaurants, cache);

        // Act
        final result = await repository.load(pin);

        // Assert
        expect(restaurants.reads, [pin]);
        expect(website.fetchCalls, isEmpty);
        final fetched = result as MenuFetched;
        expect(fetched.fromCache, isFalse);
        expect(fetched.menu.venueRef, pin);
        expect(fetched.storedName, 'Example grill');
        expect(fetched.analysis, analysis);
        expect((await cache.read(pin))?.menu.venueRef, pin);
      });
    }

    const failures = <(RestaurantMapFailureReason, MenuFetchFailureReason)>[
      (
        RestaurantMapFailureReason.notConfigured,
        MenuFetchFailureReason.placeMenuNoServer,
      ),
      (
        RestaurantMapFailureReason.notFound,
        MenuFetchFailureReason.placeMenuNotFound,
      ),
    ];
    for (final (failure, expected) in failures) {
      test('a scanned pin menu a device never opened, when the store '
          'answers ${failure.name}, is ${expected.name}, never '
          '"no longer saved on this device" (issue #738)', () async {
        // Arrange
        final restaurants = FakeRestaurantMapService()
          ..readFailure = RestaurantMapFailed(failure);
        final (:repository, website: _) = wired(restaurants, FakeMenuCache());

        // Act
        final result = await repository.load(_scan);

        // Assert
        expect(result, MenuFetchFailed(reason: expected));
      });
    }

    test('a fresh pin menu is served from the device with no read', () async {
      // Arrange
      final cache = FakeMenuCache();
      await cache.write(CachedMenu(menu: _menu(_scan, fetchedAt: _now)));
      final restaurants = FakeRestaurantMapService();
      final (:repository, website: _) = wired(restaurants, cache);

      // Act
      final result = await repository.load(_scan);

      // Assert
      expect(restaurants.reads, isEmpty);
      expect((result as MenuFetched).fromCache, isTrue);
    });

    test("a refresh reads a scanned pin's menu again from the store, which "
        "a scan of the user's own never is", () async {
      // Arrange: both fresh on the device.
      final cache = FakeMenuCache();
      await cache.write(CachedMenu(menu: _menu(_scan, fetchedAt: _now)));
      await cache.write(CachedMenu(menu: _menu(_pasted, fetchedAt: _now)));
      final restaurants = FakeRestaurantMapService();
      restaurants.details[_scan] = _detail(
        _scan,
        menu: _menu(_pasted, dish: 'סלמון'),
      );
      final (:repository, website: _) = wired(restaurants, cache);

      // Act
      final pin = await repository.load(_scan, forceRefresh: true);
      final own = await repository.load(_pasted, forceRefresh: true);

      // Assert
      expect(restaurants.reads, [_scan]);
      expect((pin as MenuFetched).menu.allDishes.single.name, 'סלמון');
      expect((own as MenuFetched).fromCache, isTrue);
      expect(own.menu.allDishes.single.name, 'סטייק אנטריקוט');
    });

    test("an expired scanned pin's menu is read again too", () async {
      // Arrange: a scan the store kept a week ago.
      final cache = FakeMenuCache();
      await cache.write(
        CachedMenu(menu: _menu(_scan, fetchedAt: DateTime.utc(2026, 12, 9))),
      );
      final restaurants = FakeRestaurantMapService()
        ..readFailure = const RestaurantMapFailed(
          RestaurantMapFailureReason.backendUnreachable,
        );
      final (:repository, website: _) = wired(restaurants, cache);

      // Act
      final result = await repository.load(_scan);

      // Assert: asked, then served as kept, saying why.
      expect(restaurants.reads, [_scan]);
      expect((result as MenuFetched).fromCache, isTrue);
      expect(result.staleReason, MenuFetchFailureReason.backendUnreachable);
    });
  });
}
