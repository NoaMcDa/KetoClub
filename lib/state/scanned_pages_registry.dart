import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';

/// A better answer the server is making for an open menu: a better reading
/// of a scan (issue #568), or Keton's verdicts for the dishes past its
/// per-request limit (architecture.md D38). The job [id] it named, what it
/// makes better ([kind]), and when the app heard of it, [since], from which
/// the menu screen counts its longest wait.
@immutable
final class PendingImprovement {
  /// Creates a pending improvement of job [id], heard of at [since].
  const new({
    required this.id,
    required this.since,
    this.kind = ImprovementKind.pages,
  });

  /// The server's opaque name for the job.
  final String id;

  /// When the answer named the job.
  final DateTime since;

  /// What the job makes better.
  final ImprovementKind kind;

  @override
  bool operator ==(Object other) =>
      other is PendingImprovement &&
      other.id == id &&
      other.since == since &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(id, since, kind);

  @override
  String toString() => 'PendingImprovement($id)';
}

/// The pages of recent scans, in memory only, keyed by the [VenueRef] of
/// the menu KetoClub's server read from them (architecture.md §6.2, D33;
/// issue #89).
///
/// A scanned menu's honest source is its pages: the menu screen offers
/// "View pages" so the user can check the transcription against them. The
/// `Menu` is cached like any other, but the pages never are — a
/// [ScannedMenu] has no `toJson`, and this registry is never written to
/// Hive, preferences or a log. They are lost when the app restarts, after
/// which the menu reads like a pasted one.
///
/// Holds at most [capacity] scans; putting one more evicts the oldest, so
/// a session of scanning cannot hold an unbounded number of photographs
/// (each scan may be up to `maxScanPages` × `maxScanPageBytes`).
///
/// The Scan controller puts a scan here as it hands the read menu over
/// (issue #82); the menu screen reads it. Not a `ChangeNotifier`: the
/// pages are put before the menu screen that reads them is pushed.
///
/// It also keeps, beside the pages, the better reading the server is
/// making of a scan ([putImprovement], issue #568), so the menu screen can
/// follow it while the menu is open. That too is memory only: after a
/// restart the first reading simply stays. The same map holds the job
/// judging the dishes past the server's limit for any menu, scanned or
/// not (D38), keyed by the menu's reference, so reopening the menu in the
/// same session follows it again.
final class ScannedPagesRegistry {
  /// Creates an empty registry holding at most [capacity] scans.
  new({this.capacity = defaultCapacity})
    : assert(capacity > 0, 'a registry must hold at least one scan');

  /// The [capacity] a registry gets when none is given.
  static const int defaultCapacity = 4;

  /// The most scans kept at once.
  final int capacity;

  // Insertion-ordered (a LinkedHashMap), so the first key is the oldest.
  final Map<VenueRef, ScannedMenu> _scans = <VenueRef, ScannedMenu>{};
  final Map<VenueRef, List<int>> _tooSmall = <VenueRef, List<int>>{};
  final Map<VenueRef, List<int>> _unread = <VenueRef, List<int>>{};

  // Insertion-ordered too, and held to [capacity] the same way.
  final Map<VenueRef, PendingImprovement> _improvements =
      <VenueRef, PendingImprovement>{};

  /// Keeps [scan] as the pages [ref]'s menu was read from, replacing any
  /// pages already kept for [ref] and evicting the oldest scan when this
  /// one would exceed [capacity]. [tooSmallPages] are the pages the server
  /// found too small to read well and [unreadPages] those nothing was
  /// read from (issue #565), kept and forgotten with the scan.
  void put(
    VenueRef ref,
    ScannedMenu scan, {
    List<int> tooSmallPages = const <int>[],
    List<int> unreadPages = const <int>[],
  }) {
    _scans
      ..remove(ref)
      ..[ref] = scan;
    _tooSmall.remove(ref);
    if (tooSmallPages.isNotEmpty) {
      _tooSmall[ref] = List<int>.unmodifiable(tooSmallPages);
    }
    _unread.remove(ref);
    if (unreadPages.isNotEmpty) {
      _unread[ref] = List<int>.unmodifiable(unreadPages);
    }
    while (_scans.length > capacity) {
      remove(_scans.keys.first);
    }
  }

  /// The pages [ref]'s menu was read from, or null when none are kept:
  /// the menu was pasted, was read in an earlier run of the app, or its
  /// pages were evicted or removed.
  ScannedMenu? get(VenueRef ref) => _scans[ref];

  /// The pages of [ref]'s scan that were too small to read well (issue
  /// #565), numbered from 1; empty when none were, or when [get] holds no
  /// pages for [ref].
  List<int> tooSmallPages(VenueRef ref) => _tooSmall[ref] ?? const <int>[];

  /// The pages of [ref]'s scan nothing was read from (issue #565),
  /// numbered from 1; empty when every page was read, or when [get] holds
  /// no pages for [ref].
  List<int> unreadPages(VenueRef ref) => _unread[ref] ?? const <int>[];

  /// Forgets the pages kept for [ref], if any.
  void remove(VenueRef ref) {
    _scans.remove(ref);
    _tooSmall.remove(ref);
    _unread.remove(ref);
  }

  /// Keeps [improvement] as the better reading the server is making of
  /// [ref]'s scan, replacing any kept for [ref] and evicting the oldest
  /// when this one would exceed [capacity].
  void putImprovement(VenueRef ref, PendingImprovement improvement) {
    _improvements
      ..remove(ref)
      ..[ref] = improvement;
    while (_improvements.length > capacity) {
      _improvements.remove(_improvements.keys.first);
    }
  }

  /// The better reading being made of [ref]'s scan, or null when none is
  /// being followed.
  PendingImprovement? improvementFor(VenueRef ref) => _improvements[ref];

  /// Stops following the better reading of [ref]'s scan, if any.
  void removeImprovement(VenueRef ref) {
    _improvements.remove(ref);
  }

  /// Moves the pages kept for [from] to [to] (issue #568): the better
  /// reading of a scan has other dishes, so another reference, but it was
  /// read from the same pages. Forgets any improvement kept for [from]. A
  /// no-op for the pages when none are kept for [from]. The pages the
  /// first reading found too small or could not read (issue #565) are
  /// dropped, under either reference: the better reading is a new reading,
  /// and they described the first one.
  void move(VenueRef from, VenueRef to) {
    _improvements.remove(from);
    _tooSmall.remove(from);
    _unread.remove(from);
    if (from == to) return;
    final scan = _scans.remove(from);
    if (scan != null) put(to, scan);
  }
}
