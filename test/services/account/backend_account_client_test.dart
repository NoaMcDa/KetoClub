import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';

import '../../fakes/fake_auth_service.dart';
import '../../fakes/fake_install_id_store.dart';

final Uri _base = Uri.parse('https://api.ketoclub.test/');

const String _installId = '0123456789abcdef0123456789abcdef';

/// A signed-in fake whose token is `tok`.
FakeAuthService _signedIn() => FakeAuthService()
  ..current = const AuthUser('u1')
  ..token = 'tok';

BackendAccountClient _client(
  http.Client client, {
  Uri? base,
  bool noBase = false,
  FakeAuthService? auth,
  Duration timeout = const Duration(seconds: 20),
}) => BackendAccountClient(
  client: client,
  baseUrl: noBase ? null : (base ?? _base),
  authService: auth ?? _signedIn(),
  installIdStore: FakeInstallIdStore(installId: _installId),
  timeout: timeout,
);

http.Response _json(Object body, int status) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: const <String, String>{'content-type': 'application/json'},
);

void main() {
  group('BackendAccountClient', () {
    test('read sends the bearer token and the install id to /v1/me', () async {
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
      expect(seen.headers['X-KetoClub-Install-Id'], _installId);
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
          installIdStore: FakeInstallIdStore(),
        );

        final result = await client.save(nickname: null, anonymous: true);

        expect((result as ProfileFailed).reason, expected);
        expect(sent, 0);
      });
    }

    final statusCases = <(int, String?), AccountFailureReason>{
      (401, 'unauthorized'): AccountFailureReason.signedOut,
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
