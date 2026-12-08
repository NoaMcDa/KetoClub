import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/wolt/wolt_menu_mapper.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/utils/wolt_headers.dart';

/// Fetches menus from Wolt's consumer-assortment endpoint, the one
/// wolt.com's own web app reads a venue's menu from (architecture.md
/// §6.1, §8; issue #168).
///
/// This class does one thing: an HTTP GET, with the failure mapping
/// architecture.md §8 and §10 specify. Turning the response body into a
/// menu is entirely [WoltMenuMapper]'s job, so a change to Wolt's JSON
/// shape never touches this file (architecture.md §18.1).
///
/// A direct request carries the header set wolt.com sends
/// ([woltWebHeaders]): the assortment endpoint answers an anonymous
/// caller with that set, and Wolt's older menu endpoint answered every
/// anonymous caller with a zero-byte body, with or without it. An empty
/// or non-JSON 2xx body is still [MenuFetchFailureReason.platformChanged]
/// — never an empty menu — so if this endpoint goes the same way, the
/// user is told the platform changed rather than shown nothing.
///
/// **Phones only (architecture.md D39).** Wolt does not send CORS headers
/// for foreign origins, so a browser could never read the answer, and
/// KetoClub's backend no longer fetches Wolt for anyone. In a browser
/// ([runsInBrowser]) [fetch] therefore sends nothing and answers
/// [MenuFetchFailureReason.blockedByBrowser] at once: the user's way out
/// is the Scan tab or the restaurant's website, not a retry
/// (architecture.md §10, §13).
final class WoltMenuAdapter implements PlatformMenuAdapter {
  /// Creates an adapter that sends its requests through [client]. The
  /// parameter is named `client`, not `_client`, so it cannot be an
  /// initializing formal (`this._client`) and is assigned explicitly.
  ///
  /// [runsInBrowser] defaults to [kIsWeb] and exists so a test can
  /// exercise both the browser and the native mapping of a failed
  /// request on one platform.
  ///
  /// [random] is the source of the per-instance web client id and
  /// defaults to [Random.secure]; nothing is drawn from it until the
  /// first direct request, so the constructor performs no work at all.
  ///
  /// [clock] stamps each fetched menu's `fetchedAt` (issue #284), so the
  /// cache's age and a test's expectations read the same time source.
  new({
    required http.Client client,
    required Clock clock,
    this.runsInBrowser = kIsWeb,
    Random? random,
  })
    // The fields are private and the parameters are not, so `this._client`
    // is not available; see the constructor doc above.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason as above: a private field, a public parameter name.
       // ignore: prefer_initializing_formals
       _clock = clock,
       // Same reason as above: a private field, a public parameter name.
       // ignore: prefer_initializing_formals
       _random = random;

  /// How long [fetch] waits for a response before giving up. Wolt's
  /// endpoint is normally fast; a slower answer than this is treated the
  /// same as no network at all, since neither is diagnosable further
  /// from here (architecture.md §10, `MenuFetch.offline`).
  static const Duration _timeout = Duration(seconds: 15);

  final http.Client _client;

  final Clock _clock;

  final Random? _random;

  /// Whether this build runs in a browser, where Wolt's missing CORS
  /// headers block every request, so [fetch] sends none
  /// (architecture.md §13, D39).
  final bool runsInBrowser;

  /// The `x-wolt-web-clientid` value: a random UUID generated once per
  /// adapter, the way wolt.com keeps one per browser. Deliberately not
  /// KetoClub's install id, which goes to KetoClub's backend only (D12).
  late final String _webClientId = woltWebClientId(_random ?? Random.secure());

  @override
  MenuSource get source => MenuSource.wolt;

  @override
  bool canHandle(VenueRef ref) => ref.source == MenuSource.wolt;

  @override
  Future<MenuFetchResult> fetch(VenueRef ref) async {
    if (runsInBrowser) {
      return const MenuFetchFailed(
        reason: MenuFetchFailureReason.blockedByBrowser,
      );
    }
    final uri = Uri(
      scheme: 'https',
      host: 'consumer-api.wolt.com',
      // Segments, so a slug holding a decoded `/` or `?` (#283) is
      // escaped rather than read as more path or a query.
      pathSegments: <String>[
        'consumer-api',
        'consumer-assortment',
        'v1',
        'venues',
        'slug',
        ref.platformId,
        'assortment',
      ],
    );
    final headers = woltWebHeaders(
      language: woltDefaultAppLanguage,
      webClientId: _webClientId,
    );

    http.Response response;
    try {
      response = await _client.get(uri, headers: headers).timeout(_timeout);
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

    // An empty body — what Wolt's retired menu endpoint answers every
    // anonymous caller with — fails the decode below like any other
    // non-JSON body: platformChanged, never an empty menu.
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

    return WoltMenuMapper.toMenu(decoded, ref: ref, fetchedAt: _clock.now());
  }
}
