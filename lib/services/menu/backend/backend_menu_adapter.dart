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
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';

/// Reads a restaurant website's complete menu, and usually its analysis,
/// from Komeet's backend in one request (architecture.md D19, D25, D73).
///
/// **It is the only way the app reads a website (D73).** The app never
/// sends a request to a restaurant's site: the server fetches the page and
/// finds the menu. So this adapter has no fallback, and two builds or
/// settings read no website at all, and send nothing:
///
/// - a build with no backend ([baseUrl] is null) answers
///   [MenuFetchFailureReason.websiteNoServer];
/// - without the user's analysis consent it answers
///   [MenuFetchFailureReason.websiteNoConsent], since the route analyses
///   what it reads and calling it is the consent (D25, §11).
///
/// It serves [MenuSource.website] only, with `POST {base}/v1/website-menu`,
/// `{url, options: {netCarbLimitGrams, dietaryConstraints}}`; the ref's
/// `platformId` is the URL. Nothing reads a Wolt or 10bis menu (D39, D61).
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
/// **A server that cannot answer is not a site that cannot be read.** No
/// answer, a timeout, or an answer outside the route contract (an older
/// backend without the route) is
/// [MenuFetchFailureReason.backendUnreachable]; a server error naming no
/// reason (a 5xx, issue #608) is
/// [MenuFetchFailureReason.backendUnavailable]. The menu screen offers
/// "Paste or scan a menu" first for either (D73).
///
/// **No answer on a device that looks offline is
/// [MenuFetchFailureReason.offline] (issue #637).** With the browser
/// offline the page said Komeet's server could not be reached, under a
/// banner saying there was no connection: two causes on one page. So a
/// request that got no answer asks the [Connectivity] hint, and reports
/// `offline` only when the device looks offline.
/// Never throws.
final class BackendMenuAdapter implements PlatformMenuAdapter {
  /// Creates an adapter that asks [baseUrl] through [client].
  ///
  /// A null [baseUrl] means this build has no backend: [fetch] then performs
  /// no I/O. [readOptions]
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

  /// Komeet's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long the single HTTP request is given before it is abandoned.
  final Duration timeout;

  @override
  MenuSource get source => MenuSource.website;

  final http.Client _client;
  final InstallIdStore _installIdStore;
  final Future<ClassificationOptions> Function() _readOptions;
  final Connectivity? _connectivity;

  @override
  bool canHandle(VenueRef ref) => ref.source == MenuSource.website;

  @override
  Future<MenuFetchResult> fetch(VenueRef ref) async {
    if (!canHandle(ref) || !_isWebUrl(ref.platformId)) return _unsupported;
    final baseUrl = this.baseUrl;
    if (baseUrl == null) return _noServer;

    final options = await _readOptions();
    if (!options.estimationConsentGiven) return _noConsent;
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
  /// The site's budget (`siteRateLimited`) and this install's
  /// (`rateLimited`) are told apart (issue #284), as are a site that did
  /// not answer (`offline`, `timeout`, `upstreamStatus`) and one that
  /// answered and turned the reader away (`siteRefused`, issue #617).
  /// `noDishesFound` and `otherLanguage` (a PDF in another script, R5 T5)
  /// are [MenuFetchFailureReason.websitePdfUnread], and so is a 502
  /// `notConfigured`: a PDF with no text layer on a server without
  /// Tesseract (D33).
  ///
  /// Any other name, or none, is the server not serving the request. A 429
  /// (a proxy's or an older server's rate limit, issue #700) is
  /// [MenuFetchFailureReason.backendRateLimited]; a server error (any 5xx,
  /// issue #608) is [MenuFetchFailureReason.backendUnavailable], since it
  /// did answer; a refused header, a validation 422 or a route this backend
  /// does not have is [MenuFetchFailureReason.backendUnreachable].
  static MenuFetchFailureReason websiteReasonFor(
    int statusCode,
    String? reason,
  ) => switch (reason) {
    'menuNotFound' ||
    'unsupportedContent' => MenuFetchFailureReason.menuNotFound,
    'noDishesFound' ||
    'otherLanguage' => MenuFetchFailureReason.websitePdfUnread,
    'notConfigured' when statusCode == 502 =>
      MenuFetchFailureReason.websitePdfUnread,
    'invalidUrl' => MenuFetchFailureReason.unsupportedSource,
    'disallowedByRobots' ||
    'aiReserved' => MenuFetchFailureReason.disallowedByRobots,
    'jsOnlyPage' => MenuFetchFailureReason.jsOnlyPage,
    'tooLarge' => MenuFetchFailureReason.websiteTooLarge,
    // The site's own 404 (issue #637): a page, not a venue on a platform.
    'notFound' => MenuFetchFailureReason.websitePageNotFound,
    'offline' ||
    'timeout' ||
    'upstreamStatus' => MenuFetchFailureReason.websiteUnreachable,
    'siteRefused' => MenuFetchFailureReason.websiteRefused,
    'siteRateLimited' => MenuFetchFailureReason.websiteRateLimited,
    'rateLimited' => MenuFetchFailureReason.backendRateLimited,
    _ when statusCode == 429 => MenuFetchFailureReason.backendRateLimited,
    _ when statusCode >= 500 => MenuFetchFailureReason.backendUnavailable,
    _ => MenuFetchFailureReason.backendUnreachable,
  };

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
      dishesJob: reusable ? ticket?.id : null,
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

  static const MenuFetchFailed _noServer = MenuFetchFailed(
    reason: MenuFetchFailureReason.websiteNoServer,
  );

  static const MenuFetchFailed _noConsent = MenuFetchFailed(
    reason: MenuFetchFailureReason.websiteNoConsent,
  );

  static const MenuFetchFailed _unsupported = MenuFetchFailed(
    reason: MenuFetchFailureReason.unsupportedSource,
  );
}
