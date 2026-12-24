import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';

import '../../fakes/fake_app_check_token_provider.dart';
import '../../fakes/fake_auth_service.dart';

final Uri _base = Uri.parse('https://api.ketoclub.test/');

/// A signed-in fake whose token is `tok`.
FakeAuthService _signedIn() => FakeAuthService()
  ..current = const AuthUser('u1')
  ..token = 'tok';

BackendAccountClient _client(
  http.Client client, {
  Uri? base,
  bool noBase = false,
  FakeAuthService? auth,
  FakeAppCheckTokenProvider? appCheck,
  Duration timeout = const Duration(seconds: 20),
}) => BackendAccountClient(
  client: client,
  baseUrl: noBase ? null : (base ?? _base),
  authService: auth ?? _signedIn(),
  appCheck: appCheck ?? FakeAppCheckTokenProvider(),
  timeout: timeout,
);

http.Response _json(Object body, int status) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: const <String, String>{'content-type': 'application/json'},
);

void main() {
  group('BackendAccountClient', () {
    test('read sends the bearer token to /v1/me', () async {
      // Arrange
      late http.Request seen;
      final client = _client(
        MockClient((request) async {
          seen = request;
          return _json(<String, Object?>{
            'nickname': null,
            'anonymous': true,
            'created_at': '2026-12-13T09:30:00Z',
          }, 200);
        }),
      );

      // Act
      final result = await client.read();

      // Assert
      expect(result, isA<ProfileLoaded>());
      expect((result as ProfileLoaded).profile, AccountProfile.fresh);
      expect(seen.method, 'GET');
      expect(seen.url.toString(), 'https://api.ketoclub.test/v1/me');
      expect(seen.headers['Authorization'], 'Bearer tok');
    });

    test('save puts the nickname and the choice as JSON', () async {
      late http.Request seen;
      final client = _client(
        MockClient((request) async {
          seen = request;
          return _json(<String, Object?>{
            'nickname': 'נועה',
            'anonymous': false,
            'created_at': '2026-12-13T09:30:00Z',
          }, 200);
        }),
      );

      final result = await client.save(nickname: 'נועה', anonymous: false);

      expect(
        (result as ProfileLoaded).profile,
        const AccountProfile(nickname: 'נועה', anonymous: false),
      );
      expect(seen.method, 'PUT');
      expect(seen.headers['Content-Type'], startsWith('application/json'));
      expect(jsonDecode(utf8.decode(seen.bodyBytes)), <String, Object?>{
        'nickname': 'נועה',
        'anonymous': false,
      });
    });

    test('delete answers AccountDeleted on 204', () async {
      late http.Request seen;
      final client = _client(
        MockClient((request) async {
          seen = request;
          return http.Response('', 204);
        }),
      );

      expect(await client.delete(), isA<AccountDeleted>());
      expect(seen.method, 'DELETE');
      expect(seen.headers['Authorization'], 'Bearer tok');
    });

    group('App Check (D52)', () {
      Map<String, String> profile() => <String, String>{
        'created_at': '2026-12-13T09:30:00Z',
      };

      test('save alone carries the token', () async {
        final seen = <http.Request>[];
        final appCheck = FakeAppCheckTokenProvider(answer: 'app-check-tok');
        final client = _client(
          MockClient((request) async {
            seen.add(request);
            return request.method == 'DELETE'
                ? http.Response('', 204)
                : _json(<String, Object?>{
                    ...profile(),
                    'nickname': null,
                    'anonymous': true,
                  }, 200);
          }),
          appCheck: appCheck,
        );

        await client.read();
        await client.save(nickname: null, anonymous: true);
        await client.delete();

        expect(seen.map((r) => r.method), <String>['GET', 'PUT', 'DELETE']);
        expect(seen.map((r) => r.headers['X-Firebase-AppCheck']), <String?>[
          null,
          'app-check-tok',
          null,
        ]);
        // Asked for only as the write was about to go.
        expect(appCheck.calls, 1);
      });

      test('save with no token sends no header', () async {
        late http.Request seen;
        final client = _client(
          MockClient((request) async {
            seen = request;
            return _json(<String, Object?>{
              ...profile(),
              'nickname': null,
              'anonymous': true,
            }, 200);
          }),
        );

        await client.save(nickname: null, anonymous: true);

        expect(seen.headers.containsKey('X-Firebase-AppCheck'), isFalse);
      });

      test('no token is asked for when nothing is sent', () async {
        final appCheck = FakeAppCheckTokenProvider(answer: 'tok');
        final client = _client(
          MockClient((_) async => http.Response('', 500)),
          auth: FakeAuthService(),
          appCheck: appCheck,
        );

        await client.save(nickname: 'Noa', anonymous: false);

        expect(appCheck.calls, 0);
      });
    });

    test('with no backend nothing is read or sent', () async {
      var sent = 0;
      final auth = _signedIn();
      final client = _client(
        MockClient((_) async {
          sent++;
          return http.Response('', 200);
        }),
        noBase: true,
        auth: auth,
      );

      expect(client.isConfigured, isFalse);
      expect(
        ((await client.read()) as ProfileFailed).reason,
        AccountFailureReason.notConfigured,
      );
      expect(
        ((await client.delete()) as DeletionFailed).reason,
        AccountFailureReason.notConfigured,
      );
      expect(sent, 0);
    });

    test('openPass posts the code to /v1/me/pass and reads the profile '
        '(D105)', () async {
      late http.Request seen;
      final client = _client(
        MockClient((request) async {
          seen = request;
          return _json(<String, Object?>{
            'nickname': null,
            'anonymous': true,
            'menus': <String, Object?>{
              'limit': 30,
              'left': 30,
              'pass_until': '2027-01-22',
              'again_on': null,
            },
          }, 200);
        }),
      );

      final result = await client.openPass('ABCD-EFGH-JKMN');

      expect(seen.method, 'POST');
      expect(seen.url.toString(), 'https://api.ketoclub.test/v1/me/pass');
      expect(seen.headers['Authorization'], 'Bearer tok');
      expect(jsonDecode(seen.body), {'code': 'ABCD-EFGH-JKMN'});
      expect(
        (result as ProfileLoaded).profile.menus,
        MenusLeft(limit: 30, left: 30, passUntil: DateTime(2027, 1, 22)),
      );
    });

    final codeCases = <(int, String), AccountFailureReason>{
      (404, 'passCodeUnknown'): AccountFailureReason.passCodeUnknown,
      (409, 'passCodeUsed'): AccountFailureReason.passCodeUsed,
      (410, 'passCodeEnded'): AccountFailureReason.passCodeEnded,
      (503, 'notConfigured'): AccountFailureReason.serverNotConfigured,
      (429, 'rateLimited'): AccountFailureReason.rateLimited,
    };
    for (final MapEntry(key: (status, reason), value: expected)
        in codeCases.entries) {
      test('a code answered $status $reason reads as $expected', () async {
        final client = _client(
          MockClient((_) async => _json({'reason': reason}, status)),
        );

        final result = await client.openPass('ABCD-EFGH-JKMN');

        expect((result as ProfileFailed).reason, expected);
      });
    }

    test('openPass sends nothing without a token, and a build with no '
        'backend has none', () async {
      final client = _client(
        MockClient((_) async => fail('nothing is sent')),
        auth: FakeAuthService(),
      );

      expect(
        (await client.openPass('x') as ProfileFailed).reason,
        AccountFailureReason.signedOut,
      );
      expect(
        (await const NoAccountClient().openPass('x') as ProfileFailed).reason,
        AccountFailureReason.notConfigured,
      );
    });

    final tokenCases = <AuthFailureReason, AccountFailureReason>{
      AuthFailureReason.signedOut: AccountFailureReason.signedOut,
      AuthFailureReason.notConfigured: AccountFailureReason.notConfigured,
      AuthFailureReason.network: AccountFailureReason.backendUnreachable,
      AuthFailureReason.failed: AccountFailureReason.badResponse,
      AuthFailureReason.cancelled: AccountFailureReason.badResponse,
      AuthFailureReason.rejected: AccountFailureReason.badResponse,
      AuthFailureReason.unsupported: AccountFailureReason.badResponse,
      AuthFailureReason.popupBlocked: AccountFailureReason.badResponse,
    };
    for (final MapEntry(key: auth, value: expected) in tokenCases.entries) {
      test('no token ($auth) sends nothing and reads as $expected', () async {
        var sent = 0;
        final client = BackendAccountClient(
          client: MockClient((_) async {
            sent++;
            return http.Response('', 200);
          }),
          baseUrl: _base,
          authService: _NoToken(auth),
        );

        final result = await client.save(nickname: null, anonymous: true);

        expect((result as ProfileFailed).reason, expected);
        expect(sent, 0);
      });
    }

    final statusCases = <(int, String?), AccountFailureReason>{
      (401, 'unauthorized'): AccountFailureReason.signedOut,
      // App Check (D52): not a sign-out.
      (401, 'appCheckRequired'): AccountFailureReason.appNotVerified,
      (503, 'appCheckUnavailable'): AccountFailureReason.identityUnavailable,
      (429, 'rateLimited'): AccountFailureReason.rateLimited,
      (404, null): AccountFailureReason.serverNotConfigured,
      (503, 'notConfigured'): AccountFailureReason.serverNotConfigured,
      (503, 'identityUnavailable'): AccountFailureReason.identityUnavailable,
      (503, 'other'): AccountFailureReason.badResponse,
      (422, 'nicknameTooShort'): AccountFailureReason.nicknameTooShort,
      (422, 'nicknameTooLong'): AccountFailureReason.nicknameTooLong,
      (422, 'nicknameCharacters'): AccountFailureReason.nicknameCharacters,
      (422, 'nicknameReserved'): AccountFailureReason.nicknameReserved,
      (422, 'nicknameRequired'): AccountFailureReason.nicknameRequired,
      (422, null): AccountFailureReason.badResponse,
      (500, 'internalError'): AccountFailureReason.badResponse,
    };
    for (final MapEntry(key: (status, reason), value: expected)
        in statusCases.entries) {
      test('$status $reason reads as $expected', () async {
        final client = _client(
          MockClient(
            (_) async => reason == null
                ? http.Response('not json', status)
                : _json(<String, Object?>{
                    'reason': reason,
                    'status_code': status,
                  }, status),
          ),
        );

        final saved = await client.save(nickname: 'Noa', anonymous: false);
        final deleted = await client.delete();

        expect((saved as ProfileFailed).reason, expected);
        expect((deleted as DeletionFailed).reason, expected);
      });
    }

    test('a 200 of another shape is badResponse', () async {
      final client = _client(
        MockClient((_) async => _json(<String, Object?>{'anonymous': 1}, 200)),
      );

      expect(
        ((await client.read()) as ProfileFailed).reason,
        AccountFailureReason.badResponse,
      );
    });

    test('a thrown transport error is backendUnreachable', () async {
      final client = _client(
        MockClient((_) async => throw http.ClientException('down')),
      );

      expect(
        ((await client.read()) as ProfileFailed).reason,
        AccountFailureReason.backendUnreachable,
      );
      expect(
        ((await client.delete()) as DeletionFailed).reason,
        AccountFailureReason.backendUnreachable,
      );
    });

    test('no answer in time is a timeout', () async {
      final never = Completer<http.Response>();
      final client = _client(
        MockClient((_) => never.future),
        timeout: const Duration(milliseconds: 10),
      );

      expect(
        ((await client.read()) as ProfileFailed).reason,
        AccountFailureReason.timeout,
      );
    });

    test('a base with a path keeps it', () async {
      late Uri seen;
      final client = _client(
        MockClient((request) async {
          seen = request.url;
          return http.Response('', 204);
        }),
        base: Uri.parse('https://example.test/api'),
      );

      await client.delete();

      expect(seen.toString(), 'https://example.test/api/v1/me');
    });
  });

  group('NoAccountClient', () {
    test('answers notConfigured to everything', () async {
      const client = NoAccountClient();

      expect(client.isConfigured, isFalse);
      expect(
        ((await client.read()) as ProfileFailed).reason,
        AccountFailureReason.notConfigured,
      );
      expect(
        ((await client.save(
          nickname: 'x',
          anonymous: false,
        )) as ProfileFailed).reason,
        AccountFailureReason.notConfigured,
      );
      expect(
        ((await client.delete()) as DeletionFailed).reason,
        AccountFailureReason.notConfigured,
      );
    });
  });
}

/// An [AuthService] whose token is always refused for [reason].
final class _NoToken implements AuthService {
  new(this.reason);

  final AuthFailureReason reason;

  @override
  bool get isConfigured => true;

  @override
  List<SignInProvider> get providers => const <SignInProvider>[];

  @override
  Future<IdTokenResult> idToken() async => NoIdToken(reason);

  @override
  Future<AuthUser?> restore() async => null;

  @override
  Future<void> prepare() async {}

  @override
  Future<SignInResult> signIn(SignInProvider provider) async =>
      SignInFailed(reason);

  @override
  Future<void> signOut() async {}
}
