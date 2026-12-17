import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';

/// Reads a menu the map opened by its restaurant's place (`place/<id>`,
/// [isPlaceRef]; architecture.md D44, D46, D48; issues #736, #738) from
/// KetoClub's shared menu store, again: once the device's copy is stale,
/// when the user refreshes it, and on a device that never opened it (a
/// shared link, a bookmark).
///
/// Such a reference is the store's own key, no website address and no
/// content fingerprint, so no other adapter can read it: the website reader
/// would answer `unsupportedSource`, and a scan has no reader at all. This
/// one asks the restaurant read route through [RestaurantMapService.read],
/// the route the map's card already reads, which tries the store's other
/// source when the place's menu is filed under it (D47).
///
/// One adapter per store source ([storedMenuAdapters]); [canHandle] is true
/// only for a place-keyed reference of its [source]. It answers the stored
/// menu re-addressed to the reference asked for, with the stored analysis
/// on [MenuFetched.analysis] when there is one, so the repository keeps
/// both and the menu screen shows that analysis rather than asking for
/// another (D25's rule for an analysis that came with the fetch), and the
/// restaurant's stored name on [MenuFetched.storedName], which names the
/// menu on a device that never opened it (issue #738). The menu keeps the
/// time it was read, so its age on the screen is the reading's.
///
/// **No fallback.** No device reader can stand in for the store, so every
/// failure is the answer, each under its own reason (architecture.md §10):
///
/// - no backend in this build: [MenuFetchFailureReason.placeMenuNoServer],
///   with nothing sent;
/// - the store holds no menu for the place:
///   [MenuFetchFailureReason.placeMenuNotFound];
/// - no answer or a timeout: [MenuFetchFailureReason.backendUnreachable],
///   or [MenuFetchFailureReason.offline] when [Connectivity] says the
///   device looks offline (issue #637's rule);
/// - this install's budget: [MenuFetchFailureReason.backendRateLimited];
/// - a server error: [MenuFetchFailureReason.backendUnavailable];
/// - any other answer, or a stored menu this build does not read:
///   [MenuFetchFailureReason.placeMenuUnreadable].
///
/// With a copy on the device the repository serves it with that reason as
/// its stale reason; without one the menu screen shows the reason's page.
/// Never throws.
final class StoredMenuAdapter implements PlatformMenuAdapter {
  /// Creates the adapter for the store source [source] (scan or website),
  /// reading through the restaurants service. [connectivity], asked only
  /// after a request got no answer, tells a device that looks offline
  /// from a server that is down; with none, no answer is
  /// `backendUnreachable`.
  const new(this.source, this._restaurants, {Connectivity? connectivity})
    // A private field, a public parameter name.
    // ignore: prefer_initializing_formals
    : _connectivity = connectivity;

  @override
  final MenuSource source;

  final RestaurantMapService _restaurants;
  final Connectivity? _connectivity;

  @override
  bool canHandle(VenueRef ref) => ref.source == source && isPlaceRef(ref);

  @override
  Future<MenuFetchResult> fetch(VenueRef ref) async {
    if (!canHandle(ref)) {
      return const MenuFetchFailed(
        reason: MenuFetchFailureReason.unsupportedSource,
      );
    }
    final result = await _restaurants.read(ref);
    switch (result) {
      case RestaurantRead(:final detail):
        final menu = detail.menuAs(ref);
        if (menu == null) {
          return const MenuFetchFailed(
            reason: MenuFetchFailureReason.placeMenuUnreadable,
          );
        }
        return MenuFetched(
          menu: menu,
          analysis: detail.analysis,
          storedName: detail.restaurant.name,
        );
      case RestaurantMapFailed(:final reason, :final statusCode):
        return MenuFetchFailed(
          reason: await _reasonFor(reason, statusCode),
          statusCode: statusCode,
        );
    }
  }

  /// The [MenuFetchFailureReason] a failed restaurant read for [reason]
  /// (with the HTTP [statusCode] behind it, when any) reads as.
  Future<MenuFetchFailureReason> _reasonFor(
    RestaurantMapFailureReason reason,
    int? statusCode,
  ) async => switch (reason) {
    RestaurantMapFailureReason.notConfigured =>
      MenuFetchFailureReason.placeMenuNoServer,
    RestaurantMapFailureReason.notFound =>
      MenuFetchFailureReason.placeMenuNotFound,
    RestaurantMapFailureReason.rateLimited =>
      MenuFetchFailureReason.backendRateLimited,
    RestaurantMapFailureReason.timeout ||
    RestaurantMapFailureReason.backendUnreachable =>
      (await _connectivity?.isOnline() ?? true)
          ? MenuFetchFailureReason.backendUnreachable
          : MenuFetchFailureReason.offline,
    RestaurantMapFailureReason.badResponse =>
      statusCode != null && statusCode >= 500
          ? MenuFetchFailureReason.backendUnavailable
          : MenuFetchFailureReason.placeMenuUnreadable,
  };
}

/// The adapters reading a map restaurant's menu again from the store, one
/// per store source (scan and website), through [restaurants]
/// ([StoredMenuAdapter]). `di.dart` registers them before every other
/// adapter, so a website reference keyed by a place never reaches the
/// website reader. Constructing them performs no I/O.
List<PlatformMenuAdapter> storedMenuAdapters(
  RestaurantMapService restaurants, {
  Connectivity? connectivity,
}) => <PlatformMenuAdapter>[
  StoredMenuAdapter(MenuSource.scan, restaurants, connectivity: connectivity),
  StoredMenuAdapter(
    MenuSource.website,
    restaurants,
    connectivity: connectivity,
  ),
];
