import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/tenbis/tenbis_menu_mapper.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/utils/constants.dart';

/// Fetches menus from 10bis's `NextApi/GetRestaurantMenu` endpoint, the
/// one 10bis's own web app reads (architecture.md §6.1, §8, issues #46,
/// #468). The older `api/v1.0/Restaurants/{id}/Menu` answers 404 for
/// every id.
///
/// This class mirrors `wolt_adapter.dart`'s `WoltMenuAdapter` on purpose:
/// an HTTP GET plus the failure mapping architecture.md §8 and §10
/// specify, nothing else. Turning the response body into a menu is
/// entirely [TenBisMenuMapper]'s job, so a schema change touches only
/// that file (architecture.md §18.1). The two adapters are kept as
/// separate files rather than sharing a base class, the same trade the
/// issue accepts: duplicating this fetch-and-map shape is cheaper to
/// keep obviously correct than a shared abstraction would be, and a URL
/// change for one platform still touches exactly one file.
///
/// **Phones only (architecture.md D39).** `www.10bis.co.il` sends no CORS
/// headers for foreign origins (`menu_api_research` §3.2, unverified — see
/// the class doc on [TenBisMenuMapper]), so a browser could never read the
/// answer, and KetoClub's backend no longer fetches 10bis for anyone. In a
/// browser ([runsInBrowser]) [fetch] therefore sends nothing and answers
/// [MenuFetchFailureReason.blockedByBrowser] at once.
final class TenBisAdapter implements PlatformMenuAdapter {
  /// Creates an adapter that sends its requests through `client`. The
  /// parameter is named `client`, not `_client`, so it cannot be an
  /// initializing formal (`this._client`) and is assigned explicitly.
  ///
  /// [runsInBrowser] defaults to [kIsWeb] and exists so a test can
  /// exercise both the browser and the native mapping of a failed
  /// request on one platform.
  ///
  /// [clock] stamps each fetched menu's `fetchedAt` (issue #284).
  new({
    required http.Client client,
    required Clock clock,
    this.runsInBrowser = kIsWeb,
  })
    // The fields are private and the parameters are not, so `this._client`
    // is not available; see the constructor doc above.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason: a private field, a public parameter name.
       // ignore: prefer_initializing_formals
       _clock = clock;

  /// How long [fetch] waits for a response before giving up. Mirrors
  /// `WoltMenuAdapter`'s own timeout: a slower answer than this is
  /// treated the same as no network at all, since neither is
  /// diagnosable further from here (architecture.md §10,
  /// `MenuFetch.offline`).
  static const Duration _timeout = Duration(seconds: 15);

  final http.Client _client;

  final Clock _clock;

  /// Whether this build runs in a browser, where 10bis's missing CORS
  /// headers block every request, so [fetch] sends none
  /// (architecture.md §13, D39).
  final bool runsInBrowser;

  @override
  MenuSource get source => MenuSource.tenbis;

  @override
  bool canHandle(VenueRef ref) => ref.source == MenuSource.tenbis;

  @override
  Future<MenuFetchResult> fetch(VenueRef ref) async {
    if (runsInBrowser) {
      return const MenuFetchFailed(
        reason: MenuFetchFailureReason.blockedByBrowser,
      );
    }
    if (!TenBisMenuMapper.isRestaurantId(ref.platformId)) {
      // A non-numeric id names no restaurant; 10bis would only refuse it,
      // read below as platformChanged (#693).
      return const MenuFetchFailed(reason: MenuFetchFailureReason.notFound);
    }
    final uri = Uri.https(
      'www.10bis.co.il',
      '/NextApi/GetRestaurantMenu',
      menuQuery(ref.platformId),
    );

    http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: const <String, String>{
              'User-Agent': browserUserAgent,
              'Accept': 'application/json',
            },
          )
          .timeout(_timeout);
    } on TimeoutException {
      return const MenuFetchFailed(reason: MenuFetchFailureReason.offline);
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped: a
      // TLS HandshakeException, a SocketException while the body is read
      // (issue #278). `services/` may not import dart:io to name them.
      return const MenuFetchFailed(reason: MenuFetchFailureReason.offline);
    }

    final statusCode = response.statusCode;
    if (statusCode == 404) {
      return const MenuFetchFailed(
        reason: MenuFetchFailureReason.notFound,
        statusCode: 404,
      );
    }
    if (statusCode < 200 || statusCode >= 300) {
      return MenuFetchFailed(
        reason: MenuFetchFailureReason.platformChanged,
        statusCode: statusCode,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      return const MenuFetchFailed(
        reason: MenuFetchFailureReason.platformChanged,
      );
    }
    if (decoded is! Map<String, Object?>) {
      return const MenuFetchFailed(
        reason: MenuFetchFailureReason.platformChanged,
      );
    }

    return TenBisMenuMapper.toMenu(decoded, ref: ref, fetchedAt: _clock.now());
  }

  /// The query 10bis's menu endpoint is asked with for [restaurantId]:
  /// the parameters its own web app sends, in Hebrew (the menu's own
  /// language, which the waiter script is written in, §12) and for
  /// delivery (#468).
  static Map<String, String> menuQuery(String restaurantId) => <String, String>{
    'culture': 'he-IL',
    'uiCulture': 'he',
    'restaurantId': restaurantId,
    'deliveryMethod': 'delivery',
  };
}
