import 'dart:async';

import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/auth_service.dart';

/// An [AuthService] scripted by the test: no Firebase, no plugin.
final class FakeAuthService implements AuthService {
  /// A configured service offering [providers]; [isConfigured] false
  /// answers like a build with no sign-in.
  new({
    this.isConfigured = true,
    this.providers = const <SignInProvider>[
      SignInProvider.google,
      SignInProvider.apple,
    ],
  });

  @override
  bool isConfigured;

  @override
  List<SignInProvider> providers;

  /// What the next [signIn] answers; a signed-in user by default.
  SignInResult nextSignIn = const SignedIn(AuthUser('uid-fake'));

  /// When set, [signIn] waits for it before answering, so a test can see
  /// the sheet while the provider's window is open.
  Completer<void>? holdSignIn;

  /// The session [restore] finds, or null.
  AuthUser? restorable;

  /// The token [idToken] answers while signed in.
  String token = 'fake-id-token';

  /// Who is signed in, or null.
  AuthUser? current;

  /// The providers [signIn] was called with, in order.
  final List<SignInProvider> signInCalls = <SignInProvider>[];

  /// How many times [restore] ran.
  int restoreCalls = 0;

  /// How many times [signOut] ran.
  int signOutCalls = 0;

  /// How many times [prepare] ran.
  int prepareCalls = 0;

  @override
  Future<void> prepare() async => prepareCalls++;

  @override
  Future<AuthUser?> restore() async {
    restoreCalls++;
    current = restorable;
    return restorable;
  }

  @override
  Future<SignInResult> signIn(SignInProvider provider) async {
    signInCalls.add(provider);
    final hold = holdSignIn;
    if (hold != null) await hold.future;
    final result = nextSignIn;
    if (result is SignedIn) current = result.user;
    return result;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    current = null;
  }

  @override
  Future<IdTokenResult> idToken() async {
    if (!isConfigured) return const NoIdToken(AuthFailureReason.notConfigured);
    if (current == null) return const NoIdToken(AuthFailureReason.signedOut);
    return IdToken(token);
  }
}
