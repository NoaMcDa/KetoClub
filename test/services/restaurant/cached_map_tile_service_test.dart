import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/services/restaurant/cached_map_tile_service.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/services/storage/map_tile_cache.dart';

import '../../fakes/fake_clock.dart';

const String _tileBody =
    '{"cell":"sv8wr","pins":[{"id":"place_123","name":"Grill","lat":32.08,'
    '"lng":34.78,"score":7.5,"green":12,"source":"scan"}]}';

const String _newerBody =
    '{"cell":"sv8wr","pins":[{"id":"place_123","name":"Grill","lat":32.08,'
    '"lng":34.78,"score":8.1,"green":13,"source":"scan"}]}';

const String _clusterBody =
    '{"cell":"sv8w","clusters":[{"cell":"sv8wr","count":14,"lat":32.08,'
    '"lng":34.78}]}';

/// One request a [_ScriptedClient] received.
typedef _Call = ({String route, String cell, String? etag});

/// A [MapTileClient] answering the queued responses in order.
final class _ScriptedClient implements MapTileClient {
  new({this.isConfigured = true});

  @override
  final bool isConfigured;

  final List<MapTileResponse> queue = <MapTileResponse>[];
  final List<_Call> calls = <_Call>[];

  MapTileResponse _next(String route, String cell, String? etag) {
    calls.add((route: route, cell: cell, etag: etag));
    return queue.removeAt(0);
  }

  @override
  Future<MapTileResponse> tile(String cell, {String? etag}) async =>
      _next('tiles', cell, etag);

  @override
  Future<MapTileResponse> clusters(String cell, {String? etag}) async =>
      _next('clusters', cell, etag);
}

/// A [MapTileCache] in a map, aging nothing.
final class _MemoryCache implements MapTileCache {
  final Map<String, CachedTile> entries = <String, CachedTile>{};

  @override
  Future<CachedTile?> read(String key) async => entries[key];

  @override
  Future<void> write(String key, CachedTile tile) async => entries[key] = tile;

  @override
  Future<void> clear() async => entries.clear();
}

void main() {
  final start = DateTime.utc(2026, 12, 13, 9);
  late FakeClock clock;
  late _ScriptedClient client;
  late _MemoryCache cache;
  late CachedMapTileService service;

  setUp(() {
    clock = FakeClock(start);
    client = _ScriptedClient();
    cache = _MemoryCache();
    service = CachedMapTileService(client: client, cache: cache, clock: clock);
  });

  group('CachedMapTileService (D48)', () {
    test('a 200 is read, kept with its etag, and answered', () async {
      // Arrange
      client.queue.add(const MapTileBody(_tileBody, etag: '"v1"'));

      // Act
      final result = await service.pins('sv8wr');

      // Assert
      expect(result, isA<PinTileRead>());
      final tile = (result as PinTileRead).tile;
      expect(tile.pins.single.id, 'place_123');
      expect(result.stale, isFalse);
      expect(client.calls.single, (route: 'tiles', cell: 'sv8wr', etag: null));
      expect(
        cache.entries['tiles:sv8wr'],
        CachedTile(body: _tileBody, etag: '"v1"', checkedAt: start),
      );
    });

    test(
      'a cell confirmed within two minutes is answered with no request',
      () async {
        // Arrange
        client.queue.add(const MapTileBody(_tileBody, etag: '"v1"'));
        await service.pins('sv8wr');
        clock.advance(mapTileRevalidateAfter - const Duration(seconds: 1));

        // Act
        final result = await service.pins('sv8wr');

        // Assert
        expect(result, isA<PinTileRead>());
        expect(client.calls, hasLength(1));
      },
    );

    test('after a recheck every kept cell is asked once more, however lately '
        'it was confirmed (issue #830)', () async {
      // Arrange
      client.queue
        ..add(const MapTileBody(_tileBody, etag: '"v1"'))
        ..add(const MapTileBody(_newerBody, etag: '"v2"'));
      await service.pins('sv8wr');

      // Act
      clock.advance(const Duration(seconds: 1));
      service.recheck();
      clock.advance(const Duration(seconds: 1));
      final changed = await service.pins('sv8wr');
      final again = await service.pins('sv8wr');

      // Assert: asked with its etag, once; then from the device as before.
      expect((changed as PinTileRead).tile.pins.single.score, 8.1);
      expect((again as PinTileRead).tile.pins.single.score, 8.1);
      expect(client.calls.map((call) => call.etag), [null, '"v1"']);
    });

    test('past two minutes the cell is asked with its etag, and a 304 '
        'reuses the kept pins', () async {
      // Arrange
      client.queue
        ..add(const MapTileBody(_tileBody, etag: '"v1"'))
        ..add(const MapTileUnchanged());
      final first = await service.pins('sv8wr');
      clock.advance(mapTileRevalidateAfter);

      // Act
      final second = await service.pins('sv8wr');

      // Assert
      expect(second, first);
      expect(client.calls.last.etag, '"v1"');
      expect(
        cache.entries['tiles:sv8wr']!.checkedAt,
        start.add(mapTileRevalidateAfter),
      );
    });

    test('a 200 after a change replaces the kept body', () async {
      // Arrange
      client.queue
        ..add(const MapTileBody(_tileBody, etag: '"v1"'))
        ..add(const MapTileBody(_newerBody, etag: '"v2"'));
      await service.pins('sv8wr');
      clock.advance(const Duration(minutes: 5));

      // Act
      final result = await service.pins('sv8wr') as PinTileRead;

      // Assert
      expect(result.tile.pins.single.score, 8.1);
      expect(cache.entries['tiles:sv8wr']!.etag, '"v2"');
    });

    test(
      'a 304 for a cell the device does not hold is a bad response',
      () async {
        // Arrange
        client.queue.add(const MapTileUnchanged());

        // Act and assert
        expect(
          await service.pins('sv8wr'),
          const MapTileFailed(
            MapTileFailureReason.badResponse,
            statusCode: 304,
          ),
        );
      },
    );

    for (final reason in [
      MapTileFailureReason.timeout,
      MapTileFailureReason.backendUnreachable,
      MapTileFailureReason.rateLimited,
    ]) {
      test('${reason.name} answers the kept pins, marked stale', () async {
        // Arrange
        client.queue
          ..add(const MapTileBody(_tileBody, etag: '"v1"'))
          ..add(MapTileFailed(reason));
        await service.pins('sv8wr');
        clock.advance(const Duration(hours: 1));

        // Act
        final result = await service.pins('sv8wr');

        // Assert
        expect(result, isA<PinTileRead>());
        expect((result as PinTileRead).stale, isTrue);
      });

      test('${reason.name} with nothing kept is passed on', () async {
        // Arrange
        client.queue.add(MapTileFailed(reason));

        // Act and assert
        expect(await service.pins('sv8wr'), MapTileFailed(reason));
      });
    }

    test('a missing route is passed on even with pins kept', () async {
      // Arrange
      client.queue
        ..add(const MapTileBody(_tileBody, etag: '"v1"'))
        ..add(
          const MapTileFailed(
            MapTileFailureReason.routeMissing,
            statusCode: 404,
          ),
        );
      await service.pins('sv8wr');
      clock.advance(const Duration(hours: 1));

      // Act and assert
      expect(
        await service.pins('sv8wr'),
        const MapTileFailed(MapTileFailureReason.routeMissing, statusCode: 404),
      );
    });

    test(
      'a body that does not read, or names another cell, is not kept',
      () async {
        // Arrange
        client.queue
          ..add(const MapTileBody('not json{'))
          ..add(const MapTileBody('[1]'))
          ..add(const MapTileBody('{"cell":"sv8wx","pins":[]}', etag: '"v1"'));

        // Act
        final results = [
          await service.pins('sv8wr'),
          await service.pins('sv8wr'),
          await service.pins('sv8wr'),
        ];

        // Assert
        for (final result in results) {
          expect(
            result,
            const MapTileFailed(
              MapTileFailureReason.badResponse,
              statusCode: 200,
            ),
          );
        }
        expect(cache.entries, isEmpty);
      },
    );

    test(
      'a kept body that no longer reads is asked again with no etag',
      () async {
        // Arrange
        cache.entries['tiles:sv8wr'] = CachedTile(
          body: 'broken',
          etag: '"v0"',
          checkedAt: start,
        );
        client.queue.add(const MapTileBody(_tileBody, etag: '"v1"'));

        // Act
        final result = await service.pins('sv8wr');

        // Assert
        expect(result, isA<PinTileRead>());
        expect(client.calls.single.etag, isNull);
      },
    );

    test('clusters are read and kept under their own key', () async {
      // Arrange
      client.queue
        ..add(const MapTileBody(_clusterBody, etag: '"c1"'))
        ..add(const MapTileUnchanged());

      // Act
      final first = await service.clusters('sv8w');
      clock.advance(mapTileRevalidateAfter);
      final second = await service.clusters('sv8w');

      // Assert
      expect(first, isA<ClusterTileRead>());
      expect((first as ClusterTileRead).tile.clusters.single.count, 14);
      expect(second, first);
      expect(client.calls.first.route, 'clusters');
      expect(client.calls.last.etag, '"c1"');
      expect(cache.entries.keys, ['clusters:sv8w']);
    });

    test('a clusters failure with nothing kept is passed on', () async {
      // Arrange
      client.queue.add(
        const MapTileFailed(MapTileFailureReason.badResponse, statusCode: 500),
      );

      // Act and assert
      expect(
        await service.clusters('sv8w'),
        const MapTileFailed(MapTileFailureReason.badResponse, statusCode: 500),
      );
    });

    test('with no backend answers notConfigured and reads nothing', () async {
      // Arrange
      final unconfigured = CachedMapTileService(
        client: _ScriptedClient(isConfigured: false),
        cache: cache,
        clock: clock,
      );
      cache.entries['tiles:sv8wr'] = CachedTile(
        body: _tileBody,
        checkedAt: start,
      );

      // Act and assert
      expect(unconfigured.isConfigured, isFalse);
      expect(
        await unconfigured.pins('sv8wr'),
        const MapTileFailed(MapTileFailureReason.notConfigured),
      );
      expect(
        await unconfigured.clusters('sv8w'),
        const MapTileFailed(MapTileFailureReason.notConfigured),
      );
    });

    test('results compare by their fields', () {
      // Arrange
      const tile = PinTile(cell: 'sv8wr', pins: []);
      const clusters = ClusterTile(cell: 'sv8w', clusters: []);

      // Act and assert
      expect(const PinTileRead(tile), const PinTileRead(tile));
      expect(
        const PinTileRead(tile).hashCode,
        const PinTileRead(tile).hashCode,
      );
      expect(
        const PinTileRead(tile),
        isNot(const PinTileRead(tile, stale: true)),
      );
      expect(const ClusterTileRead(clusters), const ClusterTileRead(clusters));
      expect(
        const ClusterTileRead(clusters).hashCode,
        const ClusterTileRead(clusters).hashCode,
      );
    });
  });
}
