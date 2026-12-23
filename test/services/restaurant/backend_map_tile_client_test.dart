import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/services/restaurant/backend_map_tile_client.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';

import '../../fakes/fake_install_id_store.dart';
import '../../fakes/fake_transport_exceptions.dart';

final Uri _base = Uri.parse('http://localhost:8000');

const String _tileBody =
    '{"cell":"sv8wr","pins":[{"id":"place_123","name":"גריל","lat":32.08,'
    '"lng":34.78,"score":7.5,"green":12,"source":"scan"}]}';

/// A client answering every request with [status], [body] as UTF-8 and
/// [headers], recording requests into [requests] when given.
MockClient _answering(
  int status, {
  String body = '',
  Map<String, String> headers = const <String, String>{},
  List<http.Request>? requests,
}) => MockClient((request) async {
  requests?.add(request);
  return http.Response.bytes(
    utf8.encode(body),
    status,
    headers: <String, String>{'content-type': 'application/json', ...headers},
  );
});

BackendMapTileClient _client(
  http.Client client, {
  bool noBase = false,
  Uri? baseUrl,
  FakeInstallIdStore? store,
  Duration timeout = const Duration(seconds: 15),
}) => BackendMapTileClient(
  client: client,
  baseUrl: noBase ? null : (baseUrl ?? _base),
  installIdStore: store ?? FakeInstallIdStore(),
  timeout: timeout,
);

void main() {
  group('BackendMapTileClient (D48)', () {
    test('asks the tiles route for a cell with the install id and no '
        'Authorization', () async {
      // Arrange
      final requests = <http.Request>[];
      final client = _client(
        _answering(
          200,
          body: _tileBody,
          headers: {'etag': '"v1"'},
          requests: requests,
        ),
      );

      // Act
      final result = await client.tile('sv8wr');

      // Assert
      expect(result, const MapTileBody(_tileBody, etag: '"v1"'));
      final request = requests.single;
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        'http://localhost:8000/v1/map/tiles/sv8wr',
      );
      expect(request.headers[installIdHeader], isNotEmpty);
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(request.headers.containsKey('If-None-Match'), isFalse);
    });

    test(
      'asks the clusters route with If-None-Match when given an etag',
      () async {
        // Arrange
        final requests = <http.Request>[];
        final client = _client(
          _answering(304, requests: requests),
          baseUrl: Uri.parse('http://localhost:8000/'),
        );

        // Act
        final result = await client.clusters('sv8w', etag: '"v7"');

        // Assert
        expect(result, const MapTileUnchanged());
        expect(
          requests.single.url.toString(),
          'http://localhost:8000/v1/map/clusters/sv8w',
        );
        expect(requests.single.headers['If-None-Match'], '"v7"');
      },
    );

    test('a 200 with no etag carries none', () async {
      // Act
      final result = await _client(_answering(200, body: '{}')).tile('sv8wr');

      // Assert
      expect(result, const MapTileBody('{}'));
    });

    test('with no backend sends nothing and reads no install id', () async {
      // Arrange
      var sent = 0;
      final store = FakeInstallIdStore();
      final client = _client(
        MockClient((_) async {
          sent++;
          return http.Response('', 200);
        }),
        noBase: true,
        store: store,
      );

      // Act
      final result = await client.tile('sv8wr');

      // Assert
      expect(client.isConfigured, isFalse);
      expect(result, const MapTileFailed(MapTileFailureReason.notConfigured));
      expect(sent, 0);
      expect(store.calls, 0);
    });

    test(
      'refuses a cell of the wrong length or alphabet without sending',
      () async {
        // Arrange
        var sent = 0;
        final client = _client(
          MockClient((_) async {
            sent++;
            return http.Response('', 200);
          }),
        );

        // Act
        final results = [
          await client.tile('sv8w'),
          await client.tile('sv8wa'),
          await client.clusters('sv8wr'),
          await client.clusters('../x'),
        ];

        // Assert
        expect(client.isConfigured, isTrue);
        for (final result in results) {
          expect(result, const MapTileFailed(MapTileFailureReason.badResponse));
        }
        expect(sent, 0);
      },
    );

    final statuses = <int, MapTileFailed>{
      404: const MapTileFailed(
        MapTileFailureReason.routeMissing,
        statusCode: 404,
      ),
      429: const MapTileFailed(
        MapTileFailureReason.rateLimited,
        statusCode: 429,
      ),
      400: const MapTileFailed(
        MapTileFailureReason.badResponse,
        statusCode: 400,
      ),
      500: const MapTileFailed(
        MapTileFailureReason.badResponse,
        statusCode: 500,
      ),
    };
    for (final MapEntry(key: status, value: expected) in statuses.entries) {
      test('a $status is ${expected.reason.name}', () async {
        // Act
        final result = await _client(_answering(status)).tile('sv8wr');

        // Assert
        expect(result, expected);
      });
    }

    test('a body that is not UTF-8 is a bad response', () async {
      // Arrange
      final client = _client(
        MockClient((_) async => http.Response.bytes([0xff, 0xfe], 200)),
      );

      // Act
      final result = await client.tile('sv8wr');

      // Assert
      expect(
        result,
        const MapTileFailed(MapTileFailureReason.badResponse, statusCode: 200),
      );
    });

    test('a ClientException is backendUnreachable', () async {
      // Arrange
      final client = _client(
        MockClient((_) async => throw http.ClientException('refused')),
      );

      // Act and assert
      expect(
        await client.tile('sv8wr'),
        const MapTileFailed(MapTileFailureReason.backendUnreachable),
      );
    });

    test('an exception IOClient lets through is backendUnreachable', () async {
      // Arrange
      final client = _client(
        MockClient((_) async => throw const FakeSocketException()),
      );

      // Act and assert
      expect(
        await client.clusters('sv8w'),
        const MapTileFailed(MapTileFailureReason.backendUnreachable),
      );
    });

    test('a request past the timeout is a timeout', () async {
      // Arrange
      final never = Completer<http.Response>();
      final client = _client(
        MockClient((_) => never.future),
        timeout: const Duration(milliseconds: 10),
      );

      // Act and assert
      expect(
        await client.tile('sv8wr'),
        const MapTileFailed(MapTileFailureReason.timeout),
      );
    });
  });

  group('map tile results', () {
    test('compare by their fields', () {
      // Act and assert
      expect(
        const MapTileBody('a', etag: 'e'),
        const MapTileBody('a', etag: 'e'),
      );
      expect(const MapTileBody('a').hashCode, const MapTileBody('a').hashCode);
      expect(const MapTileUnchanged(), const MapTileUnchanged());
      expect(
        const MapTileUnchanged().hashCode,
        const MapTileUnchanged().hashCode,
      );
      expect(
        const MapTileFailed(MapTileFailureReason.timeout).hashCode,
        const MapTileFailed(MapTileFailureReason.timeout).hashCode,
      );
      expect(
        const MapTileFailed(MapTileFailureReason.timeout).toString(),
        'MapTileFailed(timeout)',
      );
    });
  });

  group('NoMapTileService', () {
    test('is not configured and answers notConfigured', () async {
      // Arrange
      const service = NoMapTileService();

      // Act and assert
      expect(service.isConfigured, isFalse);
      expect(
        await service.pins('sv8wr'),
        const MapTileFailed(MapTileFailureReason.notConfigured),
      );
      expect(
        await service.clusters('sv8w'),
        const MapTileFailed(MapTileFailureReason.notConfigured),
      );
    });
  });
}
