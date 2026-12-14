import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_response_parser.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/tenbis/tenbis_menu_mapper.dart';
import 'package:ketoclub/services/menu/website/backend_website_fetcher.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';

/// Reads a complete menu, and usually its analysis, from KetoClub's
/// backend in one request (architecture.md D25, issue #327;
/// `backend_plan.md` §3.3).
///
/// One instance serves one [MenuSource]:
///
/// - [MenuSource.wolt] and [MenuSource.tenbis] are read with
///   `GET {base}/v1/venue-menus/{source}/{platformId}?classify=true`, the
///   options travelling as `netCarbLimitGrams` and one repeated
///   `constraints` parameter per dietary prompt fragment (repeated, never
///   comma-joined, because a fragment contains commas).
/// - [MenuSource.website] is read with `POST {base}/v1/website-menu`,
///   `{url, options: {netCarbLimitGrams, dietaryConstraints}}`; the ref's
///   `platformId` is the URL.
///
/// **The analysis is a hint, never trusted blindly.** It rides on
/// [MenuFetched.analysis] only when it was made under the options
/// `readOptions` answers now and at the current
/// [MenuResponseParser.schemaVersion]; otherwise it is dropped and the
/// device classifies the menu as it would any other.
///
/// **No credentials.** The only identifying value sent is the anonymous
/// install id, as `X-KetoClub-Install-Id`; never an `Authorization`
/// header.
///
/// **Failures are mapped for [shouldFallBack].** A request the backend
/// could not serve — no answer, a timeout, or an answer outside the route
/// contract (an older backend without the route, a gateway's error page)
/// — is [MenuFetchFailureReason.backendUnreachable]; a rate limit is
/// [MenuFetchFailureReason.backendRateLimited] and a server error
/// [MenuFetchFailureReason.backendError] (issue #700), each with its own
/// copy. All three make a `FallbackMenuAdapter` read the menu the
/// device's own way instead. Never throws.
final class BackendMenuAdapter implements PlatformMenuAdapter {
  /// Creates an adapter for [source] that asks [baseUrl] through [client].
  ///
  /// A null [baseUrl] means this build has no backend: [canHandle] is then
  /// false for every ref and [fetch] performs no I/O. [readOptions]
  /// supplies the options to classify under — the ones the menu screen
  /// builds from Settings, so the analysis returned is one it reuses.
  /// [timeout] bounds the single request; exceeding it is
  /// [MenuFetchFailureReason.backendUnreachable].
  new({
    required http.Client client,
    required this.baseUrl,
    required InstallIdStore installIdStore,
    required this.source,
    required Future<ClassificationOptions> Function() readOptions,
    this.timeout = const Duration(seconds: 25),
  })
    // Private fields, public parameter names.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason: a private field, a public parameter name.
       // ignore: prefer_initializing_formals
       _installIdStore = installIdStore,
       // Same reason: a private field, a public parameter name.
       // ignore: prefer_initializing_formals
       _readOptions = readOptions;

  /// The header carrying the anonymous install id (`backend_plan.md`
  /// §3.4).
  static const String installIdHeader = 'X-KetoClub-Install-Id';

  /// KetoClub's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long the single HTTP request is given before it is abandoned.
  final Duration timeout;

  @override
  final MenuSource source;

  final http.Client _client;
  final InstallIdStore _installIdStore;
  final Future<ClassificationOptions> Function() _readOptions;

  /// The sources the backend serves complete menus for.
  static const Set<MenuSource> _served = <MenuSource>{
    MenuSource.wolt,
    MenuSource.tenbis,
    MenuSource.website,
  };

  /// The website fetch route's reasons the website route passes through
  /// unchanged, read by [BackendWebsiteFetcher.reasonFor].
  static const Set<String> _websiteFetchReasons = <String>{
    'invalidUrl',
    'disallowedByRobots',
    'aiReserved',
    'jsOnlyPage',
    'tooLarge',
    'unsupportedContent',
    'notFound',
    'offline',
    'timeout',
    'upstreamStatus',
    'siteRateLimited',
    'rateLimited',
  };

  /// The scan route's reasons the website route answers with a 502 when a
  /// linked PDF was read and gave nothing usable: the device would only
  /// hear the same answer.
  static const Set<String> _pdfUnreadReasons = <String>{'badResponse'};

  /// The scan route's reasons the website route answers with a 502 when
  /// the server could not run the PDF's vision read at all — no key, an
  /// empty analysis bucket, a timeout — which a scan's fallback chain
  /// treats as the backend not answering (#465; `offline` is absent: it
  /// is the site fetch's own reason too, and reads as the site not
  /// answering).
  static const Set<String> _pdfNotRunReasons = <String>{
    'notConfigured',
    'timeout',
    'rateLimited',
  };

  /// Whether a `FallbackMenuAdapter` should try the device's own adapter
  /// after this adapter failed with [reason].
  ///
  /// True for [MenuFetchFailureReason.backendUnreachable],
  /// [MenuFetchFailureReason.backendRateLimited] and
  /// [MenuFetchFailureReason.backendError] — the backend did not serve the
  /// request, which says nothing about the platform (issue #700 split the
  /// last two out of the first, and they fall back as it did) —
  /// and for [MenuFetchFailureReason.offline], which this adapter reports
  /// only when the *server* could not reach Wolt or 10bis: a device on
  /// another network (a phone in Israel, a backend host the platform
  /// blocks) may still reach it. Every other reason is the platform's or
  /// the site's own answer, which the device would only hear again.
  static bool shouldFallBack(MenuFetchFailureReason reason) =>
      reason == MenuFetchFailureReason.backendUnreachable ||
      reason == MenuFetchFailureReason.backendRateLimited ||
      reason == MenuFetchFailureReason.backendError ||
      reason == MenuFetchFailureReason.offline;

  @override
  bool canHandle(VenueRef ref) =>
      baseUrl != null && _served.contains(source) && ref.source == source;

  @override
  Future<MenuFetchResult> fetch(VenueRef ref) async {
    final baseUrl = this.baseUrl;
    if (baseUrl == null || !canHandle(ref)) return _unsupported;
    final isWebsite = source == MenuSource.website;
    if (isWebsite && !_isWebUrl(ref.platformId)) return _unsupported;
    if (source == MenuSource.tenbis &&
        !TenBisMenuMapper.isRestaurantId(ref.platformId)) {
      // The route would refuse it with a 422, which reads as the backend
      // not answering; it is the link that is wrong (#693). notFound is
      // the platform's own answer, so the device does not ask again.
      return const MenuFetchFailed(reason: MenuFetchFailureReason.notFound);
    }

    final options = await _readOptions();
    final headers = <String, String>{
      'Accept': 'application/json',
      installIdHeader: await _installIdStore.id(),
    };
    final http.Response response;
    try {
      final Future<http.Response> request;
      if (isWebsite) {
        request = _client.post(
          Uri.parse('${_trimmed(baseUrl)}/v1/website-menu'),
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json',
          },
          body: jsonEncode(<String, Object?>{
            'url': ref.platformId,
            'options': _optionsJson(options),
          }),
        );
      } else {
        request = _client.get(
          venueMenuUri(baseUrl, ref, options),
          headers: headers,
        );
      }
      response = await request.timeout(timeout);
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped: a
      // TLS HandshakeException, a SocketException while the body is read
      // (issue #278). `services/` may not import dart:io to name them.
      return _unreachable;
    }

    final decoded = _decode(response);
    final statusCode = response.statusCode;
    if (statusCode != 200) {
      final jsonBody = decoded is Map<String, Object?>;
      final rawReason = decoded is Map<String, Object?>
          ? decoded['reason']
          : null;
      final reason = rawReason is String ? rawReason : null;
      return MenuFetchFailed(
        reason: isWebsite
            ? websiteReasonFor(statusCode, reason, jsonBody: jsonBody)
            : venueReasonFor(statusCode, reason, jsonBody: jsonBody),
        statusCode: statusCode,
        pdfFailure: isWebsite ? websitePdfFailureFor(statusCode, reason) : null,
      );
    }
    return _fetched(ref, decoded, options);
  }

  /// The `GET` URL for [ref] under [base], asking for an analysis under
  /// [options]: `{base}/v1/venue-menus/{source}/{platformId}` with the
  /// platform id percent-encoded as one path segment, then `classify`,
  /// `netCarbLimitGrams` and one `constraints` per dietary constraint.
  static Uri venueMenuUri(
    Uri base,
    VenueRef ref,
    ClassificationOptions options,
  ) {
    final path =
        '${_trimmed(base)}/v1/venue-menus/${ref.source.name}/'
        '${Uri.encodeComponent(ref.platformId)}';
    return Uri.parse(path).replace(
      queryParameters: <String, Object>{
        'classify': 'true',
        'netCarbLimitGrams': '${options.netCarbLimitGrams}',
        if (options.dietaryConstraints.isNotEmpty)
          'constraints': options.dietaryConstraints,
      },
    );
  }

  /// The [MenuFetchFailureReason] for a non-200 [statusCode] from the
  /// venue route whose error body named [reason] (null when it named
  /// none); [jsonBody] says whether the body was JSON at all.
  ///
  /// `notFound` (the platform's 404), `platformChanged` and
  /// `notARestaurant` (a Wolt shop, issue #476) keep their names;
  /// `offline` and `timeout` (the server could not reach the platform) are
  /// [MenuFetchFailureReason.offline]. Anything else reads as
  /// [offContractReasonFor] reads it.
  static MenuFetchFailureReason venueReasonFor(
    int statusCode,
    String? reason, {
    bool jsonBody = true,
  }) => switch (reason) {
    'notFound' => MenuFetchFailureReason.notFound,
    'platformChanged' => MenuFetchFailureReason.platformChanged,
    'notARestaurant' => MenuFetchFailureReason.notARestaurant,
    'offline' || 'timeout' => MenuFetchFailureReason.offline,
    _ => offContractReasonFor(statusCode, jsonBody: jsonBody),
  };

  /// The gateway statuses a proxy or load balancer in front of the backend
  /// answers with its own error page when the backend behind it did not
  /// answer.
  static const Set<int> _gatewayStatuses = <int>{502, 503, 504};

  /// The [MenuFetchFailureReason] for a non-200 [statusCode] whose body
  /// named no reason the route knows (issue #700); [jsonBody] says whether
  /// the body was JSON, as the backend's own answers are.
  ///
  /// - `429`: this install's budget,
  ///   [MenuFetchFailureReason.backendRateLimited].
  /// - a 5xx from the backend itself — any `500`, or any 5xx with a JSON
  ///   body: the server was reached and failed,
  ///   [MenuFetchFailureReason.backendError].
  /// - anything else — a gateway's own 502/503/504 page, a refused header,
  ///   a validation 422, a route this backend does not have — means the
  ///   backend did not serve the request:
  ///   [MenuFetchFailureReason.backendUnreachable].
  ///
  /// All three fall back to the device ([shouldFallBack]).
  static MenuFetchFailureReason offContractReasonFor(
    int statusCode, {
    required bool jsonBody,
  }) {
    if (statusCode == 429) return MenuFetchFailureReason.backendRateLimited;
    if (statusCode >= 500 &&
        statusCode < 600 &&
        (jsonBody || !_gatewayStatuses.contains(statusCode))) {
      return MenuFetchFailureReason.backendError;
    }
    return MenuFetchFailureReason.backendUnreachable;
  }

  /// The [MenuFetchFailureReason] for a non-200 [statusCode] from the
  /// website route whose error body named [reason] (null when none);
  /// [jsonBody] says whether the body was JSON at all.
  ///
  /// `menuNotFound` keeps its name and `noDishesFound` is
  /// [MenuFetchFailureReason.websitePdfUnread]; a 502 `badResponse` is the
  /// linked PDF read with nothing usable, also
  /// [MenuFetchFailureReason.websitePdfUnread]; a 502 `notConfigured`,
  /// `timeout` or `rateLimited` is the server unable to run the read, so
  /// [MenuFetchFailureReason.backendUnreachable] and the device tries its
  /// own key (#465, as a scan's chain does); every website fetch route
  /// reason reads as [BackendWebsiteFetcher.reasonFor] reads it (so a 429
  /// `siteRateLimited` is [MenuFetchFailureReason.websiteRateLimited] and
  /// a 429 `rateLimited`, this install's budget,
  /// [MenuFetchFailureReason.backendRateLimited]).
  /// [MenuFetchFailureReason.backendRateLimited] falls back to the device
  /// ([shouldFallBack]), which spends no backend budget.
  /// Anything else — a refused header (400 `badResponse`), a validation
  /// 422, a route this backend does not have, an unknown name, a server
  /// error — reads as [offContractReasonFor] reads it.
  static MenuFetchFailureReason websiteReasonFor(
    int statusCode,
    String? reason, {
    bool jsonBody = true,
  }) {
    if (reason == null) {
      return offContractReasonFor(statusCode, jsonBody: jsonBody);
    }
    if (reason == 'menuNotFound') return MenuFetchFailureReason.menuNotFound;
    if (reason == 'noDishesFound' ||
        (statusCode == 502 && _pdfUnreadReasons.contains(reason))) {
      return MenuFetchFailureReason.websitePdfUnread;
    }
    if (statusCode == 502 && _pdfNotRunReasons.contains(reason)) {
      return MenuFetchFailureReason.backendUnreachable;
    }
    if (_websiteFetchReasons.contains(reason)) {
      return BackendWebsiteFetcher.reasonFor(reason);
    }
    return offContractReasonFor(statusCode, jsonBody: jsonBody);
  }

  /// Why the website route could not read a PDF menu, when its failure
  /// [reason] (with [statusCode]) is [MenuFetchFailureReason.websitePdfUnread]
  /// (issue #284); null for every other failure.
  static MenuAnalysisFailureReason? websitePdfFailureFor(
    int statusCode,
    String? reason,
  ) {
    if (websiteReasonFor(statusCode, reason) !=
        MenuFetchFailureReason.websitePdfUnread) {
      return null;
    }
    return reason == 'noDishesFound'
        ? MenuAnalysisFailureReason.noDishesFound
        : MenuAnalysisFailureReason.badResponse;
  }

  /// A 200 body [decoded] as a [MenuFetched] for [ref], or
  /// [MenuFetchFailureReason.platformChanged] when its menu is unreadable.
  ///
  /// The menu is re-addressed to [ref]: the server may normalise a
  /// website URL differently, and the ref is how the app keys the venue.
  MenuFetchResult _fetched(
    VenueRef ref,
    Object? decoded,
    ClassificationOptions options,
  ) {
    final rawMenu = decoded is Map<String, Object?> ? decoded['menu'] : null;
    final menu = rawMenu is Map<String, Object?> ? Menu.tryFrom(rawMenu) : null;
    if (decoded is! Map<String, Object?> || menu == null) {
      return const MenuFetchFailed(
        reason: MenuFetchFailureReason.platformChanged,
        statusCode: 200,
      );
    }
    final rawAnalysis = decoded['analysis'];
    final analysis = rawAnalysis is Map<String, Object?>
        ? MenuAnalysed.tryFrom(rawAnalysis)
        : null;
    return MenuFetched(
      menu: Menu(
        venueRef: ref,
        currency: menu.currency,
        fetchedAt: menu.fetchedAt,
        categories: menu.categories,
        venueName: menu.venueName,
      ),
      analysis: _reusable(analysis, options) ? analysis : null,
    );
  }

  /// Whether [analysis] answers the user's [options] at the current
  /// schema version, as `MenuController` would accept a cached one.
  static bool _reusable(
    MenuAnalysed? analysis,
    ClassificationOptions options,
  ) =>
      analysis != null &&
      analysis.schemaVersion == MenuResponseParser.schemaVersion &&
      options.matches(analysis.options);

  static Map<String, Object?> _optionsJson(ClassificationOptions options) =>
      <String, Object?>{
        'netCarbLimitGrams': options.netCarbLimitGrams,
        'dietaryConstraints': options.dietaryConstraints,
      };

  static bool _isWebUrl(String raw) {
    final url = Uri.tryParse(raw);
    return url != null &&
        (url.scheme == 'http' || url.scheme == 'https') &&
        url.host.isNotEmpty;
  }

  /// [base] rendered without a trailing slash.
  static String _trimmed(Uri base) {
    final rendered = base.toString();
    return rendered.endsWith('/')
        ? rendered.substring(0, rendered.length - 1)
        : rendered;
  }

  /// [response]'s body decoded as JSON, or null when it is not JSON.
  static Object? _decode(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
  }

  static const MenuFetchFailed _unreachable = MenuFetchFailed(
    reason: MenuFetchFailureReason.backendUnreachable,
  );

  static const MenuFetchFailed _unsupported = MenuFetchFailed(
    reason: MenuFetchFailureReason.unsupportedSource,
  );
}
