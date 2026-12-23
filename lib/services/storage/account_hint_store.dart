import 'package:shared_preferences/shared_preferences.dart';

/// Whether this device signed in to a contributor account last time
/// (architecture.md D50), so the app knows whether to start Firebase to
/// restore the session.
///
/// Firebase keeps its own session, but asking it means starting Firebase,
/// and a person who never signed in should never pay for that (or send
/// anything to Google). One boolean, no uid, no name: the session itself
/// is Firebase's.
abstract interface class AccountHintStore {
  /// Whether the device was signed in when the app last knew.
  Future<bool> wasSignedIn();

  /// Records whether the device is signed in now.
  Future<void> setSignedIn({required bool signedIn});
}

/// The shared_preferences key the hint is stored under.
const String _accountHintKey = 'ketoclub_account_signed_in';

/// An [AccountHintStore] over `shared_preferences`, loaded on first use
/// through [load] (never at construction: `di.dart` performs no plugin
/// I/O). A preferences failure reads as "not signed in" and drops writes.
final class PrefsAccountHintStore implements AccountHintStore {
  /// A store whose preferences come from [load] on first use.
  new({required this.load});

  /// Loads the backing preferences; invoked at most once.
  final Future<SharedPreferences> Function() load;

  Future<SharedPreferences>? _prefs;

  Future<SharedPreferences> _preferences() => _prefs ??= load();

  @override
  Future<bool> wasSignedIn() async {
    try {
      return (await _preferences()).getBool(_accountHintKey) ?? false;
    } on Exception {
      return false;
    }
  }

  @override
  Future<void> setSignedIn({required bool signedIn}) async {
    try {
      final prefs = await _preferences();
      if (signedIn) {
        await prefs.setBool(_accountHintKey, true);
      } else {
        await prefs.remove(_accountHintKey);
      }
    } on Exception {
      // The hint is a convenience: a lost write means one restore too many
      // or too few, never a wrong account.
    }
  }
}

/// An [AccountHintStore] that remembers nothing and does no I/O: the
/// default in tests that never sign in.
final class NoAccountHintStore implements AccountHintStore {
  /// The store that remembers nothing.
  const new();

  @override
  Future<bool> wasSignedIn() async => false;

  @override
  Future<void> setSignedIn({required bool signedIn}) async {}
}
