// Flow test (FLOW_TEST_CONVENTIONS.md; architecture.md D101): a diner in Tel
// Aviv types the name of a restaurant in Haifa, sees it under the search
// field and goes to it on the map.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/services/restaurant/map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/utils/geohash.dart';
import 'package:ketoclub/utils/restaurant_name_search.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/map_search_results.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// An invented restaurant in Haifa.
const TilePin _far = TilePin(
  id: 'place_far',
  name: 'Example bistro',
  latitude: 32.8,
  longitude: 34.99,
  score: 6.4,
  green: 2,
  source: PinSource.scan,
);

/// A server that holds [_far] alone, by cell and by name. Kept in this
/// file: a flow's imports must be same-directory or `package:`.
final class _FlowFakeServer implements MapTileService, MapNameSearch {
  /// Every name searched.
  final List<String> searched = <String>[];

  @override
  bool get isConfigured => true;

  @override
  Future<PinTileResult> pins(String cell) async => PinTileRead(
    PinTile(
      cell: cell,
      pins: <TilePin>[
        if (geohashEncode(_far.latitude, _far.longitude, 5) == cell) _far,
      ],
    ),
  );

  @override
  Future<ClusterTileResult> clusters(String cell) async =>
      ClusterTileRead(ClusterTile(cell: cell, clusters: const <MapCluster>[]));

  @override
  Future<MapNameResult> search(String name) async {
    searched.add(name);
    return MapNamesFound(<TilePin>[
      if (NameQuery(name).matches(_far.name!)) _far,
    ]);
  }
}

/// Lets a typed name or a camera move rest and its read arrive.
Future<void> _rest(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map name search flow', () {
    testWidgets('user finds a restaurant in another city by its name and '
        'goes to it on the map', (tester) async {
      // Setup
      final server = _FlowFakeServer();
      final fakes = FakeAppDependencies()
        ..backendConfigured = true
        ..mapTileService = server
        ..mapNameSearch = server;
      await pumpApp(tester, fakes);
      await _rest(tester);
      final field = find.descendant(
        of: find.byType(MapScreen),
        matching: find.byType(TextField),
      );

      // Act
      await tester.enterText(field, 'no such place');
      await _rest(tester);

      // Assert
      expect(find.text(_en.mapSearchNone), findsOneWidget);

      // Act
      await tester.enterText(field, 'BISTRO');
      await _rest(tester);

      // Assert: found, though its city is not on the screen.
      expect(server.searched, ['no such place', 'BISTRO']);
      expect(find.text(_en.mapSearchElsewhere(1)), findsOneWidget);
      expect(find.byType(MapPin), findsNothing);

      // Act
      await tapAndSettle(tester, find.text('Example bistro'));
      await _rest(tester);

      // Assert: the map is there, with its pin and its card. A wide window
      // has the card in the List too.
      expect(find.byKey(mapSearchResultsKey), findsNothing);
      expect(
        find.descendant(of: find.byType(MapPin), matching: find.text('6.4')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(RestaurantCard),
          matching: find.text('Example bistro'),
        ),
        findsWidgets,
      );
    });
  });
}
