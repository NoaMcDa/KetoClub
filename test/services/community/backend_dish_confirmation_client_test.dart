import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/app_check_token_provider.dart';
import 'package:ketoclub/services/community/dish_confirmation_client.dart';
import 'package:ketoclub/utils/dish_identity.dart';

import '../../fakes/fake_app_check_token_provider.dart';
import '../../fakes/fake_app_logger.dart';
import '../../fakes/fake_install_id_store.dart';
import '../../fakes/fake_transport_exceptions.dart';

final Uri _base = Uri.parse('https://api.ketoclub.test');

const String _installId = '0123456789abcdef0123456789abcdef';

/// A restaurant on the map, as a pin or a named place addresses it.
const VenueRef _place = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/osm:node/42',
);

BackendDishConfirmationClient _build(
  MockClient transport, {
  Uri? baseUrl,
  bool noBase = false,
  FakeAppLogger? logger,
  FakeAppCheckTokenProvider? appCheck,
  FakeInstallIdStore? store,
  Duration timeout = const Duration(seconds: 15),
}) => BackendDishConfirmationClient(
  client: transport,
  baseUrl: noBase ? null : (baseUrl ?? _base),
  installIdStore: store ?? FakeInstallIdStore(installId: _installId),
  logger: logger ?? FakeAppLogger(),
  appCheck: appCheck ?? FakeAppCheckTokenProvider(),
  timeout: timeout,
);

BackendDishConfirmationClient _answering(
  int status,
  String body, {
  FakeAppLogger? logger,
}) => _build(
  MockClient((_) async => http.Response(body, status)),
  logger: logger,
);

String _reason(String reason) =>
    jsonEncode(<String, Object?>{'reason': reason});

final String _counts = jsonEncode(<String, Object?>{
  'diners': 3,
  'dishes': <Object?>[
    <String, Object?>{'category': 'grill', 'name': 'entrecote', 'diners': 2},
    <String, Object?>{'category': 'salads', 'name': 'greek salad', 'diners': 1},
  ],
});

void main() {
  group('DishConfirmations (issue #656)', () {
    test('reads the counts by normalised category and name', () {
      // Act
      final read = DishConfirmations.tryFrom(jsonDecode(_counts));

      // Assert
      expect(read!.diners, 3);
      expect(read.dinersFor('Grill', 'Entrecote!'), 2);
      expect(read.dinersFor('SALADS', 'Greek  salad'), 1);
      expect(read.dinersFor('Grill', 'Burger'), 0);
    });

    test('skips a dish entry that does not read, and refuses a body of '
        'another shape', () {
      // Arrange
      final damaged = <String, Object?>{
        'diners': 1,
        'dishes': <Object?>[
          'not a map',
          <String, Object?>{'category': 'a', 'name': 'b', 'diners': 0},
          <String, Object?>{'category': 'a', 'name': 2, 'diners': 1},
          <String, Object?>{'category': 'grill', 'name': 'steak', 'diners': 1},
        ],
      };

      // Act
      final read = DishConfirmations.tryFrom(damaged);

      // Assert
      expect(read!.dishes, {dishIdentityOf('grill', 'steak'): 1});
      expect(DishConfirmations.tryFrom(<Object?>[]), isNull);
      expect(
        DishConfirmations.tryFrom(<String, Object?>{'diners': -1}),
        isNull,
      );
      expect(DishConfirmations.tryFrom(<String, Object?>{'diners': 1}), isNull);
    });

    test('withDish moves one dish and the restaurant to the answer', () {
      // Arrange
      final before = DishConfirmations.tryFrom(jsonDecode(_counts))!;

      // Act
      final after = before.withDish(
        'Grill',
        'Burger',
        dishDiners: 1,
        restaurantDiners: 4,
      );

      // Assert
      expect(after.diners, 4);
      expect(after.dinersFor('grill', 'burger'), 1);
      expect(after.dinersFor('grill', 'entrecote'), 2);
      expect(after, isNot(before));
      expect(
        after,
        before.withDish('grill', 'burger', dishDiners: 1, restaurantDiners: 4),
      );
    });
  });

  group('BackendDishConfirmationClient.read (issue #656)', () {
    test('asks the counts route once, with the install id and never an '
        'Authorization header or a body', () async {
      // Arrange
      final requests = <http.Request>[];
      final client = _build(
        MockClient((request) async {
          requests.add(request);
          return http.Response(_counts, 200);
        }),
      );

      // Act
      final result = await client.read(_place);

      // Assert
      expect(result, isA<DishConfirmationsRead>());
      final read = (result as DishConfirmationsRead).confirmations;
      expect(read.diners, 3);
      expect(requests, hasLength(1));
      final request = requests.single;
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        'https://api.ketoclub.test/v1/confirmations/scan/place/osm%3Anode/42',
      );
      expect(
        request.headers.keys.map((name) => name.toLowerCase()),
        isNot(contains('x-ketoclub-install-id')),
      );
      expect(
        request.headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(request.headers.containsKey(appCheckHeader), isFalse);
      expect(request.body, isEmpty);
    });

    test("escapes a website key's parts, and a base with a trailing "
        'slash adds none', () async {
      // Arrange
      final urls = <Uri>[];
      final client = _build(
        MockClient((request) async {
          urls.add(request.url);
          return http.Response('{"diners": 0, "dishes": []}', 200);
        }),
        baseUrl: Uri.parse('https://api.ketoclub.test/'),
      );

      // Act
      await client.read(
        const VenueRef(
          source: MenuSource.website,
          platformId: 'https://cafe.example/menu?x=1',
        ),
      );

      // Assert
      expect(
        urls.single.toString(),
        'https://api.ketoclub.test/v1/confirmations/website/'
        'https%3A//cafe.example/menu%3Fx%3D1',
      );
    });

    test('with no backend answers notConfigured and sends nothing', () async {
      // Arrange
      var sent = 0;
      final store = FakeInstallIdStore();
      final client = _build(
        MockClient((_) async {
          sent++;
          return http.Response(_counts, 200);
        }),
        noBase: true,
        store: store,
      );

      // Act
      final result = await client.read(_place);

      // Assert
      expect(client.isConfigured, isFalse);
      expect(
        result,
        const DishConfirmationsFailed(
          DishConfirmationFailureReason.notConfigured,
        ),
      );
      expect(sent, 0);
      expect(store.calls, 0);
    });

    final readFailures = <(int, String, DishConfirmationFailureReason)>[
      (200, '{"nope": 1}', DishConfirmationFailureReason.badResponse),
      (200, 'not json', DishConfirmationFailureReason.badResponse),
      (429, _reason('rateLimited'), DishConfirmationFailureReason.rateLimited),
      (
        400,
        _reason('installIdRequired'),
        DishConfirmationFailureReason.rejected,
      ),
      (422, '{"detail": []}', DishConfirmationFailureReason.rejected),
      (
        404,
        '{"detail": "Not Found"}',
        DishConfirmationFailureReason.notOffered,
      ),
      (500, 'boom', DishConfirmationFailureReason.badResponse),
    ];
    for (final (status, body, reason) in readFailures) {
      test('a $status ${body.length > 20 ? '' : body} reads as '
          '${reason.name}, logged by reason and status only', () async {
        // Arrange
        final logger = FakeAppLogger();

        // Act
        final result = await _answering(
          status,
          body,
          logger: logger,
        ).read(_place);

        // Assert
        expect(result, DishConfirmationsFailed(reason));
        expect(logger.warnings.single, contains(reason.name));
        expect(logger.warnings.single, contains('$status'));
        expect(logger.warnings.single, isNot(contains('osm')));
        expect(logger.warnings.single, isNot(contains(_installId)));
      });
    }

    test('a transport error is backendUnreachable', () async {
      // Arrange
      final client = _build(
        MockClient((_) async => throw const FakeSocketException()),
      );

      // Act
      final result = await client.read(_place);

      // Assert
      expect(
        result,
        const DishConfirmationsFailed(
          DishConfirmationFailureReason.backendUnreachable,
        ),
      );
    });

    test('a read that does not answer in time is a timeout', () {
      fakeAsync((async) {
        // Arrange
        final never = Completer<http.Response>();
        final client = _build(
          MockClient((_) => never.future),
          timeout: const Duration(seconds: 2),
        );
        DishConfirmationsResult? result;

        // Act
        unawaited(client.read(_place).then((value) => result = value));
        async.elapse(const Duration(seconds: 3));

        // Assert
        expect(
          result,
          const DishConfirmationsFailed(DishConfirmationFailureReason.timeout),
        );
      });
    });
  });

  group('BackendDishConfirmationClient.confirm (issue #656)', () {
    test('posts the key and the dish as printed, with the install id and '
        'the App Check token, and never an Authorization header', () async {
      // Arrange
      final requests = <http.Request>[];
      final appCheck = FakeAppCheckTokenProvider(answer: 'app-check-token');
      final client = _build(
        MockClient((request) async {
          requests.add(request);
          return http.Response(
            '{"counted": true, "diners": 3, "restaurant_diners": 5}',
            201,
          );
        }),
        appCheck: appCheck,
      );

      // Act
      final result = await client.confirm(
        _place,
        category: 'Grill',
        dishName: 'Entrecote',
      );

      // Assert
      expect(
        result,
        const DishConfirmed(counted: true, dishDiners: 3, restaurantDiners: 5),
      );
      final request = requests.single;
      expect(request.method, 'POST');
      expect(
        request.url.toString(),
        'https://api.ketoclub.test/v1/confirmations',
      );
      expect(request.headers['X-KetoClub-Install-Id'], _installId);
      expect(request.headers[appCheckHeader], 'app-check-token');
      expect(
        request.headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(jsonDecode(request.body), <String, Object?>{
        'source': 'scan',
        'platform_id': 'place/osm:node/42',
        'category': 'Grill',
        'dish': 'Entrecote',
      });
      expect(appCheck.calls, 1);
    });

    test('a repeat (200, counted false) reads as a confirmation that '
        'counted nothing', () async {
      // Act
      final result = await _answering(
        200,
        '{"counted": false, "diners": 3, "restaurant_diners": 5}',
      ).confirm(_place, category: 'Grill', dishName: 'Entrecote');

      // Assert
      expect(
        result,
        const DishConfirmed(counted: false, dishDiners: 3, restaurantDiners: 5),
      );
    });

    test('with no App Check token the header is left out', () async {
      // Arrange
      final requests = <http.Request>[];
      final client = _build(
        MockClient((request) async {
          requests.add(request);
          return http.Response(
            '{"counted": true, "diners": 1, "restaurant_diners": 1}',
            201,
          );
        }),
      );

      // Act
      await client.confirm(_place, category: 'Grill', dishName: 'Steak');

      // Assert
      expect(requests.single.headers.containsKey(appCheckHeader), isFalse);
    });

    test('with no backend answers notConfigured, sends nothing and asks '
        'for no token', () async {
      // Arrange
      var sent = 0;
      final appCheck = FakeAppCheckTokenProvider(answer: 'token');
      final client = _build(
        MockClient((_) async {
          sent++;
          return http.Response('{}', 201);
        }),
        noBase: true,
        appCheck: appCheck,
      );

      // Act
      final result = await client.confirm(
        _place,
        category: 'Grill',
        dishName: 'Steak',
      );

      // Assert
      expect(
        result,
        const DishConfirmFailed(DishConfirmationFailureReason.notConfigured),
      );
      expect(sent, 0);
      expect(appCheck.calls, 0);
    });

    test(
      'an empty or too long name is rejected before anything is sent',
      () async {
        // Arrange
        var sent = 0;
        final client = _build(
          MockClient((_) async {
            sent++;
            return http.Response('{}', 201);
          }),
        );
        final long = 'x' * (maxConfirmationTextLength + 1);

        // Act
        final results = [
          await client.confirm(_place, category: '', dishName: 'Steak'),
          await client.confirm(_place, category: 'Grill', dishName: ''),
          await client.confirm(_place, category: long, dishName: 'Steak'),
          await client.confirm(_place, category: 'Grill', dishName: long),
        ];

        // Assert
        expect(
          results,
          everyElement(
            const DishConfirmFailed(DishConfirmationFailureReason.rejected),
          ),
        );
        expect(sent, 0);
      },
    );

    final confirmFailures = <(int, String, DishConfirmationFailureReason)>[
      (201, '{"counted": "yes"}', DishConfirmationFailureReason.badResponse),
      (201, 'not json', DishConfirmationFailureReason.badResponse),
      (429, _reason('rateLimited'), DishConfirmationFailureReason.rateLimited),
      (
        404,
        _reason('restaurantNotFound'),
        DishConfirmationFailureReason.restaurantNotFound,
      ),
      (
        404,
        _reason('dishNotFound'),
        DishConfirmationFailureReason.dishNotFound,
      ),
      (
        404,
        '{"detail": "Not Found"}',
        DishConfirmationFailureReason.notOffered,
      ),
      (409, _reason('confirmationsFull'), DishConfirmationFailureReason.full),
      (409, _reason('other'), DishConfirmationFailureReason.badResponse),
      (
        400,
        _reason('authorizationNotAccepted'),
        DishConfirmationFailureReason.rejected,
      ),
      (413, _reason('payloadTooLarge'), DishConfirmationFailureReason.rejected),
      (422, '{"detail": []}', DishConfirmationFailureReason.rejected),
      (
        401,
        _reason('appCheckRequired'),
        DishConfirmationFailureReason.appNotVerified,
      ),
      (401, _reason('other'), DishConfirmationFailureReason.badResponse),
      (
        503,
        _reason('storeUnavailable'),
        DishConfirmationFailureReason.badResponse,
      ),
    ];
    for (final (status, body, reason) in confirmFailures) {
      test('a $status naming ${body.length > 40 ? 'more' : body} reads as '
          '${reason.name}, logged without the dish', () async {
        // Arrange
        final logger = FakeAppLogger();

        // Act
        final result = await _answering(
          status,
          body,
          logger: logger,
        ).confirm(_place, category: 'Grill', dishName: 'Entrecote');

        // Assert
        expect(result, DishConfirmFailed(reason));
        expect(logger.warnings.single, contains(reason.name));
        expect(logger.warnings.single, isNot(contains('Entrecote')));
        expect(logger.warnings.single, isNot(contains(_installId)));
      });
    }

    test('a transport error is backendUnreachable', () async {
      // Arrange
      final client = _build(
        MockClient((_) async => throw http.ClientException('refused')),
      );

      // Act
      final result = await client.confirm(
        _place,
        category: 'Grill',
        dishName: 'Steak',
      );

      // Assert
      expect(
        result,
        const DishConfirmFailed(
          DishConfirmationFailureReason.backendUnreachable,
        ),
      );
    });

    test('a confirmation that does not answer in time is a timeout', () {
      fakeAsync((async) {
        // Arrange
        final never = Completer<http.Response>();
        final client = _build(
          MockClient((_) => never.future),
          timeout: const Duration(seconds: 2),
        );
        DishConfirmResult? result;

        // Act
        unawaited(
          client
              .confirm(_place, category: 'Grill', dishName: 'Steak')
              .then((value) => result = value),
        );
        async.elapse(const Duration(seconds: 3));

        // Assert
        expect(
          result,
          const DishConfirmFailed(DishConfirmationFailureReason.timeout),
        );
      });
    });
  });

  group('NoDishConfirmationClient (issue #656)', () {
    test('is never configured and answers notConfigured', () async {
      // Arrange
      const client = NoDishConfirmationClient();

      // Act
      final read = await client.read(_place);
      final confirmed = await client.confirm(
        _place,
        category: 'Grill',
        dishName: 'Steak',
      );

      // Assert
      expect(client.isConfigured, isFalse);
      expect(
        read,
        const DishConfirmationsFailed(
          DishConfirmationFailureReason.notConfigured,
        ),
      );
      expect(
        confirmed,
        const DishConfirmFailed(DishConfirmationFailureReason.notConfigured),
      );
    });
  });
}
