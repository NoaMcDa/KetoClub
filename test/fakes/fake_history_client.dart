import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/services/account/history_client.dart';

/// One account's copy, kept as the backend keeps it (D104): the newest change
/// to a thing wins. Several [FakeHistoryClient]s may share one, as several
/// devices share an account.
final class FakeHistoryAccount {
  /// Creates an account whose mark is [mark], with no copy.
  new({this.mark = 'account-a'});

  /// The one-way mark of the account.
  final String mark;

  /// What is kept, by [HistoryItem.id].
  final Map<String, HistoryItem> items = <String, HistoryItem>{};

  /// The copy's id, or null for none.
  String? copyId;

  /// Whether the person deleted the copy.
  bool stopped = false;

  int _copies = 0;

  /// Loses the copy, as when it ran out: nobody asked for it.
  void lose() {
    items.clear();
    copyId = null;
  }

  /// Deletes the copy, as the person asked.
  void delete() {
    lose();
    stopped = true;
  }

  /// Merges [changes] in.
  void merge(List<HistoryItem> changes) {
    copyId ??= 'copy-${++_copies}';
    for (final change in changes) {
      final kept = items[change.id];
      if (kept == null || !change.changedAt.isBefore(kept.changedAt)) {
        items[change.id] = change;
      }
    }
  }

  /// The answer to a request.
  HistoryLoaded get answer => HistoryLoaded(
    HistoryCopy(
      account: mark,
      copyId: copyId,
      stopped: stopped,
      items: List<HistoryItem>.of(items.values),
    ),
  );
}

/// A [HistoryClient] over a [FakeHistoryAccount].
final class FakeHistoryClient implements HistoryClient {
  /// Creates a client signed in to [account].
  new(this.account);

  /// The account that answers. Set another to sign in as someone else.
  FakeHistoryAccount account;

  /// When set, every request fails with it.
  AccountFailureReason? failure;

  /// When set, [send] alone fails with it.
  AccountFailureReason? sendFailure;

  /// Runs while a request is under way.
  Future<void> Function()? during;

  /// How many times [read] ran.
  int reads = 0;

  /// The changes of each [send], in order.
  final List<List<HistoryItem>> sends = <List<HistoryItem>>[];

  /// How many times [deleteCopy] ran.
  int deletions = 0;

  @override
  bool get isConfigured => true;

  @override
  Future<HistoryResult> read() async {
    reads++;
    await during?.call();
    final failure = this.failure;
    return failure == null ? account.answer : HistoryFailed(failure);
  }

  @override
  Future<HistoryResult> send(
    List<HistoryItem> changes, {
    String? account,
    bool start = false,
  }) async {
    sends.add(changes);
    await during?.call();
    final failure = this.failure ?? sendFailure;
    if (failure != null) return HistoryFailed(failure);
    if (account != null && account != this.account.mark) {
      return const HistoryFailed(AccountFailureReason.otherAccount);
    }
    if (start) this.account.stopped = false;
    if (!this.account.stopped) this.account.merge(changes);
    return this.account.answer;
  }

  @override
  Future<AccountFailureReason?> deleteCopy() async {
    deletions++;
    if (failure == null) account.delete();
    return failure;
  }
}
