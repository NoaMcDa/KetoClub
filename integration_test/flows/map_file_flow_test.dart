// Flow test (FLOW_TEST_CONVENTIONS.md; architecture.md D72, issue #823):
// the server cannot be reached, and the map still shows the restaurants of
// the file shipped with the app, saying the list may be out of date. Once
// the server answers, its restaurants take the file's place.

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/services/restaurant/map_file_tile_service.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/widgets/map_cluster_bubble.dart';
import 'package:ketoclub/widgets/map_pin.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The file as `export_map_file.py` writes it: one invented restaurant.
const String _file =
    '{"version": 1, "made_at": "2026-12-23T10:00:00Z", "pins": [{"id": '
    '"place_grill", "name": "Example grill", "lat": 32.075, "lng": 34.78, '
    '"score": 8.6, "green": 3, "source": "scan"}]}';

/// A server that cannot be reached until [reachable], and then holds one
/// restaurant the file does not, scored 6.4, and not the file's. Kept in
/// this file: a flow's imports must be same-directory or `package:`.
final class _FlowFakeServerTiles implements MapTileService {
  /// Whether the server answers.
  bool reachable = false;

  static const MapTileFailed _failed = MapTileFailed(
    MapTileFailureReason.backendUnreachable,
  );

  @override
  bool get isConfigured => true;

  @override
  Future<PinTileResult> pins(String cell) async => reachable
      ? PinTileRead(
          PinTile(
            cell: cell,
            pins: <TilePin>[
              if (cell == 'sv8wr')
                const TilePin(
                  id: 'place_new',
                  name: 'New cafe',
                  latitude: 32.075,
                  longitude: 34.78,
                  score: 6.4,
                  green: 2,
                  source: PinSource.scan,
                ),
            ],
          ),
        )
      : _failed;

  @override
  Future<ClusterTileResult> clusters(String cell) async => _failed;
}

Finder _pin(String score) =>
    find.descendant(of: find.byType(MapPin), matching: find.text(score));

/// Lets a camera move rest and its read arrive.
Future<void> _rest(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map file flow', () {
    testWidgets("user sees the map's restaurants with the server unreachable, "
        "then the server's own once it answers", (tester) async {
      // Setup
      final server = _FlowFakeServerTiles();
      final fakes = FakeAppDependencies()
        ..backendConfigured = true
        ..mapTileService = server
        ..mapFileTiles = MapFileTileService(
          client: MockClient((_) async => http.Response(_file, 200)),
          uri: Uri.parse('https://web.example/map_restaurants.json'),
        );
      await pumpApp(tester, fakes);
      await _rest(tester);

      // Assert: the file's restaurant, counted.
      expect(find.byType(MapClusterBubble), findsOneWidget);

      // Act
      await tester.tap(
        find.descendant(
          of: find.byType(MapClusterBubble),
          matching: find.text('1'),
        ),
      );
      await _rest(tester);

      // Assert: its pin, and that the list may be out of date.
      expect(_pin('8.6'), findsOneWidget);
      expect(find.textContaining(_en.mapMayBeOutdated), findsOneWidget);

      // Act
      server.reachable = true;
      await tapAndSettle(tester, find.text(_en.actionRetry));

      // Assert
      expect(_pin('6.4'), findsOneWidget);
      expect(_pin('8.6'), findsNothing);
      expect(find.textContaining(_en.mapMayBeOutdated), findsNothing);
    });
  });
}
