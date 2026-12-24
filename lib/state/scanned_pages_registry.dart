import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';

/// The second pass the server is running for a menu: Keton's verdicts for
/// the dishes past its per-request limit (architecture.md D38). The job
/// [id] it named, and when the app heard of it, [since], from which the
/// menu screen counts its longest wait.
@immutable
final class PendingImprovement {
  /// Creates a pending improvement of job [id], heard of at [since].
  const new({required this.id, required this.since});

  /// The server's opaque name for the job.
  final String id;

  /// When the answer named the job.
  final DateTime since;

  @override
  bool operator ==(Object other) =>
      other is PendingImprovement && other.id == id && other.since == since;

  @override
  int get hashCode => Object.hash(id, since);

  @override
  String toString() => 'PendingImprovement($id)';
}

/// The pages of recent scans, in memory only, keyed by the [VenueRef] of
/// the menu Komeet's server read from them (architecture.md §6.2, D33;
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
/// It also keeps the job judging the dishes past the server's limit for any
/// menu, scanned or not ([putImprovement], D38), keyed by the menu's
/// reference, so the menu screen can follow it, and follow it again when the
/// menu is reopened in the same session. That too is memory only: after a
/// restart the first verdicts simply stay.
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
  final Map<VenueRef, List<int>> _doubtful = <VenueRef, List<int>>{};

  // Insertion-ordered too, and held to [capacity] the same way.
  final Map<VenueRef, PendingImprovement> _improvements =
      <VenueRef, PendingImprovement>{};

  /// Keeps [scan] as the pages [ref]'s menu was read from, replacing any
  /// pages already kept for [ref] and evicting the oldest scan when this
  /// one would exceed [capacity]. [tooSmallPages] are the pages the server
  /// found too small to read well, [unreadPages] those nothing was read
  /// from (issue #565) and [doubtfulPages] those a dish may be missing
  /// from (D106), kept and forgotten with the scan.
  void put(
    VenueRef ref,
    ScannedMenu scan, {
    List<int> tooSmallPages = const <int>[],
    List<int> unreadPages = const <int>[],
    List<int> doubtfulPages = const <int>[],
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
    _doubtful.remove(ref);
    if (doubtfulPages.isNotEmpty) {
      _doubtful[ref] = List<int>.unmodifiable(doubtfulPages);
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

  /// The pages of [ref]'s scan that a dish may be missing from (D106),
  /// numbered from 1; empty when the server saw no sign of it, or when
  /// [get] holds no pages for [ref].
  List<int> doubtfulPages(VenueRef ref) => _doubtful[ref] ?? const <int>[];

  /// Forgets the pages kept for [ref], if any.
  void remove(VenueRef ref) {
    _scans.remove(ref);
    _tooSmall.remove(ref);
    _unread.remove(ref);
    _doubtful.remove(ref);
  }

  /// Keeps [improvement] as the second pass the server is running for
  /// [ref]'s menu, replacing any kept for [ref] and evicting the oldest
  /// when this one would exceed [capacity].
  void putImprovement(VenueRef ref, PendingImprovement improvement) {
    _improvements
      ..remove(ref)
      ..[ref] = improvement;
    while (_improvements.length > capacity) {
      _improvements.remove(_improvements.keys.first);
    }
  }

  /// The second pass being run for [ref]'s menu, or null when none is
  /// being followed.
  PendingImprovement? improvementFor(VenueRef ref) => _improvements[ref];

  /// Stops following the second pass of [ref]'s menu, if any.
  void removeImprovement(VenueRef ref) {
    _improvements.remove(ref);
  }
}
