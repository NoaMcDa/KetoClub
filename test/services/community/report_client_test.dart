import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/dish_report.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/report_client.dart';

import '../../fakes/fake_app_check_token_provider.dart';
import '../../fakes/fake_auth_service.dart';
import '../../fakes/fake_transport_exceptions.dart';

final Uri _base = Uri.parse('https://api.ketoclub.test/');

const VenueRef _place = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/osm:node/42',
);

BackendReportClient _build(
  MockClient transport, {
  bool noBase = false,
  FakeAppCheckTokenProvider? appCheck,
  FakeAuthService? auth,
}) => BackendReportClient(
  client: transport,
  baseUrl: noBase ? null : _base,
  appCheck: appCheck ?? FakeAppCheckTokenProvider(),
  authService: auth ?? FakeAuthService(),
  timeout: const Duration(seconds: 1),
);

BackendReportClient _answering(int status, [String body = '{}']) =>
    _build(MockClient((_) async => http.Response(body, status)));

String _error(String reason) => jsonEncode(<String, Object?>{'reason': reason});

void main() {
  test('a dish report posts the dish and the choice, and never a token, '
      'even signed in', () async {
    // Arrange
    final requests = <http.Request>[];
    final client = _build(
      MockClient((request) async {
        requests.add(request);
        return http.Response('{"received": true}', 202);
      }),
      auth: FakeAuthService()..current = const AuthUser('uid-1'),
    );
    const report = DishReport(
      name: 'סלט',
      reason: DishReportReason.unsuitable,
      contains: <DishContent>{DishContent.dairy},
    );

    // Act
    final result = await client.reportDish(report);

    // Assert
    expect(result, isA<ReportSent>());
    expect(requests.single.url.path, '/v1/reports');
    expect(requests.single.headers, isNot(contains('Authorization')));
    expect(jsonDecode(requests.single.body), report.toJson());
  });

  test('a dish the shared menu no longer lists is not found', () async {
    final client = _answering(404, _error('dishNotFound'));

    final result = await client.reportDish(
      const DishReport(name: 'סלט', reason: DishReportReason.other),
    );

    expect(result, const ReportFailed(ReportFailureReason.notFound));
  });

  test('a restaurant report posts the place and reason once, with '
      'App Check, never Authorization', () async {
    // Arrange
    final requests = <http.Request>[];
    final client = _build(
      MockClient((request) async {
        requests.add(request);
        return http.Response('{"received": true}', 202);
      }),
      appCheck: FakeAppCheckTokenProvider(answer: 'app-check-token'),
    );

    // Act
    final result = await client.reportRestaurant(_place, ReportReason.closed);

    // Assert
    expect(result, isA<ReportSent>());
    final request = requests.single;
    expect(request.method, 'POST');
    expect(request.url.toString(), 'https://api.ketoclub.test/v1/reports');
    expect(jsonDecode(request.body), <String, Object?>{
      'restaurant': <String, Object?>{
        'source': 'scan',
        'platform_id': 'place/osm:node/42',
      },
      'reason': 'closed',
    });
    expect(request.headers['X-Firebase-AppCheck'], 'app-check-token');
    final names = request.headers.keys.map((name) => name.toLowerCase());
    expect(names, isNot(contains('authorization')));
  });

  test('a contribution report posts its id and no App Check header when '
      'the build has none', () async {
    final requests = <http.Request>[];
    final client = _build(
      MockClient((request) async {
        requests.add(request);
        return http.Response('{"received": true}', 202);
      }),
    );

    final result = await client.reportContribution('abc123', ReportReason.spam);

    expect(result, isA<ReportSent>());
    expect(jsonDecode(requests.single.body), <String, Object?>{
      'contribution_id': 'abc123',
      'reason': 'spam',
    });
    final names = requests.single.headers.keys.map((n) => n.toLowerCase());
    expect(names, isNot(contains('x-firebase-appcheck')));
  });

  test('with no backend it sends nothing', () async {
    var sent = 0;
    final client = _build(
      MockClient((_) async {
        sent++;
        return http.Response('{}', 202);
      }),
      noBase: true,
    );

    final result = await client.reportRestaurant(_place, ReportReason.other);

    expect(result, const ReportFailed(ReportFailureReason.notConfigured));
    expect(client.isConfigured, isFalse);
    expect(sent, 0);
  });

  test('maps every failure to its own reason', () async {
    final cases = <BackendReportClient, ReportFailureReason>{
      _answering(429): ReportFailureReason.rateLimited,
      _answering(404, _error('restaurantNotFound')):
          ReportFailureReason.notFound,
      _answering(404, _error('contributionNotFound')):
          ReportFailureReason.notFound,
      _answering(404, '{"detail": "Not Found"}'):
          ReportFailureReason.backendUnreachable,
      _answering(401, _error('appCheckRequired')):
          ReportFailureReason.appNotVerified,
      _answering(503, _error('appCheckUnavailable')):
          ReportFailureReason.appNotVerified,
      _answering(422): ReportFailureReason.badResponse,
      _answering(500, '<html>'): ReportFailureReason.badResponse,
      _build(MockClient((_) async => throw http.ClientException('down'))):
          ReportFailureReason.backendUnreachable,
      _build(MockClient((_) async => throw const FakeSocketException())):
          ReportFailureReason.backendUnreachable,
      _build(MockClient((_) => Completer<http.Response>().future)):
          ReportFailureReason.timeout,
    };

    for (final MapEntry(key: client, value: reason) in cases.entries) {
      expect(
        await client.reportRestaurant(_place, ReportReason.incorrect),
        ReportFailed(reason),
        reason: '$reason',
      );
    }
  });

  test('NoReportClient is never configured and sends nothing', () async {
    const client = NoReportClient();

    expect(client.isConfigured, isFalse);
    expect(
      await client.reportRestaurant(_place, ReportReason.spam),
      const ReportFailed(ReportFailureReason.notConfigured),
    );
    expect(
      await client.reportContribution('x', ReportReason.spam),
      const ReportFailed(ReportFailureReason.notConfigured),
    );
  });

  test('ReportFailed compares by reason', () {
    expect(
      const ReportFailed(ReportFailureReason.timeout).hashCode,
      ReportFailureReason.timeout.hashCode,
    );
  });

  group('a signed-in reporter (D63)', () {
    Future<http.Request> sent(
      FakeAuthService auth,
      Future<ReportResult> Function(BackendReportClient) report,
    ) async {
      final requests = <http.Request>[];
      final client = _build(
        MockClient((request) async {
          requests.add(request);
          return http.Response('{"received": true}', 202);
        }),
        auth: auth,
      );
      expect(await report(client), isA<ReportSent>());
      return requests.single;
    }

    test("a contribution's report carries the ID token", () async {
      final auth = FakeAuthService()
        ..current = const AuthUser('uid-1')
        ..token = 'id-token';

      final request = await sent(
        auth,
        (client) => client.reportContribution('c1', ReportReason.spam),
      );

      expect(request.headers['Authorization'], 'Bearer id-token');
    });

    test("a restaurant's report never does", () async {
      final auth = FakeAuthService()..current = const AuthUser('uid-1');

      final request = await sent(
        auth,
        (client) => client.reportRestaurant(_place, ReportReason.closed),
      );

      final names = request.headers.keys.map((name) => name.toLowerCase());
      expect(names, isNot(contains('authorization')));
    });

    test('signed out, or with no sign-in at all, it is sent without', () async {
      for (final auth in <FakeAuthService>[
        FakeAuthService(),
        FakeAuthService(isConfigured: false),
      ]) {
        final request = await sent(
          auth,
          (client) => client.reportContribution('c1', ReportReason.spam),
        );
        final names = request.headers.keys.map((name) => name.toLowerCase());
        expect(names, isNot(contains('authorization')));
      }
    });
  });
}
