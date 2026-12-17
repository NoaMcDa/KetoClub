import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';

/// The result of asking a [PlatformMenuAdapter] for one venue's menu
/// (architecture.md §6.1, §10).
///
/// Not constructed directly; use [MenuFetched] or [MenuFetchFailed].
@immutable
sealed class MenuFetchResult {
  /// Subclasses only.
  const new();
}

/// A menu was obtained, either freshly fetched or served from cache.
@immutable
final class MenuFetched extends MenuFetchResult {
  /// Creates a fetched result carrying [menu]. [fromCache] marks a cached
  /// menu served instead of a fresh fetch; [staleReason] must be null
  /// unless [fromCache] is true. [analysis] is set only by an adapter that
  /// classified the menu in the same request that read it.
  const new({
    required this.menu,
    this.fromCache = false,
    this.staleReason,
    this.analysis,
    this.dishesJob,
    this.storedName,
  });

  /// The menu, fresh or cached.
  final Menu menu;

  /// Whether [menu] was served from cache instead of freshly fetched.
  final bool fromCache;

  /// Why fresh data could not be had, when a cached menu is served
  /// instead.
  ///
  /// Non-null only when [fromCache] is true (architecture.md §10, row 1).
  final MenuFetchFailureReason? staleReason;

  /// The verdicts for [menu], when the adapter produced them while reading
  /// it: a website's PDF menu, read and classified by KetoClub's server in
  /// one request (architecture.md D6, D19, D33), or the menu and its
  /// analysis KetoClub's backend answered with together (D25). The
  /// repository caches it beside [menu], so the menu screen reuses it
  /// rather than classifying it again, and passes it on, so the
  /// menu screen knows it came with the fetch. Null for every other fetch,
  /// a cached menu included.
  final MenuAnalysed? analysis;

  /// The opaque id of the background job KetoClub's server started to
  /// judge the dishes past its per-request limit (architecture.md D38),
  /// when [analysis] came with the fetch and left those dishes to the rule
  /// engine; null otherwise. The menu screen follows it and swaps the
  /// better verdicts in.
  final String? dishesJob;

  /// The restaurant's name as KetoClub's shared menu store keeps it, when
  /// [menu] was read from the store by its restaurant's place
  /// (`StoredMenuAdapter`, issue #738): the name for a menu that names
  /// itself nothing, which a device that never opened it (a shared link)
  /// learns nowhere else. The menu screen names the visit by it only when
  /// nothing else names it. Null for every other fetch, a cached menu
  /// included.
  final String? storedName;

  @override
  bool operator ==(Object other) =>
      other is MenuFetched &&
      other.menu == menu &&
      other.fromCache == fromCache &&
      other.staleReason == staleReason &&
      other.analysis == analysis &&
      other.dishesJob == dishesJob &&
      other.storedName == storedName;

  @override
  int get hashCode => Object.hash(
    menu,
    fromCache,
    staleReason,
    analysis,
    dishesJob,
    storedName,
  );

  @override
  String toString() =>
      'MenuFetched(${menu.venueRef.cacheKey}, fromCache: $fromCache)';
}

/// A menu could not be obtained at all: no fresh fetch succeeded and no
/// cached menu was available to fall back to.
@immutable
final class MenuFetchFailed extends MenuFetchResult {
  /// Creates a failed result for [reason]. [statusCode] is present for
  /// [MenuFetchFailureReason.platformChanged], so a schema drift is
  /// diagnosable from the failure copy.
  const new({required this.reason, this.statusCode, this.pdfFailure});

  /// Why the fetch failed.
  final MenuFetchFailureReason reason;

  /// The HTTP status code that triggered [reason], when there is one.
  final int? statusCode;

  /// Why a website's PDF menu could not be read, for
  /// [MenuFetchFailureReason.websitePdfUnread] when the cause is known
  /// (issue #284): consent withheld, no key, offline and the rest each
  /// need a different way out. Null for every other reason.
  final MenuAnalysisFailureReason? pdfFailure;

  @override
  bool operator ==(Object other) =>
      other is MenuFetchFailed &&
      other.reason == reason &&
      other.statusCode == statusCode &&
      other.pdfFailure == pdfFailure;

  @override
  int get hashCode => Object.hash(reason, statusCode, pdfFailure);

  @override
  String toString() => 'MenuFetchFailed($reason)';
}

/// Fetches and normalises menus from one restaurant platform
/// (architecture.md §6.1).
///
/// One implementation per [MenuSource]. Does two things and only two: an
/// HTTP fetch (or the token dance a platform needs), and normalisation of
/// the platform's payload into the shared [Menu] model. Nothing in this
/// interface throws across its boundary.
abstract interface class PlatformMenuAdapter {
  /// The platform this adapter reads from. Stable across calls.
  MenuSource get source;

  /// Whether this adapter can fetch [ref].
  ///
  /// True only when `ref.source` equals [source]. Never throws.
  bool canHandle(VenueRef ref);

  /// Fetches the menu for [ref].
  ///
  /// Never throws: a network error, a non-2xx response, or an
  /// unexpectedly shaped body are all reported as a [MenuFetchFailed]
  /// result rather than an exception. A returned [MenuFetched] carries a
  /// menu whose [Menu.venueRef] equals [ref] — an adapter may not return
  /// someone else's menu.
  Future<MenuFetchResult> fetch(VenueRef ref);
}
