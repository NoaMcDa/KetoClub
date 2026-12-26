// Flow test (FLOW_TEST_CONVENTIONS.md; issue #736, architecture.md D44,
// D46, D48, D49): a diner opens a seeded restaurant's menu from its map
// pin, when the copy the device kept from an earlier visit is days old.
//
// Such a menu is addressed by its place's store key (`place/<id>`), no
// website address, so it is read again from Komeet's shared store, never
// through the website reader, which could only say it cannot read that
// "site". When the store answers, its menu replaces the old one; when it
// cannot, the old one is shown with when it was kept and why, and Refresh
// reads the store again. The menu repository is the real
// `CachedMenuRepository` over the stored-menu adapters `di.dart` registers.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/stored_menu_adapter.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/utils/geohash.dart';
import 'package:ketoclub/widgets/map_pin.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The restaurant's name as the store keeps it.
const String _stored = 'Example grill';

/// A restaurant Komeet seeded from its own website (D49), as the tiles
/// route answers its pin: keyed by an Overture place.
const TilePin _pin = TilePin(
  id: 'place_overture%3A0b5e1c',
  name: _stored,
  latitude: 32.075,
  longitude: 34.78,
  score: 8.6,
  green: 1,
  source: PinSource.seed,
);

/// The address the map opens the pin's menu by: its place's store key.
const VenueRef _pinRef = VenueRef(
  source: MenuSource.website,
  platformId: 'place/overture:0b5e1c',
);

/// The bubble counting the pin's cell.
const MapCluster _bubble = MapCluster(
  cell: 'sv8wr',
  count: 1,
  latitude: 32.075,
  longitude: 34.78,
);

/// The dish on the copy the device kept from an earlier visit.
const String _oldDish = 'סטייק אנטריקוט';

/// The dish on the menu the store holds now.
const String _newDish = 'סלמון בגריל';

/// A one-dish menu at [ref] listing [dish], read at [fetchedAt].
Menu _menu(VenueRef ref, String dish, DateTime fetchedAt) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: fetchedAt,
  categories: <MenuCategory>[
    MenuCategory(
      id: 'mains',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: dish,
          description: 'על הגריל',
          price: 0,
          options: const <DishOption>[],
        ),
      ],
    ),
  ],
);

/// Keton's analysis of the one dish, named [dish].
MenuAnalysed _analysis(String dish) => MenuAnalysed(
  dishes: <AnalysedDish>[
    AnalysedDish(
      dishId: 'd1',
      name: dish,
      verdict: DishVerdict.orderAsIs,
      why: 'Protein from the grill.',
    ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '1'),
  analysedAt: DateTime.utc(2025, 12),
  schemaVersion: MenuAnalysed.currentSchemaVersion,
);

/// The copy the device kept: read ten days before the flow clock's "now",
/// so well past the device's 24 hours.
CachedMenu _kept() => CachedMenu(
  menu: _menu(_pinRef, _oldDish, DateTime.utc(2025, 12, 22)),
  analysis: _analysis(_oldDish),
);

/// The restaurant as the store answers it now: the menu sent under the
/// website's own address, read the day before "now".
RestaurantDetail _detail() => RestaurantDetail(
  restaurant: Restaurant(
    ref: _pinRef,
    name: _stored,
    latitude: _pin.latitude,
    longitude: _pin.longitude,
    score: 8.6,
    dishCount: 1,
    lastSeenAt: DateTime.utc(2025, 12, 31),
  ),
  menu: _menu(
    const VenueRef(
      source: MenuSource.website,
      platformId: 'https://example-grill.co.il/menu',
    ),
    _newDish,
    DateTime.utc(2025, 12, 31),
  ),
  analysis: _analysis(_newDish),
);

/// The store: answers the restaurant, or [failure] while it is set. Kept
/// in this file: a flow's imports must be same-directory or `package:`.
final class _Store implements RestaurantMapService {
  /// Why a read fails, or null when the store answers.
  RestaurantMapFailed? failure;

  /// Every reference read, in order.
  final List<VenueRef> reads = <VenueRef>[];

  @override
  bool get isConfigured => true;

  @override
  Future<RestaurantsResult> inArea(
    MapArea area, {
    int limit = restaurantsPageLimit,
    int offset = 0,
  }) async => const RestaurantsFound(<Restaurant>[]);

  @override
  Future<RestaurantResult> read(VenueRef ref) async {
    reads.add(ref);
    return failure ??
        (ref == _pinRef
            ? RestaurantRead(_detail())
            : const RestaurantMapFailed(RestaurantMapFailureReason.notFound));
  }
}

/// A [MapTileService] over the one pin and its bubble.
final class _Tiles implements MapTileService {
  @override
  bool get isConfigured => true;

  @override
  Future<PinTileResult> pins(String cell) async => PinTileRead(
    PinTile(
      cell: cell,
      pins: [if (geohashEncode(_pin.latitude, _pin.longitude, 5) == cell) _pin],
    ),
  );

  @override
  Future<ClusterTileResult> clusters(String cell) async => ClusterTileRead(
    ClusterTile(
      cell: cell,
      clusters: [if (_bubble.cell.startsWith(cell)) _bubble],
    ),
  );
}

/// Fakes wired as `di.dart` wires a build with a backend: the stored-menu
/// adapters first, over [store], and a cache holding [_kept], or nothing
/// without [kept].
Future<FakeAppDependencies> _wired(_Store store, {bool kept = true}) async {
  final cache = FlowMemoryMenuCache();
  if (kept) await cache.write(_kept());
  final fakes = FakeAppDependencies()
    ..backendConfigured = true
    ..restaurantMapService = store
    ..mapTileService = _Tiles();
  fakes.repositoryOverride = CachedMenuRepository(
    adapters: [...storedMenuAdapters(store), ...flowUnreadPlatformAdapters],
    cache: cache,
    clock: fakes.clock,
  );
  return fakes;
}

/// Lets a camera move rest and its read arrive.
Future<void> _rest(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

/// Taps the pin and opens its menu.
Future<void> _openPinMenu(WidgetTester tester) async {
  await tapAndSettle(
    tester,
    find.descendant(of: find.byType(MapPin), matching: find.text('8.6')),
  );
  await tapAndSettle(
    tester,
    find.descendant(
      of: find.byKey(ValueKey<String>('mapCard:${_pinRef.cacheKey}')),
      matching: find.text(_en.mapOpenMenu),
    ),
  );
}

/// The start of the "Showing the menu saved on {date}." line.
final String _keptLine = _en.cachedFrom('\u0000').split('\u0000').first;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map pin menu expired flow', () {
    testWidgets("user opens a seeded restaurant's menu whose kept copy is "
        "days old and sees the store's menu, never a website's failure", (
      tester,
    ) async {
      // Setup
      final store = _Store();
      final fakes = await _wired(store);
      await pumpApp(tester, fakes);
      await _rest(tester);

      // Act
      await _openPinMenu(tester);

      // Assert: the store was read once, by the menu, and its menu shows
      // with its own verdict, under the stored name; no line says the menu
      // could not be refreshed or that the "site" cannot be read.
      expect(find.byType(MenuScreen), findsOneWidget);
      expect(store.reads, [_pinRef]);
      expect(find.text(_newDish), findsWidgets);
      expect(find.text(_oldDish), findsNothing);
      expect(tester.widget<Text>(find.byKey(menuHeaderTitleKey)).data, _stored);
      expect(find.textContaining(_keptLine), findsNothing);
      expect(find.text(_en.fetchFailedUnsupportedSource), findsNothing);
      expect(find.textContaining('place/'), findsNothing);
      expect(fakes.classifier.calls, isEmpty);
    });

    testWidgets('user opens it for the first time and the store is read once, '
        'though its menu is a day old (#934)', (tester) async {
      // Setup: nothing kept, and a store menu past the device's 24 hours.
      final store = _Store();
      final fakes = await _wired(store, kept: false);
      await pumpApp(tester, fakes);
      await _rest(tester);

      // Act
      await _openPinMenu(tester);

      // Assert: one read, the store's menu and its own verdict.
      expect(find.byType(MenuScreen), findsOneWidget);
      expect(store.reads, [_pinRef]);
      expect(find.text(_newDish), findsWidgets);
      expect(tester.widget<Text>(find.byKey(menuHeaderTitleKey)).data, _stored);
      expect(find.textContaining(_keptLine), findsNothing);
      expect(fakes.classifier.calls, isEmpty);
    });

    testWidgets('user opens it while the store cannot answer, sees the kept '
        'copy with when and why, then refreshes it from the store', (
      tester,
    ) async {
      // Setup: the server cannot be reached.
      final store = _Store()
        ..failure = const RestaurantMapFailed(
          RestaurantMapFailureReason.backendUnreachable,
        );
      final fakes = await _wired(store);
      await pumpApp(tester, fakes);
      await _rest(tester);

      // Act
      await _openPinMenu(tester);

      // Assert: the kept dish, with when it was kept and the store's reason.
      expect(find.text(_oldDish), findsWidgets);
      expect(find.textContaining(_keptLine), findsOneWidget);
      expect(find.text(_en.fetchFailedBackendUnreachable), findsOneWidget);
      expect(find.text(_en.fetchFailedUnsupportedSource), findsNothing);

      // Act: the server is back; refresh.
      store.failure = null;
      await tapAndSettle(tester, find.byTooltip(_en.actionRefreshMenu));

      // Assert: the store's menu, and no line about a kept copy.
      expect(store.reads, [_pinRef, _pinRef]);
      expect(find.text(_newDish), findsWidgets);
      expect(find.text(_oldDish), findsNothing);
      expect(find.textContaining(_keptLine), findsNothing);
      expect(find.text(_en.fetchFailedBackendUnreachable), findsNothing);
    });
  });
}
