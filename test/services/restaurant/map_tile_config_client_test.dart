import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/services/restaurant/map_tile_config_client.dart';
import 'package:ketoclub/utils/map_tiles.dart';

import '../../fakes/fake_transport_exceptions.dart';

final Uri _base = Uri.parse('https://api.ketoclub.test/');

const String _template = 'https://tiles.example.org/{z}/{x}/{y}.png';

BackendMapTileConfigClient _answering(int status, Object? body) =>
    BackendMapTileConfigClient(
      client: MockClient(
        (_) async => http.Response(
          body is String ? body : jsonEncode(body),
          status,
          headers: <String, String>{'content-type': 'application/json'},
        ),
      ),
      baseUrl: _base,
      timeout: const Duration(seconds: 1),
    );

void main() {
  group('BackendMapTileConfigClient (D63)', () {
    test('asks the route once with no install id, key or Authorization, and '
        'reads a served source', () async {
      // Arrange
      final requests = <http.Request>[];
      final client = BackendMapTileConfigClient(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<String, Object?>{
                'tile_url_template': _template,
                'attribution': '© Example',
              }),
            ),
            200,
          );
        }),
        baseUrl: _base,
        userAgentPackageName: 'club.keto.test',
      );

      // Act
      final result = await client.fetch();

      // Assert
      expect(
        result,
        const MapTileConfigServed(
          MapTileSource(
            urlTemplate: _template,
            attribution: '© Example',
            userAgentPackageName: 'club.keto.test',
          ),
        ),
      );
      final request = requests.single;
      expect(request.method, 'GET');
      expect(request.url.toString(), 'https://api.ketoclub.test/v1/map/config');
      final names = request.headers.keys.map((name) => name.toLowerCase());
      expect(names, isNot(contains('authorization')));
      expect(names, isNot(contains('x-ketoclub-install-id')));
    });

    test("two nulls are the app's own source", () async {
      final result = await _answering(200, <String, Object?>{
        'tile_url_template': null,
        'attribution': null,
      }).fetch();

      expect(result, const MapTileConfigBuiltIn());
    });

    test('a source the app may not use is a bad response', () async {
      for (final body in <Object?>[
        <String, Object?>{
          'tile_url_template': 'http://tiles.example.org/{z}/{x}/{y}.png',
          'attribution': '© Example',
        },
        <String, Object?>{'tile_url_template': _template, 'attribution': ''},
        <String, Object?>{'tile_url_template': _template, 'attribution': null},
        <String, Object?>{'tile_url_template': 3, 'attribution': 'x'},
        <Object?>[],
        'not json',
        '{"tile_url_template": "${'a' * 5000}"}',
      ]) {
        expect(
          await _answering(200, body).fetch(),
          const MapTileConfigFailed(MapTileConfigFailureReason.badResponse),
          reason: '$body',
        );
      }
    });

    test('maps each status to its reason', () async {
      final expected = <int, MapTileConfigFailureReason>{
        404: MapTileConfigFailureReason.routeMissing,
        429: MapTileConfigFailureReason.rateLimited,
        500: MapTileConfigFailureReason.badResponse,
        400: MapTileConfigFailureReason.badResponse,
      };
      for (final MapEntry(key: status, value: reason) in expected.entries) {
        expect(
          await _answering(status, '{}').fetch(),
          MapTileConfigFailed(reason),
          reason: '$status',
        );
      }
    });

    test(
      'a transport failure is unreachable and a slow answer a timeout',
      () async {
        for (final error in <Exception>[
          http.ClientException('down'),
          const FakeSocketException(),
        ]) {
          final client = BackendMapTileConfigClient(
            client: MockClient((_) async => throw error),
            baseUrl: _base,
          );
          expect(
            await client.fetch(),
            const MapTileConfigFailed(
              MapTileConfigFailureReason.backendUnreachable,
            ),
          );
        }
        final slow = BackendMapTileConfigClient(
          client: MockClient((_) => Completer<http.Response>().future),
          baseUrl: _base,
          timeout: const Duration(milliseconds: 10),
        );
        expect(
          await slow.fetch(),
          const MapTileConfigFailed(MapTileConfigFailureReason.timeout),
        );
      },
    );

    test('with no backend it sends nothing', () async {
      var sent = 0;
      final client = BackendMapTileConfigClient(
        client: MockClient((_) async {
          sent++;
          return http.Response('{}', 200);
        }),
        baseUrl: null,
      );

      expect(
        await client.fetch(),
        const MapTileConfigFailed(MapTileConfigFailureReason.notConfigured),
      );
      expect(
        await const NoMapTileConfigClient().fetch(),
        const MapTileConfigFailed(MapTileConfigFailureReason.notConfigured),
      );
      expect(sent, 0);
    });

    test('a base with a path keeps it', () async {
      final requests = <Uri>[];
      final client = BackendMapTileConfigClient(
        client: MockClient((request) async {
          requests.add(request.url);
          return http.Response(
            '{"tile_url_template":null,"attribution":null}',
            200,
          );
        }),
        baseUrl: Uri.parse('https://api.ketoclub.test/prefix/'),
      );

      await client.fetch();

      expect(requests.single.path, '/prefix/v1/map/config');
    });
  });
}
