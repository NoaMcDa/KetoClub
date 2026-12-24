// Flow test (FLOW_TEST_CONVENTIONS.md; architecture.md D48, D100, issues
// #653, #649): the map reads its restaurants from the backend's tiles. A
// diner opens the app on the pins of central Tel Aviv, zooms out to its
// count bubbles, taps a bubble to zoom in to its pins, taps a pin and opens
// its stored menu; the List asks to zoom in while bubbles show; and an older
// backend with no tiles routes still shows its pins from the restaurants
// route.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/utils/geohash.dart';
import 'package:ketoclub/utils/map_cells.dart';
import 'package:ketoclub/widgets/map_cluster_bubble.dart';
import 'package:ketoclub/widgets/map_pin.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The grill's pin in central Tel Aviv, in cell `sv8wr`.
const TilePin _grill = TilePin(
  id: 'place_grill',
  name: 'Example grill',
  latitude: 32.075,
  longitude: 34.78,
  score: 8.6,
  green: 3,
  source: PinSource.scan,
);

/// The address the map opens the grill's page and menu by.
const VenueRef _grillRef = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/grill',
);

/// The bubble counting the grill's cell.
const MapCluster _bubble = MapCluster(
  cell: 'sv8wr',
  count: 14,
  latitude: 32.075,
  longitude: 34.78,
);

/// The one dish on the grill's stored menu.
const String _dishName = 'Ribeye with salad';

/// The grill as the restaurants route's one-restaurant read answers it.
RestaurantDetail _grillDetail() => RestaurantDetail(
  restaurant: Restaurant(
    ref: _grillRef,
    name: 'Example grill',
    city: 'Tel Aviv',
    latitude: _grill.latitude,
    longitude: _grill.longitude,
    score: 8.6,
    counts: const RestaurantCounts(
      green: 3,
      yellow: 2,
      hiddenCarbYellow: 0,
      red: 1,
    ),
    dishCount: 6,
    lastSeenAt: DateTime.utc(2026, 12),
  ),
  menu: Menu(
    venueRef: _grillRef,
    currency: 'ILS',
    fetchedAt: DateTime.utc(2026, 12),
    venueName: 'Example grill',
    categories: const <MenuCategory>[
      MenuCategory(
        id: 'mains',
        name: 'Mains',
        dishes: <Dish>[
          Dish(
            id: 'd1',
            name: _dishName,
            description: '',
            price: 98,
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
        why: 'Protein and leaves.',
      ),
    ],
    unclassified: const <String>[],
    engine: const ModelEngine(model: 'keton', version: '1'),
    analysedAt: DateTime.utc(2026, 12),
    schemaVersion: MenuAnalysed.currentSchemaVersion,
  ),
);

/// A [MapTileService] over the grill's pin and bubble, or answering
/// [failure] for every cell. Kept in this file: a flow's imports must be
/// same-directory or `package:`.
final class _FlowFakeMapTileService implements MapTileService {
  new({this.failure});

  /// What every cell answers, when set.
  final MapTileFailed? failure;

  /// Every pins cell asked, in order.
  final List<String> pinCalls = <String>[];

  /// Every clusters cell asked, in order.
  final List<String> clusterCalls = <String>[];

  @override
  bool get isConfigured => true;

  @override
  Future<PinTileResult> pins(String cell) async {
    pinCalls.add(cell);
    final failed = failure;
    if (failed != null) return failed;
    return PinTileRead(
      PinTile(
        cell: cell,
        pins: [
          if (geohashEncode(_grill.latitude, _grill.longitude, 5) == cell)
            _grill,
        ],
      ),
    );
  }

  @override
  Future<ClusterTileResult> clusters(String cell) async {
    clusterCalls.add(cell);
    final failed = failure;
    if (failed != null) return failed;
    return ClusterTileRead(
      ClusterTile(
        cell: cell,
        clusters: [if (_bubble.cell.startsWith(cell)) _bubble],
      ),
    );
  }
}

/// The pin showing [score].
Finder _pin(String score) =>
    find.descendant(of: find.byType(MapPin), matching: find.text(score));

/// [text] on the card the grill's pin opened.
Finder _onMapCard(String text) => find.descendant(
  of: find.byKey(ValueKey<String>('mapCard:${_grillRef.cacheKey}')),
  matching: find.text(text),
);

/// Pumps the app over [tiles] and a restaurants route holding [stored]
/// and the grill's detail, and lets the map's first read arrive.
Future<FlowFakeRestaurantMapService> _pumpMap(
  WidgetTester tester,
  MapTileService tiles, {
  List<Restaurant> stored = const <Restaurant>[],
}) async {
  final service = FlowFakeRestaurantMapService(
    restaurants: stored,
    details: <VenueRef, RestaurantDetail>{_grillRef: _grillDetail()},
  );
  final fakes = FakeAppDependencies()
    ..backendConfigured = true
    ..restaurantMapService = service
    ..mapTileService = tiles;
  await pumpApp(tester, fakes);
  await _rest(tester);
  return service;
}

/// Lets a camera move rest and its read arrive.
Future<void> _rest(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

/// Zooms the map out to where it counts restaurants in bubbles, as a pinch
/// or the mouse wheel does. The map opens closer than that (D100).
Future<void> _zoomOutToBubbles(WidgetTester tester) async {
  final map = tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
  map.move(map.camera.center, mapClusterMaxZoom);
  await _rest(tester);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map tiles flow', () {
    testWidgets(
      'user zooms the map out to count bubbles, zooms in by a bubble, taps '
      'the pin and opens its stored menu',
      (tester) async {
        // Setup
        final tiles = _FlowFakeMapTileService();
        final service = await _pumpMap(tester, tiles);

        // Assert: the middle of Tel Aviv, each restaurant a pin (D100).
        expect(find.byType(MapScreen), findsOneWidget);
        expect(find.byType(MapClusterBubble), findsNothing);
        expect(_pin('8.6'), findsOneWidget);

        // Act
        await _zoomOutToBubbles(tester);

        // Assert: Tel Aviv as count bubbles, a dozen cells at most, and
        // nothing asked of the restaurants route.
        expect(find.byType(MapClusterBubble), findsOneWidget);
        expect(find.bySemanticsLabel(_en.mapClusterSemantic(14)), findsWidgets);
        expect(tiles.clusterCalls, contains('sv8w'));
        expect(tiles.clusterCalls.toSet().length, lessThanOrEqualTo(12));
        expect(service.areas, isEmpty);

        // Act
        await tester.tap(
          find.descendant(
            of: find.byType(MapClusterBubble),
            matching: find.text('14'),
          ),
        );
        await _rest(tester);

        // Assert: the cell's pin, from the pins route.
        expect(find.byType(MapClusterBubble), findsNothing);
        expect(_pin('8.6'), findsOneWidget);
        expect(tiles.pinCalls, contains('sv8wr'));

        // Act
        await tapAndSettle(tester, _pin('8.6'));
        await tapAndSettle(tester, _onMapCard(_en.mapOpenMenu));

        // Assert: the stored menu, read by the pin's address.
        expect(find.byType(MenuScreen), findsOneWidget);
        expect(find.text(_dishName), findsWidgets);
        expect(service.reads, [_grillRef]);
      },
    );

    testWidgets('user searches a name over the bubbles, and is led to the '
        'restaurant', (tester) async {
      // Setup
      final tiles = _FlowFakeMapTileService();
      await _pumpMap(tester, tiles);
      await _zoomOutToBubbles(tester);

      // Act
      final search = find.descendant(
        of: find.byType(MapScreen),
        matching: find.byType(TextField),
      );
      await tester.enterText(search, 'grill');
      await _rest(tester);

      // Assert: the bubbles cannot be searched, and the app says so.
      expect(find.text(_en.mapClustersZoomIn(14)), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.mapClustersGo));
      await _rest(tester);

      // Assert
      expect(find.byType(MapPin), findsOneWidget);
      expect(tiles.pinCalls, contains('sv8wr'));
    });

    testWidgets('user sees the List ask to zoom in while bubbles show, and '
        'goes to the restaurants from it', (tester) async {
      // Setup
      final tiles = _FlowFakeMapTileService();
      await _pumpMap(tester, tiles);
      await _zoomOutToBubbles(tester);

      // Act: on a phone the List takes the map's place; in a wide window
      // it is beside the map already.
      final list = find.text(_en.mapShowList);
      if (list.evaluate().isNotEmpty) await tapAndSettle(tester, list);

      // Assert
      expect(find.text(_en.mapClustersZoomIn(14)), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.mapClustersGo));
      await _rest(tester);

      // Assert: the restaurant, listed.
      expect(find.text(_en.mapClustersZoomIn(14)), findsNothing);
      expect(find.text('Example grill'), findsWidgets);
      expect(tiles.pinCalls, contains('sv8wr'));
    });

    testWidgets(
      'user of an older backend with no tiles routes still sees its pins',
      (tester) async {
        // Setup
        final tiles = _FlowFakeMapTileService(
          failure: const MapTileFailed(
            MapTileFailureReason.routeMissing,
            statusCode: 404,
          ),
        );
        final service = await _pumpMap(
          tester,
          tiles,
          stored: <Restaurant>[_grillDetail().restaurant],
        );

        // Assert: the restaurants route answered the view.
        expect(service.areas, isNotEmpty);
        expect(_pin('8.6'), findsOneWidget);
        expect(find.byType(MapClusterBubble), findsNothing);
      },
    );
  });
}
