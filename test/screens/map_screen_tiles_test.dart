import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/map_cells.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/widgets/map_cluster_bubble.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_location_service.dart';
import '../fakes/fake_map_tile_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_restaurant_map_service.dart';
import '../fakes/fake_settings_store.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// A grill in central Tel Aviv, and the bubble that counts it.
final TilePin _grill = samplePin(
  'place_1',
  name: 'Example grill',
  score: 8.6,
  latitude: 32.075,
);

const MapCluster _bubble = MapCluster(
  cell: 'sv8wr',
  count: 14,
  latitude: 32.075,
  longitude: 34.78,
);

/// All of Israel.
const MapArea _country = MapArea(
  west: 34.2,
  south: 29.4,
  east: 35.9,
  north: 33.4,
);

/// Pumps a [MapScreen] over a real controller reading [tiles], with
/// [service] behind it.
Future<RestaurantMapController> _pump(
  WidgetTester tester, {
  required FakeMapTileService tiles,
  FakeRestaurantMapService? service,
  Size size = const Size(420, 900),
  bool zoomedOut = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final controller = RestaurantMapController(
    service ?? FakeRestaurantMapService(),
    FakeSettingsStore(),
    FakeLocationService(),
    FakeMenuRepository(),
    debounce: Duration.zero,
    tiles: tiles,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider<RestaurantMapController>.value(
      value: controller,
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const MapScreen(tiles: null),
      ),
    ),
  );
  await _settle(tester);
  if (zoomedOut) await _zoomOutToBubbles(tester);
  return controller;
}

/// A few frames a millisecond apart, never `pumpAndSettle` (a loader may
/// be showing).
Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

/// Zooms the map out to where it counts restaurants in bubbles, as a pinch
/// or the mouse wheel does. The map opens closer than that (D100).
Future<void> _zoomOutToBubbles(WidgetTester tester) async {
  final map = tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
  map.move(map.camera.center, mapClusterMaxZoom);
  await _settle(tester);
}

void main() {
  group('MapScreen with tiles (D48)', () {
    testWidgets('opens on the pins in the middle of the city (D100)', (
      tester,
    ) async {
      // Arrange
      final tiles = FakeMapTileService(
        heldPins: [_grill],
        heldClusters: const [_bubble],
      );

      // Act
      final controller = await _pump(tester, tiles: tiles);

      // Assert: the pin, from a handful of cells, with no bubble asked for.
      expect(controller.showsClusters, isFalse);
      expect(find.byType(MapPin), findsOneWidget);
      expect(tiles.clusterCalls, isEmpty);
      expect(tiles.pinCalls.length, lessThanOrEqualTo(12));
    });

    testWidgets('zoomed out it shows count bubbles, and a bubble zooms in '
        'to the pins', (tester) async {
      // Arrange
      final tiles = FakeMapTileService(
        heldPins: [_grill],
        heldClusters: const [_bubble],
      );

      // Act
      final controller = await _pump(tester, zoomedOut: true, tiles: tiles);

      // Assert: a handful of cluster cells, and the bubble.
      expect(controller.showsClusters, isTrue);
      expect(tiles.clusterCalls, contains('sv8w'));
      expect(tiles.clusterCalls.length, lessThanOrEqualTo(12));
      expect(find.byType(MapClusterBubble), findsOneWidget);
      expect(find.byType(MapPin), findsNothing);

      // Act
      await tester.tap(find.text('14'));
      await _settle(tester);

      // Assert
      expect(controller.showsClusters, isFalse);
      expect(tiles.pinCalls, contains('sv8wr'));
      expect(find.byType(MapClusterBubble), findsNothing);
      expect(
        find.descendant(of: find.byType(MapPin), matching: find.text('8.6')),
        findsOneWidget,
      );

      // Act
      await tester.tap(find.text('8.6'));
      await _settle(tester);

      // Assert
      expect(find.byType(RestaurantCard), findsOneWidget);
      expect(find.text('Example grill'), findsOneWidget);
    });

    testWidgets('bubbles that would cover each other are one, and a tap '
        'opens it to all of its restaurants (issue #784)', (tester) async {
      // Arrange: two neighbouring cells, and one a town away.
      final tiles = FakeMapTileService(
        heldPins: [
          _grill,
          samplePin('place_2', name: 'Pasta', latitude: 32.0877),
        ],
        heldClusters: const [
          MapCluster(
            cell: 'sv8wr',
            count: 5,
            latitude: 32.075,
            longitude: 34.78,
          ),
          MapCluster(
            cell: 'sv8wx',
            count: 2,
            latitude: 32.0877,
            longitude: 34.78,
          ),
          MapCluster(
            cell: 'sv8xq',
            count: 9,
            latitude: 32.17,
            longitude: 34.84,
          ),
        ],
      );

      // Act
      final controller = await _pump(tester, zoomedOut: true, tiles: tiles);

      // Assert: every restaurant counted once, no bubble over another.
      expect(find.byType(MapClusterBubble), findsNWidgets(2));
      expect(find.text('7'), findsOneWidget);
      expect(find.text('9'), findsOneWidget);
      expect(find.bySemanticsLabel(_en.mapClusterSemantic(7)), findsOneWidget);
      expect(controller.clusterTotal, 16);
      final bubbles = tester
          .widgetList<MapClusterBubble>(find.byType(MapClusterBubble))
          .map((b) => find.text('${b.cluster.count}'))
          .map(
            (number) => tester.getRect(
              find.ancestor(of: number, matching: find.byType(InkWell)),
            ),
          )
          .toList();
      expect(bubbles.first.overlaps(bubbles.last), isFalse);
      expect(bubbles.first.shortestSide, greaterThanOrEqualTo(44));

      // Act
      await tester.tap(find.text('7'));
      await _settle(tester);

      // Assert: both cells' restaurants on screen, as pins.
      expect(controller.showsClusters, isFalse);
      expect(find.byType(MapPin), findsNWidgets(2));
    });

    testWidgets('the List says to zoom in while bubbles show', (tester) async {
      // Arrange
      final controller = await _pump(
        tester,
        zoomedOut: true,
        tiles: FakeMapTileService(heldClusters: const [_bubble]),
      );

      // Act
      controller.setView(MapView.list);
      await _settle(tester);

      // Assert
      expect(find.text(_en.mapClustersZoomIn(14)), findsOneWidget);
      expect(find.byType(RestaurantCard), findsNothing);
    });

    testWidgets('a name searched over the bubbles says to zoom in, and goes '
        'to the restaurants', (tester) async {
      // Arrange
      final tiles = FakeMapTileService(
        heldPins: [
          _grill,
          samplePin('place_2', name: 'Pasta', latitude: 32.09),
        ],
        heldClusters: const [_bubble],
      );
      await _pump(tester, zoomedOut: true, tiles: tiles);

      // Assert: the bubbles speak for themselves until something is asked.
      expect(find.text(_en.mapClustersZoomIn(14)), findsNothing);

      // Act
      await tester.enterText(find.byType(TextField), 'grill');
      await _settle(tester);

      // Assert
      expect(find.text(_en.mapClustersZoomIn(14)), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.mapClustersGo));
      await _settle(tester);

      // Assert: the one that matches.
      expect(find.byType(MapPin), findsOneWidget);
      expect(find.text(_en.mapClustersZoomIn(14)), findsNothing);
    });

    testWidgets('a filter set over the bubbles says to zoom in too', (
      tester,
    ) async {
      // Arrange
      final controller = await _pump(
        tester,
        zoomedOut: true,
        tiles: FakeMapTileService(heldClusters: const [_bubble]),
      );

      // Act
      controller.setFilters(const MapFilters(minScore: 8));
      await _settle(tester);

      // Assert
      expect(find.text(_en.mapClustersZoomIn(14)), findsOneWidget);
    });

    testWidgets('the List says it is loading while the server wakes', (
      tester,
    ) async {
      // Arrange
      final gate = Completer<void>();
      final tiles = FakeMapTileService(heldClusters: const [_bubble])
        ..gate = gate.future;
      final controller = await _pump(tester, zoomedOut: true, tiles: tiles);

      // Act
      controller.setView(MapView.list);
      await _settle(tester);

      // Assert
      expect(find.text(_en.mapLoading), findsOneWidget);

      // Act
      gate.complete();
      await _settle(tester);

      // Assert
      expect(find.text(_en.mapLoading), findsNothing);
      expect(find.text(_en.mapClustersZoomIn(14)), findsOneWidget);
    });

    testWidgets('beside the map, only the map says it is loading', (
      tester,
    ) async {
      // Arrange
      final gate = Completer<void>();
      final tiles = FakeMapTileService()..gate = gate.future;

      // Act
      await _pump(tester, tiles: tiles, size: const Size(1280, 800));

      // Assert
      expect(find.text(_en.mapLoading), findsOneWidget);

      // Act
      gate.complete();
      await _settle(tester);
    });

    testWidgets('the List goes to the restaurants itself, and the map is '
        'there too (issue #782)', (tester) async {
      // Arrange
      final tiles = FakeMapTileService(
        heldPins: [
          _grill,
          samplePin('place_2', name: 'Pasta', latitude: 32.09),
        ],
        heldClusters: const [_bubble],
      );
      final controller = await _pump(tester, zoomedOut: true, tiles: tiles);
      await tester.tap(find.text(_en.mapShowList));
      await _settle(tester);

      // Act
      await tester.tap(find.text(_en.mapClustersGo));
      await _settle(tester);

      // Assert
      expect(find.text('Example grill'), findsOneWidget);
      expect(find.text('Pasta'), findsOneWidget);
      expect(find.text(_en.mapClustersGo), findsNothing);
      final asked = tiles.pinCalls.length;

      // Act: the map, which was not there meanwhile.
      await tester.tap(find.text(_en.mapShowMap));
      await _settle(tester);

      // Assert: at the same place, with nothing read again.
      expect(controller.showsClusters, isFalse);
      expect(find.byType(MapPin), findsNWidgets(2));
      expect(tiles.pinCalls, hasLength(asked));
      expect(tiles.clusterCalls.toSet(), hasLength(tiles.clusterCalls.length));
    });

    testWidgets('on a wide window the map beside the List moves (issue '
        '#782)', (tester) async {
      // Arrange
      final controller = await _pump(
        tester,
        zoomedOut: true,
        size: const Size(1400, 900),
        tiles: FakeMapTileService(
          heldPins: [_grill],
          heldClusters: const [_bubble],
        ),
      );
      expect(find.byType(MapClusterBubble), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.mapClustersGo));
      await _settle(tester);

      // Assert
      expect(controller.showsClusters, isFalse);
      expect(find.byType(MapPin), findsOneWidget);
      expect(find.byType(RestaurantCard), findsOneWidget);
    });

    testWidgets('the filter sheet claims no number while bubbles show '
        '(issue #783)', (tester) async {
      // Arrange
      final controller = await _pump(
        tester,
        zoomedOut: true,
        tiles: FakeMapTileService(
          heldPins: [_grill],
          heldClusters: const [_bubble],
        ),
      );

      // Act
      await tester.tap(find.text(_en.mapFiltersButton));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.mapFiltersApplyUncounted), findsOneWidget);
      expect(find.text(_en.mapFiltersApply(0)), findsNothing);

      // Act: applied, then zoomed in to the pins and opened again.
      await tester.tap(find.text(_en.mapFiltersApplyUncounted));
      await tester.pumpAndSettle();
      await tester.tap(find.text('14'));
      await _settle(tester);
      expect(controller.showsClusters, isFalse);
      await tester.tap(find.text(_en.mapFiltersButton));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.mapFiltersApply(1)), findsOneWidget);
    });

    testWidgets('the whole country says only the middle is counted', (
      tester,
    ) async {
      // Arrange
      final controller = await _pump(
        tester,
        tiles: FakeMapTileService(heldClusters: const [_bubble]),
      );

      // Act
      controller.setArea(_country, zoom: 7);
      await _settle(tester);

      // Assert
      expect(controller.truncated, isTrue);
      expect(find.text(_en.mapClustersTruncated), findsOneWidget);
    });

    testWidgets('no bubble in view invites the first scan', (tester) async {
      // Act
      await _pump(tester, tiles: FakeMapTileService());

      // Assert
      expect(find.text(_en.mapEmptyArea), findsOneWidget);
    });

    testWidgets("an older backend shows the restaurants route's pins", (
      tester,
    ) async {
      // Arrange
      final tiles = FakeMapTileService()
        ..failAll = const MapTileFailed(MapTileFailureReason.routeMissing);
      final service = FakeRestaurantMapService(
        restaurants: <Restaurant>[
          sampleRestaurant('bbox', name: 'From bbox', latitude: 32.075),
        ],
      );

      // Act
      final controller = await _pump(tester, tiles: tiles, service: service);

      // Assert
      expect(controller.usesTiles, isFalse);
      expect(service.areaCalls, hasLength(1));
      expect(find.byType(MapPin), findsOneWidget);
    });
  });
}
