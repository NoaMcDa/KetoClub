import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/account/firebase_config.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// [AuthService] over Firebase Authentication (architecture.md D50): the
/// only file under `lib/` that imports `firebase_core`, `firebase_auth`,
/// `google_sign_in` or `sign_in_with_apple`.
///
/// * **Nothing starts at construction.** `Firebase.initializeApp` runs on
///   the first [signIn], or on a [restore] the caller asks for only when
///   the device remembers a session; with no [config] every call answers
///   [AuthFailureReason.notConfigured] and nothing is started at all.
/// * **Google** signs in with the provider's own window: Firebase's popup
///   in a browser, `google_sign_in`'s native sheet on Android and iOS,
///   whose ID token becomes a Firebase credential.
/// * **Apple** signs in with Firebase's popup in a browser and with
///   `sign_in_with_apple`'s native sheet on iOS and macOS, sent with a
///   hashed one-time nonce. No scope is asked for: no name, no email.
/// * Nothing here reads a user's name, email or photo, and nothing logs a
///   token or a uid.
final class FirebaseAuthService implements AuthService {
  /// A service for [config], or one that offers no sign-in when it is
  /// null. [runsInBrowser] and [platform] pick the providers and the
  /// sign-in windows.
  new({
    required this.config,
    required this.runsInBrowser,
    required this.platform,
  });

  /// The project to sign in to, or null when this build has none.
  final FirebaseConfig? config;

  /// Whether this is the web build.
  final bool runsInBrowser;

  /// The platform the app runs on.
  final TargetPlatform platform;

  Future<fb.FirebaseAuth>? _auth;
  Future<void>? _google;

  @override
  bool get isConfigured => config != null;

  @override
  List<SignInProvider> get providers => isConfigured
      ? providersFor(runsInBrowser: runsInBrowser, platform: platform)
      : const <SignInProvider>[];

  /// Firebase Auth for [config], starting Firebase once.
  Future<fb.FirebaseAuth> _firebaseAuth(FirebaseConfig config) {
    return _auth ??= () async {
      final app = Firebase.apps.isNotEmpty
          ? Firebase.app()
          : await Firebase.initializeApp(options: firebaseOptions(config));
      return fb.FirebaseAuth.instanceFor(app: app);
    }();
  }

  @override
  Future<AuthUser?> restore() async {
    final config = this.config;
    if (config == null) return null;
    try {
      final auth = await _firebaseAuth(config);
      final user = await auth.authStateChanges().first.timeout(
        const Duration(seconds: 10),
      );
      return user == null ? null : AuthUser(user.uid);
    } on Exception {
      _auth = null;
      return null;
    }
  }

  @override
  Future<void> prepare() async {
    final config = this.config;
    if (config == null || !runsInBrowser) return;
    try {
      await _firebaseAuth(config);
    } on Exception {
      // The sign-in itself will start again and say what went wrong.
      _auth = null;
    }
  }

  @override
  Future<SignInResult> signIn(SignInProvider provider) async {
    final config = this.config;
    if (config == null) {
      return const SignInFailed(AuthFailureReason.notConfigured);
    }
    if (!providers.contains(provider)) {
      return const SignInFailed(AuthFailureReason.unsupported);
    }
    final fb.FirebaseAuth auth;
    try {
      auth = await _firebaseAuth(config);
    } on Exception {
      _auth = null;
      return const SignInFailed(AuthFailureReason.notConfigured);
    }
    try {
      final credential = switch (provider) {
        SignInProvider.google => await _signInWithGoogle(auth, config),
        SignInProvider.apple => await _signInWithApple(auth),
      };
      final user = credential.user;
      if (user == null) return const SignInFailed(AuthFailureReason.failed);
      return SignedIn(AuthUser(user.uid));
    } on fb.FirebaseAuthException catch (error) {
      return SignInFailed(authFailureForFirebaseCode(error.code));
    } on GoogleSignInException catch (error) {
      return SignInFailed(authFailureForGoogle(error.code));
    } on SignInWithAppleAuthorizationException catch (error) {
      return SignInFailed(authFailureForApple(error.code));
    } on FirebaseException catch (error) {
      return SignInFailed(authFailureForFirebaseCode(error.code));
    } on Exception {
      return const SignInFailed(AuthFailureReason.failed);
    }
  }

  Future<fb.UserCredential> _signInWithGoogle(
    fb.FirebaseAuth auth,
    FirebaseConfig config,
  ) async {
    if (runsInBrowser) {
      return await auth.signInWithPopup(fb.GoogleAuthProvider());
    }
    await (_google ??= GoogleSignIn.instance.initialize(
      clientId: config.googleClientId,
      serverClientId: config.googleServerClientId,
    ));
    final account = await GoogleSignIn.instance.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw fb.FirebaseAuthException(code: 'invalid-credential');
    }
    return await auth.signInWithCredential(
      fb.GoogleAuthProvider.credential(idToken: idToken),
    );
  }

  Future<fb.UserCredential> _signInWithApple(fb.FirebaseAuth auth) async {
    if (runsInBrowser) {
      return await auth.signInWithPopup(fb.AppleAuthProvider());
    }
    final rawNonce = newSignInNonce();
    final apple = await SignInWithApple.getAppleIDCredential(
      scopes: const <AppleIDAuthorizationScopes>[],
      nonce: sha256OfNonce(rawNonce),
    );
    final idToken = apple.identityToken;
    if (idToken == null) {
      throw fb.FirebaseAuthException(code: 'invalid-credential');
    }
    return await auth.signInWithCredential(
      fb.OAuthProvider('apple.com').credential(
        idToken: idToken,
        rawNonce: rawNonce,
        accessToken: apple.authorizationCode,
      ),
    );
  }

  @override
  Future<void> signOut() async {
    final pending = _auth;
    if (pending == null) return;
    try {
      await (await pending).signOut();
    } on Exception {
      // Signing out must always leave the app signed out.
    }
    if (_google != null) {
      try {
        await GoogleSignIn.instance.signOut();
      } on Exception {
        // As above.
      }
    }
  }

  @override
  Future<IdTokenResult> idToken() async {
    final config = this.config;
    if (config == null) {
      return const NoIdToken(AuthFailureReason.notConfigured);
    }
    try {
      final auth = await _firebaseAuth(config);
      final user = auth.currentUser;
      if (user == null) return const NoIdToken(AuthFailureReason.signedOut);
      final token = await user.getIdToken();
      if (token == null || token.isEmpty) {
        return const NoIdToken(AuthFailureReason.failed);
      }
      return IdToken(token);
    } on FirebaseException catch (error) {
      final reason = authFailureForFirebaseCode(error.code);
      return NoIdToken(
        reason == AuthFailureReason.rejected
            ? AuthFailureReason.signedOut
            : reason,
      );
    } on Exception {
      return const NoIdToken(AuthFailureReason.failed);
    }
  }
}

/// The Firebase options [config] names. Pure, for tests.
FirebaseOptions firebaseOptions(FirebaseConfig config) => FirebaseOptions(
  apiKey: config.apiKey,
  appId: config.appId,
  messagingSenderId: config.messagingSenderId,
  projectId: config.projectId,
  authDomain: config.authDomain,
  iosBundleId: config.iosBundleId,
  iosClientId: config.googleClientId,
);

/// The reason a Firebase error [code] reads as.
AuthFailureReason authFailureForFirebaseCode(String code) => switch (code) {
  'network-request-failed' ||
  'timeout' ||
  'unavailable' => AuthFailureReason.network,
  'popup-closed-by-user' ||
  'cancelled-popup-request' ||
  'web-context-canceled' ||
  'web-context-cancelled' ||
  'canceled' ||
  'cancelled' => AuthFailureReason.cancelled,
  'user-disabled' ||
  'invalid-credential' ||
  'invalid-user-token' ||
  'user-token-expired' ||
  'user-not-found' ||
  'account-exists-with-different-credential' ||
  'credential-already-in-use' => AuthFailureReason.rejected,
  'operation-not-allowed' ||
  'configuration-not-found' ||
  'invalid-api-key' ||
  'api-key-not-valid' ||
  'app-not-authorized' ||
  'unauthorized-domain' ||
  'no-app' ||
  'not-initialized' => AuthFailureReason.notConfigured,
  'operation-not-supported-in-this-environment' =>
    AuthFailureReason.unsupported,
  'popup-blocked' => AuthFailureReason.popupBlocked,
  _ => AuthFailureReason.failed,
};

/// The reason a `google_sign_in` error [code] reads as.
AuthFailureReason authFailureForGoogle(GoogleSignInExceptionCode code) =>
    switch (code) {
      GoogleSignInExceptionCode.canceled => AuthFailureReason.cancelled,
      GoogleSignInExceptionCode.clientConfigurationError ||
      GoogleSignInExceptionCode.providerConfigurationError =>
        AuthFailureReason.notConfigured,
      GoogleSignInExceptionCode.userMismatch => AuthFailureReason.rejected,
      _ => AuthFailureReason.failed,
    };

/// The reason a `sign_in_with_apple` error [code] reads as.
AuthFailureReason authFailureForApple(AuthorizationErrorCode code) =>
    switch (code) {
      AuthorizationErrorCode.canceled => AuthFailureReason.cancelled,
      AuthorizationErrorCode.invalidResponse => AuthFailureReason.rejected,
      _ => AuthFailureReason.failed,
    };

const String _nonceCharacters =
    '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._';

/// A one-time nonce of [length] characters from a secure random source,
/// for Apple's sign-in (sent hashed; Firebase checks the raw one).
String newSignInNonce({int length = 32, Random? random}) {
  final source = random ?? Random.secure();
  return List<String>.generate(
    length,
    (_) => _nonceCharacters[source.nextInt(_nonceCharacters.length)],
  ).join();
}

/// The lowercase hex SHA-256 of [nonce], as Apple expects it.
String sha256OfNonce(String nonce) =>
    sha256.convert(utf8.encode(nonce)).toString();
