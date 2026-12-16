import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';

import '../../fakes/fake_app_check_token_provider.dart';
import '../../fakes/fake_auth_service.dart';
import '../../fakes/fake_install_id_store.dart';
import '../../fakes/fake_transport_exceptions.dart';

/// Signed in, but no token can be had, for [reason].
final class _NoTokenAuth implements AuthService {
  const new(this.reason);

  final AuthFailureReason reason;

  @override
  bool get isConfigured => true;

  @override
  List<SignInProvider> get providers => const <SignInProvider>[];

  @override
  Future<void> prepare() async {}

  @override
  Future<AuthUser?> restore() async => const AuthUser('uid-fake');

  @override
  Future<SignInResult> signIn(SignInProvider provider) async =>
      const SignedIn(AuthUser('uid-fake'));

  @override
  Future<void> signOut() async {}

  @override
  Future<IdTokenResult> idToken() async => NoIdToken(reason);
}

final Uri _base = Uri.parse('https://api.ketoclub.test/');

const String _installId = '0123456789abcdef0123456789abcdef';

const VenueRef _place = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/osm:node/42',
);

/// The backend's answer to a sent waiter line.
Map<String, Object?> _made({String status = 'pending'}) => <String, Object?>{
  'id': 'c1',
  'kind': 'waiterLine',
  'status': status,
  'restaurant': <String, Object?>{
    'source': 'scan',
    'platform_id': 'place/osm:node/42',
  },
  'content': <String, Object?>{
    'dish_id': 'd1',
    'dish_name': 'Entrecote',
    'text': 'Salad instead of fries',
  },
  'created_at': '2026-12-16T09:00:00Z',
  'reviewed_at': null,
};

FakeAuthService _signedIn() =>
    FakeAuthService()..current = const AuthUser('uid-fake');

BackendSuggestionClient _build(
  MockClient transport, {
  bool noBase = false,
  AuthService? auth,
  FakeInstallIdStore? store,
  FakeAppCheckTokenProvider? appCheck,
}) => BackendSuggestionClient(
  client: transport,
  baseUrl: noBase ? null : _base,
  authService: auth ?? _signedIn(),
  installIdStore: store ?? FakeInstallIdStore(installId: _installId),
  appCheck: appCheck ?? FakeAppCheckTokenProvider(),
  timeout: const Duration(seconds: 1),
);

BackendSuggestionClient _answering(int status, [String body = '{}']) =>
    _build(MockClient((_) async => http.Response(body, status)));

http.Response _json(Object body, int status) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: const <String, String>{'content-type': 'application/json'},
);

String _error(String reason) => jsonEncode(<String, Object?>{'reason': reason});

Future<SuggestionResult<MySuggestion>> _sendLine(
  BackendSuggestionClient client,
) => client.submit(
  kind: SuggestionKind.waiterLine,
  restaurant: _place,
  content: const <String, Object?>{
    'dish_id': 'd1',
    'dish_name': 'Entrecote',
    'text': 'Salad instead of fries',
  },
);

void main() {
  test('a suggestion posts its kind, restaurant and content once, signed '
      'in, with the install id and App Check', () async {
    // Arrange
    final requests = <http.Request>[];
    final client = _build(
      MockClient((request) async {
        requests.add(request);
        return _json(_made(), 201);
      }),
      appCheck: FakeAppCheckTokenProvider(answer: 'app-check-token'),
    );

    // Act
    final result = await _sendLine(client);

    // Assert
    final made = (result as SuggestionDone<MySuggestion>).value;
    expect(made.id, 'c1');
    expect(made.kind, SuggestionKind.waiterLine);
    expect(made.status, ContributionStatus.pending);
    expect(made.restaurant, _place);
    final request = requests.single;
    expect(request.method, 'POST');
    expect(request.url.toString(), 'https://api.ketoclub.test/v1/suggestions');
    expect(jsonDecode(request.body), <String, Object?>{
      'kind': 'waiterLine',
      'restaurant': <String, Object?>{
        'source': 'scan',
        'platform_id': 'place/osm:node/42',
      },
      'content': <String, Object?>{
        'dish_id': 'd1',
        'dish_name': 'Entrecote',
        'text': 'Salad instead of fries',
      },
    });
    expect(request.headers['Authorization'], 'Bearer fake-id-token');
    expect(request.headers['X-KetoClub-Install-Id'], _installId);
    expect(request.headers['X-Firebase-AppCheck'], 'app-check-token');
  });

  test('a new restaurant is sent with no restaurant', () async {
    final requests = <http.Request>[];
    final client = _build(
      MockClient((request) async {
        requests.add(request);
        return _json(<String, Object?>{
          ..._made(),
          'kind': 'newRestaurant',
          'restaurant': null,
          'content': <String, Object?>{'name': 'Cafe Keto'},
        }, 201);
      }),
    );

    final result = await client.submit(
      kind: SuggestionKind.newRestaurant,
      content: const <String, Object?>{'name': 'Cafe Keto'},
    );

    final made = (result as SuggestionDone<MySuggestion>).value;
    expect(made.restaurant, isNull);
    expect(made.text('name'), 'Cafe Keto');
    final body = jsonDecode(requests.single.body) as Map<String, Object?>;
    expect(body.containsKey('restaurant'), isFalse);
  });

  test('signed out, it sends nothing', () async {
    var sent = 0;
    final client = _build(
      MockClient((_) async {
        sent++;
        return _json(_made(), 201);
      }),
      auth: FakeAuthService(),
    );

    final result = await _sendLine(client);

    expect(
      (result as SuggestionFailed<MySuggestion>).reason,
      SuggestionFailureReason.signedOut,
    );
    expect(sent, 0);
  });

  test('with no backend it sends nothing and reads no install id', () async {
    final store = FakeInstallIdStore();
    var sent = 0;
    final client = _build(
      MockClient((_) async {
        sent++;
        return http.Response('{}', 201);
      }),
      noBase: true,
      store: store,
    );

    final results = <SuggestionResult<Object>>[
      await _sendLine(client),
      await client.mine(),
      await client.shownFor(_place),
    ];

    for (final result in results) {
      expect(
        (result as SuggestionFailed<Object>).reason,
        SuggestionFailureReason.notConfigured,
      );
    }
    expect(client.isConfigured, isFalse);
    expect(sent, 0);
    expect(store.calls, 0);
  });

  test(
    "mine lists the person's suggestions, skipping what does not read",
    () async {
      final requests = <http.Request>[];
      final client = _build(
        MockClient((request) async {
          requests.add(request);
          return _json(<String, Object?>{
            'suggestions': <Object?>[
              _made(status: 'approved'),
              <String, Object?>{'id': 'x', 'kind': 'somethingNew'},
            ],
          }, 200);
        }),
      );

      final result = await client.mine();

      final mine = (result as SuggestionDone<List<MySuggestion>>).value;
      expect(mine.single.status, ContributionStatus.approved);
      final request = requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, '/v1/suggestions/mine');
      expect(request.headers['Authorization'], 'Bearer fake-id-token');
      final names = request.headers.keys.map((name) => name.toLowerCase());
      expect(names, isNot(contains('x-firebase-appcheck')));
    },
  );

  test(
    'the public read sends the install id alone, never Authorization',
    () async {
      final requests = <http.Request>[];
      final client = _build(
        MockClient((request) async {
          requests.add(request);
          return _json(<String, Object?>{
            'waiter_lines': <Object?>[
              <String, Object?>{
                'id': 'c1',
                'dish_id': 'd1',
                'dish_name': 'Entrecote',
                'text': 'Salad instead of fries',
                'author': 'Noa',
              },
            ],
            'outdated': <String, Object?>{
              'count': 2,
              'since': '2026-12-10T08:00:00Z',
            },
          }, 200);
        }),
      );

      final result = await client.shownFor(_place);

      final shown = (result as SuggestionDone<RestaurantSuggestions>).value;
      expect(shown.waiterLines.single.author, 'Noa');
      expect(shown.outdatedSince, DateTime.utc(2026, 12, 10, 8));
      final request = requests.single;
      expect(request.url.path, '/v1/suggestions');
      expect(request.url.queryParameters, <String, String>{
        'source': 'scan',
        'platform_id': 'place/osm:node/42',
      });
      expect(request.headers['X-KetoClub-Install-Id'], _installId);
      final names = request.headers.keys.map((name) => name.toLowerCase());
      expect(names, isNot(contains('authorization')));
      expect(names, isNot(contains('x-firebase-appcheck')));
    },
  );

  test('maps every failure to its own reason', () async {
    final cases = <BackendSuggestionClient, SuggestionFailureReason>{
      _answering(401): SuggestionFailureReason.signedOut,
      _answering(401, _error('appCheckRequired')):
          SuggestionFailureReason.appNotVerified,
      _answering(503, _error('appCheckUnavailable')):
          SuggestionFailureReason.appNotVerified,
      _answering(429): SuggestionFailureReason.rateLimited,
      _answering(404, _error('restaurantNotFound')):
          SuggestionFailureReason.notFound,
      _answering(404, '{"detail": "Not Found"}'):
          SuggestionFailureReason.backendUnreachable,
      _answering(503, _error('notConfigured')):
          SuggestionFailureReason.backendUnreachable,
      _answering(422, _error('textTooShort')): SuggestionFailureReason.rejected,
      _answering(500, '<html>'): SuggestionFailureReason.badResponse,
      _answering(201, '{"id": 3}'): SuggestionFailureReason.badResponse,
      _build(MockClient((_) async => throw http.ClientException('down'))):
          SuggestionFailureReason.backendUnreachable,
      _build(MockClient((_) async => throw const FakeSocketException())):
          SuggestionFailureReason.backendUnreachable,
      _build(MockClient((_) => Completer<http.Response>().future)):
          SuggestionFailureReason.timeout,
    };

    for (final MapEntry(key: client, value: reason) in cases.entries) {
      final result = await _sendLine(client);
      expect(
        (result as SuggestionFailed<MySuggestion>).reason,
        reason,
        reason: '$reason',
      );
    }
  });

  test('a refused suggestion carries the rule it broke', () async {
    final result = await _sendLine(_answering(422, _error('dishNotFound')));

    expect((result as SuggestionFailed<MySuggestion>).problem, 'dishNotFound');
  });

  test('a token that cannot be had says why', () async {
    const offline = _NoTokenAuth(AuthFailureReason.network);
    final unconfigured = FakeAuthService(isConfigured: false);

    final first = await _sendLine(
      _build(MockClient((_) async => _json(_made(), 201)), auth: offline),
    );
    final second = await _sendLine(
      _build(MockClient((_) async => _json(_made(), 201)), auth: unconfigured),
    );

    expect(
      (first as SuggestionFailed<MySuggestion>).reason,
      SuggestionFailureReason.backendUnreachable,
    );
    expect(
      (second as SuggestionFailed<MySuggestion>).reason,
      SuggestionFailureReason.notConfigured,
    );
  });

  test('NoSuggestionClient is never configured and sends nothing', () async {
    const client = NoSuggestionClient();

    expect(client.isConfigured, isFalse);
    final results = <SuggestionResult<Object>>[
      await client.submit(
        kind: SuggestionKind.outdatedMenu,
        content: const <String, Object?>{},
        restaurant: _place,
      ),
      await client.mine(),
      await client.shownFor(_place),
    ];
    for (final result in results) {
      expect(
        (result as SuggestionFailed<Object>).reason,
        SuggestionFailureReason.notConfigured,
      );
    }
  });
}
