import 'package:ketoclub/services/storage/account_hint_store.dart';

/// An [AccountHintStore] in memory.
final class FakeAccountHintStore implements AccountHintStore {
  /// A store remembering [signedIn].
  new({this.signedIn = false});

  /// What the store remembers.
  bool signedIn;

  @override
  Future<bool> wasSignedIn() async => signedIn;

  @override
  Future<void> setSignedIn({required bool signedIn}) async {
    this.signedIn = signedIn;
  }
}
