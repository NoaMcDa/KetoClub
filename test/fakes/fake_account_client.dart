import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/account_client.dart';

/// An [AccountClient] holding one profile in memory, like the backend's
/// `/v1/me` would.
final class FakeAccountClient implements AccountClient {
  /// A configured client; [isConfigured] false answers like a build with
  /// no backend.
  new({this.isConfigured = true});

  @override
  bool isConfigured;

  /// The stored profile, or null before the first read makes it.
  AccountProfile? stored;

  /// When set, [read] fails with it.
  AccountFailureReason? readFailure;

  /// When set, [save] fails with it.
  AccountFailureReason? saveFailure;

  /// When set, [delete] fails with it.
  AccountFailureReason? deleteFailure;

  /// The saves, in order, as (nickname, anonymous).
  final List<(String?, bool)> saves = <(String?, bool)>[];

  /// When set, [openPass] fails with it.
  AccountFailureReason? passFailure;

  /// What a code opens.
  MenusLeft opened = MenusLeft(
    limit: 30,
    left: 30,
    passUntil: DateTime(2027, 1, 22),
  );

  /// The codes sent, in order.
  final List<String> codes = <String>[];

  /// How many reads ran.
  int reads = 0;

  /// How many deletions ran.
  int deletions = 0;

  @override
  Future<ProfileResult> read() async {
    reads++;
    if (!isConfigured) {
      return const ProfileFailed(AccountFailureReason.notConfigured);
    }
    final failure = readFailure;
    if (failure != null) return ProfileFailed(failure);
    return ProfileLoaded(stored ??= AccountProfile.fresh);
  }

  @override
  Future<ProfileResult> save({
    required String? nickname,
    required bool anonymous,
  }) async {
    saves.add((nickname, anonymous));
    final failure = saveFailure;
    if (failure != null) return ProfileFailed(failure);
    final profile = AccountProfile(nickname: nickname, anonymous: anonymous);
    stored = profile;
    return ProfileLoaded(profile);
  }

  @override
  Future<ProfileResult> openPass(String code) async {
    codes.add(code);
    final failure = passFailure;
    if (failure != null) return ProfileFailed(failure);
    final before = stored ?? AccountProfile.fresh;
    final profile = AccountProfile(
      nickname: before.nickname,
      anonymous: before.anonymous,
      menus: opened,
    );
    stored = profile;
    return ProfileLoaded(profile);
  }

  @override
  Future<DeletionResult> delete() async {
    deletions++;
    final failure = deleteFailure;
    if (failure != null) return DeletionFailed(failure);
    stored = null;
    return const AccountDeleted();
  }
}
