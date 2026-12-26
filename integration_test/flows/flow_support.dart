// Harness and fakes for the flow tests (FLOW_TEST_CONVENTIONS.md,
// architecture.md §18.4).
//
// **This file must stay in the same directory as the flow tests, and they must
// import it by bare filename.** `flutter drive` compiles a flow test as a web
// app entry point, and `org-dartlang-app:///` is rooted at that file's own
// directory, so any relative import escaping it — `../support/…`, or
// `../../test/fakes/…` — is unresolvable and the app fails to compile before a
// browser is ever involved. Only same-directory and `package:` imports work.
//
// That is why these fakes are here rather than reused from `test/fakes/`, which
// is otherwise the single home for them. The duplication is bounded: they
// implement the same interfaces from `lib/services/`, so a contract change
// breaks this file's compile rather than letting it drift quietly.
//
// A local check that catches a bad import here, without needing a browser:
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/flows/<file>.dart -d web-server \
//     --browser-name=chrome --headless
// The compile happens while it waits for the browser, so the error appears even
// where a browser cannot start. `flutter build web --target=…` does NOT catch
// it: that resolves imports from the package root instead.

import 'dart:convert';
import 'dart:typed_data';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/app.dart';
import 'package:ketoclub/di.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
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
import 'package:ketoclub/services/menu/backend/backend_menu_adapter.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/unread_platform_adapter.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';
import 'package:ketoclub/services/platform/app_logger.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/platform/external_link_opener.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/menu_sharer.dart';
import 'package:ketoclub/services/platform/page_picker.dart';
import 'package:ketoclub/services/platform/qr_scanner.dart';
import 'package:ketoclub/services/platform/scan_budget.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/restaurant/map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_tile_config_client.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/services/storage/account_hint_store.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';
import 'package:ketoclub/services/storage/map_tile_source_store.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/notes_store.dart';
import 'package:ketoclub/services/storage/paywall_history_store.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/state/app_dependencies.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/utils/map_tiles.dart';
import 'package:ketoclub/utils/text_normaliser.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/engine_chip.dart';
import 'package:ketoclub/widgets/rules_reason_banner.dart';
import 'package:ketoclub/widgets/status_badge.dart';

/// Pumps the whole app over [fakes] and settles it.
///
/// A flow test drives the app through its UI and asserts on what a user can
/// see, never on a controller reached from the side.
Future<void> pumpApp(WidgetTester tester, FakeAppDependencies fakes) async {
  await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
  await tester.pumpAndSettle();
}

/// Opens Explore from the map (issue #653) and settles: the link on the
/// map's card when the build has no store of restaurants, which is every
/// flow's but the map's own. Explore was the first tab before the map.
///
/// The link is taken by its first match: at 1080px and wider (`flutter
/// drive` opens a 1600px window) the List beside the map offers it too.
Future<void> openExplore(WidgetTester tester) async {
  await tester.tap(find.text(_l10n(tester).mapExploreLink).first);
  await tester.pumpAndSettle();
}

/// The strings of the language the app is showing.
AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Navigator).first))!;

/// Pumps the whole app over [fakes] and opens Explore ([openExplore]): the
/// start of every flow that began on Explore while it was the first tab.
Future<void> pumpAppOnExplore(
  WidgetTester tester,
  FakeAppDependencies fakes,
) async {
  await pumpApp(tester, fakes);
  await openExplore(tester);
}

/// Taps the Map tab and opens Explore again: what "back to Explore" is
/// since the map took the first tab (issue #653).
Future<void> backToExplore(WidgetTester tester) async {
  await tapAndSettle(tester, navDestination(_l10n(tester).mapNavLabel));
  await openExplore(tester);
}

/// Types [text] into the first text field on screen and settles.
Future<void> enterText(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText).first, text);
  await tester.pumpAndSettle();
}

/// Pastes [link] into Explore's website field and opens it with the
/// field's arrow, as a user does with a restaurant's own website (D19) or,
/// since D61 to no menu, a Wolt or 10bis link.
Future<void> openLinkOnExplore(WidgetTester tester, String link) async {
  await enterText(tester, link);
  await tapAndSettle(tester, find.byTooltip(_l10n(tester).venueSearchOpenLink));
}

/// The navigation destination labelled [label].
///
/// Scoped to the [NavigationBar] — or, at 840px and wider, the
/// [NavigationRail] that replaces it (issue #223; `flutter drive` opens a
/// 1600px browser window) — on purpose. `navSettings` and `settingsTitle`
/// are both the literal string "Settings", so a bare `find.text('Settings')`
/// matches two widgets whenever the Settings tab is showing — the
/// destination label and the app bar title — and a tap on an ambiguous
/// finder fails. Every flow test taps tabs through this.
Finder navDestination(String label) => find.descendant(
  of: find.byWidgetPredicate((w) => w is NavigationBar || w is NavigationRail),
  matching: find.text(label),
);

/// Taps the widget [finder] resolves to and settles.
Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// An [AppDependencies] of in-memory fakes, with each one exposed so a flow
/// test can steer it before pumping and assert on it afterwards.
final class FakeAppDependencies {
  /// Creates a dependency set whose services are all in-memory fakes.
  new()
    : repository = FlowFakeMenuRepository(),
      classifier = FlowFakeMenuClassifier(),
      settingsStore = FlowFakeSettingsStore(),
      notesStore = FlowFakeNotesStore(),
      clock = FlowFakeClock(),
      logger = FlowFakeAppLogger(),
      connectivity = FlowFakeConnectivity(),
      externalLinkOpener = FlowFakeExternalLinkOpener(),
      menuSharer = FlowFakeMenuSharer(),
      locationService = FlowFakeLocationService(),
      scannedClassifier = FlowFakeScannedMenuClassifier(),
      pagePicker = FlowFakePagePicker(),
      qrScanner = FlowFakeQrScanner(),
      visitHistory = FlowFakeVisitHistoryStore(),
      menuStoreClient = FlowFakeMenuStoreClient(),
      placeSearchService = FlowFakePlaceSearchService(),
      myPlaces = FlowFakeMyPlacesStore(),
      restaurantSearchService = FlowFakeRestaurantSearchService(),
      scannedPages = ScannedPagesRegistry();

  /// The faked menu repository; script it with [FlowFakeMenuRepository.stub].
  final FlowFakeMenuRepository repository;

  /// The faked classifier; script it with
  /// [FlowFakeMenuClassifier.respondWith].
  final FlowFakeMenuClassifier classifier;

  /// The faked settings store.
  final FlowFakeSettingsStore settingsStore;

  /// The faked notes store; persists across a screen revisit the same way
  /// `PrefsNotesStore` does, so a flow can assert a note survives.
  final FlowFakeNotesStore notesStore;

  /// The faked clock, fixed so nothing in a flow test reads wall time.
  final FlowFakeClock clock;

  /// The faked logger.
  final FlowFakeAppLogger logger;

  /// The faked connectivity check; flip [FlowFakeConnectivity.online] to
  /// drive the persistent offline banner (issue #68).
  final FlowFakeConnectivity connectivity;

  /// The faked external link opener.
  final FlowFakeExternalLinkOpener externalLinkOpener;

  /// The faked menu sharer (issue #54).
  final FlowFakeMenuSharer menuSharer;

  /// The faked location service (issue #37); settable via
  /// [FlowFakeLocationService.result].
  final FlowFakeLocationService locationService;

  /// The faked page reader behind the Scan tab (issue #89); script it
  /// with [FlowFakeScannedMenuClassifier.result].
  final FlowFakeScannedMenuClassifier scannedClassifier;

  /// The faked page picker behind the Scan tab (issue #82); script it
  /// with [FlowFakePagePicker.photos] and friends.
  final FlowFakePagePicker pagePicker;

  /// The faked QR scanner behind the Scan tab's "Scan QR code" action
  /// (issue #182); set [FlowFakeQrScanner.payload] to what a code decodes to.
  final FlowFakeQrScanner qrScanner;

  /// The faked visit history behind the Recent list (issue #307); persists
  /// across screens for the life of the flow, stamped by [clock]'s time.
  final FlowFakeVisitHistoryStore visitHistory;

  /// The faked shared menu store (issue #312); inspect
  /// [FlowFakeMenuStoreClient.uploads].
  final FlowFakeMenuStoreClient menuStoreClient;

  /// The faked street search behind the location picker (issue
  /// #449); set [FlowFakePlaceSearchService.result].
  final FlowFakePlaceSearchService placeSearchService;

  /// The faked restaurant search behind "Which restaurant is this?" (issue
  /// #651); set [FlowFakeRestaurantSearchService.result].
  final FlowFakeRestaurantSearchService restaurantSearchService;

  /// The in-memory scanned-pages registry (issue #89) — the real one, as
  /// it does no I/O, shared by the Scan tab and the menu screen.
  final ScannedPagesRegistry scannedPages;

  /// The faked My places store (issue #655); persists across screens for
  /// the life of the flow.
  final FlowFakeMyPlacesStore myPlaces;

  /// When set, [dependencies] wires this in place of [classifier].
  ///
  /// Every flow test that only needs to script "what the top-level
  /// classifier answered" uses [classifier] directly, matching the rest of
  /// this harness. A flow that must exercise real routing — the real
  /// `RoutingMenuClassifier` degrading to a real `HeuristicMenuClassifier`
  /// over a faked remote engine and a faked `Connectivity`, rather than a
  /// classifier scripted with the finished answer — sets this instead
  /// (see `offline_analysis_flow_test.dart`,
  /// `consent_withheld_flow_test.dart` and
  /// `backend_unreachable_analysis_flow_test.dart`).
  MenuClassifier? classifierOverride;

  /// When set, [dependencies] wires this in place of [repository] — for a
  /// flow that must run the real `CachedMenuRepository` over a real
  /// platform adapter and a scripted HTTP client (see [wireBackendBuild]),
  /// rather than a repository scripted with the finished menu.
  MenuRepository? repositoryOverride;

  /// When set, [dependencies] wires this in place of [scannedClassifier]
  /// — for a scan flow that must run the real scan path over a scripted
  /// `/v1/scan` ([wireScanServer], issue #84), the same way
  /// [classifierOverride] does for the text path.
  ScannedMenuClassifier? scannedClassifierOverride;

  /// When set, [dependencies] wires this in place of [pagePicker].
  PagePicker? pagePickerOverride;

  /// Follows a scan's better reading (issue #568); [wireScanServer] sets
  /// the real client over its server. Sends nothing by default.
  ScanImprovementClient scanImprovementClient = const NoScanImprovementClient();

  /// When set, [dependencies] wires this as the Scan tab's budget — for a
  /// flow that runs the real PDF shrinker (D35) — in place of the default,
  /// which shrinks nothing.
  ScanBudget? scanBudgetOverride;

  /// The restaurants on the map (issue #653): none by default, as in a
  /// build with no backend, so the map shows its no-restaurants card and
  /// its link to Explore. A map flow sets a [FlowFakeRestaurantMapService].
  RestaurantMapService restaurantMapService = const NoRestaurantMapService();

  /// The contributor sign-in (architecture.md D50); none by default, as in
  /// a build with no Firebase project.
  AuthService authService = const UnavailableAuthService();

  /// The contributor profile's client (D50); none by default.
  AccountClient accountClient = const NoAccountClient();

  /// Whether the device remembers a session (D50); nothing by default.
  AccountHintStore accountHints = const NoAccountHintStore();

  /// A signed-in diner's suggestions (issue #662); none by default, as in
  /// a build with no backend.
  SuggestionClient suggestionClient = const NoSuggestionClient();

  /// When set, [dependencies] wires this in place of [menuStoreClient], for
  /// a flow that runs the real client over a scripted backend.
  MenuStoreClient? menuStoreOverride;

  /// "Report this restaurant" (issue #660); none by default, as in a build
  /// with no backend.
  ReportClient reportClient = const NoReportClient();

  /// The owner's review queue (issue #660); none by default.
  ModerationClient moderationClient = const NoModerationClient();

  /// The map's tiles (D48): none by default, so the map reads whole areas
  /// from [restaurantMapService]. A tiles flow sets a scripted service.
  MapTileService mapTileService = const NoMapTileService();

  /// The restaurants saved with the web app (D72): none by default.
  MapTileService mapFileTiles = const NoMapTileService();

  /// The search by name over the whole map (D101): none by default, so the
  /// field only filters what the map shows.
  MapNameSearch mapNameSearch = const NoMapNameSearch();

  /// The build's own background tiles (issue #653): none by default, so a
  /// flow's map fetches no tiles. A tile-source flow sets one.
  MapTileSource? mapTiles;

  /// Where the backend says the tiles come from (D63): asks nothing by
  /// default, so [mapTiles] stays.
  MapTileConfigClient mapTileConfig = const NoMapTileConfigClient();

  /// The last tile source the backend named, kept on the device (D63);
  /// nothing kept by default.
  MapTileSourceStore mapTileSourceStore = const NoMapTileSourceStore();

  /// Whether the app is told it has a Komeet backend (issues #330,
  /// #331). False by default, the no-backend build's value — in which the
  /// Scan tab reads no photographs (D32): a flow that picks pages sets it,
  /// as [wireScanServer] and [wireBackendBuild] do.
  bool backendConfigured = false;

  /// The company the build names as the one that receives photographs of
  /// menus (D107): none by default. [wireScanServer] sets it.
  String? photosProvider;

  /// How the app takes a tip (issue #676): null by default, a build that
  /// takes none. A Support flow sets one over [FlowFakeTipStore].
  TipJar? tipJar;

  /// Whether the app sells Komeet Premium (issue #664): a build that
  /// sells nothing by default, so nothing is gated. A Premium flow sets the
  /// app's own `PreviewEntitlement`, which charges nothing.
  Entitlement entitlement = const NullEntitlement();

  /// Where the unasked paywall's milestones and the reminders are kept
  /// (D53): in memory, empty, so nothing opens unasked unless seeded.
  MemoryPaywallHistoryStore paywallHistory = MemoryPaywallHistoryStore();

  /// Whether the build offers the dietary preferences (D64): false by
  /// default, as in every build until the menu and the map follow them.
  bool dietPreferencesEnabled = false;

  /// What each dish of a menu holds (D64); none by default.
  MenuFactsService menuFacts = const NoMenuFactsService();

  /// "I ordered this and it worked", as a count (issue #656): none by
  /// default, a build with no backend, so no menu shows a count or the
  /// share switch. A confirmation flow sets the real client over a
  /// scripted backend.
  DishConfirmationClient dishConfirmations = const NoDishConfirmationClient();

  /// The history sync (D104); null by default, as in every build that does
  /// not offer it. Its stores then stand in for [myPlaces] and [notesStore],
  /// as in `di.dart`.
  HistorySync? historySync;

  /// The contact form (D102): none by default. The contact flow sets the
  /// app's own client over a scripted database.
  ContactClient contactClient = const NoContactClient();

  /// The dependency set to hand to the app widget.
  AppDependencies get dependencies => AppDependencies(
    menuRepository: repositoryOverride ?? repository,
    backendConfigured: backendConfigured,
    menuClassifier: classifierOverride ?? classifier,
    settingsStore: settingsStore,
    notesStore: historySync?.notes ?? notesStore,
    clock: clock,
    logger: logger,
    connectivity: connectivity,
    externalLinkOpener: externalLinkOpener,
    menuSharer: menuSharer,
    locationService: locationService,
    scannedMenuClassifier: scannedClassifierOverride ?? scannedClassifier,
    pagePicker: pagePickerOverride ?? pagePicker,
    qrScanner: qrScanner,
    scannedPages: scannedPages,
    visitHistory: visitHistory,
    menuStoreClient: menuStoreOverride ?? menuStoreClient,
    reportClient: reportClient,
    moderationClient: moderationClient,
    placeSearchService: placeSearchService,
    restaurantSearchService: restaurantSearchService,
    scanImprovementClient: scanImprovementClient,
    myPlaces: historySync?.places ?? myPlaces,
    historySync: historySync,
    restaurantMapService: restaurantMapService,
    authService: authService,
    accountClient: accountClient,
    accountHints: accountHints,
    mapTileService: mapTileService,
    mapFileTiles: mapFileTiles,
    mapNameSearch: mapNameSearch,
    mapTiles: mapTiles,
    mapTileConfig: mapTileConfig,
    mapTileSourceStore: mapTileSourceStore,
    scanBudget:
        scanBudgetOverride ?? const ScanBudget(downscaler: NoImageDownscaler()),
    tipJar: tipJar,
    entitlement: entitlement,
    paywallHistory: paywallHistory,
    dishConfirmations: dishConfirmations,
    suggestionClient: suggestionClient,
    dietPreferencesEnabled: dietPreferencesEnabled,
    menuFacts: menuFacts,
    photosProvider: photosProvider,
    contactClient: contactClient,
    operatorName: 'Example Person',
  );
}

/// An [InstallIdStore] answering one fixed, well-formed id — mirrors
/// `test/fakes`' `FakeInstallIdStore`, duplicated here for the reason this
/// file's own top doc comment gives.
final class FlowFakeInstallIdStore implements InstallIdStore {
  /// The id every call answers: 32 lowercase hex characters, the shape
  /// the backend accepts.
  static const String fixedId = '0123456789abcdef0123456789abcdef';

  @override
  Future<String> id() async => fixedId;
}

/// A [MenuCache] that remembers nothing, so a real `CachedMenuRepository`
/// built over it goes to its adapter on every open.
final class FlowForgetfulMenuCache implements MenuCache {
  @override
  Future<CachedMenu?> read(VenueRef ref) async => null;

  @override
  Future<void> write(CachedMenu entry) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<int> size() async => 0;

  @override
  Future<List<CachedMenuEntry>> entries() async => const <CachedMenuEntry>[];

  @override
  Future<int> count() async => 0;

  @override
  Future<void> remove(VenueRef ref) async {}

  @override
  Future<void> pin(VenueRef ref, {bool pinned = true}) async {}

  @override
  Future<bool> isPinned(VenueRef ref) async => false;
}

/// A [MenuRepository] that answers from a scripted map.
final class FlowFakeMenuRepository implements MenuRepository {
  final Map<String, MenuFetchResult> _stubs = <String, MenuFetchResult>{};
  final Map<String, CachedMenu> _cached = <String, CachedMenu>{};
  final Set<String> _pins = <String>{};

  /// When set, [load] waits on it before answering a platform or website
  /// reference, so a flow can look at the menu screen while it waits.
  Future<void>? gate;

  /// Scripts [load] to answer [result] for [ref].
  void stub(VenueRef ref, MenuFetchResult result) {
    _stubs[ref.cacheKey] = result;
  }

  /// Seeds the entry [cached] reads back, so a flow can start with an
  /// analysis already saved beside its menu (issue #57).
  void seedCache(CachedMenu entry) {
    _cached[entry.menu.venueRef.cacheKey] = entry;
  }

  @override
  Future<MenuFetchResult> load(
    VenueRef ref, {
    bool forceRefresh = false,
  }) async {
    // A pasted menu is answered from the cache alone, as the real
    // repository does (architecture.md D18).
    if (ref.source == MenuSource.scan) {
      final scanned = _cached[ref.cacheKey];
      return scanned == null
          ? const MenuFetchFailed(reason: MenuFetchFailureReason.scanNotSaved)
          : MenuFetched(menu: scanned.menu, fromCache: true);
    }
    final pending = gate;
    if (pending != null) await pending;
    final stubbed = _stubs[ref.cacheKey];
    if (stubbed == null) {
      return const MenuFetchFailed(
        reason: MenuFetchFailureReason.unsupportedSource,
      );
    }
    // Mirrors CachedMenuRepository.load: a successful fetch is cached, so
    // a flow test that opens a venue and then visits Saved
    // (`saved_tab_flow_test.dart`) finds it there exactly as it would over
    // the real repository — a plain `MenuFetched` stub is enough; nothing
    // has to call `saveAnalysis` first just to seed the list. And, as the
    // real repository does (architecture.md §6.4), an analysis already
    // cached for the same dish text survives the refetch, so a flow that
    // seeds one sees it reused rather
    // than silently dropped.
    if (stubbed case MenuFetched(menu: final fetched)) {
      final previous = _cached[ref.cacheKey];
      final sameMenu =
          previous != null &&
          TextNormaliser.menuFingerprint(previous.menu) ==
              TextNormaliser.menuFingerprint(fetched);
      _cached[ref.cacheKey] = CachedMenu(
        menu: fetched,
        analysis: sameMenu ? previous.analysis : null,
      );
    }
    return stubbed;
  }

  @override
  Future<void> keepRead(MenuFetched read) async {
    _cached[read.menu.venueRef.cacheKey] = CachedMenu(
      menu: read.menu,
      analysis: read.analysis,
    );
  }

  @override
  Future<void> store(Menu menu) async {
    _cached[menu.venueRef.cacheKey] = CachedMenu(
      menu: menu,
      analysis: _cached[menu.venueRef.cacheKey]?.analysis,
    );
  }

  @override
  Future<CachedMenu?> cached(VenueRef ref) async => _cached[ref.cacheKey];

  @override
  Future<void> saveAnalysis(VenueRef ref, MenuAnalysis analysis) async {
    final entry = _cached[ref.cacheKey];
    if (entry != null) {
      _cached[ref.cacheKey] = CachedMenu(menu: entry.menu, analysis: analysis);
    }
  }

  @override
  Future<void> clearCache() async => _cached.clear();

  @override
  Future<List<CachedMenuEntry>> savedMenus() async => [
    for (final entry in _cached.values)
      CachedMenuEntry.summarise(
        entry,
        pinned: _pins.contains(entry.menu.venueRef.cacheKey),
      ),
  ];

  @override
  Future<int> cachedMenuCount() async => _cached.length;

  @override
  Future<void> remove(VenueRef ref) async {
    _cached.remove(ref.cacheKey);
    _pins.remove(ref.cacheKey);
  }

  @override
  Future<void> restore(CachedMenu entry, {bool pinned = false}) async {
    final key = entry.menu.venueRef.cacheKey;
    _cached[key] = entry;
    if (pinned) {
      _pins.add(key);
    } else {
      _pins.remove(key);
    }
  }

  @override
  Future<void> pin(VenueRef ref, {bool pinned = true}) async {
    if (!pinned) {
      _pins.remove(ref.cacheKey);
    } else if (_cached.containsKey(ref.cacheKey)) {
      _pins.add(ref.cacheKey);
    }
  }
}

/// A [MenuClassifier] that returns whatever was scripted, or an all-green
/// analysis derived from the menu it is given.
final class FlowFakeMenuClassifier implements MenuClassifier {
  MenuAnalysis? _scripted;

  /// Every menu this classifier was asked about, in order.
  final List<Menu> calls = <Menu>[];

  /// The options each call in [calls] carried, in the same order.
  final List<ClassificationOptions> optionCalls = <ClassificationOptions>[];

  /// Scripts [classify] to return [analysis] for every later call, and
  /// forgets the calls recorded so far, so a test can script mid-journey and
  /// then assert on what the app asked for afterwards.
  void respondWith(MenuAnalysis analysis) {
    _scripted = analysis;
    calls.clear();
    optionCalls.clear();
  }

  @override
  Future<MenuAnalysis> classify(
    Menu menu, {
    ClassificationOptions options = const ClassificationOptions(),
  }) async {
    calls.add(menu);
    optionCalls.add(options);
    final scripted = _scripted;
    if (scripted != null) return scripted;
    return MenuAnalysed(
      dishes: <AnalysedDish>[
        for (final dish in menu.allDishes)
          AnalysedDish(
            dishId: dish.id,
            name: dish.name,
            verdict: DishVerdict.orderAsIs,
            why: 'Nothing starchy turned up in this dish.',
          ),
      ],
      unclassified: const <String>[],
      engine: const RulesEngine(
        reason: MenuAnalysisFailureReason.notConfigured,
      ),
      analysedAt: DateTime.utc(2026),
      options: options.snapshot,
      schemaVersion: MenuAnalysed.currentSchemaVersion,
    );
  }
}

/// A [Connectivity] whose answer is settable — mirrors `test/fakes`'
/// `FakeConnectivity`, duplicated here for the reason this file's own top
/// doc comment gives.
final class FlowFakeConnectivity implements Connectivity {
  /// Creates a connectivity fake reporting [online].
  new({this.online = true});

  /// Settable so a flow can flip it mid-journey.
  bool online;

  @override
  Future<bool> isOnline() async => online;
}

/// A [SettingsStore] backed by one in-memory value.
final class FlowFakeSettingsStore implements SettingsStore {
  AppSettings? _saved;

  @override
  Future<AppSettings> read() async => _saved ?? const AppSettings();

  @override
  Future<bool> hasSaved() async => _saved != null;

  @override
  Future<void> write(AppSettings settings) async => _saved = settings;

  @override
  Future<AppSettings> update(
    AppSettings Function(AppSettings latest) change,
  ) async => _saved = change(_saved ?? const AppSettings());
}

/// A [Clock] fixed at a constant, so no flow test reads wall time.
final class FlowFakeClock implements Clock {
  @override
  DateTime now() => DateTime.utc(2026);
}

/// An [AppLogger] that records what it was told.
final class FlowFakeAppLogger implements AppLogger {
  /// Messages passed to [info].
  final List<String> infos = <String>[];

  /// Messages passed to [warn].
  final List<String> warnings = <String>[];

  @override
  void info(String message) => infos.add(message);

  @override
  void warn(String message, {Object? error}) => warnings.add(message);
}

/// An [ExternalLinkOpener] that records every call and never touches a
/// real platform channel (issue #53).
final class FlowFakeExternalLinkOpener implements ExternalLinkOpener {
  /// Every URI [open] was called with, in call order.
  final List<Uri> openCalls = <Uri>[];

  @override
  Future<bool> open(Uri uri) async {
    openCalls.add(uri);
    return true;
  }
}

/// A [MenuSharer] that records every call and never touches a real
/// platform channel (issue #54).
final class FlowFakeMenuSharer implements MenuSharer {
  /// Every call [shareText] received, in call order.
  final List<({String text, String? subject})> shareCalls =
      <({String text, String? subject})>[];

  @override
  Future<ShareOutcome> shareText(String text, {String? subject}) async {
    shareCalls.add((text: text, subject: subject));
    return ShareOutcome.shared;
  }
}

/// A [LocationService] whose answer is settable — mirrors `test/fakes`'
/// `FakeLocationService`, duplicated here for the reason this file's own
/// top doc comment gives.
final class FlowFakeLocationService implements LocationService {
  /// Creates a location fake reporting [result].
  new({
    this.result = const LocationFound(
      latitude: 32.0809,
      longitude: 34.7806,
      accuracyMetres: 20,
    ),
  });

  /// Settable so a flow can steer it mid-journey.
  LocationResult result;

  /// When set, [current] waits for it before answering, so a flow can
  /// hold the "Finding your location…" wait open (issue #450).
  Future<void>? gate;

  @override
  Future<LocationResult> current() async {
    final pending = gate;
    if (pending != null) await pending;
    return result;
  }

  @override
  Future<bool> openSettings({required bool servicesOff}) async => true;
}

/// A [NotesStore] backed by an in-memory map, keyed by [VenueRef.cacheKey]
/// then dish id — persists for the lifetime of one flow test the same way
/// `PrefsNotesStore` persists across a real app session.
final class FlowFakeNotesStore implements NotesStore {
  final Map<String, Map<String, String>> _notes =
      <String, Map<String, String>>{};

  @override
  Future<String?> read(VenueRef ref, String dishId) async =>
      _notes[ref.cacheKey]?[dishId];

  @override
  Future<void> write(VenueRef ref, String dishId, String note) async {
    (_notes[ref.cacheKey] ??= <String, String>{})[dishId] = note;
  }

  @override
  Future<void> delete(VenueRef ref, String dishId) async {
    _notes[ref.cacheKey]?.remove(dishId);
  }

  @override
  Future<Map<String, String>> readAll(VenueRef ref) async =>
      Map<String, String>.from(
        _notes[ref.cacheKey] ?? const <String, String>{},
      );

  @override
  Future<Map<VenueRef, Map<String, String>>> entries() async =>
      <VenueRef, Map<String, String>>{
        for (final MapEntry(key: cacheKey, value: notes) in _notes.entries)
          if (notes.isNotEmpty)
            VenueRef(
              source: MenuSource.tryParse(cacheKey.split('/').first)!,
              platformId: cacheKey.substring(cacheKey.indexOf('/') + 1),
            ): Map<String, String>.of(
              notes,
            ),
      };
}

/// A [MyPlacesStore] backed by an in-memory map (issue #655) — mirrors
/// `test/fakes`' `FakeMyPlacesStore`, duplicated here for the reason this
/// file's own top doc comment gives.
final class FlowFakeMyPlacesStore implements MyPlacesStore {
  final Map<String, PlaceMemory> _memories = <String, PlaceMemory>{};

  @override
  Future<PlaceMemory?> read(VenueRef ref) async => _memories[ref.cacheKey];

  @override
  Future<List<PlaceMemory>> entries() async =>
      List<PlaceMemory>.of(_memories.values);

  @override
  Future<void> write(PlaceMemory memory) async {
    if (memory.isEmpty) {
      _memories.remove(memory.ref.cacheKey);
    } else {
      _memories[memory.ref.cacheKey] = memory;
    }
  }

  @override
  Future<void> update(
    VenueRef ref,
    PlaceMemory Function(PlaceMemory memory) change,
  ) => write(change(_memories[ref.cacheKey] ?? PlaceMemory(ref: ref)));

  @override
  Future<void> clear() async => _memories.clear();
}

/// A [VisitHistoryStore] backed by an in-memory map — mirrors `test/fakes`'
/// `FakeVisitHistoryStore`, duplicated here for the reason this file's own
/// top doc comment gives. Every visit is stamped with [FlowFakeClock]'s
/// fixed time.
final class FlowFakeVisitHistoryStore implements VisitHistoryStore {
  final Map<String, VisitEntry> _entries = <String, VisitEntry>{};

  /// Puts [entry] in the history as if it had been recorded.
  void seed(VisitEntry entry) => _entries[entry.ref.cacheKey] = entry;

  @override
  Future<VisitEntry?> read(VenueRef ref) async => _entries[ref.cacheKey];

  @override
  Future<List<VisitEntry>> entries() async =>
      List<VisitEntry>.of(_entries.values);

  @override
  Future<void> recordVisit(
    VenueRef ref, {
    String? name,
    String? city,
    int? dishCount,
    double? score,
    int? greenCount,
    int? yellowCount,
    int? redCount,
  }) async {
    final now = FlowFakeClock().now();
    final existing = _entries[ref.cacheKey];
    _entries[ref.cacheKey] = VisitEntry(
      ref: ref,
      name: name ?? existing?.name,
      city: city ?? existing?.city,
      firstOpenedAt: existing?.firstOpenedAt ?? now,
      lastOpenedAt: now,
      // The real stores' rule: within the window, the same visit (#591).
      openCount: openCountAfter(existing, now),
      dishCount: dishCount ?? existing?.dishCount,
      score: score ?? existing?.score,
      greenCount: greenCount ?? existing?.greenCount,
      yellowCount: yellowCount ?? existing?.yellowCount,
      redCount: redCount ?? existing?.redCount,
      place: existing?.place,
      placeShared: existing?.placeShared ?? false,
    );
  }

  @override
  Future<void> rename(
    VenueRef ref, {
    required String? name,
    required String? city,
  }) async {
    final existing = _entries[ref.cacheKey];
    if (existing == null) return;
    _entries[ref.cacheKey] = VisitEntry(
      ref: existing.ref,
      name: name,
      city: city,
      firstOpenedAt: existing.firstOpenedAt,
      lastOpenedAt: existing.lastOpenedAt,
      openCount: existing.openCount,
      dishCount: existing.dishCount,
      score: existing.score,
      greenCount: existing.greenCount,
      yellowCount: existing.yellowCount,
      redCount: existing.redCount,
      place: existing.place,
      placeShared: existing.placeShared,
    );
  }

  @override
  Future<void> setPlace(
    VenueRef ref,
    RestaurantPlace place, {
    required bool shared,
  }) async {
    final existing = _entries[ref.cacheKey];
    if (existing == null) return;
    _entries[ref.cacheKey] = visitPlaced(existing, place, shared: shared);
  }

  @override
  Future<void> remove(VenueRef ref) async {
    _entries.remove(ref.cacheKey);
  }

  @override
  Future<void> restore(VisitEntry entry) async {
    _entries[entry.ref.cacheKey] = entry;
  }

  @override
  Future<void> clear() async {
    _entries.clear();
  }
}

/// A [MenuStoreClient] that records every upload and accepts it — mirrors
/// `test/fakes`' `FakeMenuStoreClient`, duplicated here for the reason this
/// file's own top doc comment gives.
final class FlowFakeMenuStoreClient implements MenuStoreClient {
  /// Every upload the app sent, in call order.
  final List<MenuUpload> uploads = <MenuUpload>[];

  @override
  bool get isConfigured => true;

  /// What every lookup answers (issue #651): nothing stored until a flow
  /// sets it.
  StoredMenuLookup lookupResult = const StoredMenuAbsent();

  /// What every upload answers: stored as new until a flow sets it (a
  /// replacement waiting for review, or no one signed in; D62).
  MenuStoreResult result = const MenuStored(created: true);

  @override
  Future<MenuStoreResult> upload(MenuUpload upload) async {
    uploads.add(upload);
    return result;
  }

  @override
  Future<StoredMenuLookup> lookup(
    MenuSource source,
    RestaurantPlace place,
  ) async => lookupResult;
}

/// A [PlaceSearchService] answering one settable [result] and recording
/// every query — mirrors `test/fakes`' `FakePlaceSearchService`,
/// duplicated here for the reason this file's own top doc comment gives.
final class FlowFakePlaceSearchService implements PlaceSearchService {
  /// What every search answers; no places until a flow sets it.
  PlaceSearchResult result = const PlacesFound(<StreetPlace>[]);

  /// Every query [search] was asked for, in call order.
  final List<String> calls = <String>[];

  @override
  Future<PlaceSearchResult> search(
    String query, {
    required String language,
  }) async {
    calls.add(query);
    return result;
  }
}

/// A [RestaurantSearchService] answering one settable [result] and
/// recording every query — mirrors `test/fakes`'
/// `FakeRestaurantSearchService`, duplicated here for the reason this
/// file's own top doc comment gives (issue #651).
final class FlowFakeRestaurantSearchService implements RestaurantSearchService {
  /// What every search answers; no places until a flow sets it.
  RestaurantSearchResult result = const RestaurantPlacesFound(
    <RestaurantPlace>[],
  );

  /// Every query [search] was asked for, in call order.
  final List<String> calls = <String>[];

  @override
  Future<RestaurantSearchResult> search(
    String query, {
    required String language,
  }) async {
    calls.add(query);
    return result;
  }
}

/// A [ScannedMenuClassifier] answering one settable [result] and recording
/// every call — mirrors `test/fakes`' `FakeScannedMenuClassifier`,
/// duplicated here for the reason this file's own top doc comment gives.
final class FlowFakeScannedMenuClassifier implements ScannedMenuClassifier {
  /// What every call answers; `notConfigured` — the shipped placeholder's
  /// answer — until a flow sets it.
  ScannedMenuResult result = const ScannedMenuFailed(
    reason: MenuAnalysisFailureReason.notConfigured,
  );

  /// Every scan this classifier was asked about, in order.
  final List<ScannedMenu> calls = <ScannedMenu>[];

  /// The options each call in [calls] carried, in the same order.
  final List<ClassificationOptions> optionCalls = <ClassificationOptions>[];

  @override
  Future<ScannedMenuResult> classify(
    ScannedMenu scan, {
    required ClassificationOptions options,
  }) async {
    calls.add(scan);
    optionCalls.add(options);
    return result;
  }
}

/// A [PagePicker] answering settable lists and counting calls — mirrors
/// `test/fakes`' `FakePagePicker`, duplicated here for the reason this
/// file's own top doc comment gives. Every list starts empty, which reads
/// as a cancelled picker.
final class FlowFakePagePicker implements PagePicker {
  /// What every [takePhoto] answers.
  List<ScannedPage> photos = const <ScannedPage>[];

  /// What every [pickImages] answers.
  List<ScannedPage> images = const <ScannedPage>[];

  /// What every [pickPdf] answers.
  List<ScannedPage> pdf = const <ScannedPage>[];

  /// The name of every method called, in call order.
  final List<String> calls = <String>[];

  @override
  bool get canTakePhoto => true;

  @override
  Future<PagePickResult> takePhoto() async {
    calls.add('takePhoto');
    return PagesPicked(photos);
  }

  @override
  Future<PagePickResult> pickImages() async {
    calls.add('pickImages');
    return PagesPicked(images);
  }

  @override
  Future<PagePickResult> pickPdf() async {
    calls.add('pickPdf');
    return PagesPicked(pdf);
  }
}

/// A [QrScanner] answering one settable payload and counting calls —
/// mirrors `test/fakes`' `FakeQrScanner`, duplicated here for the reason
/// this file's own top doc comment gives. [payload] starts null, which
/// reads as a cancelled camera.
final class FlowFakeQrScanner implements QrScanner {
  /// What every [scan] answers; null is a cancelled or denied camera.
  String? payload;

  /// Whether [isAvailable] answers true, so the Scan tab shows its action.
  bool available = true;

  /// How many times [scan] was called.
  int scanCallCount = 0;

  @override
  bool get isAvailable => available;

  @override
  Future<String?> scan() async {
    scanCallCount++;
    return payload;
  }
}

/// One `POST /v1/scan` the app sent, as [FlowScanServer] read it: the
/// pages in the order sent, the options object, and the company the app says
/// receives the photographs (D107), when it names one.
typedef FlowScanRequest = ({
  List<ScannedPage> pages,
  Map<String, Object?> options,
  String? provider,
});

/// Komeet's backend at [flowBackendUrl] as the Scan tab reaches it
/// (architecture.md D25, D32, D33; issue #84): `POST /v1/scan` answered
/// from a queue, every request recorded. Nothing on the device reads a
/// page, so this is the only reader a scan flow has.
///
/// Answers the replies queued with [enqueueRead], [enqueueMenu],
/// [enqueueFailure] and [enqueueUnreachable] in order, one per request.
/// With the queue empty it answers what a server with no Tesseract answers
/// a scan of photographs (D33, #506): 503 `notConfigured`. Any other route
/// is a 404.
final class FlowScanServer {
  final List<http.Response Function(FlowScanRequest request)> _queue =
      <http.Response Function(FlowScanRequest request)>[];

  /// When set, every scan waits for it, once received, before it is
  /// answered: a slow server.
  Future<void>? gate;

  /// Every scan request, in order.
  final List<FlowScanRequest> requests = <FlowScanRequest>[];

  /// The client the scan path is built over.
  late final http.Client client = MockClient(_answer);

  /// Queues a read of the first [n] of [scannedReplyDishNames] (1 to 4)
  /// as the answer to the next request: the menu [scannedRead] builds,
  /// with its dishes on [pages] as far as the request has pages, and
  /// Keton's verdicts stamped with the request's options.
  void enqueueRead(int n, {List<int?>? pages}) => _queue.add((request) {
    final read = scannedRead(n, pages: pages, pageCount: request.pages.length);
    final options = AnalysisOptionsSnapshot.tryFrom(request.options)!;
    return _json(200, _readBody(read, options));
  });

  /// The `{menu, analysis}` body of [read], stamped with [options].
  static Map<String, Object?> _readBody(
    ({Menu menu, List<AnalysedDish> verdicts}) read,
    AnalysisOptionsSnapshot? options,
  ) => <String, Object?>{
    'menu': read.menu.toJson(),
    'analysis': MenuAnalysed(
      dishes: read.verdicts,
      unclassified: const <String>[],
      engine: FlowBackendNetwork.ketonEngine,
      analysedAt: FlowFakeClock().now(),
      options: options,
      schemaVersion: MenuAnalysed.currentSchemaVersion,
    ).toJson(),
  };

  /// Queues [menu] — read from the pages the way the server's reader
  /// addresses one (D33): `scan/<fingerprint hex>`, each dish with its
  /// page, price 0 — and [verdicts], stamped [engine] (Keton unless told
  /// otherwise) and the request's options, as the answer to the next
  /// request: exactly the `{menu, analysis}` body `POST /v1/scan` returns,
  /// plus [extra]'s optional fields (`tooSmallPages`, issue #565).
  void enqueueMenu(
    Menu menu,
    List<AnalysedDish> verdicts, {
    AnalysisEngine engine = FlowBackendNetwork.ketonEngine,
    Map<String, Object?> extra = const <String, Object?>{},
  }) => _queue.add((request) {
    final options = AnalysisOptionsSnapshot.tryFrom(request.options)!;
    return _json(200, <String, Object?>{
      ...extra,
      'menu': menu.toJson(),
      'analysis': MenuAnalysed(
        dishes: verdicts,
        unclassified: const <String>[],
        engine: engine,
        analysedAt: FlowFakeClock().now(),
        options: options,
        schemaVersion: MenuAnalysed.currentSchemaVersion,
      ).toJson(),
    });
  });

  /// Queues a dropped connection as the answer to the next request: the
  /// `ClientException` a server that cannot be reached produces.
  void enqueueUnreachable() =>
      _queue.add((_) => throw http.ClientException('connection refused'));

  /// Queues an error body naming [reason], with [status] and any [extra]
  /// fields (a 422 `tooSmall`'s pages, #588), as the answer to the next
  /// request.
  void enqueueFailure(
    String reason,
    int status, {
    Map<String, Object?> extra = const <String, Object?>{},
  }) => _queue.add(
    (_) => _json(status, <String, Object?>{
      'reason': reason,
      'status_code': status,
      ...extra,
    }),
  );

  Future<http.Response> _answer(http.Request request) async {
    if (request.method != 'POST' || request.url.path != '/v1/scan') {
      return _json(404, <String, Object?>{
        'reason': 'notFound',
        'status_code': 404,
      });
    }
    final body = jsonDecode(request.body) as Map<String, Object?>;
    final sent = (
      pages: <ScannedPage>[
        for (final page
            in (body['pages']! as List<Object?>).cast<Map<String, Object?>>())
          ScannedPage(
            mimeType: page['mimeType']! as String,
            bytes: base64Decode(page['data']! as String),
          ),
      ],
      options: body['options']! as Map<String, Object?>,
      provider: body['provider'] as String?,
    );
    requests.add(sent);
    await gate;
    if (_queue.isEmpty) {
      return _json(503, <String, Object?>{
        'reason': 'notConfigured',
        'status_code': 503,
      });
    }
    return _queue.removeAt(0)(sent);
  }

  static http.Response _json(int status, Map<String, Object?> body) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
}

/// Wires [fakes] with the real scan path of a build compiled with
/// [flowBackendUrl] (D32) over [server]: `di.dart`'s own
/// `scannedClassifierFor` — consent, then [connectivity] (else [fakes]'),
/// then `POST /v1/scan` — and tells the app it has a backend, so the Scan
/// tab offers its pickers.
void wireScanServer(
  FakeAppDependencies fakes,
  FlowScanServer server, {
  Connectivity? connectivity,
  String? photosProvider,
}) {
  fakes
    ..backendConfigured = true
    ..photosProvider = photosProvider
    // The better reading's status route (issue #568), on the same server.
    ..scanImprovementClient = BackendScanImprovementClient(
      client: server.client,
      baseUrl: backendBaseUrl(flowBackendUrl),
    )
    ..scannedClassifierOverride = scannedClassifierFor(
      backendBase: backendBaseUrl(flowBackendUrl),
      client: server.client,
      connectivity: connectivity ?? fakes.connectivity,
      photosProvider: allowedPhotosProvider(
        photosProvider,
        fakes.settingsStore,
      ),
    );
}

/// A valid 1×1 white PNG, for a page a flow "photographs".
final Uint8List whitePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4//8/AAX+Av4N'
  '70a4AAAAAElFTkSuQmCC',
);

/// A valid 1×1 black PNG, so two pages differ and their order is checkable.
final Uint8List blackPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgYGAAAAAEAAH2'
  'FzhVAAAAAElFTkSuQmCC',
);

/// A few bytes that open with the `%PDF-` magic, standing in for a document.
final Uint8List pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4\n%%EOF\n'));

/// The dish names [scannedRead] transcribes, in reading order.
const List<String> scannedReplyDishNames = <String>[
  'Grilled Salmon',
  'Ribeye Steak with Fries',
  'Spaghetti Carbonara',
  'Lamb Chops',
];

/// The menu and verdicts Komeet's server answers for a read of the
/// first [n] of [scannedReplyDishNames] (1 to 4), the way its reader
/// shapes one (D33): ids `v1..vN` under the scanned category, no price,
/// addressed `scan/<fingerprint hex>`; a green, a yellow with its waiter
/// instruction, a red and a green. Each dish is on [pages]`[i]` when
/// given (null for none), else page `i + 1`, and on no page when that is
/// past [pageCount].
({Menu menu, List<AnalysedDish> verdicts}) scannedRead(
  int n, {
  List<int?>? pages,
  int pageCount = 4,
}) {
  assert(n >= 1 && n <= scannedReplyDishNames.length, 'n out of range');
  assert(pages == null || pages.length >= n, 'pages shorter than n');
  const verdicts = <DishVerdict>[
    DishVerdict.orderAsIs,
    DishVerdict.modifiable,
    DishVerdict.nonKeto,
    DishVerdict.orderAsIs,
  ];
  const reasons = <String>[
    'Grilled fish with lemon butter, nothing starchy.',
    'Great protein, but it comes with fries.',
    'Built on wheat pasta, which cannot be made keto.',
    'Plain grilled lamb.',
  ];
  final dishes = <Dish>[
    for (var i = 0; i < n; i++)
      Dish(
        id: 'v${i + 1}',
        name: scannedReplyDishNames[i],
        // Hebrew, so the scan is in a language an engine answers (D40).
        description: 'מנה מהתפריט',
        price: 0,
        options: const <DishOption>[],
        page: switch (pages == null ? i + 1 : pages[i]) {
          final int page when page <= pageCount => page,
          _ => null,
        },
      ),
  ];
  final categories = <MenuCategory>[
    MenuCategory(id: 'scanned', name: 'Scanned menu', dishes: dishes),
  ];
  final fetchedAt = FlowFakeClock().now();
  final provisional = Menu(
    venueRef: const VenueRef(source: MenuSource.scan, platformId: 'pending'),
    currency: 'ILS',
    fetchedAt: fetchedAt,
    categories: categories,
  );
  final fingerprint = TextNormaliser.menuFingerprint(provisional);
  return (
    menu: Menu(
      venueRef: VenueRef(
        source: MenuSource.scan,
        platformId: fingerprint.toRadixString(16).padLeft(8, '0'),
      ),
      currency: 'ILS',
      fetchedAt: fetchedAt,
      categories: categories,
    ),
    verdicts: <AnalysedDish>[
      for (var i = 0; i < n; i++)
        AnalysedDish(
          dishId: dishes[i].id,
          name: dishes[i].name,
          verdict: verdicts[i],
          why: reasons[i],
          modification: verdicts[i] == DishVerdict.modifiable
              ? 'Replace the fries with a green salad.'
              : null,
        ),
    ],
  );
}

/// A [MenuCache] kept in memory for the life of one flow, so a real
/// `CachedMenuRepository` — or two sharing it, as `di.dart` builds them
/// with a backend (issue #331) — behaves as it would over Hive.
final class FlowMemoryMenuCache implements MenuCache {
  final Map<String, CachedMenu> _entries = <String, CachedMenu>{};
  final Set<String> _pins = <String>{};

  @override
  Future<CachedMenu?> read(VenueRef ref) async => _entries[ref.cacheKey];

  @override
  Future<void> write(CachedMenu entry) async {
    _entries[entry.menu.venueRef.cacheKey] = entry;
  }

  @override
  Future<void> clear() async {
    _entries.clear();
    _pins.clear();
  }

  @override
  Future<int> size() async => _entries.length;

  @override
  Future<List<CachedMenuEntry>> entries() async => [
    for (final entry in _entries.values)
      CachedMenuEntry.summarise(
        entry,
        pinned: _pins.contains(entry.menu.venueRef.cacheKey),
      ),
  ];

  @override
  Future<int> count() async => _entries.length;

  @override
  Future<void> remove(VenueRef ref) async {
    _entries.remove(ref.cacheKey);
    _pins.remove(ref.cacheKey);
  }

  @override
  Future<void> pin(VenueRef ref, {bool pinned = true}) async {
    if (!pinned) {
      _pins.remove(ref.cacheKey);
    } else if (_entries.containsKey(ref.cacheKey)) {
      _pins.add(ref.cacheKey);
    }
  }

  @override
  Future<bool> isPinned(VenueRef ref) async => _pins.contains(ref.cacheKey);
}

/// The backend URL [wireBackendBuild] compiles in.
const String flowBackendUrl = 'http://localhost:8000';

/// The host of [flowBackendUrl].
const String flowBackendHost = 'localhost';

/// A scripted network for the D25 flows (issue #331): Komeet's backend
/// at [flowBackendUrl], as one `MockClient` that records every request.
/// Any other host answers 599 and is recorded too, so [strayHosts] shows a
/// request that should never have been made — to Wolt or 10bis, which no
/// device reads since D61, or to a language model's API, which no part of
/// the app calls since D32.
///
/// The backend answers the routes the thin client calls — `POST
/// /v1/website-menu` with [menu] and a model analysis of it under the
/// request's options, and `POST /v1/classify` with a model analysis of the
/// posted menu — the way `backend_plan.md` §3.3 specifies them; anything
/// else, such as the Wolt routes it no longer has (architecture.md D39), is
/// a 404. [backendReachable] false makes it throw the `ClientException` an
/// unreachable server produces.
///
/// The backend's analyses carry [engine] — Keton unless told otherwise, as
/// the server answers since D32 — and, when [analysedDishes] is given,
/// exactly those verdicts; otherwise every dish is order-as-is. Keton's
/// verdicts carry no estimate and kitchen questions as hidden-carb entries
/// (issue #529).
final class FlowBackendNetwork {
  /// Creates a network whose backend reads [menu] from every website.
  new({
    required this.menu,
    this.backendReachable = true,
    this.engine = ketonEngine,
    this.analysedDishes,
  });

  /// The menu the backend's website route reads from every site.
  final Menu menu;

  /// Whether Komeet's backend answers at all.
  bool backendReachable;

  /// The engine every backend analysis is stamped with.
  final AnalysisEngine engine;

  /// The verdicts every backend analysis carries, or null for every dish
  /// of the analysed menu placed order-as-is.
  final List<AnalysedDish>? analysedDishes;

  /// Keton as the server stamps it:
  /// `{"kind": "model", "model": "keton", "version": "0.4"}`.
  static const ModelEngine ketonEngine = ModelEngine(
    model: 'keton',
    version: '0.4',
  );

  /// Every request, in order.
  final List<http.Request> requests = <http.Request>[];

  /// The client the app's services are built over.
  late final http.Client client = MockClient(_answer);

  /// The path of every request to [host], in order.
  List<String> pathsTo(String host) => [
    for (final request in requests)
      if (request.url.host == host) request.url.path,
  ];

  /// Every host a request went to other than [flowBackendHost], the only
  /// one the app is expected to reach: empty unless something asked
  /// another service, such as Wolt or 10bis (D61) or a language model's
  /// API (D32).
  Set<String> get strayHosts => {
    for (final request in requests)
      if (request.url.host != flowBackendHost) request.url.host,
  };

  Future<http.Response> _answer(http.Request request) async {
    requests.add(request);
    final host = request.url.host;
    if (host == flowBackendHost) {
      if (!backendReachable) {
        throw http.ClientException('connection refused', request.url);
      }
      return _backend(request);
    }
    return http.Response('unexpected host', 599);
  }

  http.Response _backend(http.Request request) {
    final path = request.url.path;
    if (request.method == 'POST' && path == '/v1/classify') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      final posted = Menu.tryFrom(body['menu']! as Map<String, Object?>)!;
      final options = AnalysisOptionsSnapshot.tryFrom(
        body['options']! as Map<String, Object?>,
      )!;
      return _json(<String, Object?>{
        'analysis': _analysisOf(posted, options).toJson(),
      });
    }
    if (request.method == 'POST' && path == '/v1/website-menu') {
      // The site's menu, read on the server, with its analysis under the
      // posted options (issue #547): `{menu, analysis}`.
      final body = jsonDecode(request.body) as Map<String, Object?>;
      final options = AnalysisOptionsSnapshot.tryFrom(
        body['options']! as Map<String, Object?>,
      )!;
      return _json(<String, Object?>{
        'menu': menu.toJson(),
        'analysis': _analysisOf(menu, options).toJson(),
      });
    }
    return http.Response(
      jsonEncode(<String, Object?>{'reason': 'notFound', 'status_code': 404}),
      404,
    );
  }

  /// The server's analysis of [of] under [options], stamped [engine]: the
  /// [analysedDishes] when given, else every dish placed order-as-is.
  MenuAnalysed _analysisOf(Menu of, AnalysisOptionsSnapshot options) =>
      MenuAnalysed(
        dishes:
            analysedDishes ??
            [
              for (final dish in of.allDishes)
                AnalysedDish(
                  dishId: dish.id,
                  name: dish.name,
                  verdict: DishVerdict.orderAsIs,
                  why: 'Protein and fat, no starch.',
                ),
            ],
        unclassified: const <String>[],
        engine: engine,
        analysedAt: FlowFakeClock().now(),
        options: options,
        schemaVersion: MenuAnalysed.currentSchemaVersion,
      );

  static http.Response _json(Map<String, Object?> body) => http.Response(
    jsonEncode(body),
    200,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

/// The [StatusBadge] on the dish card showing [dishName] (issues #546,
/// #547), wherever the card sits in the lazy list.
Finder verdictBadgeOf(String dishName) => find.descendant(
  of: find.widgetWithText(DishCard, dishName, skipOffstage: false),
  matching: find.byType(StatusBadge, skipOffstage: false),
);

/// Asserts the menu screen names [engine] the way `EngineChip` renders a
/// model engine (issues #528, #546, #547): one chip holding its display
/// name and its version, announced with [l10n]'s model label, and no AI
/// or Rules chip and no rules banner text beside it.
void expectModelEngineChip(AppLocalizations l10n, ModelEngine engine) {
  final chip = find.byType(EngineChip);
  expect(chip, findsOneWidget);
  expect(
    find.descendant(of: chip, matching: find.text(engine.displayName)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: chip, matching: find.text(' ${engine.version}')),
    findsOneWidget,
  );
  final label = l10n.engineChipModelSemanticLabel(
    engine.displayName,
    engine.version,
  );
  expect(
    find.descendant(
      of: chip,
      matching: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == label,
      ),
    ),
    findsOneWidget,
  );
  expect(find.text(l10n.engineChipRules), findsNothing);
  expect(
    find.descendant(
      of: find.byType(RulesReasonBanner),
      matching: find.byType(Text),
    ),
    findsNothing,
  );
}

/// The adapters `di.dart` registers for Wolt and 10bis (architecture.md
/// D61): no device reads either platform, so each answers
/// `platformNotRead` at once and sends nothing.
const List<PlatformMenuAdapter> flowUnreadPlatformAdapters =
    <PlatformMenuAdapter>[
      UnreadPlatformAdapter(MenuSource.wolt),
      UnreadPlatformAdapter(MenuSource.tenbis),
    ];

/// Wires [fakes] with the menu repository a Wolt or 10bis link meets in
/// every build (D61): a real `CachedMenuRepository` over
/// [flowUnreadPlatformAdapters] and [cache] (an empty in-memory one by
/// default), so a flow proves the production answer rather than one
/// scripted into a fake repository. A flow seeds [cache] with a menu this
/// device read before D61 to open it again.
void wireUnreadPlatforms(FakeAppDependencies fakes, {MenuCache? cache}) {
  fakes.repositoryOverride = CachedMenuRepository(
    adapters: flowUnreadPlatformAdapters,
    cache: cache ?? FlowMemoryMenuCache(),
    clock: fakes.clock,
  );
}

/// Wires [fakes] the way `di.dart` wires a build compiled with
/// [backendUrl] (architecture.md D25, D39, D61, D73; issue #331), over
/// [client]: a real `CachedMenuRepository` over [flowUnreadPlatformAdapters]
/// and the [BackendMenuAdapter], the only reader of a restaurant's website;
/// and [menuClassifierFor], the backend's classify route in front of the
/// real rule engine (D32). An empty [backendUrl] is a build with no
/// backend. Nothing fetches Wolt or 10bis (D39, D61).
void wireBackendBuild(
  FakeAppDependencies fakes,
  http.Client client, {
  String backendUrl = flowBackendUrl,
}) {
  final base = backendBaseUrl(backendUrl);
  fakes
    ..backendConfigured = base != null
    ..repositoryOverride = CachedMenuRepository(
      adapters: <PlatformMenuAdapter>[
        ...flowUnreadPlatformAdapters,
        BackendMenuAdapter(
          client: client,
          baseUrl: base,
          readOptions: () async => ClassificationOptions.fromSettings(
            await fakes.settingsStore.read(),
          ),
          timeout: backendMenuTimeout,
          connectivity: fakes.connectivity,
        ),
      ],
      cache: FlowMemoryMenuCache(),
      clock: fakes.clock,
    )
    ..classifierOverride = menuClassifierFor(
      backendBase: base,
      client: client,
      heuristic: HeuristicMenuClassifier(clock: fakes.clock),
      connectivity: fakes.connectivity,
    );
}

/// A [RestaurantMapService] answering from a fixed list (issue #653): every
/// area gets the [restaurants] inside it, in one page, and a read gets the
/// [details] entry for its reference, else `notFound`.
final class FlowFakeRestaurantMapService implements RestaurantMapService {
  /// Creates the service over [restaurants] and [details].
  new({required this.restaurants, this.details = const {}});

  /// Every restaurant the store holds.
  final List<Restaurant> restaurants;

  /// What a read answers, by reference.
  final Map<VenueRef, RestaurantDetail> details;

  /// Every area asked for, in order.
  final List<MapArea> areas = <MapArea>[];

  /// Every reference read, in order.
  final List<VenueRef> reads = <VenueRef>[];

  @override
  bool get isConfigured => true;

  @override
  Future<RestaurantsResult> inArea(
    MapArea area, {
    int limit = restaurantsPageLimit,
    int offset = 0,
  }) async {
    areas.add(area);
    return RestaurantsFound([
      for (final restaurant in restaurants)
        if (area.contains(restaurant.latitude, restaurant.longitude))
          restaurant,
    ]);
  }

  @override
  Future<RestaurantResult> read(VenueRef ref) async {
    reads.add(ref);
    final detail = details[ref];
    return detail == null
        ? const RestaurantMapFailed(RestaurantMapFailureReason.notFound)
        : RestaurantRead(detail);
  }
}

/// A [TipStore] answering [result] for every tip, at the store prices in
/// [catalogue] (issue #676) — mirrors `test/fakes`' `FakeTipStore`,
/// duplicated here for the reason this file's own top doc comment gives.
final class FlowFakeTipStore implements TipStore {
  /// What [load] answers.
  TipCatalogue catalogue = const TipCatalogue(
    available: true,
    prices: {
      TipSize.small: '₪5.90',
      TipSize.medium: '₪10.90',
      TipSize.large: '₪20.90',
    },
  );

  /// What [tip] answers.
  TipResult result = const TipPurchased();

  /// Every size [tip] was asked for, in call order.
  final List<TipSize> tipCalls = <TipSize>[];

  @override
  void listen() {}

  @override
  Future<TipCatalogue> load() async => catalogue;

  @override
  Future<TipResult> tip(TipSize size) async {
    tipCalls.add(size);
    return result;
  }
}
