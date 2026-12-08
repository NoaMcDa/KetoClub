import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/wolt/wolt_adapter.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/wolt_headers.dart';

import '../../../fakes/fake_clock.dart';
import '../../../fakes/fake_transport_exceptions.dart';
import '../platform_menu_adapter_contract.dart';

/// The clock every adapter here stamps its menus with (issue #284).
final FakeClock _clock = FakeClock(DateTime.utc(2026, 11, 13, 9, 30));

/// The ref used everywhere a working fetch is exercised.
const VenueRef _refItHandles = VenueRef(
  source: MenuSource.wolt,
  platformId: 'inventa',
);

/// A ref on a different [MenuSource], for the shared contract suite.
const VenueRef _refItRejects = VenueRef(
  source: MenuSource.tenbis,
  platformId: 'some-tenbis-id',
);

/// A minimal, valid, empty consumer-assortment payload.
final String _emptyMenuBody = jsonEncode(<String, Object?>{
  'categories': <Object?>[],
  'items': <Object?>[],
  'options': <Object?>[],
});

/// The expected request URL for [_refItHandles].
final Uri _expectedUri = Uri.https(
  'consumer-api.wolt.com',
  '/consumer-api/consumer-assortment/v1/venues/slug/inventa/assortment',
);

/// A canonical lowercase version 4 UUID.
final RegExp _uuid4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// Builds an adapter whose client always answers with a valid, empty
/// menu, regardless of the request — enough for the shared contract
/// suite, which asserts shape and provenance only.
WoltMenuAdapter _buildContractAdapter() => WoltMenuAdapter(
  clock: _clock,
  client: MockClient((request) async => http.Response(_emptyMenuBody, 200)),
);

void main() {
  runPlatformMenuAdapterContract(
    'WoltMenuAdapter',
    _buildContractAdapter,
    refItHandles: _refItHandles,
    refItRejects: _refItRejects,
  );

  group('WoltMenuAdapter', () {
    test('fetch sends the exact consumer-assortment URL', () async {
      // Arrange
      Uri? capturedUri;
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient((request) async {
          capturedUri = request.url;
          return http.Response(_emptyMenuBody, 200);
        }),
      );

      // Act
      await adapter.fetch(_refItHandles);

      // Assert
      expect(capturedUri, equals(_expectedUri));
    });

    test('fetch escapes a slash or question mark in the slug (#283)', () async {
      // Arrange
      final captured = <String>[];
      Future<http.Response> answer(http.Request request) async {
        captured.add(request.url.toString());
        return http.Response(_emptyMenuBody, 200);
      }

      const odd = VenueRef(source: MenuSource.wolt, platformId: 'a/b?c');

      // Act
      await WoltMenuAdapter(
        clock: _clock,
        client: MockClient(answer),
      ).fetch(odd);

      // Assert
      const direct =
          'https://consumer-api.wolt.com/consumer-api/consumer-assortment/v1/'
          'venues/slug/a%2Fb%3Fc/assortment';
      expect(captured, [direct]);
    });

    test('fetch sends the browser User-Agent and Accept headers outside a '
        'browser', () async {
      // Arrange
      Map<String, String>? capturedHeaders;
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient((request) async {
          capturedHeaders = request.headers;
          return http.Response(_emptyMenuBody, 200);
        }),
        runsInBrowser: false,
      );

      // Act
      await adapter.fetch(_refItHandles);

      // Assert
      expect(capturedHeaders, isNotNull);
      expect(capturedHeaders!['User-Agent'], equals(browserUserAgent));
      expect(capturedHeaders!['Accept'], equals('application/json'));
    });

    test("fetch sends wolt.com's web-client header set", () async {
      // Arrange
      Map<String, String>? capturedHeaders;
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient((request) async {
          capturedHeaders = request.headers;
          return http.Response(_emptyMenuBody, 200);
        }),
        runsInBrowser: false,
      );

      // Act
      await adapter.fetch(_refItHandles);

      // Assert: the set the recorded fixture's _fixture_note names, plus
      // the rest of what wolt.com sends (phase2_discovery_research.md
      // §2.2).
      final headers = capturedHeaders!;
      expect(headers['platform'], equals('Web'));
      expect(headers['app-language'], equals(woltDefaultAppLanguage));
      expect(headers['client-version'], equals(woltClientVersion));
      expect(headers['clientversionnumber'], equals(woltClientVersion));
      expect(headers['w-wolt-session-id'], equals(woltSessionIdNoConsent));
      expect(headers['x-wolt-web-clientid'], matches(_uuid4));
    });

    test('fetch keeps one web client id per adapter, drawn from the given '
        'random source', () async {
      // Arrange
      final ids = <String?>[];
      http.Client recordingClient() => MockClient((request) async {
        ids.add(request.headers['x-wolt-web-clientid']);
        return http.Response(_emptyMenuBody, 200);
      });
      final first = WoltMenuAdapter(
        clock: _clock,
        client: recordingClient(),
        random: Random(1),
        runsInBrowser: false,
      );
      final second = WoltMenuAdapter(
        clock: _clock,
        client: recordingClient(),
        random: Random(2),
        runsInBrowser: false,
      );

      // Act
      await first.fetch(_refItHandles);
      await first.fetch(_refItHandles);
      await second.fetch(_refItHandles);

      // Assert
      expect(ids[0], equals(ids[1]));
      expect(ids[2], isNot(equals(ids[0])));
    });

    test('fetch maps an empty 200 body to platformChanged, never an empty '
        'menu', () async {
      // Arrange: what Wolt's retired menu endpoint answers every anonymous
      // caller with (issues #22, #168).
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient((request) async => http.Response('', 200)),
      );

      // Act
      final result = await adapter.fetch(_refItHandles);

      // Assert
      expect(
        result,
        equals(
          const MenuFetchFailed(reason: MenuFetchFailureReason.platformChanged),
        ),
      );
    });

    test('fetch maps a 404 status to notFound with the status code', () async {
      // Arrange
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient((request) async {
          return http.Response('not found', 404);
        }),
      );

      // Act
      final result = await adapter.fetch(_refItHandles);

      // Assert
      expect(
        result,
        equals(
          const MenuFetchFailed(
            reason: MenuFetchFailureReason.notFound,
            statusCode: 404,
          ),
        ),
      );
    });

    test('fetch maps a non-404 non-2xx status to platformChanged with the '
        'status code', () async {
      // Arrange
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient((request) async {
          return http.Response('server error', 503);
        }),
      );

      // Act
      final result = await adapter.fetch(_refItHandles);

      // Assert
      expect(
        result,
        equals(
          const MenuFetchFailed(
            reason: MenuFetchFailureReason.platformChanged,
            statusCode: 503,
          ),
        ),
      );
    });

    test('fetch maps a 2xx non-JSON body to platformChanged with no status '
        'code', () async {
      // Arrange
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient((request) async {
          return http.Response('<html>not json</html>', 200);
        }),
      );

      // Act
      final result = await adapter.fetch(_refItHandles);

      // Assert
      expect(
        result,
        equals(
          const MenuFetchFailed(reason: MenuFetchFailureReason.platformChanged),
        ),
      );
    });

    test(
      'fetch maps a 2xx JSON body of the wrong shape to platformChanged',
      () async {
        // Arrange
        final adapter = WoltMenuAdapter(
          clock: _clock,
          client: MockClient((request) async {
            return http.Response(
              jsonEncode(<String, Object?>{'resultCode': 0}),
              200,
            );
          }),
        );

        // Act
        final result = await adapter.fetch(_refItHandles);

        // Assert
        expect(
          result,
          equals(
            const MenuFetchFailed(
              reason: MenuFetchFailureReason.platformChanged,
            ),
          ),
        );
      },
    );

    test('fetch maps a ClientException to offline outside a browser', () async {
      // Arrange
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient((request) async {
          throw http.ClientException('Connection failed', request.url);
        }),
        runsInBrowser: false,
      );

      // Act
      final result = await adapter.fetch(_refItHandles);

      // Assert
      expect(
        result,
        equals(const MenuFetchFailed(reason: MenuFetchFailureReason.offline)),
      );
    });

    test('fetch in a browser answers blockedByBrowser and sends nothing '
        '(D39)', () async {
      // Arrange
      var calls = 0;
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient((request) async {
          calls++;
          return http.Response(_emptyMenuBody, 200);
        }),
        runsInBrowser: true,
      );

      // Act
      final result = await adapter.fetch(_refItHandles);

      // Assert
      expect(
        result,
        const MenuFetchFailed(reason: MenuFetchFailureReason.blockedByBrowser),
      );
      expect(calls, 0);
    });

    test('fetch stamps the menu with the injected clock (#284)', () async {
      // Arrange
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient(
          (request) async => http.Response(_emptyMenuBody, 200),
        ),
        runsInBrowser: false,
      );

      // Act
      final result = await adapter.fetch(_refItHandles);

      // Assert
      expect((result as MenuFetched).menu.fetchedAt, _clock.now());
    });

    for (final (label, error) in <(String, Exception)>[
      ('a TLS handshake failure', const FakeHandshakeException()),
      ('a socket closed mid-body', const FakeSocketException()),
    ]) {
      test('fetch maps $label to a failure, never a throw (#278)', () async {
        // Arrange: IOClient lets these through unwrapped.
        final adapter = WoltMenuAdapter(
          clock: _clock,
          client: MockClient((request) async => throw error),
          runsInBrowser: false,
        );

        // Act
        final direct = await adapter.fetch(_refItHandles);

        // Assert
        expect(
          direct,
          const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
        );
      });
    }

    test('fetch maps a TimeoutException to offline', () async {
      // Arrange
      final adapter = WoltMenuAdapter(
        clock: _clock,
        client: MockClient((request) async {
          throw TimeoutException('Timed out');
        }),
      );

      // Act
      final result = await adapter.fetch(_refItHandles);

      // Assert
      expect(
        result,
        equals(const MenuFetchFailed(reason: MenuFetchFailureReason.offline)),
      );
    });
  });
}
