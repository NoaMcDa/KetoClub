import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/venue.dart';

/// Why a diner reports something on the map (issue #660), by the name
/// the backend's report route reads.
enum ReportReason {
  /// Wrong: the place, the menu or the words are not right.
  incorrect,

  /// The restaurant has closed.
  closed,

  /// Offensive or inappropriate.
  offensive,

  /// Spam or advertising.
  spam,

  /// Something else.
  other,
}

/// Where a contribution stands in the review queue (issue #660).
enum ContributionStatus {
  /// Waiting for the operator; nobody else sees it.
  pending,

  /// Approved: everyone sees it.
  approved,

  /// Rejected: it changed nothing.
  rejected,

  /// Removed after it was shown, or taken out of the queue.
  removed;

  /// The status whose [name] equals [wire], or null.
  static ContributionStatus? tryParse(Object? wire) {
    for (final status in values) {
      if (status.name == wire) return status;
    }
    return null;
  }
}

/// What the operator can do to a contribution (issue #660).
enum ReviewAction {
  /// Show it to everyone (a restaurant's report: take the restaurant off
  /// the map).
  approve,

  /// Turn it down; nothing changes.
  reject,

  /// Hide it again, or take it out of the queue.
  remove,

  /// Change its words; its status stays.
  edit,
}

/// The kind of a restaurant's report: one queue item per restaurant,
/// never shown to anyone.
const String restaurantReportKind = 'restaurantReport';

/// The kind of a report that a dish was marked wrong (issue #543, D103):
/// one queue item per dish, never shown to anyone.
const String dishReportKind = 'dishReport';

/// The kind of an upload that would replace the menu of a restaurant
/// already on the map (architecture.md D62): it waits for the owner, and
/// the menu on the map stays until she approves it.
const String menuReplacementKind = 'menuReplacement';

/// One contribution as the operator's review queue shows it (issue #660).
/// Never names who sent it beyond the nickname they chose to show
/// ([author]).
@immutable
final class ModerationItem {
  /// An item as the backend answered it.
  const new({
    required this.id,
    required this.kind,
    required this.status,
    required this.restaurant,
    required this.content,
    required this.author,
    required this.fromAccount,
    required this.reports,
    required this.reportReasons,
    required this.queuedAt,
    required this.dueAt,
    required this.overdue,
    this.authorTrusted = false,
    this.flagged = false,
  });

  /// The server's id for it.
  final String id;

  /// Its kind: [restaurantReportKind], or a kind of suggestion or tip.
  /// Kept as the server wrote it, so a kind this build does not know yet
  /// still shows.
  final String kind;

  /// Where it stands.
  final ContributionStatus status;

  /// The restaurant it is about, as the map addresses it, or null.
  final VenueRef? restaurant;

  /// What it says: a report's restaurant name and place, a suggestion's
  /// words.
  final Map<String, Object?> content;

  /// The nickname its author shows, or null (anonymous, or no account).
  final String? author;

  /// Whether a signed-in contributor sent it.
  final bool fromAccount;

  /// Whether the owner marked its sender's account trusted (D62).
  final bool authorTrusted;

  /// Whether it was reported and is still shown while it waits
  /// (architecture.md D63): approving it keeps it, rejecting or removing
  /// it takes it down.
  final bool flagged;

  /// How many diners reported it.
  final int reports;

  /// How many reports gave each [ReportReason], by its name.
  final Map<String, int> reportReasons;

  /// When it joined the queue (its submission or the report that sent it
  /// back), UTC.
  final DateTime queuedAt;

  /// When the operator should have decided (the owner's 48 hours), UTC.
  final DateTime dueAt;

  /// Whether it has waited past [dueAt].
  final bool overdue;

  /// Whether it is a restaurant's report.
  bool get isRestaurantReport => kind == restaurantReportKind;

  /// Whether it is a report that a dish was marked wrong (D103).
  bool get isDishReport => kind == dishReportKind;

  /// The counts [content] holds under [key], by name; empty for none.
  Map<String, int> counts(String key) => switch (content[key]) {
    final Map<String, Object?> values => <String, int>{
      for (final MapEntry(:key, :value) in values.entries)
        if (value is int) key: value,
    },
    _ => const <String, int>{},
  };

  /// Whether it is a menu that would replace one on the map (D62).
  bool get isMenuReplacement => kind == menuReplacementKind;

  /// The text field [content] holds under [key], or null.
  String? text(String key) {
    final value = content[key];
    return value is String && value.trim().isNotEmpty ? value : null;
  }

  /// The item read from the route's JSON, or null when it is not that
  /// shape. Never throws.
  static ModerationItem? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final id = json['id'];
    final kind = json['kind'];
    final status = ContributionStatus.tryParse(json['status']);
    final content = json['content'];
    final author = json['author'];
    final fromAccount = json['from_account'];
    final reports = json['reports'];
    final reasons = json['report_reasons'];
    final queuedAt = _time(json['queued_at']);
    final dueAt = _time(json['due_at']);
    final overdue = json['overdue'];
    if (id is! String || id.isEmpty || kind is! String || status == null) {
      return null;
    }
    if (content is! Map<String, Object?> || reasons is! Map<String, Object?>) {
      return null;
    }
    if (author != null && author is! String) return null;
    if (fromAccount is! bool || reports is! int || overdue is! bool) {
      return null;
    }
    if (queuedAt == null || dueAt == null) return null;
    final counted = <String, int>{};
    for (final MapEntry(:key, :value) in reasons.entries) {
      if (value is! int) return null;
      counted[key] = value;
    }
    return ModerationItem(
      id: id,
      kind: kind,
      status: status,
      restaurant: _restaurant(json['restaurant']),
      content: Map<String, Object?>.unmodifiable(content),
      author: author as String?,
      fromAccount: fromAccount,
      reports: reports,
      reportReasons: Map<String, int>.unmodifiable(counted),
      queuedAt: queuedAt,
      dueAt: dueAt,
      overdue: overdue,
      authorTrusted: json['author_trusted'] == true,
      flagged: json['flagged'] == true,
    );
  }

  static VenueRef? _restaurant(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final source = json['source'];
    final platformId = json['platform_id'];
    if (source is! String || platformId is! String || platformId.isEmpty) {
      return null;
    }
    final parsed = MenuSource.tryParse(source);
    return parsed == null
        ? null
        : VenueRef(source: parsed, platformId: platformId);
  }

  @override
  bool operator ==(Object other) =>
      other is ModerationItem &&
      other.id == id &&
      other.status == status &&
      other.reports == reports &&
      other.authorTrusted == authorTrusted &&
      other.flagged == flagged &&
      mapEquals(other.content, content);

  @override
  int get hashCode => Object.hash(id, status, reports);
}

/// The operator's queue: what waits, the longest waiting first.
@immutable
final class ModerationQueue {
  /// A queue of [items]; [more] says the server holds more than it sent.
  const new({
    required this.items,
    required this.more,
    required this.reviewHours,
  });

  /// What waits, the longest waiting first.
  final List<ModerationItem> items;

  /// Whether more wait than [items] holds.
  final bool more;

  /// How long an item may wait (the owner's 48 hours).
  final int reviewHours;

  /// How many [items] have waited past their due time.
  int get overdueCount => items.where((item) => item.overdue).length;

  /// The queue read from the route's JSON, or null when it is not that
  /// shape. An element that does not read is skipped.
  static ModerationQueue? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final raw = json['items'];
    final more = json['more'];
    final hours = json['review_hours'];
    if (raw is! List<Object?> || more is! bool || hours is! int) return null;
    final items = <ModerationItem>[
      for (final element in raw) ?ModerationItem.tryFrom(element),
    ];
    return ModerationQueue(
      items: List<ModerationItem>.unmodifiable(items),
      more: more,
      reviewHours: hours,
    );
  }
}

/// One logged action of the review queue (issue #660). Holds no content
/// and no author.
@immutable
final class ModerationLogEntry {
  /// An entry as the backend answered it.
  const new({
    required this.contributionId,
    required this.kind,
    required this.action,
    required this.toStatus,
    required this.at,
    this.fromStatus,
    this.note,
    this.changed = const <String>[],
  });

  /// The contribution it is about.
  final String contributionId;

  /// That contribution's kind.
  final String kind;

  /// What happened: `submitted`, `reported`, `approved`, `rejected`,
  /// `removed` or `edited`.
  final String action;

  /// The status before, or null for a submission.
  final String? fromStatus;

  /// The status after.
  final String toStatus;

  /// When, UTC.
  final DateTime at;

  /// The operator's note, or null.
  final String? note;

  /// The content fields an edit changed.
  final List<String> changed;

  /// The entry read from the route's JSON, or null when it is not that
  /// shape.
  static ModerationLogEntry? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final contributionId = json['contribution_id'];
    final kind = json['kind'];
    final action = json['action'];
    final fromStatus = json['from_status'];
    final toStatus = json['to_status'];
    final at = _time(json['at']);
    final note = json['note'];
    final changed = json['changed'];
    if (contributionId is! String || kind is! String || action is! String) {
      return null;
    }
    if (toStatus is! String || at == null || changed is! List<Object?>) {
      return null;
    }
    if (fromStatus != null && fromStatus is! String) return null;
    if (note != null && note is! String) return null;
    return ModerationLogEntry(
      contributionId: contributionId,
      kind: kind,
      action: action,
      fromStatus: fromStatus as String?,
      toStatus: toStatus,
      at: at,
      note: note as String?,
      changed: List<String>.unmodifiable(changed.whereType<String>()),
    );
  }
}

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toUtc() : null;

/// An account the owner marked trusted (architecture.md D62), as the admin
/// page names it: an opaque [handle] and the nickname it shows, never its
/// uid.
@immutable
final class TrustedAccount {
  /// An account as the backend answered it.
  const new({
    required this.handle,
    required this.nickname,
    required this.trusted,
  });

  /// The server's opaque name for the account.
  final String handle;

  /// The nickname it shows, or null (anonymous).
  final String? nickname;

  /// Whether it is trusted now.
  final bool trusted;

  /// The account read from the route's JSON, or null when it is not that
  /// shape. Never throws.
  static TrustedAccount? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final handle = json['handle'];
    final nickname = json['nickname'];
    final trusted = json['trusted'];
    if (handle is! String || handle.isEmpty || trusted is! bool) return null;
    if (nickname != null && nickname is! String) return null;
    return TrustedAccount(
      handle: handle,
      nickname: nickname as String?,
      trusted: trusted,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TrustedAccount &&
      other.handle == handle &&
      other.nickname == nickname &&
      other.trusted == trusted;

  @override
  int get hashCode => Object.hash(handle, nickname, trusted);
}
