import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/services/restaurant/map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/widgets/map_search_results.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_location_service.dart';
import '../fakes/fake_map_name_search.dart';
import '../fakes/fake_map_tile_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_restaurant_map_service.dart';
import '../fakes/fake_settings_store.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));
final AppLocalizations _he = lookupAppLocalizations(const Locale('he'));

/// Where the map of these tests opens, close enough for pins.
const MapPoint _telAviv = (latitude: 32.08, longitude: 34.78);

/// In view when the map opens.
final TilePin _near = samplePin('place_near', name: 'Grill here');

/// In Haifa.
final TilePin _far = samplePin(
  'place_far',
  name: 'Grill far away',
  latitude: 32.8,
  longitude: 34.99,
  score: 6.4,
);

/// Pumps a [MapScreen] over a real controller whose map opens on
/// [_telAviv]'s pins, or on count bubbles with [clusters].
Future<RestaurantMapController> _pump(
  WidgetTester tester, {
  required FakeMapNameSearch search,
  Size size = const Size(420, 900),
  Locale locale = const Locale('en'),
  bool clusters = false,
  List<TilePin>? held,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final controller = RestaurantMapController(
    FakeRestaurantMapService(),
    FakeSettingsStore(),
    FakeLocationService(),
    FakeMenuRepository(),
    debounce: Duration.zero,
    tiles: FakeMapTileService(
      heldPins: held ?? [_near, _far],
      heldClusters: const [
        MapCluster(cell: 'sv8wr', count: 2, latitude: 32.08, longitude: 34.78),
      ],
    ),
    nameSearch: search,
  );
  addTearDown(controller.dispose);
  // Any area at the zoom wanted, so the map opens there.
  final half = clusters ? 0.1 : 0.01;
  controller.setArea(
    MapArea(
      west: _telAviv.longitude - half,
      south: _telAviv.latitude - half,
      east: _telAviv.longitude + half,
      north: _telAviv.latitude + half,
    ),
    zoom: clusters ? 11 : 15,
  );
  await tester.pumpWidget(
    ChangeNotifierProvider<RestaurantMapController>.value(
      value: controller,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const MapScreen(tiles: null),
      ),
    ),
  );
  await _settle(tester);
  return controller;
}

/// A few frames a millisecond apart, never `pumpAndSettle` (a loader may
/// be showing).
Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 6; frame++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await _settle(tester);
}

Finder _inResults(Finder matching) =>
    find.descendant(of: find.byKey(mapSearchResultsKey), matching: matching);

void main() {
  group('The map screen searches the whole map by name (D101)', () {
    testWidgets('a restaurant in another city is listed under the field, '
        'and choosing it shows its card', (tester) async {
      // Arrange
      final controller = await _pump(
        tester,
        search: FakeMapNameSearch(answer: MapNamesFound([_near, _far])),
      );

      // Act
      await _type(tester, 'grill');

      // Assert: the one in view is on the map only.
      expect(find.text(_en.mapSearchElsewhere(1)), findsOneWidget);
      expect(_inResults(find.text('Grill far away')), findsOneWidget);
      expect(_inResults(find.text(_en.mapSearchNear('Haifa'))), findsOneWidget);
      expect(_inResults(find.text('Grill here')), findsNothing);
      expect(controller.visible.single.name, 'Grill here');

      // Act
      await tester.tap(find.text('Grill far away'));
      await _settle(tester);

      // Assert
      expect(find.byKey(mapSearchResultsKey), findsNothing);
      expect(
        find.descendant(
          of: find.byType(RestaurantCard),
          matching: find.text('Grill far away'),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        isEmpty,
      );
      expect(controller.viewpoint?.centre.latitude, closeTo(32.8, 0.001));
      expect(controller.viewpoint?.zoom, mapPlaceZoom);
    });

    testWidgets('while count bubbles show, the results stand in place of '
        '"zoom in"', (tester) async {
      await _pump(
        tester,
        clusters: true,
        search: FakeMapNameSearch(answer: MapNamesFound([_near])),
      );

      await _type(tester, 'grill');

      expect(_inResults(find.text('Grill here')), findsOneWidget);
      expect(find.text(_en.mapClustersZoomIn(2)), findsNothing);
    });

    testWidgets('while count bubbles show and there is no such search, the '
        'map still says to zoom in', (tester) async {
      await _pump(
        tester,
        clusters: true,
        search: FakeMapNameSearch(isConfigured: false),
      );

      await _type(tester, 'grill');

      expect(find.byKey(mapSearchResultsKey), findsNothing);
      expect(find.text(_en.mapClustersZoomIn(2)), findsOneWidget);
    });

    testWidgets('it says that it searches, then that nothing has the name, '
        'once', (tester) async {
      final gate = Completer<void>();
      await _pump(tester, search: FakeMapNameSearch()..gate = gate.future);

      await _type(tester, 'nowhere');
      expect(find.text(_en.mapSearchSearching), findsOneWidget);

      gate.complete();
      await _settle(tester);
      expect(find.text(_en.mapSearchNone), findsOneWidget);
      expect(find.text(_en.mapNoMatches), findsNothing);
    });

    testWidgets('nothing shows when everything found is in view', (
      tester,
    ) async {
      await _pump(
        tester,
        search: FakeMapNameSearch(answer: MapNamesFound([_near])),
      );

      await _type(tester, 'grill');

      expect(find.byKey(mapSearchResultsKey), findsNothing);
    });

    testWidgets('a failure says why and Retry searches again', (tester) async {
      final search = FakeMapNameSearch(
        answer: const MapNamesFailed(MapTileFailureReason.timeout),
      );
      await _pump(tester, search: search);

      await _type(tester, 'grill');
      expect(
        find.text(_en.mapSearchFailed(_en.mapReadFailureTimeout)),
        findsOneWidget,
      );

      search.answer = MapNamesFound([_far]);
      await tester.tap(_inResults(find.text(_en.actionRetry)));
      await _settle(tester);
      expect(_inResults(find.text('Grill far away')), findsOneWidget);
    });

    testWidgets('restaurants of the saved file may be out of date, and '
        'more may match', (tester) async {
      await _pump(
        tester,
        search: FakeMapNameSearch(
          answer: MapNamesFound(
            [_far],
            more: true,
            serverFailure: MapTileFailureReason.backendUnreachable,
          ),
        ),
      );

      await _type(tester, 'grill');

      expect(find.text(_en.mapSearchMore), findsOneWidget);
      expect(
        find.text('${_en.mapReadFailureUnreachable} ${_en.mapMayBeOutdated}'),
        findsOneWidget,
      );
    });

    testWidgets('the List has the results too, and choosing one opens the '
        'map', (tester) async {
      final controller = await _pump(
        tester,
        search: FakeMapNameSearch(answer: MapNamesFound([_far])),
      );
      controller.setView(MapView.list);
      await _settle(tester);

      await _type(tester, 'grill');
      await tester.tap(_inResults(find.text('Grill far away')));
      await _settle(tester);

      expect(controller.view, MapView.map);
      expect(find.byType(RestaurantCard), findsOneWidget);
    });

    testWidgets('on a wide window the results are in the List beside the '
        'map, once', (tester) async {
      final controller = await _pump(
        tester,
        size: const Size(1400, 900),
        search: FakeMapNameSearch(answer: MapNamesFound([_far])),
      );

      await _type(tester, 'grill');
      expect(find.byKey(mapSearchResultsKey), findsOneWidget);
      await tester.tap(_inResults(find.text('Grill far away')));
      await _settle(tester);

      expect(controller.selected?.name, 'Grill far away');
    });

    testWidgets('a row is one button to a screen reader, named and placed, '
        'and the keyboard reaches it from the field', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = await _pump(
        tester,
        search: FakeMapNameSearch(answer: MapNamesFound([_far])),
      );
      await _type(tester, 'grill');

      expect(
        tester.getSemantics(find.text('Grill far away')),
        isSemantics(
          label: 'Grill far away\n${_en.mapSearchNear('Haifa')}',
          isButton: true,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.text(_en.mapSearchElsewhere(1))),
        isSemantics(isHeader: true, isLiveRegion: true),
      );

      // The field, its clear button, the first row.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);

      expect(controller.selected?.name, 'Grill far away');
      handle.dispose();
    });

    testWidgets('in Hebrew, ten results on a small phone with large text '
        'scroll and do not overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(
        tester,
        size: const Size(320, 568),
        locale: const Locale('he'),
        search: FakeMapNameSearch(
          answer: MapNamesFound([
            for (var i = 0; i < 10; i++)
              samplePin(
                'place_$i',
                name: 'גריל הדוגמה $i',
                latitude: 32.8,
                longitude: 34.99,
              ),
          ], more: true),
        ),
      );

      await _type(tester, 'גריל');

      expect(tester.takeException(), isNull);
      expect(find.text(_he.mapSearchElsewhere(10)), findsOneWidget);
      final icon = tester.getCenter(
        _inResults(find.byIcon(Icons.place_outlined)).first,
      );
      expect(
        icon.dx,
        greaterThan(tester.getCenter(find.text('גריל הדוגמה 0')).dx),
        reason: 'the row is laid out right to left',
      );
      await tester.ensureVisible(find.text(_he.mapSearchMore));
      expect(find.text(_he.mapSearchMore), findsOneWidget);
    });
  });
}
