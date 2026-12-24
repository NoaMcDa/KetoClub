import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/history_client.dart';

import '../../fakes/fake_app_check_token_provider.dart';
import '../../fakes/fake_auth_service.dart';

final _item = HistoryItem(
  ref: const VenueRef(source: MenuSource.website, platformId: 'https://g.test'),
  kind: HistoryKind.like,
  changedAt: DateTime.utc(2026, 12, 24),
);

const _empty = <String, Object?>{
  'account': 'a',
  'copy_id': null,
  'stopped': false,
  'items': <Object?>[],
};

typedef _Rig = ({BackendHistoryClient client, List<http.Request> requests});

_Rig _rig(Object? body, {int status = 200, bool signedIn = true, Uri? base}) {
  final requests = <http.Request>[];
  return (
    client: BackendHistoryClient(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response.bytes(
          body == null ? const <int>[] : utf8.encode(jsonEncode(body)),
          status,
        );
      }),
      baseUrl: base ?? Uri.parse('https://api.ketoclub.test/'),
      authService: FakeAuthService()
        ..current = signedIn ? const AuthUser('u1') : null
        ..token = 'tok',
      appCheck: FakeAppCheckTokenProvider(),
    ),
    requests: requests,
  );
}

void main() {
  group('BackendHistoryClient', () {
    test('read asks the route with the token', () async {
      final rig = _rig(<String, Object?>{
        ..._empty,
        'copy_id': 'c',
        'items': <Object?>[_item.toJson()],
      });

      final result = await rig.client.read();

      expect((result as HistoryLoaded).copy.items, [_item]);
      final request = rig.requests.single;
      expect(request.method, 'GET');
      expect('${request.url}', 'https://api.ketoclub.test/v1/me/history');
      expect(request.headers['Authorization'], 'Bearer tok');
    });

    test('send posts the changes, the account and whether to start', () async {
      final rig = _rig(_empty);

      await rig.client.send([_item], account: 'a', start: true);

      final request = rig.requests.single;
      expect(request.method, 'POST');
      expect(jsonDecode(utf8.decode(request.bodyBytes)), <String, Object?>{
        'account': 'a',
        'start': true,
        'changes': <Object?>[_item.toJson()],
      });
    });

    test('deleteCopy deletes, and says why when it could not', () async {
      final done = _rig(null, status: 204);
      expect(await done.client.deleteCopy(), isNull);
      expect(done.requests.single.method, 'DELETE');

      expect(
        await _rig(null, status: 500).client.deleteCopy(),
        AccountFailureReason.badResponse,
      );
    });

    test("the history's own refusals keep their reasons", () async {
      for (final (status, reason, expected) in [
        (403, 'passRequired', AccountFailureReason.passRequired),
        (409, 'otherAccount', AccountFailureReason.otherAccount),
        (413, 'historyFull', AccountFailureReason.historyFull),
        (503, 'notConfigured', AccountFailureReason.serverNotConfigured),
      ]) {
        final rig = _rig(<String, Object?>{
          'reason': reason,
          'status_code': status,
        }, status: status);

        final result = await rig.client.send([_item]);

        expect((result as HistoryFailed).reason, expected, reason: reason);
      }
    });

    test('a body of another shape is a bad response', () async {
      final result = await _rig(<String, Object?>{}).client.read();

      expect(
        (result as HistoryFailed).reason,
        AccountFailureReason.badResponse,
      );
    });

    test('signed out, or with no backend, it sends nothing', () async {
      final out = _rig(_empty, signedIn: false);
      expect(
        (await out.client.read() as HistoryFailed).reason,
        AccountFailureReason.signedOut,
      );
      expect(out.requests, isEmpty);

      final none = BackendHistoryClient(
        client: MockClient((_) async => fail('nothing may be sent')),
        baseUrl: null,
        authService: FakeAuthService(),
      );
      expect(none.isConfigured, isFalse);
      expect(
        (await none.read() as HistoryFailed).reason,
        AccountFailureReason.notConfigured,
      );
    });
  });
}
