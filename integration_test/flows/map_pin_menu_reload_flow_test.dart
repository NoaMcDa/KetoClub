// Flow test (FLOW_TEST_CONVENTIONS.md; issue #737, architecture.md D44,
// D46, D48): a diner opens a scanned restaurant's menu from its map pin,
// then reloads the page.
//
// Such a menu is addressed by its place's store key, `place/osm:node/42`,
// and the browser's address bar holds the route decoded once:
// `/venue/scan/place/osm:node/42`. A reload, a bookmark or a link copied
// from the address bar starts the app at exactly that address, so the flow
// does the same and expects the same menu, named the same, never the
// not-found page. The menu repository is the real `CachedMenuRepository`
// over an in-memory cache, where the map's card keeps the stored menu.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/app.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/screens/not_found_screen.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/utils/geohash.dart';
import 'package:ketoclub/widgets/map_cluster_bubble.dart';
import 'package:ketoclub/widgets/map_pin.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The restaurant's name as the store keeps it.
const String _stored = 'Example grill';

/// A scanned restaurant's pin, as the tiles route answers it: keyed by an
/// OpenStreetMap node, whose id holds a slash of its own.
const TilePin _pin = TilePin(
  id: 'place_osm%3Anode%2F42',
  name: _stored,
  latitude: 32.075,
  longitude: 34.78,
  score: 8.6,
  green: 1,
  source: PinSource.scan,
);

/// The address the map opens the pin's menu by: its place's store key.
const VenueRef _pinRef = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/osm:node/42',
);

/// What the browser's address bar holds while that menu is open.
const String _address = '/venue/scan/place/osm:node/42';

/// The bubble counting the pin's cell.
const MapCluster _bubble = MapCluster(
  cell: 'sv8wr',
  count: 1,
  latitude: 32.075,
  longitude: 34.78,
);

/// The one dish on the stored menu.
const String _dishName = 'סטייק אנטריקוט';

/// The restaurant as the restaurants route's one-restaurant read answers:
/// a scanned menu, sent under its content fingerprint, with no name of
/// its own, and Keton's analysis.
RestaurantDetail _detail() => RestaurantDetail(
  restaurant: Restaurant(
    ref: _pinRef,
    name: _stored,
    latitude: _pin.latitude,
    longitude: _pin.longitude,
    score: 8.6,
    dishCount: 1,
    lastSeenAt: DateTime.utc(2026, 12),
  ),
  menu: Menu(
    venueRef: const VenueRef(source: MenuSource.scan, platformId: 'ab12cd'),
    currency: 'ILS',
    fetchedAt: DateTime.utc(2026, 12),
    categories: const <MenuCategory>[
      MenuCategory(
        id: 'mains',
        name: 'עיקריות',
        dishes: <Dish>[
          Dish(
            id: 'd1',
            name: _dishName,
            description: 'על הגריל',
            price: 0,
            options: <DishOption>[],
          ),
        ],
      ),
    ],
  ),
  analysis: MenuAnalysed(
    dishes: const <AnalysedDish>[
      AnalysedDish(
        dishId: 'd1',
        name: _dishName,
        verdict: DishVerdict.orderAsIs,
        why: 'Protein from the grill.',
      ),
    ],
    unclassified: const <String>[],
    engine: const ModelEngine(model: 'keton', version: '1'),
    analysedAt: DateTime.utc(2026, 12),
    schemaVersion: MenuAnalysed.currentSchemaVersion,
  ),
);

/// A [MapTileService] over the one pin and its bubble. Kept in this file:
/// a flow's imports must be same-directory or `package:`.
final class _FlowFakeMapTileService implements MapTileService {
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

/// Lets a camera move rest and its read arrive.
Future<void> _rest(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

/// The name of the route the menu screen sits on.
String _menuRouteName(WidgetTester tester) =>
    ModalRoute.of(tester.element(find.byType(MenuScreen)))!.settings.name!;

/// Starts the app afresh at [address] over the same [fakes], as a browser
/// does on a reload or on a link opened in a new tab.
Future<void> _reloadAt(
  WidgetTester tester,
  FakeAppDependencies fakes,
  String address,
) async {
  tester.binding.platformDispatcher.defaultRouteNameTestValue = address;
  addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
  await tester.pumpWidget(
    KetoClubApp(key: UniqueKey(), dependencies: fakes.dependencies),
  );
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map pin menu reload flow', () {
    testWidgets("user reloads a scanned restaurant's menu opened from its pin "
        'and sees the same menu, named the same, not "Page not found"', (
      tester,
    ) async {
      // Setup: the store holds the restaurant; the device's repository is
      // the real one, over a cache the map's card writes into.
      final fakes = FakeAppDependencies()
        ..backendConfigured = true
        ..restaurantMapService = FlowFakeRestaurantMapService(
          restaurants: const <Restaurant>[],
          details: <VenueRef, RestaurantDetail>{_pinRef: _detail()},
        )
        ..mapTileService = _FlowFakeMapTileService();
      fakes.repositoryOverride = CachedMenuRepository(
        adapters: flowUnreadPlatformAdapters,
        cache: FlowMemoryMenuCache(),
        clock: fakes.clock,
      );
      await pumpApp(tester, fakes);
      await _rest(tester);

      // Act: zoom in by the bubble, tap the pin, open its menu.
      await tester.tap(
        find.descendant(
          of: find.byType(MapClusterBubble),
          matching: find.text('${_bubble.count}'),
        ),
      );
      await _rest(tester);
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

      // Assert: the stored menu, under a route the browser shows with the
      // place's own slashes.
      expect(find.text(_dishName), findsWidgets);
      expect(Uri.decodeComponent(_menuRouteName(tester)), _address);

      // Act: reload the page at the address in the address bar.
      await _reloadAt(tester, fakes, _address);

      // Assert: the same menu under the same name, not "Page not found",
      // under the address the app writes.
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(tester.widget<MenuScreen>(find.byType(MenuScreen)).ref, _pinRef);
      expect(find.text(_dishName), findsWidgets);
      expect(tester.widget<Text>(find.byKey(menuHeaderTitleKey)).data, _stored);
      expect(find.textContaining('place/'), findsNothing);
      expect(Uri.decodeComponent(_menuRouteName(tester)), _address);

      // Act: the browser's Back.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Assert: the map was under it.
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(MenuScreen), findsNothing);
    });
  });
}
