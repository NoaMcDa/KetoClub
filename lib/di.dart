import 'package:connectivity_plus/connectivity_plus.dart' as plus;
import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        defaultTargetPlatform,
        kDebugMode,
        kIsWeb,
        kReleaseMode;
import 'package:flutter/widgets.dart' show GlobalKey, NavigatorState;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/app_check_token_provider.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/account/firebase_auth_service.dart';
import 'package:ketoclub/services/account/firebase_config.dart';
import 'package:ketoclub/services/classifier/backend_menu_classifier.dart';
import 'package:ketoclub/services/classifier/backend_scanned_menu_classifier.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scan_improvement_client.dart';
import 'package:ketoclub/services/classifier/scanned_classifier_router.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/community/dish_confirmation_client.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/community/moderation_client.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/services/facts/backend_menu_facts_service.dart';
import 'package:ketoclub/services/facts/kept_menu_facts_service.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/location/geolocator_location_service.dart';
import 'package:ketoclub/services/menu/backend/backend_menu_adapter.dart';
import 'package:ketoclub/services/menu/fallback_menu_adapter.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/stored_menu_adapter.dart';
import 'package:ketoclub/services/menu/unread_platform_adapter.dart';
import 'package:ketoclub/services/menu/website/backend_website_fetcher.dart';
import 'package:ketoclub/services/menu/website/direct_website_fetcher.dart';
import 'package:ketoclub/services/menu/website/website_adapter.dart';
import 'package:ketoclub/services/menu/website/website_fetcher.dart';
import 'package:ketoclub/services/place/backend_place_search_service.dart';
import 'package:ketoclub/services/place/fallback_place_search_service.dart';
import 'package:ketoclub/services/place/photon/photon_place_search_service.dart';
import 'package:ketoclub/services/place/photon/photon_restaurant_search_service.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/services/platform/app_info.dart';
import 'package:ketoclub/services/platform/app_logger.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/platform/device_page_picker.dart';
import 'package:ketoclub/services/platform/external_link_opener.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/menu_sharer.dart';
import 'package:ketoclub/services/platform/pdf/isolate_pdf_shrinker.dart';
import 'package:ketoclub/services/platform/pdf/pdf_picture_codec.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/services/platform/qr_scanner.dart';
import 'package:ketoclub/services/platform/scan_budget.dart';
import 'package:ketoclub/services/platform/screen_brightness.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/premium/preview_entitlement.dart';
import 'package:ketoclub/services/restaurant/backend_map_tile_client.dart';
import 'package:ketoclub/services/restaurant/backend_restaurant_map_service.dart';
import 'package:ketoclub/services/restaurant/cached_map_tile_service.dart';
import 'package:ketoclub/services/restaurant/map_file_tile_service.dart';
import 'package:ketoclub/services/restaurant/map_tile_config_client.dart';
import 'package:ketoclub/services/storage/account_hint_store.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';
import 'package:ketoclub/services/storage/map_tile_cache.dart';
import 'package:ketoclub/services/storage/map_tile_source_store.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/menu_facts_cache.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/notes_store.dart';
import 'package:ketoclub/services/storage/paywall_history_store.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/services/support/store_tip_store.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/state/app_dependencies.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/utils/map_tiles.dart';
import 'package:ketoclub/utils/public_web_address.dart';
import 'package:ketoclub/widgets/mobile_qr_scanner.dart';
import 'package:screen_brightness/screen_brightness.dart' as plugin;
import 'package:shared_preferences/shared_preferences.dart';

/// The name of the Hive box holding cached menus and their analyses.
const String _menuCacheBoxName = 'menu_cache';

/// The name of the Hive box holding the cache keys of pinned menus, apart
/// from [_menuCacheBoxName] so the entries' stored shape never changes.
const String _menuCachePinsBoxName = 'menu_cache_pins';

/// The name of the Hive box holding the visit history behind the Recent list
/// (issue #307): one entry per menu opened on this device.
const String _menuHistoryBoxName = 'menu_history';

/// The name of the Hive box holding My places (issue #655): the liked
/// restaurants, the dishes that worked or did not, the usual orders.
const String _myPlacesBoxName = 'my_places';

/// The name of the Hive box holding the map's tiles (D48): each cell's
/// last body and `ETag`, bounded by `mapTileCacheMaxEntries`.
const String _mapTilesBoxName = 'map_tiles';

/// The Hive box holding what each dish of a menu holds (D64), bounded by
/// `menuFactsCacheMaxEntries`.
const String _menuFactsBoxName = 'menu_facts';

/// Komeet's own backend, read at build time (`backend_plan.md` §4.1).
/// Empty when the app was built with no `--dart-define=KETOCLUB_BACKEND_URL=…`,
/// which is every build until issue #99 adds a Settings override.
///
/// **D25 amends D17: every platform, phones included, asks the backend
/// first when this is set** (issue #331). A restaurant website's menu
/// arrives with its analysis from its complete-result route
/// ([websiteMenuAdapterFor]), and a menu the app already holds and a
/// scan's pages are classified there ([menuClassifierFor],
/// [scannedClassifierFor]). The website menu keeps the device's own
/// reader as its fallback, so the backend stays an accelerator, never a
/// dependency (D11).
///
/// **Nothing fetches Wolt or 10bis (D39, D61).** The backend stopped
/// under D39, and since D61 a phone does what a browser does: a Wolt or
/// 10bis link answers `platformNotRead` and sends nothing, and Explore
/// lists no venues.
///
/// **The device's only engine is the rule engine (D32).** A menu the
/// backend could not classify is classified by it; a scan the backend
/// could not read is not read at all. With no address
/// every text menu is the rule engine's and scanning says it is not
/// available yet.
///
/// The shared menu store (D24) uses the same address on every platform
/// through [BackendMenuStoreClient]; with none configured that client
/// answers `notConfigured` without I/O, so a build with no backend still
/// sends nothing anywhere.
const String _configuredBackendUrl = String.fromEnvironment(
  'KETOCLUB_BACKEND_URL',
);

/// The file of the map's restaurants that ships beside the web app (issue
/// #823, D72): `--dart-define=KETOCLUB_MAP_FILE_URL=…`. The web build names
/// a path of its own address (`deploy/firebase-hosting/build.sh`), a phone
/// build the whole web address. Empty means no file.
const String _configuredMapFileUrl = String.fromEnvironment(
  'KETOCLUB_MAP_FILE_URL',
);

/// The map's tile URL template (issue #653), with `{z}`, `{x}` and `{y}`:
/// `--dart-define=KETOCLUB_MAP_TILE_URL=…`. Empty means OpenStreetMap's own
/// tiles ([defaultMapTileUrl]), whose usage policy then applies.
const String _configuredMapTileUrl = String.fromEnvironment(
  'KETOCLUB_MAP_TILE_URL',
);

/// The credit the tile provider requires, drawn on the map:
/// `--dart-define=KETOCLUB_MAP_ATTRIBUTION=…`. Empty means OpenStreetMap's
/// credit for its own tiles, or the provider's host for any other.
const String _configuredMapAttribution = String.fromEnvironment(
  'KETOCLUB_MAP_ATTRIBUTION',
);

/// The Firebase project this build signs contributors in to (architecture.md
/// D50), from `--dart-define`s (`docs/ACCOUNTS_SETUP.md`): never a committed
/// file. Every value empty, as in every build until the owner sets the
/// project up, means no sign-in at all.
const Map<String, String> _firebaseDefines = <String, String>{
  'KETOCLUB_FIREBASE_API_KEY': String.fromEnvironment(
    'KETOCLUB_FIREBASE_API_KEY',
  ),
  'KETOCLUB_FIREBASE_APP_ID': String.fromEnvironment(
    'KETOCLUB_FIREBASE_APP_ID',
  ),
  'KETOCLUB_FIREBASE_SENDER_ID': String.fromEnvironment(
    'KETOCLUB_FIREBASE_SENDER_ID',
  ),
  'KETOCLUB_FIREBASE_PROJECT_ID': String.fromEnvironment(
    'KETOCLUB_FIREBASE_PROJECT_ID',
  ),
  'KETOCLUB_FIREBASE_AUTH_DOMAIN': String.fromEnvironment(
    'KETOCLUB_FIREBASE_AUTH_DOMAIN',
  ),
  'KETOCLUB_FIREBASE_IOS_BUNDLE_ID': String.fromEnvironment(
    'KETOCLUB_FIREBASE_IOS_BUNDLE_ID',
  ),
  'KETOCLUB_GOOGLE_CLIENT_ID': String.fromEnvironment(
    'KETOCLUB_GOOGLE_CLIENT_ID',
  ),
  'KETOCLUB_GOOGLE_SERVER_CLIENT_ID': String.fromEnvironment(
    'KETOCLUB_GOOGLE_SERVER_CLIENT_ID',
  ),
  // App Check on the writes (D52): `true` on a phone build, the reCAPTCHA
  // v3 site key on a web build. Both empty: no App Check token is sent.
  'KETOCLUB_FIREBASE_APP_CHECK': String.fromEnvironment(
    'KETOCLUB_FIREBASE_APP_CHECK',
  ),
  'KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY': String.fromEnvironment(
    'KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY',
  ),
};

/// Whether this build offers Apple sign-in beside Google's
/// (architecture.md D70): `--dart-define=KETOCLUB_APPLE_SIGN_IN=true`.
///
/// Off by default: the app launches with Google only. It needs a paid Apple
/// Developer account and the Apple part of `docs/ACCOUNTS_SETUP.md`.
const bool kAppleSignInEnabled = bool.fromEnvironment('KETOCLUB_APPLE_SIGN_IN');

/// The contributor sign-in (architecture.md D50): Firebase's for [config],
/// or [UnavailableAuthService] when this build has none, which answers
/// `notConfigured` and starts nothing. Constructing either starts no
/// plugin: Firebase starts on the first sign-in tap. Apple is offered only
/// with [appleSignIn] ([kAppleSignInEnabled]).
///
/// A pure, top-level function so `di_test.dart` can cover both branches.
AuthService authServiceFor({
  required FirebaseConfig? config,
  required bool runsInBrowser,
  required TargetPlatform platform,
  required bool appleSignIn,
}) => config == null
    ? const UnavailableAuthService()
    : FirebaseAuthService(
        config: config,
        runsInBrowser: runsInBrowser,
        platform: platform,
        appleSignIn: appleSignIn,
      );

/// The App Check token provider for this build (architecture.md D52):
/// Firebase's when [config] turns App Check on for this platform
/// ([FirebaseConfig.appCheckOn]), else [NoAppCheckTokenProvider], which
/// sends no token. Constructing either starts nothing: Firebase and App
/// Check start on the first write that asks for a token.
///
/// A pure, top-level function so `di_test.dart` can cover every branch.
AppCheckTokenProvider appCheckTokenProviderFor({
  required FirebaseConfig? config,
  required bool runsInBrowser,
  required bool debug,
}) => config == null || !config.appCheckOn(runsInBrowser: runsInBrowser)
    ? const NoAppCheckTokenProvider()
    : FirebaseAppCheckTokenProvider(
        config: config,
        runsInBrowser: runsInBrowser,
        debug: debug,
      );

/// The owner's Buy Me a Coffee page, for the web build's Support Komeet
/// page (issue #676, D51): `--dart-define=KETOCLUB_TIP_URL=https://…`.
/// Empty until the owner has the page, which hides Support on the web. A
/// phone never links out to it: Apple rejects an external tip link
/// (guideline 3.1.1), so there a tip is an in-app purchase.
const String _configuredTipUrl = String.fromEnvironment('KETOCLUB_TIP_URL');

/// The owner's tip page parsed from [configured], or null when there is
/// none: only an absolute `https` address with a host is accepted.
///
/// A pure, top-level function so `di_test.dart` can cover every branch.
Uri? tipPageUrl(String configured) {
  if (configured.isEmpty) return null;
  final uri = Uri.tryParse(configured);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return uri;
}

/// How this build takes a tip for Support Komeet (issue #676, D51), or
/// null when it takes none.
///
/// In a browser: the owner's page at [configuredTipUrl] ([tipPageUrl]),
/// or none while it is not set. On iOS and Android: a consumable in-app
/// purchase from [store], whatever the URL says (store rules). Anywhere
/// else, a desktop build, none: the plugin sells nothing there.
/// Calls [store] only when a phone needs it; constructing the answer
/// performs no plugin I/O.
///
/// A pure, top-level function so `di_test.dart` can cover every branch.
TipJar? tipJarFor({
  required bool runsInBrowser,
  required TargetPlatform platform,
  required String configuredTipUrl,
  required TipStore Function() store,
}) {
  if (runsInBrowser) {
    final page = tipPageUrl(configuredTipUrl);
    return page == null ? null : TipJar(channel: TipPageChannel(page));
  }
  return switch (platform) {
    TargetPlatform.android ||
    TargetPlatform.iOS => TipJar(channel: StoreTipChannel(store())),
    _ => null,
  };
}

/// Whether this build sells Komeet Premium (issue #664, D53):
/// `--dart-define=KETOCLUB_PREMIUM=preview`. Empty, the default, keeps the
/// app exactly as it was before Premium: nothing is gated and no Premium
/// surface shows.
const String _configuredPremium = String.fromEnvironment('KETOCLUB_PREMIUM');

/// Whether this build lets a person choose dietary preferences (D64,
/// `docs/DIET_APP_PLAN.md`): `--dart-define=KETOCLUB_DIET_PREFERENCES=true`.
///
/// Off by default. The picker and the Settings card say that every menu
/// and the map are judged by the choice, which is not built yet, so no
/// released build may turn this on before it is.
const bool kDietPreferencesEnabled = bool.fromEnvironment(
  'KETOCLUB_DIET_PREFERENCES',
);

/// The company whose model reads the dishes for the preferences (D64,
/// issue #812), as the privacy text names it:
/// `--dart-define=KETOCLUB_FACTS_PROVIDER=…`, the `company` of the server's
/// model in its price table. Empty, the default, means no dish is read by
/// anyone else, and nothing asks.
const String _configuredFactsProvider = String.fromEnvironment(
  'KETOCLUB_FACTS_PROVIDER',
);

/// The company the privacy text names (issue #812): [configured], trimmed,
/// in a build that offers preferences and has a backend; null in any other,
/// where no dish is sent to be read.
String? factsProviderFor({
  required bool enabled,
  required Uri? backendBase,
  required String configured,
}) {
  final company = configured.trim();
  return enabled && backendBase != null && company.isNotEmpty ? company : null;
}

/// The Premium entitlement for [configured] (issue #664, D53).
///
/// `preview` gives [PreviewEntitlement]: the gates and the paywall show as
/// they will, and Subscribe turns Premium on in memory, charging nothing.
/// Anything else, the empty default included, gives [NullEntitlement],
/// which sells nothing and gates nothing. No value reaches a store yet:
/// the store products do not exist, so a store-backed entitlement is
/// future work. Neither answer performs I/O.
///
/// A pure, top-level function so `di_test.dart` can cover every branch.
Entitlement entitlementFor(String configured) =>
    configured.trim().toLowerCase() == 'preview'
    ? PreviewEntitlement()
    : const NullEntitlement();

/// Komeet's backend address parsed from [configured], or null when there
/// is none (`backend_plan.md` §4.1).
///
/// Only an absolute `http` or `https` URI with a host is accepted; a blank,
/// malformed or non-http(s) value is treated the same as "not configured"
/// rather than risking a request to a nonsense address. A null result is
/// what makes [BackendMenuClassifier] answer `notConfigured` without any
/// I/O.
///
/// A release build ([releaseBuild], `kReleaseMode` by default) refuses
/// plain `http` to a public host (#171): a hosted backend is reached over
/// https only, so nothing on the way can read or change a menu or its
/// verdicts. `http` to a host on the device's own network ([isPublicHost]
/// says no: `localhost`, a private or link-local address, a `.local` or
/// dotless name) is kept in every build, so a phone can still be pointed at
/// a developer's machine on the LAN (#99); debug and profile builds keep
/// `http` everywhere.
///
/// A pure, top-level function rather than a private helper so
/// `di_test.dart` can cover every branch without a `--dart-define` of its
/// own.
Uri? backendBaseUrl(String configured, {bool releaseBuild = kReleaseMode}) {
  if (configured.isEmpty) return null;
  final uri = Uri.tryParse(configured);
  if (uri == null || !uri.isAbsolute || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (releaseBuild && uri.scheme == 'http' && isPublicHost(uri.host)) {
    return null;
  }
  return uri;
}

/// Where the map's file is (D72), or null for none: [configured], which in
/// a browser may be a path beside [page], under [backendBaseUrl]'s rules.
Uri? mapFileUrl(
  String configured, {
  Uri? page,
  bool releaseBuild = kReleaseMode,
}) {
  final named = Uri.tryParse(configured);
  if (configured.isEmpty || named == null) return null;
  return backendBaseUrl(
    (page == null ? named : page.resolveUri(named)).toString(),
    releaseBuild: releaseBuild,
  );
}

/// Whether the device's own website reader ([websiteFetcherFor]) should
/// fetch a restaurant's site through Komeet's website route instead of
/// directly, and at what address (`backend_plan.md` §3.3, §4.1, D19).
///
/// Only a browser needs it — native HTTP has no CORS problem to route
/// around — and only when [configured] is a usable [backendBaseUrl].
/// Wolt and 10bis are read nowhere (D39, D61).
///
/// A pure, top-level function rather than a private helper so
/// `di_test.dart` can cover every branch without a `--dart-define` of its
/// own.
Uri? menuProxyBase({required bool runsInBrowser, required String configured}) =>
    runsInBrowser ? backendBaseUrl(configured) : null;

/// How a restaurant's own website is fetched (architecture.md D19): through
/// Komeet's backend when [proxyBase] is set — the web build with a
/// backend, see [menuProxyBase] — and straight from the site otherwise.
/// On a phone that is the rule (D17); in a browser with no backend the
/// direct fetch meets the site's cross-origin block and says so
/// (`blockedByBrowser`). Constructing either performs no I/O.
///
/// A pure, top-level function so `di_test.dart` can cover both branches.
///
/// [connectivity] lets the direct fetcher tell a site that does not
/// answer from a device that is offline (issue #284).
WebsiteFetcher websiteFetcherFor({
  required http.Client client,
  required Uri? proxyBase,
  required InstallIdStore installIdStore,
  Connectivity? connectivity,
}) => proxyBase != null
    ? BackendWebsiteFetcher(
        client: client,
        proxyBase: proxyBase,
        installIdStore: installIdStore,
        connectivity: connectivity,
      )
    : DirectWebsiteFetcher(client: client, connectivity: connectivity);

/// What keeps every scanned page, and a website's PDF, under the scan
/// upload limit (architecture.md D35): photographs re-encoded, PDFs
/// rewritten in pure Dart to keep what the server's reader reads, off the
/// UI thread where the platform has one to spare.
const ScanBudget _scanBudget = ScanBudget(
  downscaler: JpegImageDownscaler(),
  pdfShrinker: IsolatePdfShrinker(
    RewritingPdfShrinker(codec: ImagePdfPictureCodec()),
  ),
);

/// The menu screen's classifier (architecture.md §6.2, D25, D32): a
/// `RoutingMenuClassifier` with a [BackendMenuClassifier] for [backendBase]
/// in its remote slot and [heuristic] as its fallback, pre-checking
/// [connectivity].
///
/// The router asks for consent and connectivity before anything leaves
/// the device, then sends the menu to the backend's classify route,
/// which answers with Keton or its own rule engine; any failure but
/// `noDishesFound` falls back to [heuristic], stamped with the reason.
/// With no [backendBase] the backend classifier answers `notConfigured`
/// without I/O, so every menu is the rule engine's. Constructing it
/// performs no I/O.
MenuClassifier menuClassifierFor({
  required Uri? backendBase,
  required http.Client client,
  required InstallIdStore installIdStore,
  required MenuClassifier heuristic,
  required Connectivity connectivity,
}) => RoutingMenuClassifier(
  BackendMenuClassifier(
    client: client,
    baseUrl: backendBase,
    installIdStore: installIdStore,
  ),
  heuristic,
  connectivity,
);

/// Reads what each dish of a menu holds (D64), or [NoMenuFactsService]
/// where the build offers no preferences or has no [backendBase]: the
/// device has no reader of its own. With no [provider] to name to the user
/// only what the device already keeps is answered, and nothing is sent
/// (issue #812). Constructing it performs no I/O.
MenuFactsService menuFactsFor({
  required bool enabled,
  required Uri? backendBase,
  required String? provider,
  required http.Client client,
  required InstallIdStore installIdStore,
  required Connectivity connectivity,
  required Clock clock,
}) => !enabled || backendBase == null
    ? const NoMenuFactsService()
    : KeptMenuFactsService(
        provider == null
            ? const NoMenuFactsService()
            : BackendMenuFactsService(
                client: client,
                baseUrl: backendBase,
                installIdStore: installIdStore,
                provider: provider,
              ),
        HiveMenuFactsCache(
          openBox: () async {
            await Hive.initFlutter();
            return await Hive.openBox<String>(_menuFactsBoxName);
          },
          clock: clock,
        ),
        connectivity,
      );

/// The Scan tab's reader of photographed and PDF pages (architecture.md
/// D15, D25, D32), also used for a website's PDF menu (D19).
///
/// With a [backendBase] it is a `RoutingScannedMenuClassifier` — consent,
/// then [connectivity] — in front of a [BackendScannedMenuClassifier]
/// there: the backend's scan route, which answers 503 `notConfigured`
/// until the server has a reader that needs no tokens (#506, #507).
/// Nothing on the device reads a page, so there is no fallback. Without
/// one it is an [UnavailableScannedMenuClassifier], which answers
/// `notConfigured` without I/O, and the Scan tab says reading photographs
/// is not available yet. Constructing either performs no I/O.
ScannedMenuClassifier scannedClassifierFor({
  required Uri? backendBase,
  required http.Client client,
  required InstallIdStore installIdStore,
  required Connectivity connectivity,
}) => backendBase == null
    ? const UnavailableScannedMenuClassifier()
    : RoutingScannedMenuClassifier(
        reader: BackendScannedMenuClassifier(
          client: client,
          baseUrl: backendBase,
          installIdStore: installIdStore,
        ),
        connectivity: connectivity,
      );

/// The street search behind the location picker (issue #449, D28).
///
/// With a [backendBase] it is a [FallbackPlaceSearchService] asking a
/// [BackendPlaceSearchService] there first and a
/// [PhotonPlaceSearchService] — Photon, straight from the device — when
/// the backend could not answer. Without one it is Photon alone, on every
/// platform: Photon allows any origin, so a browser needs no proxy.
/// Constructing it sends nothing.
PlaceSearchService placeSearchFor({
  required Uri? backendBase,
  required http.Client client,
  required InstallIdStore installIdStore,
}) {
  final direct = PhotonPlaceSearchService(client: client);
  return backendBase == null
      ? direct
      : FallbackPlaceSearchService(
          primary: BackendPlaceSearchService(
            client: client,
            baseUrl: backendBase,
            installIdStore: installIdStore,
          ),
          fallback: direct,
        );
}

/// How long a [BackendMenuAdapter] waits for a website's menu and its
/// analysis: the same two minutes as a classify call
/// (`analysisRequestTimeout`'s value), since the server fetches, reads and
/// classifies in that one request.
const Duration backendMenuTimeout = Duration(seconds: 120);

/// The adapter a restaurant website's menu is read through
/// (architecture.md D19, D25).
///
/// With a [backendBase] it is a [FallbackMenuAdapter] asking a
/// [BackendMenuAdapter] there first — the menu and its analysis in one
/// request, under the options [readOptions] answers — and [direct], the
/// device's own `WebsiteMenuAdapter`, when the backend could not serve it.
/// The backend is asked only while those options carry the user's
/// analysis consent: its route analyses what it reads, so without it the
/// device reads the menu its own way. Without a [backendBase] the answer
/// is [direct] itself. [connectivity] lets the backend adapter tell a
/// device that looks offline from a server that is down (issue #637). Constructing either performs no I/O.
PlatformMenuAdapter websiteMenuAdapterFor({
  required Uri? backendBase,
  required http.Client client,
  required InstallIdStore installIdStore,
  required Future<ClassificationOptions> Function() readOptions,
  required PlatformMenuAdapter direct,
  Connectivity? connectivity,
}) {
  if (backendBase == null) return direct;
  Future<bool> consentGiven() async =>
      (await readOptions()).estimationConsentGiven;
  return FallbackMenuAdapter(
    primary: BackendMenuAdapter(
      client: client,
      baseUrl: backendBase,
      installIdStore: installIdStore,
      readOptions: readOptions,
      timeout: backendMenuTimeout,
      connectivity: connectivity,
    ),
    fallback: direct,
    usePrimary: consentGiven,
  );
}

/// The QR scanner behind the Scan tab's "Scan QR code" action (issue #182),
/// or one that says it is unavailable when this build has no camera scanner.
///
/// In a browser the answer is [NoQrScanner]: pasting the URL already works
/// there, and the Scan tab hides the action. Everywhere else it is a
/// [MobileQrScanner] that shows its camera page on the navigator behind
/// [navigatorKey], which the app also gives `MaterialApp`. Constructing
/// either performs no plugin I/O; the camera opens only when a scan runs.
///
/// A pure, top-level function so `di_test.dart` can cover both branches.
QrScanner qrScannerFor({
  required bool runsInBrowser,
  required GlobalKey<NavigatorState> navigatorKey,
}) => runsInBrowser
    ? const NoQrScanner()
    : MobileQrScanner(navigatorKey: navigatorKey);

/// Composition root (architecture.md §18.1).
///
/// This is the only file under lib/ that may construct a concrete service,
/// an `http.Client`, a storage box, or a plugin wrapper. Everything it builds
/// is handed to the app as an [AppDependencies] of interfaces.
///
/// Tests build the app widget with their own [AppDependencies] made of fakes
/// and never go through this function.
///
/// **No constructor called here may perform plugin I/O.** This function runs
/// from `main()` and from widget tests that have no plugin binding, so anything
/// needing a platform channel is passed as a closure and invoked on first use —
/// see the Hive opener and the preferences loader below. Keeping this
/// synchronous is what lets `di_test.dart`, `main_test.dart` and the launch
/// flow test all call it, and `di_test` asserts that it stays that way.
AppDependencies buildDependencies() {
  final client = http.Client();
  const clock = SystemClock();
  final connectivity = DeviceConnectivity(plus.Connectivity());
  // Passed to every client of Komeet's own backend: the install id is
  // sent nowhere but the `X-KetoClub-Install-Id` header on a request to it
  // (`backend_plan.md` §3.4), which rate-limits its routes by it. With no
  // backend configured nothing reads it.
  final installIdStore = PrefsInstallIdStore(
    load: SharedPreferences.getInstance,
  );
  // Komeet's backend, on every platform (D25 amending D17); null when
  // this build has none, which makes every selector below answer the
  // graph the app had before D25.
  final backendBase = backendBaseUrl(_configuredBackendUrl);
  final factsProvider = factsProviderFor(
    enabled: kDietPreferencesEnabled,
    backendBase: backendBase,
    configured: _configuredFactsProvider,
  );
  // The contributor sign-in (D50): nothing starts until a sign-in tap.
  final firebaseConfig = FirebaseConfig.tryFrom(_firebaseDefines);
  final authService = authServiceFor(
    config: firebaseConfig,
    runsInBrowser: kIsWeb,
    platform: defaultTargetPlatform,
    appleSignIn: kAppleSignInEnabled,
  );
  // App Check on the writes (D52): nothing starts until a write asks.
  final appCheck = appCheckTokenProviderFor(
    config: firebaseConfig,
    runsInBrowser: kIsWeb,
    debug: kDebugMode,
  );

  const logger = DeveloperLogAppLogger();
  const heuristic = HeuristicMenuClassifier(clock: clock);
  final settingsStore = PrefsSettingsStore(load: SharedPreferences.getInstance);
  // The options the menu screen builds from Settings, read on use: the
  // backend's menu routes and a website's PDF read classify under them, so
  // the analysis either caches is one the menu screen reuses.
  Future<ClassificationOptions> readOptions() async =>
      ClassificationOptions.fromSettings(await settingsStore.read());
  // The scan path (issue #89, D15, D32): the backend's reader behind
  // consent and the connectivity pre-check, or nothing at all without a
  // backend. No rules fallback: a photograph has no text for the rule
  // engine. Constructing any of it does no I/O. A website's PDF menu is
  // read through it too (D19).
  final scannedMenuClassifier = scannedClassifierFor(
    backendBase: backendBase,
    client: client,
    installIdStore: installIdStore,
    connectivity: connectivity,
  );
  final proxyBase = menuProxyBase(
    runsInBrowser: kIsWeb,
    configured: _configuredBackendUrl,
  );
  // `screen_brightness` has no web implementation; the no-op is a
  // deliberate composition choice for that platform, not a fallback from a
  // caught failure (screen_brightness.dart's own doc comment).
  final screenBrightness = kIsWeb
      ? const NoOpScreenBrightness()
      : DeviceScreenBrightness(plugin.ScreenBrightness());

  // The QR camera pushes a page on the app's own navigator, so the scanner
  // and `MaterialApp` share this key (issue #182). Web has no camera
  // scanner: pasting the URL already works there.
  final navigatorKey = GlobalKey<NavigatorState>();
  final qrScanner = qrScannerFor(
    runsInBrowser: kIsWeb,
    navigatorKey: navigatorKey,
  );

  // The map's restaurants (issue #653): the backend's stored menus with
  // coordinates; with no backend URL it answers `notConfigured` with no
  // I/O. The constructor reads no install id and sends nothing.
  final restaurantMapService = BackendRestaurantMapService(
    client: client,
    baseUrl: backendBase,
    installIdStore: installIdStore,
  );

  final adapters = <PlatformMenuAdapter>[
    // A map restaurant's menu, keyed by its place (`place/<id>`): read
    // again from the store, never from a website (issues #736, #738).
    // First, so a website reference keyed by a place never reaches the
    // website reader below. Sends nothing until a menu goes stale.
    ...storedMenuAdapters(restaurantMapService, connectivity: connectivity),
    // Wolt and 10bis are read on no device (D39, D61): their links answer
    // platformNotRead, on a phone as in a browser, and send nothing.
    const UnreadPlatformAdapter(MenuSource.wolt),
    const UnreadPlatformAdapter(MenuSource.tenbis),
    // Any other restaurant URL (D19): through the backend first when there
    // is one (D25). A PDF menu is read by the scan path under the options
    // the menu screen would build, so the analysis it caches is the one
    // the screen reuses.
    websiteMenuAdapterFor(
      backendBase: backendBase,
      client: client,
      installIdStore: installIdStore,
      readOptions: readOptions,
      connectivity: connectivity,
      direct: WebsiteMenuAdapter(
        fetcher: websiteFetcherFor(
          client: client,
          proxyBase: proxyBase,
          installIdStore: installIdStore,
          connectivity: connectivity,
        ),
        scannedClassifier: scannedMenuClassifier,
        readOptions: readOptions,
        clock: clock,
        // A website PDF over the scan upload limit is shrunk before it is
        // sent (D35); pure Dart and const, nothing runs until one is.
        scanBudget: _scanBudget,
      ),
    ),
  ];
  final menuCache = HiveMenuCache(
    openBox: () async {
      await Hive.initFlutter();
      return await Hive.openBox<String>(_menuCacheBoxName);
    },
    openPinBox: () async {
      await Hive.initFlutter();
      return await Hive.openBox<String>(_menuCachePinsBoxName);
    },
  );
  final menuRepository = CachedMenuRepository(
    adapters: adapters,
    cache: menuCache,
    clock: clock,
  );

  return AppDependencies(
    menuRepository: menuRepository,
    menuClassifier: menuClassifierFor(
      backendBase: backendBase,
      client: client,
      installIdStore: installIdStore,
      heuristic: heuristic,
      connectivity: connectivity,
    ),
    settingsStore: settingsStore,
    notesStore: PrefsNotesStore(load: SharedPreferences.getInstance),
    clock: clock,
    logger: logger,
    // The same instance the classifier router already pre-checks with
    // (architecture.md §14 D10) — the persistent offline banner (issue
    // #68) reads it too, rather than opening a second platform channel.
    connectivity: connectivity,
    screenBrightness: screenBrightness,
    externalLinkOpener: const UrlLauncherLinkOpener(),
    // Reads the version lazily, after Settings' first frame (issue #258).
    appInfo: const DeviceAppInfo(),
    menuSharer: const SharePlusMenuSharer(),
    // Every geolocator call defaults to the real plugin inside
    // GeolocatorLocationService itself, so no arguments are needed here
    // (its own doc comment) — this is also why `di.dart` needs no import
    // of `package:geolocator`.
    locationService: GeolocatorLocationService(),
    scannedMenuClassifier: scannedMenuClassifier,
    // In memory only; the pages never reach Hive (issue #89).
    scannedPages: ScannedPagesRegistry(),
    // The device picker builds no plugin state until a page is picked
    // (issue #82), so this stays free of plugin I/O at start-up.
    pagePicker: DevicePagePicker(),
    // Opens no camera until a scan is asked for (issue #182).
    qrScanner: qrScanner,
    // Pure Dart and const: decodes nothing until a page is over the
    // per-page limit (D35).
    scanBudget: _scanBudget,
    navigatorKey: navigatorKey,
    // Opened on first use, like the menu cache's boxes; the history never
    // leaves the device through this store (issue #307, D8).
    visitHistory: HiveVisitHistoryStore(
      openBox: () async {
        await Hive.initFlutter();
        return await Hive.openBox<String>(_menuHistoryBoxName);
      },
      clock: clock,
    ),
    // On every platform, phones included (D24 amending D17; see
    // [_configuredBackendUrl]): the menu store is the backend's alone.
    // Sends only with the user's analysis consent (MenuController.open),
    // never a personal setting, and nothing at all when no backend is
    // configured. The constructor reads no install id and sends nothing.
    menuStoreClient: BackendMenuStoreClient(
      client: client,
      baseUrl: backendBase,
      installIdStore: installIdStore,
      logger: logger,
      authService: authService,
      appCheck: appCheck,
    ),
    // Whether menus, scans and searches go to the backend first (D25);
    // the consent and scan disclosures follow it (issue #330).
    backendConfigured: backendBase != null,
    // Sends only on the picker's explicit "Search streets" tap (D28); the
    // constructors read no install id and send nothing.
    placeSearchService: placeSearchFor(
      backendBase: backendBase,
      client: client,
      installIdStore: installIdStore,
    ),
    // Sends only on the "Which restaurant is this?" step's explicit search
    // (issue #651, the D28 rule); Photon straight from the device, on every
    // platform. The constructor sends nothing.
    restaurantSearchService: PhotonRestaurantSearchService(client: client),
    // Follows the second pass over a long menu's dishes (D38); the
    // constructor reads no install id and sends nothing.
    scanImprovementClient: backendBase == null
        ? const NoScanImprovementClient()
        : BackendScanImprovementClient(
            client: client,
            baseUrl: backendBase,
            installIdStore: installIdStore,
          ),
    // Opened on first use, like the visit history; it never leaves the
    // device (issue #655).
    myPlaces: HiveMyPlacesStore(
      openBox: () async {
        await Hive.initFlutter();
        return await Hive.openBox<String>(_myPlacesBoxName);
      },
    ),
    // The same service the stored-menu adapters above read through.
    restaurantMapService: restaurantMapService,
    // The map's pins, cell by cell (D48): the backend's tiles routes, kept
    // on the device and revalidated with their ETag. With no backend URL
    // the client answers `notConfigured` with no I/O, and the map behaves
    // as before. The box is opened on first use; the constructors send
    // nothing and read no install id.
    mapTileService: CachedMapTileService(
      client: BackendMapTileClient(
        client: client,
        baseUrl: backendBase,
        installIdStore: installIdStore,
      ),
      cache: HiveMapTileCache(
        openBox: () async {
          await Hive.initFlutter();
          return await Hive.openBox<String>(_mapTilesBoxName);
        },
        clock: clock,
      ),
      clock: clock,
    ),
    // The restaurants shown until the server answers (D72). Fetched when
    // the map first reads a cell.
    mapFileTiles: MapFileTileService(
      client: client,
      uri: mapFileUrl(_configuredMapFileUrl, page: kIsWeb ? Uri.base : null),
    ),
    // The map's background (issue #653): OpenStreetMap's tiles unless the
    // build names another provider. Nothing is fetched until the map is
    // drawn.
    mapTiles: MapTileSource.fromDefines(
      url: _configuredMapTileUrl,
      attribution: _configuredMapAttribution,
    ),
    // The tile source the backend names, switchable without an app update
    // (D63), and the last one it named, kept on the device. Asked once,
    // when the map is first drawn; with no backend URL it asks nothing.
    // Neither constructor sends or reads anything.
    mapTileConfig: BackendMapTileConfigClient(
      client: client,
      baseUrl: backendBase,
    ),
    mapTileSourceStore: PrefsMapTileSourceStore(
      load: SharedPreferences.getInstance,
    ),
    // Accounts for contributors (D50). The only client that sends an
    // `Authorization` header, to `/v1/me` alone and only while someone is
    // signed in; with no backend URL it answers `notConfigured`. None of
    // the three constructors reads a preference, a token or the install id.
    authService: authService,
    accountClient: BackendAccountClient(
      client: client,
      baseUrl: backendBase,
      authService: authService,
      installIdStore: installIdStore,
      appCheck: appCheck,
    ),
    accountHints: PrefsAccountHintStore(load: SharedPreferences.getInstance),
    // Support Komeet (issue #676, D51): the store on a phone, the
    // owner's page on the web once it is set. The store connects to the
    // plugin on first use: nothing here performs plugin I/O.
    tipJar: tipJarFor(
      runsInBrowser: kIsWeb,
      platform: defaultTargetPlatform,
      configuredTipUrl: _configuredTipUrl,
      store: StoreTipStore.new,
    ),
    // Komeet Premium (issue #664, D53): sells nothing unless the build
    // asks for the preview, so the default app gates nothing.
    entitlement: entitlementFor(_configuredPremium),
    // Read and written only when Premium is sold; on the device only.
    paywallHistory: PrefsPaywallHistoryStore(
      load: SharedPreferences.getInstance,
    ),
    // "I ordered this and it worked", as a count (issue #656): sends only
    // when the person shares a dish that worked, and reads counts only of
    // a menu on the map. No account, and never an `Authorization` header.
    // The constructor reads no install id and sends nothing.
    dishConfirmations: backendBase == null
        ? const NoDishConfirmationClient()
        : BackendDishConfirmationClient(
            client: client,
            baseUrl: backendBase,
            installIdStore: installIdStore,
            logger: logger,
            appCheck: appCheck,
          ),
    // The review queue (issue #660). A diner's report sends the install
    // id and an App Check token, only on the report sheet's Send; the
    // operator's client sends the token typed on its screen, held in that
    // screen's memory alone. Neither constructor reads or sends anything.
    reportClient: BackendReportClient(
      client: client,
      baseUrl: backendBase,
      installIdStore: installIdStore,
      appCheck: appCheck,
      // A signed-in diner's report of a contribution carries their token,
      // so the backend can tell a trusted reporter (D63); read on Send.
      authService: authService,
    ),
    moderationClient: BackendModerationClient(
      client: client,
      baseUrl: backendBase,
    ),
    // Suggestions (issue #662): sending one carries the Firebase ID token,
    // the install id and an App Check token, read on the sheet's Send; the
    // restaurant page's read carries the install id alone. The constructor
    // reads nothing.
    suggestionClient: BackendSuggestionClient(
      client: client,
      baseUrl: backendBase,
      authService: authService,
      installIdStore: installIdStore,
      appCheck: appCheck,
    ),
    // The dietary preferences (D64): off unless the build asks. The value is
    // the default only in a build, such as this analysis, without the define.
    // ignore: avoid_redundant_argument_values
    dietPreferencesEnabled: kDietPreferencesEnabled,
    // What each dish holds, for the preferences other than keto (D64):
    // kept on the device, then the backend, with consent. The box is
    // opened on first use; the constructors send and read nothing.
    factsProvider: factsProvider,
    menuFacts: menuFactsFor(
      enabled: kDietPreferencesEnabled,
      backendBase: backendBase,
      provider: factsProvider,
      client: client,
      installIdStore: installIdStore,
      connectivity: connectivity,
      clock: clock,
    ),
  );
}
