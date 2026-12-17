import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/utils/constants.dart' show analysisRequestTimeout;

import '../../fakes/fake_app_check_token_provider.dart';
import '../../fakes/fake_app_logger.dart';
import '../../fakes/fake_auth_service.dart';
import '../../fakes/fake_install_id_store.dart';
import '../../fakes/fake_transport_exceptions.dart';

/// The backend base every test uses unless it is exercising the URL
/// composition itself.
final Uri _base = Uri.parse('https://api.ketoclub.test');

/// The install id the fake store answers with in every test.
const String _installId = '0123456789abcdef0123456789abcdef';

/// The venue every upload in this file belongs to.
const VenueRef _ref = VenueRef(source: MenuSource.wolt, platformId: 'inventa');

/// A menu for [_ref] whose one dish has a [description].
Menu _menu({String description = 'With fries'}) => Menu(
  venueRef: _ref,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 10, 8),
  categories: <MenuCategory>[
    MenuCategory(
      id: 'mains',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: 'Steak',
          description: description,
          price: 9800,
          options: const <DishOption>[],
        ),
      ],
    ),
  ],
);

/// An upload of a small menu, with an analysis carrying diet options.
MenuUpload _upload() => MenuUpload(
  ref: _ref,
  venueName: 'Inventa',
  city: 'Tel Aviv',
  menu: _menu(),
  analysis: MenuAnalysed(
    dishes: const <AnalysedDish>[
      AnalysedDish(
        dishId: 'd1',
        name: 'Steak',
        verdict: DishVerdict.orderAsIs,
        why: 'Protein.',
      ),
    ],
    unclassified: const <String>[],
    engine: const ModelEngine(model: 'test-model', version: '0.4'),
    analysedAt: DateTime.utc(2026, 10, 8),
    options: const AnalysisOptionsSnapshot(netCarbLimitGrams: 20),
  ),
);

/// A backend error body naming [reason].
String _errorBody(String reason) =>
    jsonEncode(<String, Object?>{'reason': reason});

/// Builds a client over [transport], posting to [baseUrl].
BackendMenuStoreClient _build(
  MockClient transport, {
  Uri? baseUrl,
  bool noBase = false,
  FakeInstallIdStore? store,
  FakeAppLogger? logger,
  FakeAppCheckTokenProvider? appCheck,
  FakeAuthService? auth,
  Duration timeout = const Duration(seconds: 20),
}) => BackendMenuStoreClient(
  client: transport,
  baseUrl: noBase ? null : (baseUrl ?? _base),
  installIdStore: store ?? FakeInstallIdStore(installId: _installId),
  logger: logger ?? FakeAppLogger(),
  appCheck: appCheck ?? FakeAppCheckTokenProvider(),
  authService: auth ?? _signedIn(),
  timeout: timeout,
);

/// An auth service with someone signed in (D62: uploads need an account).
FakeAuthService _signedIn() =>
    FakeAuthService()..current = const AuthUser('uid-uploader');

/// Builds a client whose transport always answers [body] with [status].
BackendMenuStoreClient _answering(
  int status, {
  String body = '{}',
  FakeAppLogger? logger,
}) => _build(
  MockClient((_) async => http.Response(body, status)),
  logger: logger,
);

/// The restaurant a lookup asks about (issue #651).
const RestaurantPlace _place = RestaurantPlace(
  id: 'osm:node/42',
  name: 'Inventa',
  latitude: 32.0625,
  longitude: 34.7698,
);

void main() {
  group('BackendMenuStoreClient.lookup (issue #651)', () {
    test("asks for the place's row once, with no install id, body or "
        'Authorization', () async {
      // Arrange
      final requests = <http.Request>[];
      final store = FakeInstallIdStore(installId: _installId);
      final client = _build(
        MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(<String, Object?>{
              'last_seen_at': '2026-03-04T05:06:07Z',
            }),
            200,
          );
        }),
        store: store,
      );

      // Act
      final result = await client.lookup(MenuSource.scan, _place);

      // Assert
      expect(
        result,
        StoredMenuFound(lastSeenAt: DateTime.utc(2026, 3, 4, 5, 6, 7)),
      );
      final request = requests.single;
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        'https://api.ketoclub.test/v1/menus/scan/place/osm%3Anode/42',
      );
      expect(request.body, isEmpty);
      final headers = request.headers.keys.map((k) => k.toLowerCase());
      expect(headers, isNot(contains('x-ketoclub-install-id')));
      expect(headers, isNot(contains('authorization')));
      expect(store.calls, 0);
    });

    test('a 404 naming menuNotFound is absent; any other 404 is a bad '
        'response', () async {
      // Act
      final absent = await _answering(
        404,
        body: _errorBody('menuNotFound'),
      ).lookup(MenuSource.website, _place);
      final unmounted = await _answering(
        404,
        body: '{"detail":"Not Found"}',
      ).lookup(MenuSource.website, _place);

      // Assert
      expect(absent, const StoredMenuAbsent());
      expect(
        unmounted,
        const StoredMenuLookupFailed(
          reason: MenuStoreFailureReason.badResponse,
        ),
      );
    });

    test('maps statuses, bodies and transport failures to distinct '
        'reasons, and logs never the place', () async {
      // Arrange
      final logger = FakeAppLogger();
      final cases = <BackendMenuStoreClient, MenuStoreFailureReason>{
        _answering(429, logger: logger): MenuStoreFailureReason.rateLimited,
        _answering(422, logger: logger): MenuStoreFailureReason.rejected,
        _answering(400, logger: logger): MenuStoreFailureReason.rejected,
        _answering(500, logger: logger): MenuStoreFailureReason.badResponse,
        _answering(200, body: '[]', logger: logger):
            MenuStoreFailureReason.badResponse,
        _answering(200, body: '<html>', logger: logger):
            MenuStoreFailureReason.badResponse,
        _answering(200, body: '{"last_seen_at": 3}', logger: logger):
            MenuStoreFailureReason.badResponse,
        _build(
          MockClient((_) async => throw http.ClientException('down')),
          logger: logger,
        ): MenuStoreFailureReason.backendUnreachable,
        _build(MockClient((_) async => http.Response('{}', 200)), noBase: true):
            MenuStoreFailureReason.notConfigured,
      };

      for (final MapEntry(key: client, value: reason) in cases.entries) {
        // Act
        final result = await client.lookup(MenuSource.scan, _place);

        // Assert
        expect(result, StoredMenuLookupFailed(reason: reason));
      }
      expect(logger.warnings.join(), isNot(contains('Inventa')));
      expect(logger.warnings.join(), isNot(contains('osm')));
    });

    test('no answer within the budget is a timeout', () async {
      // Arrange
      final never = Completer<http.Response>();
      final client = _build(
        MockClient((_) => never.future),
        timeout: const Duration(milliseconds: 10),
      );

      // Act
      final result = await client.lookup(MenuSource.scan, _place);

      // Assert
      expect(
        result,
        const StoredMenuLookupFailed(reason: MenuStoreFailureReason.timeout),
      );
    });

    test('NoMenuStoreClient answers notConfigured', () async {
      expect(
        await const NoMenuStoreClient().lookup(MenuSource.scan, _place),
        const StoredMenuLookupFailed(
          reason: MenuStoreFailureReason.notConfigured,
        ),
      );
    });

    test('lookup results compare by their fields', () {
      final found = StoredMenuFound(lastSeenAt: DateTime.utc(2026));
      expect(found, StoredMenuFound(lastSeenAt: DateTime.utc(2026)));
      expect(
        found.hashCode,
        StoredMenuFound(lastSeenAt: DateTime.utc(2026)).hashCode,
      );
      expect(found.toString(), contains('2026'));
      expect(const StoredMenuAbsent(), const StoredMenuAbsent());
      expect(
        const StoredMenuAbsent().hashCode,
        const StoredMenuAbsent().hashCode,
      );
      expect(const StoredMenuAbsent().toString(), contains('Absent'));
      const failed = StoredMenuLookupFailed(
        reason: MenuStoreFailureReason.timeout,
      );
      expect(failed.hashCode, isNot(found.hashCode));
      expect(failed.toString(), contains('timeout'));
    });
  });

  group('BackendMenuStoreClient with no base URL', () {
    test('is not configured and uploads nothing', () async {
      // Arrange
      var transportCalls = 0;
      final store = FakeInstallIdStore(installId: _installId);
      final client = _build(
        MockClient((_) async {
          transportCalls++;
          return http.Response('{}', 201);
        }),
        noBase: true,
        store: store,
      );

      // Act
      final result = await client.upload(_upload());

      // Assert
      expect(client.isConfigured, isFalse);
      expect(
        result,
        equals(
          const MenuStoreFailed(reason: MenuStoreFailureReason.notConfigured),
        ),
      );
      expect(transportCalls, equals(0));
      expect(store.calls, equals(0));
    });
  });

  group('BackendMenuStoreClient request', () {
    test('is configured with a base URL', () {
      // Assert
      expect(_answering(201).isConfigured, isTrue);
    });

    test('posts the upload as JSON to {base}/v1/menus', () async {
      // Arrange
      http.Request? captured;
      final upload = _upload();
      final client = _build(
        MockClient((request) async {
          captured = request;
          return http.Response('{}', 201);
        }),
      );

      // Act
      await client.upload(upload);

      // Assert
      expect(captured!.method, equals('POST'));
      expect(
        captured!.url,
        equals(Uri.parse('https://api.ketoclub.test/v1/menus')),
      );
      expect(captured!.headers['Content-Type'], startsWith('application/json'));
      expect(
        jsonDecode(captured!.body),
        equals(jsonDecode(jsonEncode(upload.toJson()))),
      );
      expect(captured!.body, isNot(contains('netCarbLimitGrams')));
    });

    test('normalises a base URL with a trailing slash', () async {
      // Arrange
      Uri? capturedUri;
      final client = _build(
        MockClient((request) async {
          capturedUri = request.url;
          return http.Response('{}', 201);
        }),
        baseUrl: Uri.parse('https://api.ketoclub.test/'),
      );

      // Act
      await client.upload(_upload());

      // Assert
      expect(
        capturedUri,
        equals(Uri.parse('https://api.ketoclub.test/v1/menus')),
      );
    });

    test('keeps a base URL path prefix', () async {
      // Arrange
      Uri? capturedUri;
      final client = _build(
        MockClient((request) async {
          capturedUri = request.url;
          return http.Response('{}', 201);
        }),
        baseUrl: Uri.parse('https://api.ketoclub.test/prefix/'),
      );

      // Act
      await client.upload(_upload());

      // Assert
      expect(
        capturedUri,
        equals(Uri.parse('https://api.ketoclub.test/prefix/v1/menus')),
      );
    });

    test('sends the install id, read per call, and the ID token', () async {
      // Arrange
      final headers = <Map<String, String>>[];
      final store = FakeInstallIdStore(installId: _installId);
      final client = _build(
        MockClient((request) async {
          headers.add(request.headers);
          return http.Response('{}', 201);
        }),
        store: store,
      );

      // Act
      await client.upload(_upload());
      await client.upload(_upload());

      // Assert
      expect(store.calls, equals(2));
      for (final sent in headers) {
        expect(
          sent[BackendMenuStoreClient.installIdHeader],
          equals(_installId),
        );
        expect(sent['Authorization'], equals('Bearer fake-id-token'));
      }
    });

    test('sends nothing while nobody is signed in (D62)', () async {
      // Arrange
      var sent = 0;
      final client = _build(
        MockClient((request) async {
          sent++;
          return http.Response('{}', 201);
        }),
        auth: FakeAuthService(),
      );

      // Act
      final result = await client.upload(_upload());

      // Assert
      expect(
        result,
        equals(const MenuStoreFailed(reason: MenuStoreFailureReason.signedOut)),
      );
      expect(sent, equals(0));
    });

    test('a build with no sign-in sends nothing either (D62)', () async {
      // Arrange
      var sent = 0;
      final client = _build(
        MockClient((request) async {
          sent++;
          return http.Response('{}', 201);
        }),
        auth: FakeAuthService(isConfigured: false),
      );

      // Act
      final result = await client.upload(_upload());

      // Assert
      expect(
        result,
        equals(const MenuStoreFailed(reason: MenuStoreFailureReason.signedOut)),
      );
      expect(sent, equals(0));
    });

    test('202 is a replacement waiting for review (D62)', () async {
      // Arrange
      final client = _build(
        MockClient(
          (request) async => http.Response(
            jsonEncode(<String, Object?>{
              'created': false,
              'submission_count': 1,
              'queued': true,
            }),
            202,
          ),
        ),
      );

      // Act
      final result = await client.upload(_upload());

      // Assert
      expect(result, equals(const MenuQueuedForReview()));
    });

    test('a 401 that is not App Check is signedOut (D62)', () async {
      // Arrange
      final client = _build(
        MockClient(
          (request) async => http.Response(_errorBody('unauthorized'), 401),
        ),
      );

      // Act
      final result = await client.upload(_upload());

      // Assert
      expect(
        result,
        equals(const MenuStoreFailed(reason: MenuStoreFailureReason.signedOut)),
      );
    });

    test('an upload carries the App Check token (D52); a lookup never '
        'does', () async {
      // Arrange
      final headers = <Map<String, String>>[];
      final appCheck = FakeAppCheckTokenProvider(answer: 'app-check-tok');
      final client = _build(
        MockClient((request) async {
          headers.add(request.headers);
          return request.method == 'POST'
              ? http.Response('{}', 201)
              : http.Response(_errorBody('menuNotFound'), 404);
        }),
        appCheck: appCheck,
      );

      // Act
      await client.upload(_upload());
      await client.lookup(MenuSource.scan, _place);

      // Assert
      expect(headers.first['X-Firebase-AppCheck'], equals('app-check-tok'));
      expect(headers.last.containsKey('X-Firebase-AppCheck'), isFalse);
      expect(appCheck.calls, equals(1));
    });

    test('an upload with no App Check token sends no header', () async {
      // Arrange
      late Map<String, String> sent;
      final client = _build(
        MockClient((request) async {
          sent = request.headers;
          return http.Response('{}', 201);
        }),
      );

      // Act
      await client.upload(_upload());

      // Assert
      expect(sent.containsKey('X-Firebase-AppCheck'), isFalse);
    });

    test('an upload refused on the device asks for no token', () async {
      // Arrange
      final appCheck = FakeAppCheckTokenProvider(answer: 'tok');
      final client = _build(
        MockClient((_) async => http.Response('{}', 201)),
        noBase: true,
        appCheck: appCheck,
      );

      // Act
      await client.upload(_upload());

      // Assert
      expect(appCheck.calls, equals(0));
    });

    test('names the install id header', () {
      // Assert
      expect(
        BackendMenuStoreClient.installIdHeader,
        equals('X-KetoClub-Install-Id'),
      );
    });
  });

  group('BackendMenuStoreClient size cap', () {
    test('an upload over the cap is tooLarge with no request', () async {
      // Arrange
      var transportCalls = 0;
      final store = FakeInstallIdStore(installId: _installId);
      final logger = FakeAppLogger();
      final client = _build(
        MockClient((_) async {
          transportCalls++;
          return http.Response('{}', 201);
        }),
        store: store,
        logger: logger,
      );
      final upload = MenuUpload(
        ref: _ref,
        menu: _menu(description: 'x' * maxMenuUploadBytes),
      );

      // Act
      final result = await client.upload(upload);

      // Assert
      expect(
        result,
        equals(const MenuStoreFailed(reason: MenuStoreFailureReason.tooLarge)),
      );
      expect(transportCalls, equals(0));
      expect(store.calls, equals(0));
      expect(logger.warnings, equals(<String>['Menu upload failed: tooLarge']));
    });

    test('an upload JSON cannot carry is rejected with no request, never '
        'thrown (issue #478)', () async {
      // Arrange: a confidence built directly, past the reader's guard.
      var transportCalls = 0;
      final client = _build(
        MockClient((_) async {
          transportCalls++;
          return http.Response('{}', 201);
        }),
      );
      final upload = MenuUpload(
        ref: _ref,
        menu: _menu(),
        analysis: MenuAnalysed(
          dishes: const <AnalysedDish>[
            AnalysedDish(
              dishId: 'd1',
              name: 'Steak',
              verdict: DishVerdict.nonKeto,
              why: 'Breaded.',
              confidence: double.infinity,
            ),
          ],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test-model', version: '0.4'),
          analysedAt: DateTime.utc(2026, 10, 8),
        ),
      );

      // Act
      final result = await client.upload(upload);

      // Assert
      expect(
        result,
        equals(const MenuStoreFailed(reason: MenuStoreFailureReason.rejected)),
      );
      expect(transportCalls, equals(0));
    });

    test('the cap counts UTF-8 bytes, not characters', () async {
      // Arrange
      var transportCalls = 0;
      final client = _build(
        MockClient((_) async {
          transportCalls++;
          return http.Response('{}', 201);
        }),
      );
      // Two bytes per character: half the cap in characters is over it
      // once the rest of the body is added.
      final upload = MenuUpload(
        ref: _ref,
        menu: _menu(description: 'ש' * (maxMenuUploadBytes ~/ 2)),
      );

      // Act
      final result = await client.upload(upload);

      // Assert
      expect(
        result,
        equals(const MenuStoreFailed(reason: MenuStoreFailureReason.tooLarge)),
      );
      expect(transportCalls, equals(0));
    });

    test('is 768 KiB', () {
      // Assert
      expect(maxMenuUploadBytes, equals(786432));
    });
  });

  group('BackendMenuStoreClient response mapping', () {
    test('201 is stored and created', () async {
      // Act
      final result = await _answering(201).upload(_upload());

      // Assert
      expect(result, equals(const MenuStored(created: true)));
    });

    test('200 is stored but not created', () async {
      // Act
      final result = await _answering(200).upload(_upload());

      // Assert
      expect(result, equals(const MenuStored(created: false)));
    });

    final statusCases = <(int, MenuStoreFailureReason)>[
      (429, MenuStoreFailureReason.rateLimited),
      (413, MenuStoreFailureReason.tooLarge),
      (400, MenuStoreFailureReason.rejected),
      (422, MenuStoreFailureReason.rejected),
      (204, MenuStoreFailureReason.badResponse),
      (500, MenuStoreFailureReason.badResponse),
      (503, MenuStoreFailureReason.badResponse),
      (404, MenuStoreFailureReason.badResponse),
    ];
    for (final (status, reason) in statusCases) {
      test('$status is ${reason.name}', () async {
        // Act
        final result = await _answering(status).upload(_upload());

        // Assert
        expect(result, equals(MenuStoreFailed(reason: reason)));
      });
    }

    test('a 401 naming appCheckRequired is appNotVerified (D52); any '
        'other 401 is signedOut (D62)', () async {
      // Act
      final refused = await _answering(
        401,
        body: _errorBody('appCheckRequired'),
      ).upload(_upload());
      final other = await _answering(
        401,
        body: _errorBody('unauthorized'),
      ).upload(_upload());

      // Assert
      expect(
        refused,
        equals(
          const MenuStoreFailed(reason: MenuStoreFailureReason.appNotVerified),
        ),
      );
      expect(
        other,
        equals(const MenuStoreFailed(reason: MenuStoreFailureReason.signedOut)),
      );
    });

    test('a 429 naming storeRateLimited is rateLimited (D56): the store '
        'took all it takes for now, which reads as any rate limit', () async {
      // Act
      final result = await _answering(
        429,
        body: _errorBody('storeRateLimited'),
      ).upload(_upload());

      // Assert
      expect(
        result,
        equals(
          const MenuStoreFailed(reason: MenuStoreFailureReason.rateLimited),
        ),
      );
    });

    test('a status mapped on its own ignores the body reason', () async {
      // Act
      final result = await _answering(
        429,
        body: _errorBody('timeout'),
      ).upload(_upload());

      // Assert
      expect(
        result,
        equals(
          const MenuStoreFailed(reason: MenuStoreFailureReason.rateLimited),
        ),
      );
    });

    final bodyCases = <(String, MenuStoreFailureReason)>[
      ('notConfigured', MenuStoreFailureReason.notConfigured),
      ('timeout', MenuStoreFailureReason.timeout),
      ('tooLarge', MenuStoreFailureReason.tooLarge),
      ('rateLimited', MenuStoreFailureReason.rateLimited),
      ('rejected', MenuStoreFailureReason.rejected),
      ('badResponse', MenuStoreFailureReason.badResponse),
      ('backendUnreachable', MenuStoreFailureReason.badResponse),
      ('somethingElse', MenuStoreFailureReason.badResponse),
    ];
    for (final (name, reason) in bodyCases) {
      test('a 503 naming $name is ${reason.name}', () async {
        // Act
        final result = await _answering(
          503,
          body: _errorBody(name),
        ).upload(_upload());

        // Assert
        expect(result, equals(MenuStoreFailed(reason: reason)));
      });
    }

    test('a non-JSON error body is badResponse', () async {
      // Act
      final result = await _answering(
        502,
        body: '<html>Bad gateway</html>',
      ).upload(_upload());

      // Assert
      expect(
        result,
        equals(
          const MenuStoreFailed(reason: MenuStoreFailureReason.badResponse),
        ),
      );
    });

    test('a JSON error body that is not an object is badResponse', () async {
      // Act
      final result = await _answering(
        500,
        body: '["timeout"]',
      ).upload(_upload());

      // Assert
      expect(
        result,
        equals(
          const MenuStoreFailed(reason: MenuStoreFailureReason.badResponse),
        ),
      );
    });

    test('a non-string reason is badResponse', () async {
      // Act
      final result = await _answering(
        500,
        body: '{"reason": 7}',
      ).upload(_upload());

      // Assert
      expect(
        result,
        equals(
          const MenuStoreFailed(reason: MenuStoreFailureReason.badResponse),
        ),
      );
    });
  });

  group('BackendMenuStoreClient transport failures', () {
    test('a ClientException is backendUnreachable', () async {
      // Arrange
      final client = _build(
        MockClient((request) async {
          throw http.ClientException('Connection refused', request.url);
        }),
      );

      // Act
      final result = await client.upload(_upload());

      // Assert
      expect(
        result,
        equals(
          const MenuStoreFailed(
            reason: MenuStoreFailureReason.backendUnreachable,
          ),
        ),
      );
    });

    test('a TLS handshake failure (#278) is backendUnreachable', () async {
      // Arrange
      final client = _build(
        MockClient((request) async {
          throw const FakeHandshakeException();
        }),
      );

      // Act
      final result = await client.upload(_upload());

      // Assert
      expect(
        result,
        equals(
          const MenuStoreFailed(
            reason: MenuStoreFailureReason.backendUnreachable,
          ),
        ),
      );
    });

    test('a TimeoutException from the transport is timeout', () async {
      // Arrange
      final client = _build(
        MockClient((_) async {
          throw TimeoutException('slow');
        }),
      );

      // Act
      final result = await client.upload(_upload());

      // Assert
      expect(
        result,
        equals(const MenuStoreFailed(reason: MenuStoreFailureReason.timeout)),
      );
    });

    test('a request outliving the timeout is timeout', () {
      fakeAsync((async) {
        // Arrange
        final client = _build(
          MockClient((_) => Completer<http.Response>().future),
          timeout: const Duration(seconds: 30),
        );
        MenuStoreResult? result;

        // Act
        unawaited(client.upload(_upload()).then((value) => result = value));
        async.elapse(const Duration(seconds: 29));

        // Assert
        expect(result, isNull);

        // Act
        async.elapse(const Duration(seconds: 2));

        // Assert
        expect(
          result,
          equals(const MenuStoreFailed(reason: MenuStoreFailureReason.timeout)),
        );
      });
    });

    test('defaults the timeout to that of a classify call (D55)', () {
      // Arrange
      final client = BackendMenuStoreClient(
        client: MockClient((_) async => http.Response('{}', 201)),
        baseUrl: _base,
        installIdStore: FakeInstallIdStore(),
        logger: FakeAppLogger(),
        authService: _signedIn(),
      );

      // Assert
      // The backend may analyse the menu before it stores it.
      expect(client.timeout, equals(analysisRequestTimeout));
    });
  });

  group('BackendMenuStoreClient logging', () {
    test('a success logs nothing', () async {
      // Arrange
      final logger = FakeAppLogger();

      // Act
      await _answering(201, logger: logger).upload(_upload());

      // Assert
      expect(logger.warnings, isEmpty);
      expect(logger.infos, isEmpty);
    });

    test('a failure logs one line: reason and status only', () async {
      // Arrange
      final logger = FakeAppLogger();
      const secretBody = '{"reason": "rejected", "detail": "secret-detail"}';

      // Act
      await _answering(422, body: secretBody, logger: logger).upload(_upload());

      // Assert
      expect(
        logger.warnings,
        equals(<String>['Menu upload failed: rejected (HTTP 422)']),
      );
      final logged = logger.warnings.single;
      expect(logged, isNot(contains('secret-detail')));
      expect(logged, isNot(contains(_installId)));
      expect(logger.warningErrors.single, isNull);
    });

    test('a transport failure logs the reason with no status', () async {
      // Arrange
      final logger = FakeAppLogger();
      final client = _build(
        MockClient((request) async {
          throw http.ClientException('refused $_installId', request.url);
        }),
        logger: logger,
      );

      // Act
      await client.upload(_upload());

      // Assert
      expect(
        logger.warnings,
        equals(<String>['Menu upload failed: backendUnreachable']),
      );
      expect(logger.warningErrors.single, isNull);
    });

    test('no base URL logs notConfigured once', () async {
      // Arrange
      final logger = FakeAppLogger();
      final client = _build(
        MockClient((_) async => http.Response('{}', 201)),
        noBase: true,
        logger: logger,
      );

      // Act
      await client.upload(_upload());

      // Assert
      expect(
        logger.warnings,
        equals(<String>['Menu upload failed: notConfigured']),
      );
    });
  });
}
