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
/// **Web caveat:** `www.10bis.co.il` sends no CORS headers for foreign
/// origins (`menu_api_research` §3.2, unverified — see the class doc on
/// [TenBisMenuMapper]), so a request made from a browser is blocked
/// before this class ever sees a response. The browser surfaces that
/// block as the same [http.ClientException] a dead network would raise,
/// so [fetch] reports it as [MenuFetchFailureReason.blockedByBrowser]
/// rather than `offline` whenever it [runsInBrowser] and no [proxyBase]
/// is configured. When [proxyBase] is set — the web build routes
/// through KetoClub's own CORS-forwarding backend (`backend_plan.md`
/// §4.1, issue #122) — that caveat no longer applies: the browser talks
/// to KetoClub's own origin, which grants itself CORS, and a request
/// failure there is reported as
/// [MenuFetchFailureReason.backendUnreachable] instead.
final class TenBisAdapter implements PlatformMenuAdapter {
  /// Creates an adapter that sends its requests through `client`. The
  /// parameter is named `client`, not `_client`, so it cannot be an
  /// initializing formal (`this._client`) and is assigned explicitly.
  ///
  /// [runsInBrowser] defaults to [kIsWeb] and exists so a test can
  /// exercise both the browser and the native mapping of a failed
  /// request on one platform.
  ///
  /// [proxyBase] is null by default, meaning every request goes straight
  /// to 10bis exactly as before this parameter existed. When set,
  /// [fetch] instead asks KetoClub's own backend at [proxyBase] to fetch
  /// the menu on the client's behalf (`backend_plan.md` §3.3, §4.1,
  /// issue #122), which is how the web build works around 10bis's
  /// missing CORS headers.
  ///
  /// [clock] stamps each fetched menu's `fetchedAt` (issue #284).
  new({
    required http.Client client,
    required Clock clock,
    this.proxyBase,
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

  /// Whether requests go out through a browser. A browser forbids a page
  /// from setting `User-Agent`, so the header is omitted there, and it
  /// turns 10bis's missing CORS headers into a request failure that
  /// [fetch] must not confuse with being offline (architecture.md §13).
  final bool runsInBrowser;

  /// KetoClub's own backend, when [fetch] should go through it rather
  /// than straight to 10bis (`backend_plan.md` §3.3, §4.1, issue #122).
  /// Null means direct to 10bis, the only behaviour this adapter had
  /// before this field existed.
  final Uri? proxyBase;

  @override
  MenuSource get source => MenuSource.tenbis;

  @override
  bool canHandle(VenueRef ref) => ref.source == MenuSource.tenbis;

  @override
  Future<MenuFetchResult> fetch(VenueRef ref) async {
    if (!TenBisMenuMapper.isRestaurantId(ref.platformId)) {
      // A non-numeric id names no restaurant; the backend's proxy would
      // only refuse it with a 422, read below as platformChanged (#693).
      return const MenuFetchFailed(reason: MenuFetchFailureReason.notFound);
    }
    final proxyBase = this.proxyBase;
    final uri = proxyBase != null
        ? _proxyUri(proxyBase, ref.platformId)
        : Uri.https(
            'www.10bis.co.il',
            '/NextApi/GetRestaurantMenu',
            menuQuery(ref.platformId),
          );

    http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: <String, String>{
              // The backend sets its own User-Agent (`backend_plan.md`
              // §3.3); a browser could not set one here regardless.
              if (proxyBase == null && !runsInBrowser)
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
      if (proxyBase != null) {
        // KetoClub's own backend could not be reached at all — distinct
        // from 10bis being unreachable, which the backend reports as a
        // 502/504 status below, not an exception here.
        return const MenuFetchFailed(
          reason: MenuFetchFailureReason.backendUnreachable,
        );
      }
      // A browser reports a CORS refusal exactly as it reports a dead
      // network, and 10bis is assumed to refuse every foreign origin
      // the same way Wolt does, so in a browser a client-side failure
      // is the block, not the network (architecture.md §13).
      return MenuFetchFailed(
        reason: runsInBrowser
            ? MenuFetchFailureReason.blockedByBrowser
            : MenuFetchFailureReason.offline,
      );
    }

    final statusCode = response.statusCode;
    if (proxyBase != null && (statusCode == 502 || statusCode == 504)) {
      // The backend's own proxy-originated statuses for "10bis was
      // unreachable" and "10bis timed out" (`backend_plan.md` §3.3,
      // issue #122): both are the same "try again" story as a direct
      // offline result.
      return const MenuFetchFailed(reason: MenuFetchFailureReason.offline);
    }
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
  /// delivery. The backend's proxy sends the same (#468).
  static Map<String, String> menuQuery(String restaurantId) => <String, String>{
    'culture': 'he-IL',
    'uiCulture': 'he',
    'restaurantId': restaurantId,
    'deliveryMethod': 'delivery',
  };

  /// The proxied request URL for [platformId] under [base]
  /// (`backend_plan.md` §3.3, issues #122, #468): `{base}/v1/proxy/
  /// tenbis/restaurants/{platformId}/menu`, whether or not [base] itself
  /// ends with a trailing slash. The backend builds 10bis's own query.
  static Uri _proxyUri(Uri base, String platformId) {
    final rendered = base.toString();
    final trimmed = rendered.endsWith('/')
        ? rendered.substring(0, rendered.length - 1)
        : rendered;
    return Uri.parse('$trimmed/v1/proxy/tenbis/restaurants/$platformId/menu');
  }
}
