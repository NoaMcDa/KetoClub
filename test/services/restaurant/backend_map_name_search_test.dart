import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/services/restaurant/backend_map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';

final Uri _base = Uri.parse('https://komeet.example/api/');

const TilePin _grill = TilePin(
  id: 'place_1',
  name: 'גריל הדוגמה',
  latitude: 32.8,
  longitude: 34.99,
  score: 8.6,
  green: 3,
  source: PinSource.scan,
);

const String _body =
    '{"pins": [{"id": "place_1", "name": "גריל הדוגמה", "lat": 32.8, '
    '"lng": 34.99, "score": 8.6, "green": 3, "source": "scan"}, '
    '{"id": "broken"}], "more": true}';

BackendMapNameSearch _search(
  MockClientHandler handler, {
  Duration timeout = const Duration(seconds: 1),
}) => BackendMapNameSearch(
  client: MockClient(handler),
  baseUrl: _base,
  timeout: timeout,
);

void main() {
  group('BackendMapNameSearch (D101)', () {
    test('sends the name alone and reads the pins', () async {
      late http.Request sent;
      final search = _search((request) async {
        sent = request;
        return http.Response.bytes(utf8.encode(_body), 200);
      });

      final result = await search.search('גריל & bar');

      expect(result, const MapNamesFound([_grill], more: true));
      expect(sent.method, 'GET');
      expect(sent.url.path, '/api/v1/map/search');
      expect(sent.url.queryParameters, {'name': 'גריל & bar'});
      expect(sent.headers.keys.map((key) => key.toLowerCase()), ['accept']);
    });

    for (final (status, reason) in const [
      (400, MapTileFailureReason.badResponse),
      (404, MapTileFailureReason.routeMissing),
      (429, MapTileFailureReason.rateLimited),
      (500, MapTileFailureReason.badResponse),
    ]) {
      test('a $status is ${reason.name}', () async {
        final search = _search((_) async => http.Response('{}', status));

        expect(await search.search('grill'), MapNamesFailed(reason));
      });
    }

    for (final body in ['not json', '[]', '{"pins": 3}']) {
      test('a 200 of "$body" is a bad response', () async {
        final search = _search((_) async => http.Response(body, 200));

        expect(
          await search.search('grill'),
          const MapNamesFailed(MapTileFailureReason.badResponse),
        );
      });
    }

    test('no answer is unreachable, and a late one a timeout', () async {
      expect(
        await _search((_) => throw http.ClientException('no')).search('grill'),
        const MapNamesFailed(MapTileFailureReason.backendUnreachable),
      );
      expect(
        await _search(
          (_) => Completer<http.Response>().future,
          timeout: const Duration(milliseconds: 1),
        ).search('grill'),
        const MapNamesFailed(MapTileFailureReason.timeout),
      );
    });

    test('with no backend nothing is sent', () async {
      final search = BackendMapNameSearch(
        client: MockClient((_) => fail('nothing may be sent')),
        baseUrl: null,
      );

      expect(search.isConfigured, isFalse);
      expect(
        await search.search('grill'),
        const MapNamesFailed(MapTileFailureReason.notConfigured),
      );
    });
  });
}
