import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/storage/paywall_history_store.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/state/app_dependencies.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';

import 'fake_account_client.dart';
import 'fake_account_hint_store.dart';
import 'fake_app_logger.dart';
import 'fake_auth_service.dart';
import 'fake_clock.dart';
import 'fake_connectivity.dart';
import 'fake_contact_client.dart';
import 'fake_dish_confirmation_client.dart';
import 'fake_external_link_opener.dart';
import 'fake_location_service.dart';
import 'fake_map_name_search.dart';
import 'fake_map_tile_service.dart';
import 'fake_menu_classifier.dart';
import 'fake_menu_repository.dart';
import 'fake_menu_sharer.dart';
import 'fake_menu_store_client.dart';
import 'fake_moderation_client.dart';
import 'fake_my_places_store.dart';
import 'fake_notes_store.dart';
import 'fake_page_picker.dart';
import 'fake_place_search_service.dart';
import 'fake_qr_scanner.dart';
import 'fake_report_client.dart';
import 'fake_restaurant_map_service.dart';
import 'fake_restaurant_search_service.dart';
import 'fake_scanned_menu_classifier.dart';
import 'fake_settings_store.dart';
import 'fake_suggestion_client.dart';
import 'fake_visit_history_store.dart';

/// Builds an [AppDependencies] of fakes, for widget and flow tests.
///
/// Every field is exposed so a test can steer or assert on it. This is the
/// seam architecture.md §18.1 describes: a test gets the real app on top of
/// faked I/O, without a mocking library and without a service locator.
final class FakeAppDependencies {
  /// Creates a dependency set whose services are all in-memory fakes, with
  /// the clock fixed at [startedAt].
  new({DateTime? startedAt})
    : repository = FakeMenuRepository(),
      classifier = FakeMenuClassifier(),
      settingsStore = FakeSettingsStore(),
      notesStore = FakeNotesStore(),
      clock = FakeClock(startedAt ?? DateTime.utc(2026)),
      logger = FakeAppLogger(),
      connectivity = FakeConnectivity(),
      externalLinkOpener = FakeExternalLinkOpener(),
      menuSharer = FakeMenuSharer(),
      locationService = FakeLocationService(),
      scannedMenuClassifier = FakeScannedMenuClassifier(),
      pagePicker = FakePagePicker(),
      qrScanner = FakeQrScanner(),
      scannedPages = ScannedPagesRegistry();

  /// The faked menu repository.
  final FakeMenuRepository repository;

  /// The faked classifier.
  final FakeMenuClassifier classifier;

  /// The faked settings store.
  final FakeSettingsStore settingsStore;

  /// The faked notes store.
  final FakeNotesStore notesStore;

  /// The faked clock; advance it to control cache freshness.
  final FakeClock clock;

  /// The faked logger; inspect its records.
  final FakeAppLogger logger;

  /// The faked connectivity check; flip [FakeConnectivity.online] to
  /// drive the persistent offline banner (issue #68).
  final FakeConnectivity connectivity;

  /// The faked external link opener; inspect
  /// [FakeExternalLinkOpener.openCalls].
  final FakeExternalLinkOpener externalLinkOpener;

  /// The faked menu sharer; inspect [FakeMenuSharer.shareCalls].
  final FakeMenuSharer menuSharer;

  /// The faked location service; script it by setting
  /// [FakeLocationService.result].
  final FakeLocationService locationService;

  /// The faked vision classifier behind the Scan tab (issue #89); script
  /// it with [FakeScannedMenuClassifier.respondWith].
  final FakeScannedMenuClassifier scannedMenuClassifier;

  /// The faked page picker behind the Scan tab (issue #82); script it
  /// with [FakePagePicker.queueTakePhoto] and friends.
  final FakePagePicker pagePicker;

  /// The faked QR scanner behind the Scan tab's "Scan QR code" action
  /// (issue #182); script it with [FakeQrScanner.queuePayload].
  final FakeQrScanner qrScanner;

  /// The in-memory scanned-pages registry (issue #89) — the real one, as
  /// it does no I/O; put a scan here to drive the menu header's "View
  /// pages".
  final ScannedPagesRegistry scannedPages;

  /// The faked visit history behind the Recent list (issue #307), stamped
  /// by [clock]; seed it with [FakeVisitHistoryStore.seed].
  late final FakeVisitHistoryStore visitHistory = FakeVisitHistoryStore(clock);

  /// The faked shared menu store (issue #312); inspect
  /// [FakeMenuStoreClient.uploads].
  final FakeMenuStoreClient menuStoreClient = FakeMenuStoreClient();

  /// The faked street search behind the location picker (issue #449);
  /// script it with [FakePlaceSearchService.queueFound] and friends.
  final FakePlaceSearchService placeSearchService = FakePlaceSearchService();

  /// The faked restaurant search behind "Which restaurant is this?" (issue
  /// #651); script it with [FakeRestaurantSearchService.queueFound].
  final FakeRestaurantSearchService restaurantSearchService =
      FakeRestaurantSearchService();

  /// The faked My places store (issue #655); seed it with
  /// [FakeMyPlacesStore.seed].
  final FakeMyPlacesStore myPlaces = FakeMyPlacesStore();

  /// The restaurants on the map (issue #653); unconfigured by default, as
  /// in a build with no backend.
  FakeRestaurantMapService restaurantMapService = FakeRestaurantMapService(
    isConfigured: false,
  );

  /// The map's tiles (D48); unconfigured by default, so the map reads
  /// whole areas from [restaurantMapService].
  FakeMapTileService mapTileService = FakeMapTileService(isConfigured: false);

  /// The saved file's restaurants (D72); not configured by default.
  FakeMapTileService mapFileTiles = FakeMapTileService(isConfigured: false);

  /// The search by name over the whole map (D101); not configured by default.
  FakeMapNameSearch mapNameSearch = FakeMapNameSearch(isConfigured: false);

  /// Whether the app is built as one with a Komeet backend, which picks
  /// the consent text.
  bool backendConfigured = false;

  /// The contributor sign-in (architecture.md D50); configured, offering
  /// Google and Apple, by default.
  final FakeAuthService authService = FakeAuthService();

  /// The contributor profile on the backend (D50).
  final FakeAccountClient accountClient = FakeAccountClient();

  /// Whether the device remembers a session (D50).
  final FakeAccountHintStore accountHints = FakeAccountHintStore();

  /// How the app takes a tip (issue #676): null by default, a build that
  /// takes none, so no Support row shows.
  TipJar? tipJar;

  /// Whether the app sells Komeet Premium (issue #664): by default a
  /// build that sells nothing, so nothing is gated; set a
  /// `FakeEntitlement` to drive the gates and the paywall.
  Entitlement entitlement = const NullEntitlement();

  /// Where the unasked paywall's milestones and the reminders are kept
  /// (D53): in memory, empty, so nothing opens unasked unless seeded.
  MemoryPaywallHistoryStore paywallHistory = MemoryPaywallHistoryStore();

  /// The shared dish confirmations (issue #656); unconfigured by default,
  /// as in a build with no backend, so no menu shows a count or the share
  /// switch.
  FakeDishConfirmationClient dishConfirmations = FakeDishConfirmationClient(
    isConfigured: false,
  );

  /// A diner's reports (issue #660); unconfigured by default, as in a
  /// build with no backend, so no report action shows.
  FakeReportClient reportClient = FakeReportClient(isConfigured: false);

  /// The operator's review queue (issue #660); unconfigured by default, so
  /// the app has no `/admin` page.
  FakeModerationClient moderationClient = FakeModerationClient(
    isConfigured: false,
  );

  /// A signed-in diner's suggestions (issue #662); unconfigured by
  /// default, so no suggestion action shows.
  FakeSuggestionClient suggestionClient = FakeSuggestionClient(
    isConfigured: false,
  );

  /// The contact form (D102); it takes every message by default.
  FakeContactClient contactClient = FakeContactClient();

  /// Who runs Komeet, on the legal pages (D102): an invented name.
  String operatorName = 'Example Person';

  /// Whether the build offers the dietary preferences (D64); false by
  /// default, as in every build until the menu and the map follow them.
  bool dietPreferencesEnabled = false;

  /// What each dish of a menu holds (D64); none by default.
  MenuFactsService menuFacts = const NoMenuFactsService();

  /// The dependency set to hand to the app widget.
  AppDependencies get dependencies => AppDependencies(
    menuRepository: repository,
    menuClassifier: classifier,
    settingsStore: settingsStore,
    notesStore: notesStore,
    clock: clock,
    logger: logger,
    connectivity: connectivity,
    externalLinkOpener: externalLinkOpener,
    menuSharer: menuSharer,
    locationService: locationService,
    scannedMenuClassifier: scannedMenuClassifier,
    pagePicker: pagePicker,
    qrScanner: qrScanner,
    scannedPages: scannedPages,
    visitHistory: visitHistory,
    menuStoreClient: menuStoreClient,
    placeSearchService: placeSearchService,
    restaurantSearchService: restaurantSearchService,
    backendConfigured: backendConfigured,
    myPlaces: myPlaces,
    restaurantMapService: restaurantMapService,
    authService: authService,
    accountClient: accountClient,
    accountHints: accountHints,
    mapTileService: mapTileService,
    mapFileTiles: mapFileTiles,
    mapNameSearch: mapNameSearch,
    tipJar: tipJar,
    entitlement: entitlement,
    paywallHistory: paywallHistory,
    dishConfirmations: dishConfirmations,
    reportClient: reportClient,
    moderationClient: moderationClient,
    suggestionClient: suggestionClient,
    dietPreferencesEnabled: dietPreferencesEnabled,
    menuFacts: menuFacts,
    contactClient: contactClient,
    operatorName: operatorName,
  );
}
