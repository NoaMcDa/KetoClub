import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';

/// What one [ScannedMenuClassifier.classify] call produced (architecture.md
/// §6.2, D15; issue #89).
///
/// Sealed, so a caller's `switch` must handle both outcomes.
@immutable
sealed class ScannedMenuResult {
  /// Lets the two outcomes be `const`.
  const new();
}

/// The pages were read and classified: [menu] is the transcription and
/// [analysis] its verdicts, from the same one request.
///
/// [menu] carries a `VenueRef` whose source is `MenuSource.scan` and no
/// page bytes at all, so it can be stored and cached like a pasted menu;
/// the pages themselves stay with the caller.
final class ScannedMenuRead extends ScannedMenuResult {
  /// Creates a successful read of [menu], classified as [analysis], with
  /// [tooSmallPages] the pages that were too small to read well, the
  /// pages nothing was read from ([unreadPages]), and the better reading
  /// the server is making of the same pages, if any ([improvement], issue
  /// #568).
  const new({
    required this.menu,
    required this.analysis,
    this.tooSmallPages = const <int>[],
    this.unreadPages = const <int>[],
    this.improvement,
  });

  /// The dishes transcribed from the pages.
  final Menu menu;

  /// The verdicts for [menu]'s dishes.
  final MenuAnalysed analysis;

  /// The pages (numbered from 1, in the scan's order) whose photograph
  /// was too small for the server to read well (issue #565), ascending.
  /// Their dishes are still in [menu], but some may be missing or
  /// misread, so the menu screen asks for them to be taken again. Empty
  /// for most scans.
  final List<int> tooSmallPages;

  /// The pages (numbered from 1) nothing was read from: the server's
  /// reader failed on them or found no word, so [menu] has no dish from
  /// them (issue #565). Never also in [tooSmallPages]. Empty for most
  /// scans.
  final List<int> unreadPages;

  /// The server's slower, better reading of the same pages, queued when
  /// it answered (issue #568), or null when none is being made. [menu] is
  /// the first reading either way, shown at once.
  final ScanImprovementTicket? improvement;

  @override
  bool operator ==(Object other) =>
      other is ScannedMenuRead &&
      other.menu == menu &&
      other.analysis == analysis &&
      listEquals(other.tooSmallPages, tooSmallPages) &&
      listEquals(other.unreadPages, unreadPages) &&
      other.improvement == improvement;

  @override
  int get hashCode => Object.hash(
    menu,
    analysis,
    Object.hashAll(tooSmallPages),
    Object.hashAll(unreadPages),
    improvement,
  );

  @override
  String toString() => 'ScannedMenuRead(${menu.venueRef.cacheKey})';
}

/// What a background job of KetoClub's server is making better (issue
/// #568, architecture.md D36, D38), so the menu screen can say it plainly.
enum ImprovementKind {
  /// A slower, better reading of a scan's photographs (issue #568).
  pages,

  /// The dishes past the server's per-request limit, judged by Keton
  /// after the answer went out (D38): their first verdicts are the rule
  /// engine's.
  dishes,
}

/// A background job KetoClub's server is running for the menu it answered
/// (issue #568, D36, D38): the `improvement` field of an answer,
/// `{"id": …, "state": "queued"}`, with `"kind": "dishes"` when the job
/// judges the dishes past the per-request limit rather than reading a
/// scan's pages again.
///
/// [id] is opaque: it is only ever sent back to the server to ask how the
/// job is going. It names no dish and no page.
@immutable
final class ScanImprovementTicket {
  /// Creates a ticket for the job [id], of [kind].
  const new({required this.id, this.kind = ImprovementKind.pages});

  /// The ticket [raw] holds, or null when it holds none this app can
  /// follow: not an object, or no non-empty string `id`. A `kind` other
  /// than `dishes`, or none, is [ImprovementKind.pages]. Never throws.
  static ScanImprovementTicket? tryFrom(Object? raw) {
    if (raw is! Map<String, Object?>) return null;
    final id = raw['id'];
    if (id is! String || id.trim().isEmpty) return null;
    return ScanImprovementTicket(
      id: id,
      kind: raw['kind'] == 'dishes'
          ? ImprovementKind.dishes
          : ImprovementKind.pages,
    );
  }

  /// The server's opaque name for the job.
  final String id;

  /// What the job makes better.
  final ImprovementKind kind;

  @override
  bool operator ==(Object other) =>
      other is ScanImprovementTicket && other.id == id && other.kind == kind;

  @override
  int get hashCode => Object.hash(id, kind);

  @override
  String toString() => 'ScanImprovementTicket($id, ${kind.name})';
}

/// Why the pages of a scan gave no dish, when KetoClub's server could tell
/// (issue #588): a [ScannedMenuFailed] whose reason is
/// [MenuAnalysisFailureReason.noDishesFound] may name one, so the Scan tab
/// can say what to do rather than one sentence for every empty scan.
enum ScanReadProblem {
  /// A page was too small to read: take it again, closer to the menu. The
  /// failure's [ScannedMenuFailed.tooSmallPages] names which.
  tooSmall,

  /// Every page was read and none held writing: a blank page, or a photo
  /// of the food rather than the menu.
  noText,
}

/// The pages could not be read or classified, for [reason].
///
/// There is no rules fallback for a photograph — the rule engine needs
/// text the pages do not have — so every failure reaches the caller.
final class ScannedMenuFailed extends ScannedMenuResult {
  /// Creates a failure for [reason]. A [MenuAnalysisFailureReason.
  /// noDishesFound] may carry the server's [problem] and the pages it
  /// names (issue #588); no other reason does.
  const new({
    required this.reason,
    this.problem,
    this.tooSmallPages = const <int>[],
    this.unreadPages = const <int>[],
  }) : assert(
         problem == null || reason == MenuAnalysisFailureReason.noDishesFound,
         'Only a scan with no dish has a read problem',
       );

  /// Why the scan produced no menu.
  final MenuAnalysisFailureReason reason;

  /// Why no dish was read, when the server said; null for every other
  /// reason and for a scan the server could not explain.
  final ScanReadProblem? problem;

  /// The pages (numbered from 1, in the scan's order) too small to read,
  /// when [problem] is [ScanReadProblem.tooSmall]; else empty.
  final List<int> tooSmallPages;

  /// The pages nothing was read from, named beside [tooSmallPages]; never
  /// also in it. Empty for most failures.
  final List<int> unreadPages;

  @override
  bool operator ==(Object other) =>
      other is ScannedMenuFailed &&
      other.reason == reason &&
      other.problem == problem &&
      listEquals(other.tooSmallPages, tooSmallPages) &&
      listEquals(other.unreadPages, unreadPages);

  @override
  int get hashCode => Object.hash(
    reason,
    problem,
    Object.hashAll(tooSmallPages),
    Object.hashAll(unreadPages),
  );

  @override
  String toString() => problem == null
      ? 'ScannedMenuFailed($reason)'
      : 'ScannedMenuFailed($reason, $problem)';
}

/// Reads photographed or PDF menu pages and classifies the dishes on them
/// (architecture.md §6.2, D15; issue #89).
///
/// A sibling of [MenuClassifier], not an implementation of it:
/// [MenuClassifier.classify] takes a [Menu], which a photograph does not
/// have yet, and putting the bytes on [Menu] would push them into the
/// Hive cache. A [ScannedMenu] never reaches the cache; the [Menu] a
/// [ScannedMenuRead] returns never carries a byte of it.
abstract interface class ScannedMenuClassifier {
  /// Transcribes and classifies every page of [scan], steered by
  /// [options].
  ///
  /// Never throws: every failure is a [ScannedMenuFailed]. One call per
  /// scan, all pages in one request (D6) — an implementation must not
  /// fan out per page. Any page count, including zero, resolves to a
  /// result; bounding the count and size is the caller's job
  /// (`maxScanPages`, `maxScanPageBytes`).
  Future<ScannedMenuResult> classify(
    ScannedMenu scan, {
    required ClassificationOptions options,
  });
}

/// A [ScannedMenuClassifier] that reads nothing: it answers
/// [MenuAnalysisFailureReason.notConfigured] for every scan, without any
/// I/O, the same reason a build with no backend reports.
final class UnavailableScannedMenuClassifier implements ScannedMenuClassifier {
  /// Creates the classifier; it holds no state.
  const new();

  @override
  Future<ScannedMenuResult> classify(
    ScannedMenu scan, {
    required ClassificationOptions options,
  }) async =>
      const ScannedMenuFailed(reason: MenuAnalysisFailureReason.notConfigured);
}
