import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/services/community/moderation_client.dart';

final Uri _base = Uri.parse('https://api.ketoclub.test/root');

const String _token = 'a-test-operator-token-of-32-characters';

Map<String, Object?> _item({String status = 'pending'}) => <String, Object?>{
  'id': 'abc',
  'kind': 'restaurantReport',
  'status': status,
  'restaurant': null,
  'content': <String, Object?>{'name': 'Hamosad'},
  'author': null,
  'from_account': false,
  'reports': 1,
  'report_reasons': <String, Object?>{'spam': 1},
  'queued_at': '2026-12-14T09:00:00Z',
  'due_at': '2026-12-16T09:00:00Z',
  'overdue': false,
};

BackendModerationClient _build(MockClient transport, {bool noBase = false}) =>
    BackendModerationClient(
      client: transport,
      baseUrl: noBase ? null : _base,
      timeout: const Duration(seconds: 1),
    );

BackendModerationClient _answering(int status, [String body = '{}']) =>
    _build(MockClient((_) async => http.Response(body, status)));

String _error(String reason) => jsonEncode(<String, Object?>{'reason': reason});

void main() {
  test('reads the queue with the token as Bearer and no install id', () async {
    // Arrange
    final requests = <http.Request>[];
    final client = _build(
      MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, Object?>{
            'items': <Object?>[_item()],
            'more': false,
            'review_hours': 48,
          }),
          200,
        );
      }),
    );

    // Act
    final result = await client.queue(' $_token ', limit: 500);

    // Assert
    final queue = (result as ModerationDone<ModerationQueue>).value;
    expect(queue.items.single.id, 'abc');
    final request = requests.single;
    expect(request.method, 'GET');
    expect(
      request.url.toString(),
      'https://api.ketoclub.test/root/v1/admin/queue?limit=200',
    );
    expect(request.headers['Authorization'], 'Bearer $_token');
    final names = request.headers.keys.map((name) => name.toLowerCase());
    expect(names, isNot(contains('x-ketoclub-install-id')));
  });

  test('a review posts the action, a trimmed note and an id escaped into '
      'the path', () async {
    final requests = <http.Request>[];
    final client = _build(
      MockClient((request) async {
        requests.add(request);
        return http.Response(jsonEncode(_item(status: 'approved')), 200);
      }),
    );

    final result = await client.review(
      _token,
      'a/b',
      ReviewAction.approve,
      note: '  duplicate  ',
    );

    final item = (result as ModerationDone<ModerationItem>).value;
    expect(item.status, ContributionStatus.approved);
    final request = requests.single;
    expect(request.method, 'POST');
    expect(request.url.path, '/root/v1/admin/contributions/a%2Fb/review');
    expect(jsonDecode(request.body), <String, Object?>{
      'action': 'approve',
      'note': 'duplicate',
    });
  });

  test('an edit sends its content, and a blank note is left out', () async {
    final requests = <http.Request>[];
    final client = _build(
      MockClient((request) async {
        requests.add(request);
        return http.Response(jsonEncode(_item()), 200);
      }),
    );

    await client.review(
      _token,
      'abc',
      ReviewAction.edit,
      note: '   ',
      content: <String, Object?>{'text': 'Salad instead'},
    );

    expect(jsonDecode(requests.single.body), <String, Object?>{
      'action': 'edit',
      'content': <String, Object?>{'text': 'Salad instead'},
    });
  });

  test("reads the log, one contribution's entries when asked", () async {
    final requests = <http.Request>[];
    final client = _build(
      MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, Object?>{
            'entries': <Object?>[
              <String, Object?>{
                'contribution_id': 'abc',
                'kind': 'restaurantReport',
                'action': 'approved',
                'from_status': 'pending',
                'to_status': 'approved',
                'at': '2026-12-15T10:00:00Z',
                'note': null,
                'changed': <Object?>[],
              },
              'not an entry',
            ],
          }),
          200,
        );
      }),
    );

    final result = await client.log(_token, contributionId: 'abc');

    final entries = (result as ModerationDone<List<ModerationLogEntry>>).value;
    expect(entries.single.action, 'approved');
    expect(requests.single.url.queryParameters, <String, String>{
      'limit': '100',
      'contribution_id': 'abc',
    });
  });

  test('with no backend, or no token, nothing is sent', () async {
    var sent = 0;
    final transport = MockClient((_) async {
      sent++;
      return http.Response('{}', 200);
    });

    final none = _build(transport, noBase: true);
    final blank = _build(transport);

    expect(none.isConfigured, isFalse);
    expect(
      (await none.queue(_token) as ModerationFailed).reason,
      ModerationFailureReason.notConfigured,
    );
    expect(
      (await blank.queue('  ') as ModerationFailed).reason,
      ModerationFailureReason.tokenRejected,
    );
    expect(sent, 0);
  });

  test('maps every failure to its own reason', () async {
    final cases = <BackendModerationClient, ModerationFailureReason>{
      _answering(401, _error('unauthorized')):
          ModerationFailureReason.tokenRejected,
      _answering(429): ModerationFailureReason.tooManyAttempts,
      _answering(503, _error('notConfigured')):
          ModerationFailureReason.serverNotConfigured,
      _answering(404, _error('contributionNotFound')):
          ModerationFailureReason.notFound,
      _answering(404, '{"detail": "Not Found"}'):
          ModerationFailureReason.backendUnreachable,
      _answering(409, _error('invalidTransition')):
          ModerationFailureReason.alreadyDecided,
      _answering(422, _error('notEditable')):
          ModerationFailureReason.notEditable,
      _answering(500): ModerationFailureReason.badResponse,
      _answering(200, '[]'): ModerationFailureReason.badResponse,
      _answering(200, '<html>'): ModerationFailureReason.badResponse,
      _build(MockClient((_) async => throw http.ClientException('down'))):
          ModerationFailureReason.backendUnreachable,
      _build(MockClient((_) => Completer<http.Response>().future)):
          ModerationFailureReason.timeout,
    };

    for (final MapEntry(key: client, value: reason) in cases.entries) {
      final queue = await client.queue(_token);
      final review = await client.review(_token, 'abc', ReviewAction.reject);
      final log = await client.log(_token);
      expect((queue as ModerationFailed).reason, reason, reason: '$reason');
      expect((review as ModerationFailed).reason, reason, reason: '$reason');
      expect((log as ModerationFailed).reason, reason, reason: '$reason');
    }
  });

  group('codes for passes (D103)', () {
    test('asks for the pass by name and reads the code', () async {
      late http.Request sent;
      final client = _build(
        MockClient((request) async {
          sent = request;
          return http.Response('{"code": "ABCD-EFGH-JKMN"}', 200);
        }),
      );

      final result = await client.makePassCode(_token, PassKind.year);

      expect((result as ModerationDone<String>).value, 'ABCD-EFGH-JKMN');
      expect(sent.method, 'POST');
      expect(sent.url.path, '/root/v1/admin/pass-codes');
      expect(sent.headers['Authorization'], 'Bearer $_token');
      expect(jsonDecode(sent.body), {'kind': 'year'});
    });

    test('says when passes are off, and what else went wrong', () async {
      final cases = <ModerationClient, ModerationFailureReason>{
        _answering(503, _error('notConfigured')):
            ModerationFailureReason.passesOff,
        _answering(401, _error('unauthorized')):
            ModerationFailureReason.tokenRejected,
        _answering(200): ModerationFailureReason.badResponse,
        _build(MockClient((_) async => throw http.ClientException('down'))):
            ModerationFailureReason.backendUnreachable,
        const NoModerationClient(): ModerationFailureReason.notConfigured,
      };

      for (final MapEntry(key: client, value: reason) in cases.entries) {
        final result = await client.makePassCode(_token, PassKind.days30);
        expect((result as ModerationFailed).reason, reason);
      }
    });
  });

  test('NoModerationClient is never configured', () async {
    const client = NoModerationClient();

    expect(client.isConfigured, isFalse);
    expect(
      (await client.queue(_token) as ModerationFailed).reason,
      ModerationFailureReason.notConfigured,
    );
    expect(
      (await client.review(
        _token,
        'a',
        ReviewAction.approve,
      ) as ModerationFailed).reason,
      ModerationFailureReason.notConfigured,
    );
    expect(
      (await client.log(_token) as ModerationFailed).reason,
      ModerationFailureReason.notConfigured,
    );
  });

  group('trusted contributors (D62)', () {
    final account = <String, Object?>{
      'handle': '0123456789abcdef0123456789abcdef',
      'nickname': 'Noa',
      'trusted': true,
      'trusted_at': '2026-12-16T09:00:00Z',
    };

    test('marks a sender trusted by its contribution', () async {
      // Arrange
      final requests = <http.Request>[];
      final client = _build(
        MockClient((request) async {
          requests.add(request);
          return http.Response(jsonEncode(account), 200);
        }),
      );

      // Act
      final result = await client.setAuthorTrust(_token, 'abc', trusted: true);

      // Assert
      final done = (result as ModerationDone<TrustedAccount>).value;
      expect(done.nickname, 'Noa');
      expect(done.trusted, isTrue);
      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/root/v1/admin/contributions/abc/author-trust');
      expect(jsonDecode(request.body), <String, Object?>{'trusted': true});
    });

    test('lists the trusted accounts and unmarks one', () async {
      // Arrange
      final requests = <http.Request>[];
      final client = _build(
        MockClient((request) async {
          requests.add(request);
          return request.method == 'GET'
              ? http.Response(
                  jsonEncode(<String, Object?>{
                    'accounts': <Object?>[account, 'not an account'],
                  }),
                  200,
                )
              : http.Response(
                  jsonEncode(<String, Object?>{...account, 'trusted': false}),
                  200,
                );
        }),
      );

      // Act
      final listed = await client.trustedAccounts(_token);
      final removed = await client.untrust(
        _token,
        '0123456789abcdef0123456789abcdef',
      );

      // Assert
      final accounts = (listed as ModerationDone<List<TrustedAccount>>).value;
      expect(accounts.single.handle, '0123456789abcdef0123456789abcdef');
      expect(
        (removed as ModerationDone<TrustedAccount>).value.trusted,
        isFalse,
      );
      expect(requests.last.method, 'DELETE');
      expect(
        requests.last.url.path,
        '/root/v1/admin/trusted/0123456789abcdef0123456789abcdef',
      );
    });

    test('an unknown account is notFound, a bad body badResponse', () async {
      // Act
      final missing = await _answering(
        404,
        _error('accountNotFound'),
      ).untrust(_token, 'x');
      final garbled = await _answering(200, '[]').trustedAccounts(_token);
      final unreadable = await _answering(200)
          .setAuthorTrust(_token, 'abc', trusted: false);
      final none = await _build(
        MockClient((_) async => http.Response('{}', 200)),
        noBase: true,
      ).trustedAccounts(_token);

      // Assert
      expect(
        (missing as ModerationFailed<TrustedAccount>).reason,
        ModerationFailureReason.notFound,
      );
      expect(
        (garbled as ModerationFailed<List<TrustedAccount>>).reason,
        ModerationFailureReason.badResponse,
      );
      expect(
        (unreadable as ModerationFailed<TrustedAccount>).reason,
        ModerationFailureReason.badResponse,
      );
      expect(
        (none as ModerationFailed<List<TrustedAccount>>).reason,
        ModerationFailureReason.notConfigured,
      );
    });

    test('a build with no backend sends nothing', () async {
      // Arrange
      const client = NoModerationClient();

      // Act & Assert
      expect(
        await client.setAuthorTrust(_token, 'abc', trusted: true),
        isA<ModerationFailed<TrustedAccount>>(),
      );
      expect(
        await client.trustedAccounts(_token),
        isA<ModerationFailed<List<TrustedAccount>>>(),
      );
      expect(
        await client.untrust(_token, 'h'),
        isA<ModerationFailed<TrustedAccount>>(),
      );
    });
  });
}
