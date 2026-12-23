// Flow test (FLOW_TEST_CONVENTIONS.md; architecture.md D50, issues #658,
// #663): a contributor signs in from Settings, picks a nickname, signs out,
// signs in again and deletes the account. The sign-in itself is a fake (no
// Firebase, no provider window); the profile goes through the real
// BackendAccountClient to a faked `/v1/me`, so the flow also proves what
// reaches the server: the bearer token and the install id, on `/v1/me`
// alone.

import 'dart:convert';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/storage/account_hint_store.dart';
import 'package:ketoclub/widgets/account_panel.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';

import 'flow_support.dart';

final AppLocalizations _en = AppLocalizationsEn();

/// A sign-in that always succeeds as one user, with no window.
final class _FlowAuth implements AuthService {
  /// A sign-in offering what this build would, with Apple's behind its
  /// build setting (D70).
  new({this.appleSignIn = false});

  final bool appleSignIn;
  AuthUser? current;
  final List<SignInProvider> signIns = <SignInProvider>[];

  @override
  bool get isConfigured => true;

  @override
  List<SignInProvider> get providers => providersFor(
    runsInBrowser: true,
    platform: TargetPlatform.iOS,
    appleSignIn: appleSignIn,
  );

  @override
  Future<AuthUser?> restore() async => current;

  @override
  Future<void> prepare() async {}

  @override
  Future<SignInResult> signIn(SignInProvider provider) async {
    signIns.add(provider);
    return SignedIn(current = const AuthUser('flow-uid'));
  }

  @override
  Future<void> signOut() async => current = null;

  @override
  Future<IdTokenResult> idToken() async => current == null
      ? const NoIdToken(AuthFailureReason.signedOut)
      : const IdToken('flow-token');
}

/// The hint, in memory.
final class _FlowHints implements AccountHintStore {
  bool signedIn = false;

  @override
  Future<bool> wasSignedIn() async => signedIn;

  @override
  Future<void> setSignedIn({required bool signedIn}) async =>
      this.signedIn = signedIn;
}

/// `/v1/me` as the backend answers it, one profile in memory.
final class _FlowServer {
  Map<String, Object?>? profile;
  final List<http.Request> requests = <http.Request>[];

  late final http.Client client = MockClient((request) async {
    requests.add(request);
    if (request.url.path != '/v1/me') return http.Response('', 404);
    if (request.headers['Authorization'] != 'Bearer flow-token') {
      return _json(<String, Object?>{
        'reason': 'unauthorized',
        'status_code': 401,
      }, 401);
    }
    switch (request.method) {
      case 'GET':
        return _json(profile ??= _fresh(), 200);
      case 'PUT':
        final body = jsonDecode(request.body) as Map<String, Object?>;
        profile = <String, Object?>{
          ..._fresh(),
          'nickname': body['nickname'],
          'anonymous': body['anonymous'],
        };
        return _json(profile!, 200);
      case 'DELETE':
        profile = null;
        return http.Response('', 204);
    }
    return http.Response('', 405);
  });

  static Map<String, Object?> _fresh() => <String, Object?>{
    'nickname': null,
    'anonymous': true,
    'created_at': '2026-12-13T09:30:00Z',
  };

  static http.Response _json(Object body, int status) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: const <String, String>{'content-type': 'application/json'},
  );
}

/// The app with [auth] as its sign-in and [server] as its backend.
FakeAppDependencies _fakesWith(_FlowAuth auth, _FlowServer server) =>
    FakeAppDependencies()
      ..backendConfigured = true
      ..authService = auth
      ..accountHints = _FlowHints()
      ..accountClient = BackendAccountClient(
        client: server.client,
        baseUrl: Uri.parse('https://backend.flow.test'),
        authService: auth,
        installIdStore: FlowFakeInstallIdStore(),
      );

Future<void> _openSettingsAccount(WidgetTester tester) async {
  await tapAndSettle(tester, navDestination(_en.navSettings));
  await tester.ensureVisible(find.text(_en.accountSectionTitle));
  await tester.pumpAndSettle();
}

Future<void> _signInWithGoogle(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(accountSignInRowKey));
  await tapAndSettle(tester, find.byKey(accountSignInRowKey));
  expect(find.text(_en.accountSignInTitle), findsOneWidget);
  expect(find.text(_en.accountSignInPrivacy), findsOneWidget);
  await tapAndSettle(tester, find.byKey(signInGoogleKey));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Account flow', () {
    testWidgets('sign in, pick a nickname, sign out, sign in again and '
        'delete the account', (tester) async {
      // Setup
      final auth = _FlowAuth();
      final server = _FlowServer();
      final fakes = _fakesWith(auth, server);
      await pumpApp(tester, fakes);

      // Signed out, nothing is asked of the server.
      await _openSettingsAccount(tester);
      expect(find.byKey(accountSignInRowKey), findsOneWidget);
      expect(server.requests, isEmpty);

      // Act: sign in with Google.
      await _signInWithGoogle(tester);

      // Assert: signed in, anonymous by default, the profile read once
      // with the token and the install id.
      expect(find.byType(SignInSheet), findsNothing);
      expect(find.text(_en.accountShownAnonymous), findsOneWidget);
      expect(auth.signIns, [SignInProvider.google]);
      expect(server.requests.single.method, 'GET');
      expect(
        server.requests.single.headers['X-KetoClub-Install-Id'],
        FlowFakeInstallIdStore.fixedId,
      );

      // Act: show contributions under a nickname.
      await tester.ensureVisible(find.byKey(accountAnonymousSwitchKey));
      await tapAndSettle(tester, find.byKey(accountAnonymousSwitchKey));
      await tester.enterText(find.byKey(accountNicknameFieldKey), 'קטו נועה');
      await tester.ensureVisible(find.byKey(accountSaveKey));
      await tapAndSettle(tester, find.byKey(accountSaveKey));

      // Assert
      expect(find.text(_en.accountSaved), findsOneWidget);
      expect(find.text(_en.accountShownAs('קטו נועה')), findsOneWidget);
      expect(server.profile?['nickname'], 'קטו נועה');
      expect(server.profile?['anonymous'], isFalse);

      // Act: sign out.
      await tester.ensureVisible(find.byKey(accountSignOutKey));
      await tapAndSettle(tester, find.byKey(accountSignOutKey));
      expect(find.byKey(accountSignInRowKey), findsOneWidget);

      // Act: sign in again: the nickname is still there.
      await _signInWithGoogle(tester);
      expect(find.text(_en.accountShownAs('קטו נועה')), findsOneWidget);

      // Act: delete the account, confirming.
      await tester.ensureVisible(find.byKey(accountDeleteKey));
      await tapAndSettle(tester, find.byKey(accountDeleteKey));
      expect(find.text(_en.accountDeleteConfirmTitle), findsOneWidget);
      await tapAndSettle(tester, find.byKey(accountDeleteConfirmKey));

      // Assert: deleted on the server, signed out here.
      expect(find.text(_en.accountDeleted), findsOneWidget);
      expect(find.byKey(accountSignInRowKey), findsOneWidget);
      expect(server.profile, isNull);
      expect(server.requests.last.method, 'DELETE');
      expect(auth.current, isNull);
      // Every request went to /v1/me with the token: nothing else was
      // sent with it.
      for (final request in server.requests) {
        expect(request.url.path, '/v1/me');
        expect(request.headers['Authorization'], 'Bearer flow-token');
      }
    });

    testWidgets('the sheet offers one button, Google, and nothing names '
        'Apple', (tester) async {
      // Setup
      final auth = _FlowAuth();
      final fakes = _fakesWith(auth, _FlowServer());
      await pumpApp(tester, fakes);

      // Act: open the sheet from Settings.
      await _openSettingsAccount(tester);
      expect(find.text(_en.accountSignInRowSubtitle), findsOneWidget);
      expect(find.textContaining('Apple'), findsNothing);
      await tester.ensureVisible(find.byKey(accountSignInRowKey));
      await tapAndSettle(tester, find.byKey(accountSignInRowKey));

      // Assert: one way to sign in.
      expect(find.byKey(signInGoogleKey), findsOneWidget);
      expect(find.byKey(signInAppleKey), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SignInSheet),
          matching: find.byType(FilledButton),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Apple'), findsNothing);

      // Act: change your mind.
      await tapAndSettle(tester, find.text(_en.accountNotNow));

      // Assert
      expect(find.byType(SignInSheet), findsNothing);
      expect(auth.signIns, isEmpty);
    });

    testWidgets('with Apple sign-in turned on, Apple signs in too', (
      tester,
    ) async {
      // Setup
      final auth = _FlowAuth(appleSignIn: true);
      final fakes = _fakesWith(auth, _FlowServer());
      await pumpApp(tester, fakes);

      // Act
      await _openSettingsAccount(tester);
      await tester.ensureVisible(find.byKey(accountSignInRowKey));
      await tapAndSettle(tester, find.byKey(accountSignInRowKey));
      expect(find.byKey(signInGoogleKey), findsOneWidget);
      await tapAndSettle(tester, find.byKey(signInAppleKey));

      // Assert
      expect(find.byType(SignInSheet), findsNothing);
      expect(auth.signIns, [SignInProvider.apple]);
    });

    testWidgets('a build without sign-in says it is not available yet', (
      tester,
    ) async {
      // Setup: the default flow dependencies have no sign-in.
      final fakes = FakeAppDependencies();
      await pumpApp(tester, fakes);

      // Act
      await _openSettingsAccount(tester);

      // Assert
      final row = tester.widget<ListTile>(find.byKey(accountSignInRowKey));
      expect(row.enabled, isFalse);
      expect(find.text(_en.accountUnavailable), findsOneWidget);
    });
  });
}
