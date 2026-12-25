import 'package:flutter/widgets.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scan_improvement_client.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/community/dish_confirmation_client.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/community/moderation_client.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/services/contact/contact_client.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';
import 'package:ketoclub/services/platform/app_info.dart';
import 'package:ketoclub/services/platform/app_logger.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/platform/external_link_opener.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/menu_sharer.dart';
import 'package:ketoclub/services/platform/page_picker.dart';
import 'package:ketoclub/services/platform/qr_scanner.dart';
import 'package:ketoclub/services/platform/scan_budget.dart';
import 'package:ketoclub/services/platform/screen_brightness.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/restaurant/map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_tile_config_client.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/services/storage/account_hint_store.dart';
import 'package:ketoclub/services/storage/map_tile_source_store.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/notes_store.dart';
import 'package:ketoclub/services/storage/paywall_history_store.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/utils/map_tiles.dart';

/// The set of service interfaces the app is built on (architecture.md §18.1).
///
/// Holds interfaces only, never concrete implementations. `di.dart` fills it
/// for production; tests fill it with fakes, which is what lets a flow test run
/// the real app over faked I/O without a mocking library.
@immutable
class AppDependencies {
  /// Creates the dependency set the screens and controllers are built on.
  ///
  /// [screenBrightness] defaults to [NoOpScreenBrightness] rather than
  /// being required: it was added after every existing call site — every
  /// flow test's fake dependency set among them — was already written, and
  /// a caller with nothing to say about brightness should not have to say
  /// so.
  ///
  /// [scannedMenuClassifier] and [pagePicker] default for the same reason:
  /// they were added after those call sites, and a test that never scans
  /// should not have to build either. Their defaults do no I/O —
  /// [UnavailableScannedMenuClassifier] answers `notConfigured` and
  /// [NoPagePicker] answers as if cancelled. `di.dart` passes the real
  /// ones (issues #89 and #82).
  ///
  /// [qrScanner] and [navigatorKey] default the same way: [NoQrScanner]
  /// answers null with no plugin I/O and is unavailable, so the Scan tab
  /// hides its QR action, and a null key leaves the root navigator to
  /// `MaterialApp` (issue #182).
  ///
  /// [scanBudget] defaults to a budget over [NoImageDownscaler], which
  /// shrinks nothing and so does no decode; `di.dart` passes one over the
  /// real JPEG downscaler (issue #298).
  ///
  /// [visitHistory] defaults to [NoVisitHistoryStore], which remembers
  /// nothing and does no I/O; `di.dart` passes the Hive-backed one (issue
  /// #307).
  ///
  /// [menuStoreClient] defaults to [NoMenuStoreClient], which sends nothing
  /// and does no I/O; `di.dart` passes the backend's (issue #312, D24).
  ///
  /// [placeSearchService] defaults to null, which offers no street search
  /// in the location picker; `di.dart` always passes one (issue #449).
  ///
  /// [restaurantSearchService] defaults to null, which offers no "Which
  /// restaurant is this?" step; `di.dart` always passes one (issue #651).
  ///
  /// [backendConfigured] defaults to false, which is also the no-backend
  /// build's real value; `di.dart` passes whether a backend URL is set
  /// (issue #330).
  ///
  /// [scanImprovementClient] defaults to [NoScanImprovementClient], which
  /// sends nothing; `di.dart` passes the backend's when a backend URL is
  /// set (D38).
  ///
  /// [myPlaces] defaults to [NoMyPlacesStore], which keeps nothing and
  /// does no I/O; `di.dart` passes the Hive-backed one (issue #655).
  ///
  /// [restaurantMapService] defaults to [NoRestaurantMapService], which
  /// answers `notConfigured` with no I/O, and [mapTiles] to null, which
  /// draws the map with no background tiles and so fetches none; `di.dart`
  /// passes the backend's service and the build's tile source (issue
  /// #653). [mapTileConfig] defaults to [NoMapTileConfigClient] and
  /// [mapTileSourceStore] to [NoMapTileSourceStore]: the map keeps
  /// [mapTiles], with no I/O; `di.dart` passes the backend's route and the
  /// preferences (D63).
  ///
  /// [authService] defaults to [UnavailableAuthService], [accountClient]
  /// to [NoAccountClient] and [accountHints] to [NoAccountHintStore]: no
  /// sign-in, nothing sent, nothing remembered, no I/O. `di.dart` passes
  /// Firebase's service, the backend's account client and the preferences
  /// hint (architecture.md D50).
  /// [mapTileService] defaults to [NoMapTileService], which answers
  /// `notConfigured` with no I/O, so the map reads whole areas from
  /// [restaurantMapService]; `di.dart` passes the backend's tiles, kept on
  /// the device (D48). [mapFileTiles] defaults to the same: no file;
  /// `di.dart` passes the one the build names (D72). [mapNameSearch]
  /// defaults to [NoMapNameSearch]: a name typed on the map only filters
  /// what it shows; `di.dart` passes the backend's search (D101).
  /// [tipJar] defaults to null, a build that takes no tips: Settings shows
  /// no Support row and no menu offers one; `di.dart` passes the store's
  /// on a phone and the owner's tip page on the web when it is set (issue
  /// #676, D51).
  /// [entitlement] defaults to [NullEntitlement], a build that sells no
  /// Premium and so gates nothing; `di.dart` passes the preview store when
  /// the build asks for it (issue #664, D53). [paywallHistory] defaults to
  /// [NoPaywallHistoryStore], which keeps nothing: the unasked paywall's
  /// milestones and the reminders are read only when Premium is sold.
  ///
  /// [dishConfirmations] defaults to [NoDishConfirmationClient], which is
  /// never configured and sends nothing, so no menu shows a count or the
  /// share switch; `di.dart` passes the backend's when a backend URL is
  /// set (issue #656).
  /// [reportClient] defaults to [NoReportClient] and [moderationClient] to
  /// [NoModerationClient]: no report action, no review queue, no I/O;
  /// `di.dart` passes the backend's (issue #660). [suggestionClient]
  /// defaults to [NoSuggestionClient]: no suggestion action and nothing
  /// shown from suggestions (issue #662).
  ///
  /// [dietPreferencesEnabled] defaults to false: no picker, no Settings
  /// card and no first-run question; `di.dart` passes the build's flag
  /// (D64). [menuFacts] defaults to [NoMenuFactsService], which has none and
  /// sends nothing. [operatorName] defaults to empty, which the legal pages
  /// show as a marker, and [contactClient] to [NoContactClient], which
  /// sends nothing; `di.dart` passes the build's (D102).
  ///
  /// [historySync] defaults to null: nothing of a person's history leaves the
  /// device (D104).
  const new({
    required this.menuRepository,
    required this.menuClassifier,
    required this.settingsStore,
    required this.notesStore,
    required this.clock,
    required this.logger,
    required this.connectivity,
    required this.externalLinkOpener,
    required this.menuSharer,
    required this.locationService,
    required this.scannedPages,
    this.screenBrightness = const NoOpScreenBrightness(),
    this.appInfo = const NoAppInfo(),
    this.scannedMenuClassifier = const UnavailableScannedMenuClassifier(),
    this.pagePicker = const NoPagePicker(),
    this.qrScanner = const NoQrScanner(),
    this.scanBudget = const ScanBudget(downscaler: NoImageDownscaler()),
    this.navigatorKey,
    this.visitHistory = const NoVisitHistoryStore(),
    this.menuStoreClient = const NoMenuStoreClient(),
    this.backendConfigured = false,
    this.placeSearchService,
    this.restaurantSearchService,
    this.scanImprovementClient = const NoScanImprovementClient(),
    this.myPlaces = const NoMyPlacesStore(),
    this.restaurantMapService = const NoRestaurantMapService(),
    this.mapTileService = const NoMapTileService(),
    this.mapFileTiles = const NoMapTileService(),
    this.mapNameSearch = const NoMapNameSearch(),
    this.mapTiles,
    this.mapTileConfig = const NoMapTileConfigClient(),
    this.mapTileSourceStore = const NoMapTileSourceStore(),
    this.authService = const UnavailableAuthService(),
    this.accountClient = const NoAccountClient(),
    this.accountHints = const NoAccountHintStore(),
    this.tipJar,
    this.entitlement = const NullEntitlement(),
    this.paywallHistory = const NoPaywallHistoryStore(),
    this.dishConfirmations = const NoDishConfirmationClient(),
    this.reportClient = const NoReportClient(),
    this.moderationClient = const NoModerationClient(),
    this.suggestionClient = const NoSuggestionClient(),
    this.dietPreferencesEnabled = false,
    this.factsProvider,
    this.photosProvider,
    this.operatorName = '',
    this.contactClient = const NoContactClient(),
    this.menuFacts = const NoMenuFactsService(),
    this.historySync,
  });

  /// Loads a venue's menu, cache first (architecture.md §6.1).
  final MenuRepository menuRepository;

  /// Classifies a whole menu in one call, Komeet's backend first and the
  /// device's rules as the fallback (architecture.md §6.2, D32).
  final MenuClassifier menuClassifier;

  /// Non-secret settings: language, default filter, consent, last venue.
  final SettingsStore settingsStore;

  /// Personal, on-device notes per dish (issue #52, architecture.md D8).
  /// Never read by [menuClassifier] and never sent anywhere — see
  /// [NotesStore]'s own doc comment for that boundary.
  final NotesStore notesStore;

  /// The only source of the current time, so tests control it.
  final Clock clock;

  /// Structured logging; never receives a credential or an upstream error
  /// body.
  final AppLogger logger;

  /// Whether the device currently appears to have a route to the network
  /// (architecture.md §14 D10). A hint, never a verdict — see
  /// [Connectivity]'s own doc comment — asked by the persistent offline
  /// banner (issue #68), and by a service whose request got no answer.
  final Connectivity connectivity;

  /// Raises and restores the screen brightness while the Waiter Card is
  /// open (architecture.md §6.3). A no-op on platforms with no brightness
  /// API of their own, such as web.
  final ScreenBrightness screenBrightness;

  /// Reads the app's own version for the About section of Settings (issue
  /// #258). Defaults to [NoAppInfo], which answers null with no plugin I/O.
  final AppInfo appInfo;

  /// Opens a venue's own page on its platform outside Komeet (issue #53).
  final ExternalLinkOpener externalLinkOpener;

  /// Shares the classified menu's green and yellow dishes as plain text
  /// through the platform's own share sheet (issue #54).
  final MenuSharer menuSharer;

  /// Reads the device's current position (issue #37), for the map's
  /// "centre on me" (issue #653). Explore lists no venues since D61, so
  /// nothing else asks.
  final LocationService locationService;

  /// Reads photographed or PDF menu pages and classifies them in one
  /// request (architecture.md §6.2, D15; issue #89), on Komeet's backend
  /// only (D32). A sibling of [menuClassifier], because a scan has no
  /// `Menu` until it is read.
  final ScannedMenuClassifier scannedMenuClassifier;

  /// Collects menu pages from the camera, the photo library or a PDF for
  /// the Scan tab (issue #82).
  final PagePicker pagePicker;

  /// Reads a table's QR code with the camera for the Scan tab's "Scan QR
  /// code" action (issue #182). Unavailable on web, where pasting the URL
  /// already works.
  final QrScanner qrScanner;

  /// Keeps every page the Scan tab sends under the per-page upload limit,
  /// shrinking a PDF menu over it (D35).
  final ScanBudget scanBudget;

  /// The app's root navigator, when a service has to push a page of its own
  /// (the QR camera, issue #182). `MaterialApp` uses it as its
  /// `navigatorKey`, so the same key `di.dart` gave the scanner reaches the
  /// navigator the screens are on. Null when nothing needs it.
  final GlobalKey<NavigatorState>? navigatorKey;

  /// The pages of recent scans, in memory only, so the menu screen can
  /// show a scanned menu's pages beside its transcription (issue #89).
  /// The Scan tab puts them; the menu screen reads them. One instance for
  /// the app's lifetime, so it is required rather than defaulted: a
  /// default would be a different registry for each caller.
  final ScannedPagesRegistry scannedPages;

  /// The menus opened on this device, for the Recent list (issue #307,
  /// architecture.md D8): a list kept on the device, like pins and notes,
  /// that never leaves it through this store.
  final VisitHistoryStore visitHistory;

  /// Contributes each newly seen menu, and its Keton analysis, to
  /// Komeet's shared menu store on the backend (issue #312, D24), with
  /// the user's analysis consent. Sends no personal setting: see `MenuUpload`.
  final MenuStoreClient menuStoreClient;

  /// Whether this build has a Komeet backend (a build-time backend URL).
  /// With one, menu text and scan pages go to the server; without one,
  /// nothing is sent for analysis, the rule engine answers and scanning is
  /// not available (D32). The consent and scan disclosures follow it.
  final bool backendConfigured;

  /// Turns what the user typed in the location picker into streets (issue
  /// #449, D28), only when they tap "Search streets": Komeet's backend
  /// first and Photon directly as the fallback with a backend URL, Photon
  /// alone without one. Null offers cities only.
  final PlaceSearchService? placeSearchService;

  /// Turns a restaurant's name into places that serve food (issue #651),
  /// only on the "Which restaurant is this?" step's explicit search: Photon,
  /// straight from the device. Null offers no step.
  final RestaurantSearchService? restaurantSearchService;

  /// Asks Komeet's backend how the second pass over a long menu's dishes
  /// is going (D38), for the menu screen while that menu is open.
  final ScanImprovementClient scanImprovementClient;

  /// The restaurants the person liked, the dishes that worked or did not
  /// work for them and their usual orders (issue #655). On the device
  /// only: see [MyPlacesStore]'s library doc.
  final MyPlacesStore myPlaces;

  /// The restaurants on the map (issue #653): the menus Komeet's backend
  /// keeps with coordinates, read with their stored score and counts.
  final RestaurantMapService restaurantMapService;

  /// The map's pins and count bubbles, cell by cell (D48), or
  /// [NoMapTileService] for a build that reads whole areas.
  final MapTileService mapTileService;

  /// The restaurants in the file shipped with the web app (D72), shown
  /// until the server answers, or [NoMapTileService] for no file.
  final MapTileService mapFileTiles;

  /// Finds a restaurant by name anywhere on the map (D101), or
  /// [NoMapNameSearch] for a build with no backend.
  final MapNameSearch mapNameSearch;

  /// Where the map's background tiles come from (issue #653), or null for
  /// none.
  final MapTileSource? mapTiles;

  /// Where Komeet's backend says the map's tiles come from now (D63),
  /// or [NoMapTileConfigClient], which asks nothing, so [mapTiles] stays.
  final MapTileConfigClient mapTileConfig;

  /// The last tile source the backend named, kept on the device (D63), or
  /// [NoMapTileSourceStore], which keeps nothing.
  final MapTileSourceStore mapTileSourceStore;

  /// Signs a contributor in and out (architecture.md D50). Only
  /// contributing to the shared map needs it.
  final AuthService authService;

  /// The signed-in contributor's profile on Komeet's backend (D50).
  final AccountClient accountClient;

  /// Whether this device was signed in last time, so a person who never
  /// signed in never starts Firebase (D50).
  final AccountHintStore accountHints;

  /// How this build takes a tip for Support Komeet (issue #676, D51);
  /// null when it takes none.
  final TipJar? tipJar;

  /// Whether this install holds Komeet Premium, and how to buy it (issue
  /// #664, D53). [NullEntitlement] in every build until the owner turns
  /// Premium on: nothing is gated and no Premium surface shows.
  final Entitlement entitlement;

  /// Where the device keeps the unasked paywall's milestones and the
  /// reminders already given (D53).
  final PaywallHistoryStore paywallHistory;

  /// "I ordered this and it worked", shared as a count (issue #656): reads
  /// how many diners each dish of a restaurant on the map worked for, and
  /// adds this diner to one when they choose to share it. No account.
  final DishConfirmationClient dishConfirmations;

  /// Sends a diner's report of a restaurant or a contribution to the
  /// review queue (issue #660).
  final ReportClient reportClient;

  /// The operator's side of the review queue (issue #660).
  final ModerationClient moderationClient;

  /// A signed-in diner's suggestions, and what approved ones show (issue
  /// #662).
  final SuggestionClient suggestionClient;

  /// Whether this build lets a person choose dietary preferences (D64).
  /// False until the menu and the map are judged by them.
  final bool dietPreferencesEnabled;

  /// The company whose model reads the dishes for those preferences, which
  /// the privacy text in Settings names (issue #812); null when no dish is
  /// sent to one.
  final String? factsProvider;

  /// The company whose model copies the dishes off photographs of menus
  /// (D107), which the Scan tab asks about before the first photograph is
  /// sent; null when no photograph leaves Komeet's server.
  final String? photosProvider;

  /// The full name of the person who runs Komeet, for the privacy policy and
  /// the terms (architecture.md D102). Empty when the build does not say.
  final String operatorName;

  /// Sends a message to Komeet's owner, apart from the backend (D102).
  final ContactClient contactClient;

  /// Reads what each dish of a menu holds, for the preferences other than
  /// keto (D64).
  final MenuFactsService menuFacts;

  /// Syncs a signed-in person's likes, marked dishes, usual orders and notes
  /// between their devices, when they switch it on (D104); null in a build
  /// that does not offer it. Its stores are [myPlaces] and [notesStore].
  final HistorySync? historySync;
}
