import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/account/firebase_auth_service.dart';
import 'package:ketoclub/services/account/firebase_config.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

const FirebaseConfig _config = FirebaseConfig(
  apiKey: 'key',
  appId: '1:2:ios:3',
  messagingSenderId: '2',
  projectId: 'ketoclub-test',
  authDomain: 'ketoclub-test.firebaseapp.com',
  iosBundleId: 'club.keto.app',
  googleClientId: 'ios-client',
);

void main() {
  group('FirebaseAuthService with no configuration', () {
    // Nothing here may reach a plugin: the tests run with no binding.
    final service = FirebaseAuthService(
      config: null,
      runsInBrowser: false,
      platform: TargetPlatform.iOS,
    );

    test('offers no provider and starts nothing', () async {
      expect(service.isConfigured, isFalse);
      expect(service.providers, isEmpty);
      expect(await service.restore(), isNull);
      await service.prepare();
      await service.signOut();
    });

    test('answers notConfigured to a sign-in and a token', () async {
      final signIn = await service.signIn(SignInProvider.google);
      final token = await service.idToken();

      expect((signIn as SignInFailed).reason, AuthFailureReason.notConfigured);
      expect((token as NoIdToken).reason, AuthFailureReason.notConfigured);
    });
  });

  group('FirebaseAuthService with a configuration', () {
    test('offers the platform providers without starting Firebase', () {
      final android = FirebaseAuthService(
        config: _config,
        runsInBrowser: false,
        platform: TargetPlatform.android,
      );

      expect(android.isConfigured, isTrue);
      expect(android.providers, <SignInProvider>[SignInProvider.google]);
    });

    test('offers Apple only when the build turns it on (D70)', () async {
      FirebaseAuthService web({required bool appleSignIn}) =>
          FirebaseAuthService(
            config: _config,
            runsInBrowser: true,
            platform: TargetPlatform.iOS,
            appleSignIn: appleSignIn,
          );

      final off = web(appleSignIn: false);
      expect(off.providers, <SignInProvider>[SignInProvider.google]);
      final refused = await off.signIn(SignInProvider.apple);
      expect((refused as SignInFailed).reason, AuthFailureReason.unsupported);
      expect(web(appleSignIn: true).providers, <SignInProvider>[
        SignInProvider.google,
        SignInProvider.apple,
      ]);
    });

    test('prepares nothing outside a browser', () async {
      // No binding and no Firebase: preparing on a phone must not start it.
      await FirebaseAuthService(
        config: _config,
        runsInBrowser: false,
        platform: TargetPlatform.iOS,
      ).prepare();
    });

    test('refuses a provider this platform does not offer', () async {
      final android = FirebaseAuthService(
        config: _config,
        runsInBrowser: false,
        platform: TargetPlatform.android,
      );

      final result = await android.signIn(SignInProvider.apple);

      expect((result as SignInFailed).reason, AuthFailureReason.unsupported);
    });
  });

  test('firebaseOptions carries every configured value', () {
    final options = firebaseOptions(_config);

    expect(options.apiKey, 'key');
    expect(options.appId, '1:2:ios:3');
    expect(options.messagingSenderId, '2');
    expect(options.projectId, 'ketoclub-test');
    expect(options.authDomain, 'ketoclub-test.firebaseapp.com');
    expect(options.iosBundleId, 'club.keto.app');
    expect(options.iosClientId, 'ios-client');
  });

  group('failure mapping', () {
    test('Firebase codes', () {
      const cases = <String, AuthFailureReason>{
        'network-request-failed': AuthFailureReason.network,
        'popup-closed-by-user': AuthFailureReason.cancelled,
        'web-context-canceled': AuthFailureReason.cancelled,
        'user-disabled': AuthFailureReason.rejected,
        'account-exists-with-different-credential': AuthFailureReason.rejected,
        'operation-not-allowed': AuthFailureReason.notConfigured,
        'unauthorized-domain': AuthFailureReason.notConfigured,
        'operation-not-supported-in-this-environment':
            AuthFailureReason.unsupported,
        'popup-blocked': AuthFailureReason.popupBlocked,
        'something-new': AuthFailureReason.failed,
      };
      for (final MapEntry(key: code, value: reason) in cases.entries) {
        expect(authFailureForFirebaseCode(code), reason, reason: code);
      }
    });

    test('google_sign_in codes', () {
      expect(
        authFailureForGoogle(GoogleSignInExceptionCode.canceled),
        AuthFailureReason.cancelled,
      );
      expect(
        authFailureForGoogle(
          GoogleSignInExceptionCode.clientConfigurationError,
        ),
        AuthFailureReason.notConfigured,
      );
      expect(
        authFailureForGoogle(
          GoogleSignInExceptionCode.providerConfigurationError,
        ),
        AuthFailureReason.notConfigured,
      );
      expect(
        authFailureForGoogle(GoogleSignInExceptionCode.userMismatch),
        AuthFailureReason.rejected,
      );
      expect(
        authFailureForGoogle(GoogleSignInExceptionCode.interrupted),
        AuthFailureReason.failed,
      );
    });

    test('sign_in_with_apple codes', () {
      expect(
        authFailureForApple(AuthorizationErrorCode.canceled),
        AuthFailureReason.cancelled,
      );
      expect(
        authFailureForApple(AuthorizationErrorCode.invalidResponse),
        AuthFailureReason.rejected,
      );
      expect(
        authFailureForApple(AuthorizationErrorCode.failed),
        AuthFailureReason.failed,
      );
    });
  });

  group('nonce', () {
    test('is 32 characters from the allowed set, different each time', () {
      final first = newSignInNonce();
      final second = newSignInNonce();

      expect(first, hasLength(32));
      expect(first, matches(RegExp(r'^[0-9A-Za-z\-._]+$')));
      expect(first, isNot(second));
    });

    test('is deterministic for a seeded source', () {
      expect(
        newSignInNonce(length: 8, random: Random(1)),
        newSignInNonce(length: 8, random: Random(1)),
      );
    });

    test('hashes as lowercase hex SHA-256', () {
      expect(
        sha256OfNonce('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });
  });

  group('FirebaseAppCheckTokenProvider (D52)', () {
    test('starts nothing at construction', () {
      final provider = FirebaseAppCheckTokenProvider(
        config: _config,
        runsInBrowser: false,
        debug: false,
      );

      expect(provider.config, same(_config));
      expect(provider.timeout, const Duration(seconds: 5));
    });

    test('answers no token, never an error, when Firebase cannot '
        'start', () async {
      // No binding and no plugin here: starting Firebase fails, and the
      // write would go out with no token.
      final provider = FirebaseAppCheckTokenProvider(
        config: _config,
        runsInBrowser: true,
        debug: true,
        timeout: const Duration(milliseconds: 200),
      );

      expect(await provider.token(), isNull);
      // A failed start is tried again, and fails the same way.
      expect(await provider.token(), isNull);
    });
  });
}
