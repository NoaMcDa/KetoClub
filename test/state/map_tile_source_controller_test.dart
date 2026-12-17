import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/restaurant/map_tile_config_client.dart';
import 'package:ketoclub/services/storage/map_tile_source_store.dart';
import 'package:ketoclub/state/map_tile_source_controller.dart';
import 'package:ketoclub/utils/map_tiles.dart';

const MapTileSource _builtIn = MapTileSource(
  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  attribution: '© OpenStreetMap contributors',
  userAgentPackageName: 'club.keto.build',
);

const MapTileSource _served = MapTileSource(
  urlTemplate: 'https://tiles.example.org/{z}/{x}/{y}.png',
  attribution: '© Example',
);

const MapTileSource _kept = MapTileSource(
  urlTemplate: 'https://kept.example.org/{z}/{x}/{y}.png',
  attribution: '© Kept',
);

/// The served or kept [source] as the controller shows it: with the
/// build's User-Agent id.
MapTileSource _shown(MapTileSource source) => MapTileSource(
  urlTemplate: source.urlTemplate,
  attribution: source.attribution,
  userAgentPackageName: _builtIn.userAgentPackageName,
);

final class _ScriptedClient implements MapTileConfigClient {
  new(this.answer);

  final MapTileConfigResult answer;
  int calls = 0;

  @override
  Future<MapTileConfigResult> fetch() async {
    calls++;
    return answer;
  }
}

final class _MemoryStore implements MapTileSourceStore {
  new([this.kept]);

  MapTileSource? kept;
  int reads = 0;

  @override
  Future<MapTileSource?> read() async {
    reads++;
    return kept;
  }

  @override
  Future<void> write(MapTileSource source) async => kept = source;

  @override
  Future<void> clear() async => kept = null;
}

void main() {
  group('MapTileSourceController (D63)', () {
    test("starts on the build's own source and asks nothing until loaded", () {
      final client = _ScriptedClient(const MapTileConfigBuiltIn());
      final controller = MapTileSourceController(
        builtIn: _builtIn,
        client: client,
      );

      expect(controller.source, _builtIn);
      expect(client.calls, 0);
    });

    test('a served source replaces the shown one and is kept', () async {
      // Arrange
      final store = _MemoryStore();
      final controller = MapTileSourceController(
        builtIn: _builtIn,
        client: _ScriptedClient(const MapTileConfigServed(_served)),
        store: store,
      );
      var notified = 0;
      controller.addListener(() => notified++);

      // Act
      await controller.load();

      // Assert
      expect(controller.source, _shown(_served));
      expect(store.kept, _served);
      expect(notified, 1);
    });

    test('the kept source shows when the backend cannot answer', () async {
      final controller = MapTileSourceController(
        builtIn: _builtIn,
        client: _ScriptedClient(
          const MapTileConfigFailed(MapTileConfigFailureReason.timeout),
        ),
        store: _MemoryStore(_kept),
      );

      await controller.load();

      expect(controller.source, _shown(_kept));
    });

    test("with nothing kept a failure keeps the build's own", () async {
      final controller = MapTileSourceController(
        builtIn: _builtIn,
        client: _ScriptedClient(
          const MapTileConfigFailed(
            MapTileConfigFailureReason.backendUnreachable,
          ),
        ),
        store: _MemoryStore(),
      );

      await controller.load();

      expect(controller.source, _builtIn);
    });

    test("an answer naming none returns to the build's own and forgets the "
        'kept one', () async {
      final store = _MemoryStore(_kept);
      final controller = MapTileSourceController(
        builtIn: _builtIn,
        client: _ScriptedClient(const MapTileConfigBuiltIn()),
        store: store,
      );

      await controller.load();

      expect(controller.source, _builtIn);
      expect(store.kept, isNull);
    });

    test('loads once however often asked', () async {
      final client = _ScriptedClient(const MapTileConfigServed(_served));
      final store = _MemoryStore();
      final controller = MapTileSourceController(
        builtIn: _builtIn,
        client: client,
        store: store,
      );

      await Future.wait(<Future<void>>[controller.load(), controller.load()]);
      await controller.load();

      expect(client.calls, 1);
      expect(store.reads, 1);
    });

    test('with no source of its own it reads and asks nothing', () async {
      final client = _ScriptedClient(const MapTileConfigServed(_served));
      final store = _MemoryStore(_kept);
      final controller = MapTileSourceController(
        builtIn: null,
        client: client,
        store: store,
      );

      await controller.load();

      expect(controller.source, isNull);
      expect(client.calls, 0);
      expect(store.reads, 0);
    });

    test('an answer after dispose changes nothing', () async {
      final controller = MapTileSourceController(
        builtIn: _builtIn,
        client: _ScriptedClient(const MapTileConfigServed(_served)),
      );
      final loading = controller.load();
      controller.dispose();

      await loading;

      expect(controller.source, _builtIn);
    });
  });
}
