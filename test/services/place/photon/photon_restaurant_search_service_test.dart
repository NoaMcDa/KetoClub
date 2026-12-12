import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/services/place/photon/photon_place_search_service.dart';
import 'package:ketoclub/services/place/photon/photon_restaurant_search_service.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';

import '../../../fakes/fake_transport_exceptions.dart';

/// The synthetic restaurant reply (see `test/fixtures/README.md`).
List<int> _reply() =>
    File('test/fixtures/photon/photon_restaurants_synthetic.json')
        .readAsBytesSync();

/// A client answering every request with [status] and [bytes], recording
/// requests into [requests] when given.
MockClient _answering(
  int status,
  List<int> bytes, [
  List<http.Request>? requests,
]) => MockClient((request) async {
  requests?.add(request);
  return http.Response.bytes(
    bytes,
    status,
    headers: <String, String>{'content-type': 'application/json'},
  );
});

PhotonRestaurantSearchService _service(
  http.Client client, {
  Duration timeout = const Duration(seconds: 10),
  bool runsInBrowser = false,
}) => PhotonRestaurantSearchService(
  client: client,
  timeout: timeout,
  runsInBrowser: runsInBrowser,
);

void main() {
  group('PhotonRestaurantSearchService (issue #651)', () {
    test('asks Photon once with the query, the box and amenities only, and '
        'sends no install id, key or position', () async {
      // Arrange
      final requests = <http.Request>[];
      final service = _service(_answering(200, _reply(), requests));

      // Act
      await service.search('  Example grill ', language: 'he');

      // Assert
      final request = requests.single;
      expect(request.method, 'GET');
      expect(request.url.host, PhotonPlaceSearchService.host);
      expect(request.url.path, '/api/');
      expect(request.url.queryParametersAll, <String, List<String>>{
        'q': <String>['Example grill'],
        'limit': <String>['20'],
        'lang': <String>['default'],
        'bbox': <String>['34.2,29.4,35.9,33.4'],
        'osm_tag': <String>['amenity'],
      });
      final headers = request.headers.keys.map((k) => k.toLowerCase());
      expect(headers, isNot(contains('authorization')));
      expect(headers, isNot(contains('x-ketoclub-install-id')));
      expect(
        request.headers['User-Agent'],
        PhotonPlaceSearchService.photonUserAgent,
      );
    });

    test('asks for English names under English, and in a browser leaves '
        'the User-Agent to the browser', () async {
      // Arrange
      final requests = <http.Request>[];
      final service = _service(
        _answering(200, _reply(), requests),
        runsInBrowser: true,
      );

      // Act
      await service.search('grill', language: 'en');

      // Assert
      expect(requests.single.url.queryParameters['lang'], 'en');
      expect(
        requests.single.headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('user-agent')),
      );
    });

    test('reads the reply into restaurants', () async {
      // Arrange
      final service = _service(_answering(200, _reply()));

      // Act
      final result = await service.search('grill', language: 'he');

      // Assert
      final places = (result as RestaurantPlacesFound).places;
      expect(places, hasLength(5));
      expect(places.first.name, 'Example Grill');
      expect(() => places.add(places.first), throwsUnsupportedError);
    });

    test('sends nothing for a query too short to send', () async {
      // Arrange
      final requests = <http.Request>[];
      final service = _service(_answering(200, _reply(), requests));

      // Act
      final result = await service.search(' a ', language: 'en');

      // Assert
      expect(result, const RestaurantPlacesFound([]));
      expect(requests, isEmpty);
    });

    test('no connection, or a TLS failure, is offline', () async {
      for (final client in <http.Client>[
        MockClient((_) async => throw http.ClientException('no route')),
        MockClient((_) async => throw const FakeHandshakeException()),
      ]) {
        // Act
        final result = await _service(client).search('grill', language: 'en');

        // Assert
        expect(
          result,
          const RestaurantSearchFailed(PlaceSearchFailureReason.offline),
        );
      }
    });

    test('no answer within the budget is a timeout', () async {
      // Arrange
      final never = Completer<http.Response>();
      final service = _service(
        MockClient((_) => never.future),
        timeout: const Duration(milliseconds: 10),
      );

      // Act
      final result = await service.search('grill', language: 'en');

      // Assert
      expect(
        result,
        const RestaurantSearchFailed(PlaceSearchFailureReason.timeout),
      );
    });

    test('429 is rate limited, any other non-2xx a changed provider', () async {
      // Act
      final limited = await _service(_answering(429, utf8.encode('slow')))
          .search('grill', language: 'en');
      final forbidden = await _service(_answering(403, utf8.encode('<html>')))
          .search('grill', language: 'en');

      // Assert
      expect(
        limited,
        const RestaurantSearchFailed(
          PlaceSearchFailureReason.rateLimited,
          statusCode: 429,
        ),
      );
      expect(
        forbidden,
        const RestaurantSearchFailed(
          PlaceSearchFailureReason.providerChanged,
          statusCode: 403,
        ),
      );
    });

    test('a body that is not JSON or not a feature collection is a changed '
        'provider', () async {
      for (final body in <List<int>>[
        utf8.encode('<html>'),
        <int>[0xff, 0xfe, 0x00],
        utf8.encode('[]'),
      ]) {
        // Act
        final result = await _service(_answering(200, body))
            .search('grill', language: 'en');

        // Assert
        expect(
          result,
          const RestaurantSearchFailed(
            PlaceSearchFailureReason.providerChanged,
          ),
          reason: '$body',
        );
      }
    });
  });

  group('RestaurantSearchResult', () {
    test('equal results are equal and hash alike, and say what they are', () {
      const a = RestaurantPlacesFound([]);
      const b = RestaurantPlacesFound([]);
      const failed = RestaurantSearchFailed(
        PlaceSearchFailureReason.timeout,
        statusCode: 504,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.toString(), contains('0 places'));
      expect(
        failed,
        const RestaurantSearchFailed(
          PlaceSearchFailureReason.timeout,
          statusCode: 504,
        ),
      );
      expect(failed.hashCode, isNot(a.hashCode));
      expect(failed.toString(), contains('timeout'));
    });
  });
}
