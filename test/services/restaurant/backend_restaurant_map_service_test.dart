import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/restaurant/backend_restaurant_map_service.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';

import '../../fakes/fake_install_id_store.dart';
import '../../fakes/fake_transport_exceptions.dart';

final Uri _base = Uri.parse('http://localhost:8000');

const MapArea _area = MapArea(west: 34.7, south: 32, east: 34.9, north: 32.2);

const VenueRef _ref = VenueRef(source: MenuSource.scan, platformId: 'abc');

/// A client answering every request with [status] and [body] as UTF-8,
/// with FastAPI's own `content-type` (no charset), recording requests
/// into [requests] when given.
MockClient _answering(
  int status,
  String body, [
  List<http.Request>? requests,
]) => MockClient((request) async {
  requests?.add(request);
  return http.Response.bytes(
    utf8.encode(body),
    status,
    headers: <String, String>{'content-type': 'application/json'},
  );
});

BackendRestaurantMapService _service(
  http.Client client, {
  Uri? baseUrl,
  bool noBase = false,
  FakeInstallIdStore? store,
  Duration timeout = const Duration(seconds: 15),
}) => BackendRestaurantMapService(
  client: client,
  baseUrl: noBase ? null : (baseUrl ?? _base),
  installIdStore: store ?? FakeInstallIdStore(),
  timeout: timeout,
);

String _error(String reason, int status) =>
    jsonEncode(<String, Object?>{'reason': reason, 'status_code': status});

Map<String, Object?> _summary(String id, {String name = 'גריל'}) =>
    <String, Object?>{
      'source': 'scan',
      'platform_id': id,
      'name': name,
      'city': null,
      'address': null,
      'place_id': null,
      'latitude': 32.1,
      'longitude': 34.8,
      'score': 7.5,
      'counts': <String, Object?>{
        'green': 3,
        'yellow': 1,
        'hidden_carb_yellow': 0,
        'red': 1,
      },
      'dish_count': 5,
      'last_seen_at': '2026-12-01T10:00:00Z',
    };

String _page(List<Object?> restaurants, {Object? next}) => jsonEncode(
  <String, Object?>{'restaurants': restaurants, 'next_offset': next},
);

void main() {
  group('BackendRestaurantMapService (issue #653)', () {
    test('gets an area with the bbox, limit and offset, with the install '
        'id and no key', () async {
      // Arrange
      final requests = <http.Request>[];
      final store = FakeInstallIdStore();
      final service = _service(
        _answering(200, _page(<Object?>[]), requests),
        baseUrl: Uri.parse('http://localhost:8000/'),
        store: store,
      );

      // Act
      await service.inArea(_area, limit: 50, offset: 100);

      // Assert
      final request = requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, '/v1/restaurants');
      expect(request.url.queryParameters, <String, String>{
        'bbox': '34.700000,32.000000,34.900000,32.200000',
        'limit': '50',
        'offset': '100',
      });
      expect(request.headers[installIdHeader], isNotEmpty);
      expect(
        request.headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(store.calls, 1);
    });

    test('clamps the limit and the offset to what the route takes', () async {
      // Arrange
      final requests = <http.Request>[];
      final service = _service(_answering(200, _page([]), requests));

      // Act
      await service.inArea(_area, limit: 5000, offset: -3);

      // Assert
      expect(requests.single.url.queryParameters['limit'], '200');
      expect(requests.single.url.queryParameters['offset'], '0');
    });

    test('reads the page, in UTF-8, with its next offset', () async {
      // Arrange
      final service = _service(
        _answering(200, _page([_summary('a'), _summary('b')], next: 200)),
      );

      // Act
      final result = await service.inArea(_area);

      // Assert
      expect(result, isA<RestaurantsFound>());
      final found = result as RestaurantsFound;
      expect(found.restaurants.map((r) => r.ref.platformId), ['a', 'b']);
      expect(found.restaurants.first.name, 'גריל');
      expect(found.nextOffset, 200);
    });

    test('skips an element that does not read rather than the page', () async {
      // Arrange
      final service = _service(
        _answering(
          200,
          _page([_summary('a'), 'not a restaurant', <String, Object?>{}]),
        ),
      );

      // Act
      final result = await service.inArea(_area);

      // Assert
      expect((result as RestaurantsFound).restaurants, hasLength(1));
      expect(result.nextOffset, isNull);
    });

    for (final (label, body) in <(String, String)>[
      ('a body that is not JSON', '<html>'),
      ('a list body', '[]'),
      ('no restaurants list', jsonEncode(<String, Object?>{'x': 1})),
      ('a text next offset', _page([], next: '200')),
    ]) {
      test('answers badResponse for $label', () async {
        // Arrange
        final service = _service(_answering(200, body));

        // Act
        final result = await service.inArea(_area);

        // Assert
        expect(
          (result as RestaurantMapFailed).reason,
          RestaurantMapFailureReason.badResponse,
        );
      });
    }

    test('without a backend answers notConfigured with no I/O', () async {
      // Arrange
      var calls = 0;
      final store = FakeInstallIdStore();
      final service = _service(
        MockClient((_) async {
          calls++;
          return http.Response('', 200);
        }),
        noBase: true,
        store: store,
      );

      // Act
      final area = await service.inArea(_area);
      final one = await service.read(_ref);

      // Assert
      expect(service.isConfigured, isFalse);
      expect(
        (area as RestaurantMapFailed).reason,
        RestaurantMapFailureReason.notConfigured,
      );
      expect(
        (one as RestaurantMapFailed).reason,
        RestaurantMapFailureReason.notConfigured,
      );
      expect(calls, 0);
      expect(store.calls, 0);
    });

    for (final (label, status, body, reason)
        in <(String, int, String, RestaurantMapFailureReason)>[
          (
            '429',
            429,
            _error('rateLimited', 429),
            RestaurantMapFailureReason.rateLimited,
          ),
          (
            'a missing route (404)',
            404,
            '{"detail":"Not Found"}',
            RestaurantMapFailureReason.backendUnreachable,
          ),
          (
            '500',
            500,
            _error('internal', 500),
            RestaurantMapFailureReason.badResponse,
          ),
          ('422', 422, '{}', RestaurantMapFailureReason.badResponse),
        ]) {
      test('an area answering $label reads as ${reason.name}', () async {
        // Arrange
        final service = _service(_answering(status, body));

        // Act
        final result = await service.inArea(_area);

        // Assert
        final failed = result as RestaurantMapFailed;
        expect(failed.reason, reason);
        expect(failed.statusCode, status);
      });
    }

    test('an area that never answers reads as timeout', () async {
      // Arrange
      final never = Completer<http.Response>();
      final service = _service(
        MockClient((_) => never.future),
        timeout: const Duration(milliseconds: 10),
      );

      // Act
      final result = await service.inArea(_area);

      // Assert
      expect(
        (result as RestaurantMapFailed).reason,
        RestaurantMapFailureReason.timeout,
      );
    });

    for (final (label, error) in <(String, Exception)>[
      ('ClientException', http.ClientException('refused')),
      ('TLS failure', const FakeHandshakeException()),
      ('socket reset', const FakeSocketException()),
    ]) {
      test('a $label reads as backendUnreachable', () async {
        // Arrange
        final service = _service(MockClient((_) async => throw error));

        // Act
        final area = await service.inArea(_area);
        final one = await service.read(_ref);

        // Assert
        expect(
          (area as RestaurantMapFailed).reason,
          RestaurantMapFailureReason.backendUnreachable,
        );
        expect(
          (one as RestaurantMapFailed).reason,
          RestaurantMapFailureReason.backendUnreachable,
        );
      });
    }

    test('reads one restaurant at its escaped path', () async {
      // Arrange
      final requests = <http.Request>[];
      final service = _service(
        _answering(200, jsonEncode(_summary('a b/c')), requests),
      );

      // Act
      final result = await service.read(
        const VenueRef(source: MenuSource.website, platformId: 'a b/c'),
      );

      // Assert
      expect(
        requests.single.url.toString(),
        'http://localhost:8000/v1/restaurants/website/a%20b%2Fc',
      );
      expect(requests.single.headers[installIdHeader], isNotEmpty);
      final detail = (result as RestaurantRead).detail;
      expect(detail.restaurant.ref.platformId, 'a b/c');
      expect(detail.menu, isNull);
      expect(detail.analysis, isNull);
    });

    test('a 404 naming restaurantNotFound reads as notFound', () async {
      // Arrange
      final service = _service(
        _answering(404, _error('restaurantNotFound', 404)),
      );

      // Act
      final result = await service.read(_ref);

      // Assert
      final failed = result as RestaurantMapFailed;
      expect(failed.reason, RestaurantMapFailureReason.notFound);
      expect(failed.statusCode, 404);
    });

    test(
      'a place not found under one source is read under the other',
      () async {
        // Arrange
        final requests = <http.Request>[];
        var calls = 0;
        final service = _service(
          MockClient((request) async {
            requests.add(request);
            calls++;
            return calls == 1
                ? http.Response(_error('restaurantNotFound', 404), 404)
                : http.Response.bytes(
                    utf8.encode(jsonEncode(_summary('place/osm:node/1'))),
                    200,
                  );
          }),
        );

        // Act
        final result = await service.read(
          const VenueRef(
            source: MenuSource.scan,
            platformId: 'place/osm:node/1',
          ),
        );

        // Assert
        expect(requests.map((r) => r.url.pathSegments[2]), ['scan', 'website']);
        expect(result, isA<RestaurantRead>());
      },
    );

    test('a key that is not a place is not retried', () async {
      // Arrange
      final requests = <http.Request>[];
      final service = _service(
        _answering(404, _error('restaurantNotFound', 404), requests),
      );

      // Act
      final result = await service.read(_ref);

      // Assert
      expect(requests, hasLength(1));
      expect(
        (result as RestaurantMapFailed).reason,
        RestaurantMapFailureReason.notFound,
      );
    });

    test('another 404 on one restaurant reads as backendUnreachable', () async {
      // Arrange
      final service = _service(_answering(404, '{"detail":"Not Found"}'));

      // Act
      final result = await service.read(_ref);

      // Assert
      expect(
        (result as RestaurantMapFailed).reason,
        RestaurantMapFailureReason.backendUnreachable,
      );
    });

    for (final (label, body) in <(String, String)>[
      ('a body that is not JSON', 'oops'),
      ('a summary that does not read', jsonEncode(<String, Object?>{})),
    ]) {
      test('one restaurant with $label reads as badResponse', () async {
        // Arrange
        final service = _service(_answering(200, body));

        // Act
        final result = await service.read(_ref);

        // Assert
        expect(
          (result as RestaurantMapFailed).reason,
          RestaurantMapFailureReason.badResponse,
        );
      });
    }

    test('NoRestaurantMapService answers notConfigured', () async {
      // Arrange
      const service = NoRestaurantMapService();

      // Act
      final area = await service.inArea(_area);
      final one = await service.read(_ref);

      // Assert
      expect(service.isConfigured, isFalse);
      expect(
        (area as RestaurantMapFailed).reason,
        RestaurantMapFailureReason.notConfigured,
      );
      expect(
        (one as RestaurantMapFailed).reason,
        RestaurantMapFailureReason.notConfigured,
      );
    });
  });
}
