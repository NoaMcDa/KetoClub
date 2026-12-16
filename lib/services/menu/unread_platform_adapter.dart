import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';

/// The adapter for a delivery platform KetoClub does not read, on any
/// device: Wolt and 10bis (architecture.md D61, the owner's decision of
/// 2026-12-16).
///
/// It sends nothing. Every [fetch] answers
/// [MenuFetchFailureReason.platformNotRead] at once, so a pasted link, a
/// QR code or the Explore field naming one of them opens the same page on
/// a phone and in a browser: the menu screen names the platform and offers
/// the Scan tab first, then the link to copy and the way back.
///
/// It exists, rather than leaving the platform without an adapter, so the
/// page says why ("KetoClub does not open Wolt menus") instead of the
/// repository's generic [MenuFetchFailureReason.unsupportedSource]. A menu
/// of this platform the device opened before D61 is still served from the
/// cache while it is fresh or kept; once stale, the cache serves it with
/// this reason as its stale banner (`CachedMenuRepository`).
///
/// The platforms' mappers (`WoltMenuMapper`, `TenBisMenuMapper`) stay:
/// the golden corpus and Keton's tooling read dish text through them.
final class UnreadPlatformAdapter implements PlatformMenuAdapter {
  /// Creates the adapter for [source].
  const new(this.source);

  @override
  final MenuSource source;

  @override
  bool canHandle(VenueRef ref) => ref.source == source;

  @override
  Future<MenuFetchResult> fetch(VenueRef ref) async =>
      const MenuFetchFailed(reason: MenuFetchFailureReason.platformNotRead);
}
