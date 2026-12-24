import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/moderation_client.dart';

/// The token [FakeModerationClient] accepts unless told otherwise.
const String fakeOperatorToken = 'a-fake-operator-token-of-32-characters';

/// A queue item for tests: a restaurant's report by default.
ModerationItem fakeModerationItem({
  String id = 'report_1',
  String kind = restaurantReportKind,
  ContributionStatus status = ContributionStatus.pending,
  bool overdue = false,
  String? author,
  bool fromAccount = false,
  bool authorTrusted = false,
  bool flagged = false,
  int reports = 1,
  String reason = 'spam',
  Map<String, Object?> content = const <String, Object?>{
    'name': 'Hamosad',
    'address': 'Herzl 5',
    'city': 'Tel Aviv',
  },
}) => ModerationItem(
  id: id,
  kind: kind,
  status: status,
  restaurant: const VenueRef(
    source: MenuSource.scan,
    platformId: 'place/osm:node/42',
  ),
  content: content,
  author: author,
  fromAccount: fromAccount,
  authorTrusted: authorTrusted,
  flagged: flagged,
  reports: reports,
  reportReasons: <String, int>{if (reports > 0) reason: reports},
  queuedAt: DateTime.utc(2026, 12, 14, 9),
  dueAt: DateTime.utc(2026, 12, 16, 9),
  overdue: overdue,
);

/// A [ModerationClient] over an in-memory queue, accepting [token] alone.
final class FakeModerationClient implements ModerationClient {
  /// A configured client accepting [token].
  new({this.isConfigured = true, this.token = fakeOperatorToken});

  @override
  bool isConfigured;

  /// The one token accepted; any other is `tokenRejected`.
  String token;

  /// What waits.
  List<ModerationItem> items = <ModerationItem>[];

  /// What the log answers.
  List<ModerationLogEntry> entries = <ModerationLogEntry>[];

  /// When set, [queue] fails with it.
  ModerationFailureReason? queueFailure;

  /// When set, [review] fails with it.
  ModerationFailureReason? reviewFailure;

  /// When set, [log] fails with it.
  ModerationFailureReason? logFailure;

  /// The trusted accounts (D62).
  List<TrustedAccount> trusted = <TrustedAccount>[];

  /// The trust changes asked for, in order: a contribution id or a handle,
  /// and the new state.
  final List<({String target, bool trusted})> trustChanges =
      <({String target, bool trusted})>[];

  /// Every token a call carried, in order.
  final List<String> tokens = <String>[];

  /// The reviews, in order.
  final List<({String id, ReviewAction action, String? note})> reviews =
      <({String id, ReviewAction action, String? note})>[];

  /// When set, [makePassCode] fails with it.
  ModerationFailureReason? passCodeFailure;

  /// The passes a code was made for, in order.
  final List<PassKind> passCodes = <PassKind>[];

  @override
  Future<ModerationResult<String>> makePassCode(
    String token,
    PassKind kind,
  ) async {
    if (!_accepts(token)) {
      return const ModerationFailed(ModerationFailureReason.tokenRejected);
    }
    final failure = passCodeFailure;
    if (failure != null) return ModerationFailed(failure);
    passCodes.add(kind);
    return ModerationDone('ABCD-EFGH-JKM${passCodes.length + 1}');
  }

  bool _accepts(String sent) {
    tokens.add(sent);
    return sent == token;
  }

  @override
  Future<ModerationResult<ModerationQueue>> queue(
    String token, {
    int limit = 50,
  }) async {
    if (!_accepts(token)) {
      return const ModerationFailed(ModerationFailureReason.tokenRejected);
    }
    final failure = queueFailure;
    if (failure != null) return ModerationFailed(failure);
    return ModerationDone(
      ModerationQueue(
        items: List<ModerationItem>.unmodifiable(items.take(limit)),
        more: items.length > limit,
        reviewHours: 48,
      ),
    );
  }

  @override
  Future<ModerationResult<ModerationItem>> review(
    String token,
    String contributionId,
    ReviewAction action, {
    String? note,
    Map<String, Object?>? content,
  }) async {
    if (!_accepts(token)) {
      return const ModerationFailed(ModerationFailureReason.tokenRejected);
    }
    reviews.add((id: contributionId, action: action, note: note));
    final failure = reviewFailure;
    if (failure != null) return ModerationFailed(failure);
    final index = items.indexWhere((item) => item.id == contributionId);
    if (index < 0) {
      return const ModerationFailed(ModerationFailureReason.notFound);
    }
    final item = items[index];
    final status = switch (action) {
      ReviewAction.approve => ContributionStatus.approved,
      ReviewAction.reject => ContributionStatus.rejected,
      ReviewAction.remove => ContributionStatus.removed,
      ReviewAction.edit => item.status,
    };
    final updated = fakeModerationItem(
      id: item.id,
      kind: item.kind,
      status: status,
      reports: item.reports,
    );
    items = <ModerationItem>[
      for (final each in items)
        if (each.id != contributionId) each,
    ];
    return ModerationDone(updated);
  }

  @override
  Future<ModerationResult<List<ModerationLogEntry>>> log(
    String token, {
    String? contributionId,
    int limit = 100,
  }) async {
    if (!_accepts(token)) {
      return const ModerationFailed(ModerationFailureReason.tokenRejected);
    }
    final failure = logFailure;
    if (failure != null) return ModerationFailed(failure);
    return ModerationDone(List<ModerationLogEntry>.unmodifiable(entries));
  }

  @override
  Future<ModerationResult<TrustedAccount>> setAuthorTrust(
    String token,
    String contributionId, {
    required bool trusted,
  }) async {
    if (!_accepts(token)) {
      return const ModerationFailed(ModerationFailureReason.tokenRejected);
    }
    trustChanges.add((target: contributionId, trusted: trusted));
    final index = items.indexWhere((item) => item.id == contributionId);
    if (index < 0) {
      return const ModerationFailed(ModerationFailureReason.notFound);
    }
    final item = items[index];
    if (!item.fromAccount) {
      return const ModerationFailed(ModerationFailureReason.notEditable);
    }
    final account = TrustedAccount(
      handle: 'handle-${item.id}',
      nickname: item.author,
      trusted: trusted,
    );
    this.trusted = <TrustedAccount>[
      for (final each in this.trusted)
        if (each.handle != account.handle) each,
      if (trusted) account,
    ];
    items = <ModerationItem>[
      for (final each in items)
        if (each.id != item.id)
          each
        else
          fakeModerationItem(
            id: item.id,
            kind: item.kind,
            author: item.author,
            fromAccount: true,
            authorTrusted: trusted,
            reports: item.reports,
            content: item.content,
          ),
    ];
    return ModerationDone(account);
  }

  @override
  Future<ModerationResult<List<TrustedAccount>>> trustedAccounts(
    String token,
  ) async {
    if (!_accepts(token)) {
      return const ModerationFailed(ModerationFailureReason.tokenRejected);
    }
    return ModerationDone(List<TrustedAccount>.unmodifiable(trusted));
  }

  @override
  Future<ModerationResult<TrustedAccount>> untrust(
    String token,
    String handle,
  ) async {
    if (!_accepts(token)) {
      return const ModerationFailed(ModerationFailureReason.tokenRejected);
    }
    trustChanges.add((target: handle, trusted: false));
    final found = trusted.where((each) => each.handle == handle).firstOrNull;
    if (found == null) {
      return const ModerationFailed(ModerationFailureReason.notFound);
    }
    trusted = <TrustedAccount>[
      for (final each in trusted)
        if (each.handle != handle) each,
    ];
    return ModerationDone(
      TrustedAccount(handle: handle, nickname: found.nickname, trusted: false),
    );
  }
}
