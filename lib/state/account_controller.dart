import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/storage/account_hint_store.dart';
import 'package:ketoclub/utils/nickname_rules.dart';

/// Where the contributor account stands (architecture.md D50).
enum AccountPhase {
  /// Not asked yet: nothing has started Firebase.
  unknown,

  /// Asking Firebase for a session this device remembers.
  restoring,

  /// Nobody is signed in.
  signedOut,

  /// A provider's sign-in window is open.
  signingIn,

  /// Someone is signed in.
  signedIn,
}

/// The contributor account, for the profile in Settings and for
/// `requireAccount` (architecture.md D50, issues #658, #663).
///
/// App-lifetime, like the map's controller: one account for every screen.
/// It starts nothing on its own. [restore] asks Firebase for a session
/// only when [AccountHintStore] says this device was signed in, so a
/// person who never signs in never starts Firebase or sends anything to
/// Google.
class AccountController extends ChangeNotifier {
  /// A controller signing in through `auth`, keeping the profile through
  /// `client` and remembering a session in `hints`.
  new({required this._auth, required this._client, required this._hints});

  final AuthService _auth;
  final AccountClient _client;
  final AccountHintStore _hints;

  AccountPhase _phase = AccountPhase.unknown;
  AuthUser? _user;
  AccountProfile? _profile;
  AccountFailureReason? _profileFailure;
  AuthFailureReason? _signInFailure;
  bool _busy = false;
  bool _wasDeleted = false;
  Future<void>? _restoring;
  bool _disposed = false;

  /// Where the account stands.
  AccountPhase get phase => _phase;

  /// Who is signed in, or null. Never shown: it is an opaque Firebase id.
  AuthUser? get user => _user;

  /// Whether someone is signed in.
  bool get isSignedIn => _phase == AccountPhase.signedIn;

  /// Whether nobody is signed in because the last person here deleted their
  /// account, rather than signed out.
  bool get wasDeleted => _wasDeleted;

  /// Whether this build can sign in at all: it has a sign-in
  /// configuration and a backend to keep the profile on.
  bool get isAvailable => _auth.isConfigured && _client.isConfigured;

  /// The ways to sign in offered here, or none when [isAvailable] is
  /// false.
  List<SignInProvider> get providers =>
      isAvailable ? _auth.providers : const <SignInProvider>[];

  /// The profile the backend holds, once read.
  AccountProfile? get profile => _profile;

  /// Why the profile could not be read, if it could not.
  AccountFailureReason? get profileFailure => _profileFailure;

  /// Why the last sign-in did not happen, if it did not.
  AuthFailureReason? get signInFailure => _signInFailure;

  /// Whether a save, a deletion or a profile read is under way.
  bool get isBusy => _busy;

  /// Finds out whether someone is signed in, once; later calls wait for
  /// the first.
  Future<void> restore() => _restoring ??= _restore();

  Future<void> _restore() async {
    if (_phase != AccountPhase.unknown) return;
    if (!isAvailable || !await _hints.wasSignedIn()) {
      _set(AccountPhase.signedOut);
      return;
    }
    _set(AccountPhase.restoring);
    final user = await _auth.restore();
    if (user == null) {
      await _hints.setSignedIn(signedIn: false);
      _set(AccountPhase.signedOut);
      return;
    }
    _user = user;
    _set(AccountPhase.signedIn);
    await loadProfile();
  }

  /// Gets the sign-in ready as the sign-in sheet opens
  /// ([AuthService.prepare]); nothing when sign-in is not available.
  Future<void> prepareSignIn() async {
    if (isAvailable && !isSignedIn) await _auth.prepare();
  }

  /// Signs in with [provider]; whether someone is signed in afterwards.
  Future<bool> signIn(SignInProvider provider) async {
    if (_phase == AccountPhase.signingIn) return false;
    if (isSignedIn) return true;
    _signInFailure = null;
    final before = _phase;
    _set(AccountPhase.signingIn);
    final result = await _auth.signIn(provider);
    switch (result) {
      case SignedIn(:final user):
        _user = user;
        _wasDeleted = false;
        _restoring ??= Future<void>.value();
        await _hints.setSignedIn(signedIn: true);
        _set(AccountPhase.signedIn);
        await loadProfile();
        return isSignedIn;
      case SignInFailed(:final reason):
        _signInFailure = reason;
        _set(before == AccountPhase.unknown ? AccountPhase.signedOut : before);
        return false;
    }
  }

  /// Reads the profile from the backend again.
  Future<void> loadProfile() async {
    if (!isSignedIn) return;
    _busy = true;
    _profileFailure = null;
    _notify();
    final result = await _client.read();
    _busy = false;
    switch (result) {
      case ProfileLoaded(:final profile):
        _profile = profile;
      case ProfileFailed(:final reason):
        if (reason == AccountFailureReason.signedOut) {
          await _refused();
          return;
        }
        _profileFailure = reason;
    }
    _notify();
  }

  /// Saves how contributions are shown: [nickname] (blank for none) and
  /// whether they are [anonymous]. Answers null when saved, else why not;
  /// a nickname the device can already tell is refused is never sent.
  Future<AccountFailureReason?> saveProfile({
    required String nickname,
    required bool anonymous,
  }) async {
    if (!isSignedIn) return AccountFailureReason.signedOut;
    final trimmed = nickname.trim();
    if (trimmed.isEmpty && !anonymous) {
      return AccountFailureReason.nicknameRequired;
    }
    if (trimmed.isNotEmpty) {
      final problem = nicknameProblem(trimmed);
      if (problem != null) return problem;
    }
    _busy = true;
    _notify();
    final result = await _client.save(
      nickname: trimmed.isEmpty ? null : trimmed,
      anonymous: anonymous,
    );
    _busy = false;
    switch (result) {
      case ProfileLoaded(:final profile):
        _profile = profile;
        _profileFailure = null;
        _notify();
        return null;
      case ProfileFailed(:final reason):
        if (reason == AccountFailureReason.signedOut) await _refused();
        _notify();
        return reason;
    }
  }

  /// Opens a pass with [code] (architecture.md D105). Answers null when it is
  /// open, else why not; a blank code is never sent.
  Future<AccountFailureReason?> openPass(String code) async {
    if (!isSignedIn) return AccountFailureReason.signedOut;
    final trimmed = code.trim();
    if (trimmed.isEmpty) return AccountFailureReason.passCodeUnknown;
    _busy = true;
    _notify();
    final result = await _client.openPass(trimmed);
    _busy = false;
    switch (result) {
      case ProfileLoaded(:final profile):
        _profile = profile;
        _profileFailure = null;
        _notify();
        return null;
      case ProfileFailed(:final reason):
        if (reason == AccountFailureReason.signedOut) await _refused();
        _notify();
        return reason;
    }
  }

  /// Signs out on this device.
  Future<void> signOut() async {
    await _auth.signOut();
    await _forget();
  }

  /// Deletes the account on the backend (the profile and the Firebase
  /// user), then signs out. Answers null when deleted, else why not; the
  /// user stays signed in and may try again.
  Future<AccountFailureReason?> deleteAccount() async {
    if (!isSignedIn) return AccountFailureReason.signedOut;
    _busy = true;
    _notify();
    final result = await _client.delete();
    _busy = false;
    switch (result) {
      case AccountDeleted():
        _wasDeleted = true;
        await _auth.signOut();
        await _forget();
        return null;
      case DeletionFailed(:final reason):
        if (reason == AccountFailureReason.signedOut) await _refused();
        _notify();
        return reason;
    }
  }

  /// The backend refused the token (a `401`): expired, or revoked since
  /// it was minted (architecture.md D52). Signs out of Firebase too, so
  /// the session it still holds on this device is dropped rather than
  /// offered again, then forgets the user.
  Future<void> _refused() async {
    await _auth.signOut();
    await _forget();
  }

  /// Forgets the signed-in user on this device.
  Future<void> _forget() async {
    _user = null;
    _profile = null;
    _profileFailure = null;
    _busy = false;
    await _hints.setSignedIn(signedIn: false);
    _set(AccountPhase.signedOut);
  }

  void _set(AccountPhase phase) {
    _phase = phase;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
