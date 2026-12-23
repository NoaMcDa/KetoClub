import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/website/backend_website_fetcher.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';

/// Reads a restaurant website's complete menu, and usually its analysis,
/// from KetoClub's backend in one request (architecture.md D19, D25,
/// issue #327; `backend_plan.md` §3.3).
///
/// It serves [MenuSource.website] only, with `POST {base}/v1/website-menu`,
/// `{url, options: {netCarbLimitGrams, dietaryConstraints}}`; the ref's
/// `platformId` is the URL. The backend reads no Wolt or 10bis menu
/// (D39): a phone reads those itself.
///
/// **The analysis is a hint, never trusted blindly.** It rides on
/// [MenuFetched.analysis] only when it was made under the options
/// `readOptions` answers now and at
/// [MenuAnalysed.currentSchemaVersion]; otherwise it is dropped and the
/// device classifies the menu as it would any other. When it is kept and
/// the answer names a job judging the dishes past the server's limit
/// (`improvement`, `kind: "dishes"`, D38), the job's id rides on
/// [MenuFetched.dishesJob].
///
/// **No credentials.** The only identifying value sent is the anonymous
/// install id, as `X-KetoClub-Install-Id`; never an `Authorization`
/// header.
///
/// **Failures are mapped for [shouldFallBack].** A request the backend
/// could not serve — no answer, a timeout, or an answer outside the route
/// contract (an older backend without the route) — is
/// [MenuFetchFailureReason.backendUnreachable], and a server error naming
/// no reason (a 5xx, issue #608) is
/// [MenuFetchFailureReason.backendUnavailable]; for both a
/// `FallbackMenuAdapter` reads the menu the device's own way instead.
///
/// **No answer on a device that looks offline is
/// [MenuFetchFailureReason.offline] (issue #637).** With the browser
/// offline the page said KetoClub's server could not be reached, under a
/// banner saying there was no connection: two causes on one page. So a
/// request that got no answer asks the [Connectivity] hint, and reports
/// `offline` only when the device looks offline. `offline` stays on the
/// fall-through side of [shouldFallBack], as `backendUnreachable` is
/// (D25): the device's own reader is still asked, and with no network it
/// fails too, so this adapter's `offline` is what the page shows.
/// Never throws.
final class BackendMenuAdapter implements PlatformMenuAdapter {
  /// Creates an adapter that asks [baseUrl] through [client].
  ///
  /// A null [baseUrl] means this build has no backend: [canHandle] is then
  /// false for every ref and [fetch] performs no I/O. [readOptions]
  /// supplies the options to classify under — the ones the menu screen
  /// builds from Settings, so the analysis returned is one it reuses.
  /// [timeout] bounds the single request; exceeding it is
  /// [MenuFetchFailureReason.backendUnreachable]. [connectivity], asked
  /// only after a request got no answer, tells a device that looks
  /// offline from a server that is down (see the class doc); with none,
  /// no answer is always `backendUnreachable`.
  new({
    required http.Client client,
    required this.baseUrl,
    required InstallIdStore installIdStore,
    required Future<ClassificationOptions> Function() readOptions,
    this.timeout = const Duration(seconds: 25),
    Connectivity? connectivity,
  })
    // Private fields, public parameter names.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason: a private field, a public parameter name.
       // ignore: prefer_initializing_formals
       _installIdStore = installIdStore,
       // Same reason: a private field, a public parameter name.
       // ignore: prefer_initializing_formals
       _readOptions = readOptions,
       // Same reason: a private field, a public parameter name.
       // ignore: prefer_initializing_formals
       _connectivity = connectivity;

  /// The header carrying the anonymous install id (`backend_plan.md`
  /// §3.4).
  static const String installIdHeader = 'X-KetoClub-Install-Id';

  /// KetoClub's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long the single HTTP request is given before it is abandoned.
  final Duration timeout;

  @override
  MenuSource get source => MenuSource.website;

  final http.Client _client;
  final InstallIdStore _installIdStore;
  final Future<ClassificationOptions> Function() _readOptions;
  final Connectivity? _connectivity;

  /// The page reader's reasons the website route answers with a 502 when
  /// it could not read a PDF menu (D33): `notConfigured`, a PDF with no
  /// text layer on a server without Tesseract. The device would hear the
  /// same answer from the scan route, so the user is told at once, after
  /// one request.
  static const Set<String> _pdfUnreadReasons = <String>{'notConfigured'};

  /// Whether a `FallbackMenuAdapter` should try the device's own adapter
  /// after this adapter failed with [reason].
  ///
  /// True for [MenuFetchFailureReason.backendUnreachable] and
  /// [MenuFetchFailureReason.backendUnavailable] — the backend did not
  /// serve the request, which says nothing about the site (issue #608 told
  /// the two apart for the user, not for this chain) —
  /// for [MenuFetchFailureReason.backendRateLimited], this install's
  /// budget on the server, and for [MenuFetchFailureReason.offline],
  /// which this adapter reports when the *server* could not reach the
  /// site, where a device on another network may still reach it, and when
  /// no answer came to a device that looks offline (issue #637), where
  /// the device's own reader, asked anyway, fails the same way. Every other
  /// reason is the site's own answer, which the device would only hear
  /// again. The stored map menu's reasons
  /// ([MenuFetchFailureReason.placeMenuNotFound],
  /// [MenuFetchFailureReason.placeMenuNoServer],
  /// [MenuFetchFailureReason.placeMenuUnreadable]) never come from this
  /// adapter and sit on the same side on purpose: no device reader can
  /// stand in for the store (`StoredMenuAdapter`, issue #736).
  static bool shouldFallBack(MenuFetchFailureReason reason) =>
      reason == MenuFetchFailureReason.backendUnreachable ||
      reason == MenuFetchFailureReason.backendUnavailable ||
      reason == MenuFetchFailureReason.backendRateLimited ||
      reason == MenuFetchFailureReason.offline;

  @override
  bool canHandle(VenueRef ref) =>
      baseUrl != null && ref.source == MenuSource.website;

  @override
  Future<MenuFetchResult> fetch(VenueRef ref) async {
    final baseUrl = this.baseUrl;
    if (baseUrl == null || !canHandle(ref)) return _unsupported;
    if (!_isWebUrl(ref.platformId)) return _unsupported;

    final options = await _readOptions();
    final headers = <String, String>{
      'Accept': 'application/json',
      installIdHeader: await _installIdStore.id(),
    };
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('${_trimmed(baseUrl)}/v1/website-menu'),
            headers: <String, String>{
              ...headers,
              'Content-Type': 'application/json',
            },
            body: jsonEncode(<String, Object?>{
              'url': ref.platformId,
              'options': _optionsJson(options),
            }),
          )
          .timeout(timeout);
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped: a
      // TLS HandshakeException, a SocketException while the body is read
      // (issue #278). `services/` may not import dart:io to name them.
      // A device that looks offline is told so (issue #637).
      final online = await _connectivity?.isOnline() ?? true;
      return online ? _unreachable : _offline;
    }

    final decoded = _decode(response);
    final statusCode = response.statusCode;
    if (statusCode != 200) {
      final rawReason = decoded is Map<String, Object?>
          ? decoded['reason']
          : null;
      final reason = rawReason is String ? rawReason : null;
      return MenuFetchFailed(
        reason: websiteReasonFor(statusCode, reason),
        statusCode: statusCode,
        pdfFailure: websitePdfFailureFor(statusCode, reason),
      );
    }
    return _fetched(ref, decoded, options);
  }

  /// The [MenuFetchFailureReason] for a non-200 [statusCode] from the
  /// website route whose error body named [reason] (null when none).
  ///
  /// `menuNotFound` keeps its name and `noDishesFound` and
  /// `otherLanguage` (a PDF in another script, R5 T5) are
  /// [MenuFetchFailureReason.websitePdfUnread]; a 502 `notConfigured` is a
  /// PDF the server's reader could not read, also
  /// [MenuFetchFailureReason.websitePdfUnread], which the device does not
  /// retry ([shouldFallBack]); every website fetch route
  /// reason reads as [BackendWebsiteFetcher.reasonFor] reads it (so a 429
  /// `siteRateLimited` is [MenuFetchFailureReason.websiteRateLimited] and
  /// a 429 `rateLimited`, this install's budget,
  /// [MenuFetchFailureReason.backendRateLimited]).
  /// [MenuFetchFailureReason.backendRateLimited] falls back to the device
  /// ([shouldFallBack]), which spends no backend budget.
  /// A 429 naming no reason of the route's (a proxy's or an older
  /// server's rate limit, issue #700) is
  /// [MenuFetchFailureReason.backendRateLimited] too.
  /// Anything else is the server not serving the request: a server error
  /// (any 5xx: a 503 from the server or a proxy in front of it, issue
  /// #608) is [MenuFetchFailureReason.backendUnavailable], since it did
  /// answer; a refused header (400 `badResponse`), a validation 422, a
  /// route this backend does not have or an unknown name is
  /// [MenuFetchFailureReason.backendUnreachable]. Both fall back to the
  /// device ([shouldFallBack]).
  static MenuFetchFailureReason websiteReasonFor(
    int statusCode,
    String? reason,
  ) {
    if (reason == 'menuNotFound') return MenuFetchFailureReason.menuNotFound;
    if (reason == 'noDishesFound' ||
        reason == 'otherLanguage' ||
        (statusCode == 502 && _pdfUnreadReasons.contains(reason))) {
      return MenuFetchFailureReason.websitePdfUnread;
    }
    // The website fetch route's reasons, which this route passes through
    // unchanged.
    if (BackendWebsiteFetcher.wireReasons.contains(reason)) {
      return BackendWebsiteFetcher.reasonFor(reason);
    }
    if (statusCode == 429) return MenuFetchFailureReason.backendRateLimited;
    return statusCode >= 500
        ? MenuFetchFailureReason.backendUnavailable
        : MenuFetchFailureReason.backendUnreachable;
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
    return switch (reason) {
      'noDishesFound' => MenuAnalysisFailureReason.noDishesFound,
      // A PDF written in another script, Russian or Arabic (R5 T5).
      'otherLanguage' => MenuAnalysisFailureReason.otherLanguage,
      _ => MenuAnalysisFailureReason.notConfigured,
    };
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
    final reusable = _reusable(analysis, options);
    final ticket = ScanImprovementTicket.tryFrom(decoded['improvement']);
    return MenuFetched(
      menu: Menu(
        venueRef: ref,
        currency: menu.currency,
        fetchedAt: menu.fetchedAt,
        categories: menu.categories,
        venueName: menu.venueName,
      ),
      analysis: reusable ? analysis : null,
      dishesJob: reusable && ticket?.kind == ImprovementKind.dishes
          ? ticket?.id
          : null,
    );
  }

  /// Whether [analysis] answers the user's [options] at the current
  /// schema version, as `MenuController` would accept a cached one.
  static bool _reusable(
    MenuAnalysed? analysis,
    ClassificationOptions options,
  ) =>
      analysis != null &&
      analysis.schemaVersion == MenuAnalysed.currentSchemaVersion &&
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

  static const MenuFetchFailed _offline = MenuFetchFailed(
    reason: MenuFetchFailureReason.offline,
  );

  static const MenuFetchFailed _unsupported = MenuFetchFailed(
    reason: MenuFetchFailureReason.unsupportedSource,
  );
}
