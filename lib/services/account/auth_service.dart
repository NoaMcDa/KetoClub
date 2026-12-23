import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/account.dart';

/// Signs a contributor in and out (architecture.md D50, issue #658).
///
/// An account is needed only to contribute to the shared map: tips,
/// ratings and suggested changes (#649). Browsing, scanning and My places
/// never call this. Every method answers a sealed result and never throws.
///
/// **Nothing runs until it is asked.** Constructing a service, or asking
/// [isConfigured] or [providers], performs no plugin I/O and does not
/// start Firebase: the first [signIn], or a [restore] after a session
/// this device remembers, does.
abstract interface class AuthService {
  /// Whether this build has a sign-in configuration at all. When false,
  /// every call answers [AuthFailureReason.notConfigured] with no I/O.
  bool get isConfigured;

  /// The ways to sign in offered on this platform, in the order shown.
  List<SignInProvider> get providers;

  /// The user Firebase still holds a session for, or null. Starts Firebase
  /// to ask; callers ask only when the device remembers a session
  /// (`AccountHintStore`).
  Future<AuthUser?> restore();

  /// Gets ready for a sign-in the person is about to choose, so the
  /// provider's window opens straight from their tap: a browser blocks a
  /// pop-up opened after a long wait. Called when the sign-in sheet opens;
  /// starts Firebase in a browser, and does nothing elsewhere or with no
  /// configuration. Never fails.
  Future<void> prepare();

  /// Signs in with [provider], showing the provider's own window.
  Future<SignInResult> signIn(SignInProvider provider);

  /// Signs out on this device. Never fails from the caller's view: a
  /// sign-out that could not reach Firebase still forgets the session.
  Future<void> signOut();

  /// A fresh Firebase ID token for the signed-in user, for the account
  /// routes' `Authorization: Bearer` header only.
  Future<IdTokenResult> idToken();
}

/// What [AuthService.signIn] answered.
sealed class SignInResult {
  const new();
}

/// The user signed in as [user].
final class SignedIn extends SignInResult {
  /// A sign-in that succeeded as [user].
  const new(this.user);

  /// Who signed in.
  final AuthUser user;
}

/// The sign-in did not happen, for [reason].
final class SignInFailed extends SignInResult {
  /// A sign-in that did not happen, for [reason].
  const new(this.reason);

  /// Why.
  final AuthFailureReason reason;
}

/// What [AuthService.idToken] answered.
sealed class IdTokenResult {
  const new();
}

/// A token to send.
final class IdToken extends IdTokenResult {
  /// [value], the ID token itself. Never logged, never stored.
  const new(this.value);

  /// The token.
  final String value;

  @override
  String toString() => 'IdToken(<redacted>)';
}

/// No token, for [reason].
final class NoIdToken extends IdTokenResult {
  /// No token, for [reason].
  const new(this.reason);

  /// Why.
  final AuthFailureReason reason;
}

/// The providers a platform offers: Google everywhere, and nothing else
/// unless [appleSignIn] is set (architecture.md D70). With it, Apple too on
/// iOS, macOS and the web (D50).
///
/// Pure, for tests; `FirebaseAuthService` passes the running platform.
List<SignInProvider> providersFor({
  required bool runsInBrowser,
  required TargetPlatform platform,
  bool appleSignIn = false,
}) {
  final apple =
      appleSignIn &&
      (runsInBrowser ||
          platform == TargetPlatform.iOS ||
          platform == TargetPlatform.macOS);
  return List<SignInProvider>.unmodifiable(<SignInProvider>[
    SignInProvider.google,
    if (apple) SignInProvider.apple,
  ]);
}

/// The [AuthService] of a build with no sign-in configuration: every call
/// answers [AuthFailureReason.notConfigured] and nothing is started.
final class UnavailableAuthService implements AuthService {
  /// The service that offers no sign-in.
  const new();

  @override
  bool get isConfigured => false;

  @override
  List<SignInProvider> get providers => const <SignInProvider>[];

  @override
  Future<AuthUser?> restore() async => null;

  @override
  Future<void> prepare() async {}

  @override
  Future<SignInResult> signIn(SignInProvider provider) async =>
      const SignInFailed(AuthFailureReason.notConfigured);

  @override
  Future<void> signOut() async {}

  @override
  Future<IdTokenResult> idToken() async =>
      const NoIdToken(AuthFailureReason.notConfigured);
}
