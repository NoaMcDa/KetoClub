// Flow test (FLOW_TEST_CONVENTIONS.md; architecture.md D63): the map's
// tile provider is switched on the backend, without an app update. A
// diner opens the map and it is credited to the provider the backend
// names; on the next launch, with the backend out of reach, the map still
// uses that provider, kept on the device; and once the backend names none,
// the map is back on the build's own tiles. Every tile host is under
// `.invalid`, so no test run asks a real tile server for anything.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/services/restaurant/map_tile_config_client.dart';
import 'package:ketoclub/services/storage/map_tile_source_store.dart';
import 'package:ketoclub/utils/map_tiles.dart';

import 'flow_support.dart';

/// The build's own provider (OpenStreetMap's in a real build).
const MapTileSource _builtIn = MapTileSource(
  urlTemplate: 'https://builtin.example.invalid/{z}/{x}/{y}.png',
  attribution: '© Built-in tiles',
);

/// The provider the backend switches the map to.
const MapTileSource _served = MapTileSource(
  urlTemplate: 'https://tiles.example.invalid/{z}/{x}/{y}.png',
  attribution: '© Example tiles, © OpenStreetMap contributors',
);

/// A [MapTileConfigClient] answering [answer]. Kept in this file: a flow's
/// imports must be same-directory or `package:`.
final class _FlowFakeMapTileConfigClient implements MapTileConfigClient {
  new(this.answer);

  /// What every request answers.
  final MapTileConfigResult answer;

  /// How many times the app asked.
  int fetchCalls = 0;

  @override
  Future<MapTileConfigResult> fetch() async {
    fetchCalls++;
    return answer;
  }
}

/// A [MapTileSourceStore] in memory, shared across launches in one test.
final class _FlowMemoryTileSourceStore implements MapTileSourceStore {
  MapTileSource? kept;

  @override
  Future<MapTileSource?> read() async => kept;

  @override
  Future<void> write(MapTileSource source) async => kept = source;

  @override
  Future<void> clear() async => kept = null;
}

/// Launches the app on the map with [_builtIn] as the build's own tiles,
/// [config] as the backend's answer and [store] as the device.
Future<void> _launch(
  WidgetTester tester,
  MapTileConfigClient config,
  MapTileSourceStore store,
) async {
  final fakes = FakeAppDependencies()
    ..mapTiles = _builtIn
    ..mapTileConfig = config
    ..mapTileSourceStore = store;
  await pumpApp(tester, fakes);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map tile source flow', () {
    testWidgets(
      'user opens the map on the provider the backend names, keeps it while '
      'the backend is away, and is back on its own once it names none',
      (tester) async {
        // Setup
        final store = _FlowMemoryTileSourceStore();
        final served = _FlowFakeMapTileConfigClient(
          const MapTileConfigServed(_served),
        );

        // Act
        await _launch(tester, served, store);

        // Assert: the map is credited to the provider the backend names,
        // asked once.
        expect(find.byType(MapScreen), findsOneWidget);
        expect(find.text(_served.attribution), findsOneWidget);
        expect(find.text(_builtIn.attribution), findsNothing);
        expect(served.fetchCalls, 1);

        // Act: the next launch, with the backend out of reach.
        await tester.pumpWidget(const SizedBox.shrink());
        await _launch(
          tester,
          _FlowFakeMapTileConfigClient(
            const MapTileConfigFailed(
              MapTileConfigFailureReason.backendUnreachable,
            ),
          ),
          store,
        );

        // Assert: the provider kept on the device.
        expect(find.text(_served.attribution), findsOneWidget);

        // Act: a launch after the backend went back to the app's own.
        await tester.pumpWidget(const SizedBox.shrink());
        await _launch(
          tester,
          _FlowFakeMapTileConfigClient(const MapTileConfigBuiltIn()),
          store,
        );

        // Assert: the build's own tiles and credit, and nothing kept.
        expect(find.text(_builtIn.attribution), findsOneWidget);
        expect(find.text(_served.attribution), findsNothing);
        expect(store.kept, isNull);

        // Cleanup: the flows of a shard share one app process.
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
