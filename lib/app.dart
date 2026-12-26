// This SDK's material.dart exports its own MenuController (a menu-anchor
// widget), which collides with ours in state/. Hiding it keeps the import
// unprefixed everywhere else.
import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/contact_screen.dart';
import 'package:ketoclub/screens/diet_first_run_gate.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/screens/drinks_guide_screen.dart';
import 'package:ketoclub/screens/legal_screen.dart';
import 'package:ketoclub/screens/licences_screen.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/screens/moderation_screen.dart';
import 'package:ketoclub/screens/my_suggestions_screen.dart';
import 'package:ketoclub/screens/not_found_screen.dart';
import 'package:ketoclub/screens/paywall_screen.dart';
import 'package:ketoclub/screens/restaurant_screen.dart';
import 'package:ketoclub/screens/saved_screen.dart';
import 'package:ketoclub/screens/scan_screen.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/screens/support_screen.dart';
import 'package:ketoclub/screens/venue_search_screen.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/state/app_dependencies.dart';
import 'package:ketoclub/state/contact_controller.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/dish_confirmation_controller.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/state/locale_controller.dart';
import 'package:ketoclub/state/map_tile_source_controller.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/moderation_controller.dart';
import 'package:ketoclub/state/my_places_controller.dart';
import 'package:ketoclub/state/name_place_controller.dart';
import 'package:ketoclub/state/place_memory_controller.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/state/restaurant_page_controller.dart';
import 'package:ketoclub/state/saved_controller.dart';
import 'package:ketoclub/state/scan_controller.dart';
import 'package:ketoclub/state/scan_improvement_watcher.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/state/settings_controller.dart';
import 'package:ketoclub/state/support_controller.dart';
import 'package:ketoclub/state/theme_mode_controller.dart';
import 'package:ketoclub/state/venue_search_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:ketoclub/utils/premium_gates.dart';
import 'package:ketoclub/utils/restaurant_route.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/app_shell.dart';
import 'package:ketoclub/widgets/browser_history_navigator.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/failure_copy.dart';
import 'package:ketoclub/widgets/legal_links.dart';
import 'package:ketoclub/widgets/menu_name_copy.dart';
import 'package:ketoclub/widgets/premium_gate.dart';
import 'package:ketoclub/widgets/premium_prompts.dart';
import 'package:ketoclub/widgets/route_title.dart';
import 'package:provider/provider.dart';

/// The root widget: MaterialApp, theme, routes, localisation
/// (architecture.md §6.6, §12; issues #8, #11).
///
/// Receives its services from the composition root so that tests can pump
/// the whole app with fakes.
///
/// A `StatefulWidget` for exactly one reason: it owns a [LocaleController],
/// a [ThemeModeController], the Map tab's [RestaurantMapController],
/// the Explore page's [VenueSearchController] and the Scan tab's
/// [ScanController] for the lifetime of the
/// app, each created once in `initState` rather than rebuilt on every
/// `build`. The last three live here, not in their routes, so Explore's
/// field, the map's area, filters and search, and a scan and its pages
/// survive a tab switch (issues #233, #653, #932). A
/// `StatelessWidget` has no such hook — `provider`'s `create` runs once per
/// *provider*, but there would be nothing to host that provider above
/// without a place to call `dispose` — so this mirrors why `SettingsScreen`
/// and `MenuScreen` are themselves stateful for their own single
/// post-frame load.
class KetoClubApp extends StatefulWidget {
  /// Creates the app on top of [dependencies].
  const new({required this.dependencies, super.key});

  /// The service interfaces the screens and controllers are built on.
  final AppDependencies dependencies;

  @override
  State<KetoClubApp> createState() => _KetoClubAppState();
}

class _KetoClubAppState extends State<KetoClubApp> {
  late final LocaleController _localeController;
  late final ThemeModeController _themeModeController;
  late final VenueSearchController _venueSearch;
  late final RestaurantMapController _restaurantMap;
  late final ScanController _scan;
  late final MapTileSourceController _mapTileSource;
  late final AccountController _account;
  late final PremiumController _premium;
  late final DietPreferencesController _dietPreferences;
  HistorySyncController? _historySync;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    _localeController = LocaleController(widget.dependencies.settingsStore);
    _themeModeController = ThemeModeController(
      widget.dependencies.settingsStore,
    );
    final dependencies = widget.dependencies;
    // Explore's field and Continue row (D61: it lists no venues); the
    // repository is read for the row's name only, never fetched.
    _venueSearch = VenueSearchController(
      dependencies.settingsStore,
      dependencies.menuRepository,
      visitHistory: dependencies.visitHistory,
    );
    // The map's restaurants, filters and view survive a tab switch, as
    // Explore's search does (issues #233, #653).
    _restaurantMap = RestaurantMapController(
      dependencies.restaurantMapService,
      dependencies.settingsStore,
      dependencies.locationService,
      dependencies.menuRepository,
      tiles: dependencies.mapTileService,
      savedTiles: dependencies.mapFileTiles,
      nameSearch: dependencies.mapNameSearch,
      facts: dependencies.menuFacts,
    );
    // A scan goes on, and its unsent pages stay, while the person looks at
    // another tab (D112). In memory only: they go when the app closes.
    _scan = ScanController(
      classifier: dependencies.scannedMenuClassifier,
      repository: dependencies.menuRepository,
      clock: dependencies.clock,
      settingsStore: dependencies.settingsStore,
      pagesRegistry: dependencies.scannedPages,
      qrScanner: dependencies.qrScanner,
      scanBudget: dependencies.scanBudget,
    );
    // The map's background (D63): the build's own source until the
    // backend names another; asked once, when the map is first drawn.
    _mapTileSource = MapTileSourceController(
      builtIn: dependencies.mapTiles,
      client: dependencies.mapTileConfig,
      store: dependencies.mapTileSourceStore,
    );
    // The contributor account (D50), app-lifetime: one account for every
    // screen, and `requireAccount` reads it from above the navigator. It
    // starts nothing until Settings' account group or a contribution asks.
    _account = AccountController(
      auth: dependencies.authService,
      client: dependencies.accountClient,
      hints: dependencies.accountHints,
    );
    // Komeet Premium (issue #664, D53), app-lifetime: one answer for
    // every gate. It reads the store only when a gate or the paywall asks;
    // in a build that sells nothing it gates nothing.
    _premium = PremiumController(
      dependencies.entitlement,
      history: dependencies.paywallHistory,
      clock: dependencies.clock,
    );
    // The dietary preferences (D64), app-lifetime: one choice for every
    // screen. In a build that does not offer them it stays keto and reads
    // nothing.
    _dietPreferences = DietPreferencesController(
      dependencies.settingsStore,
      dependencies.visitHistory,
      enabled: dependencies.dietPreferencesEnabled,
    );
    // The map judges its restaurants by the same choice, wherever it is
    // changed from.
    _dietPreferences.addListener(
      () => _restaurantMap.judgeBy(_dietPreferences.profiles),
    );
    // The person's history on all their devices (D104), only in a build that
    // offers it. It reads one local record after the first frame, and sends
    // nothing until the person switches it on.
    final sync = dependencies.historySync;
    if (sync != null) {
      final historySync = _historySync = HistorySyncController(
        sync,
        _account,
        onSecondDevice: () => unawaited(
          _premium.noteMilestone(PaywallMilestone.secondDeviceSignIn),
        ),
      );
      _lifecycle = AppLifecycleListener(
        onHide: () => unawaited(historySync.flush()),
      );
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(historySync.start()),
      );
    }
    // Fire-and-forget: the first frame renders in the device locale (and,
    // for appearance, ThemeMode.system) and flips once each resolves
    // (LocaleController's and ThemeModeController's class docs, issue #8,
    // #58).
    unawaited(_localeController.load());
    unawaited(_themeModeController.load());
    unawaited(_dietPreferences.load());
    // A tip an earlier session left unfinished is finished as soon as the
    // store hands it back (issue #676, D51): after the first frame, so
    // building the app performs no plugin I/O.
    final tips = dependencies.tipJar?.channel;
    if (tips is StoreTipChannel) {
      WidgetsBinding.instance.addPostFrameCallback((_) => tips.store.listen());
    }
  }

  @override
  void dispose() {
    _localeController.dispose();
    _themeModeController.dispose();
    _venueSearch.dispose();
    _restaurantMap.dispose();
    _scan.dispose();
    _mapTileSource.dispose();
    _lifecycle?.dispose();
    _historySync?.dispose();
    _account.dispose();
    _premium.dispose();
    _dietPreferences.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ChangeNotifierProvider.value (not `create`) because this state class,
    // not provider, owns each controller's lifecycle — see the class doc.
    // AnimatedBuilder (over Listenable.merge of both controllers) is what
    // actually makes MaterialApp rebuild when the locale or the appearance
    // mode changes; the providers only make the controllers reachable from
    // SettingsScreen, several routes below.
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<LocaleController>.value(
          value: _localeController,
        ),
        ChangeNotifierProvider<ThemeModeController>.value(
          value: _themeModeController,
        ),
        ChangeNotifierProvider<VenueSearchController>.value(
          value: _venueSearch,
        ),
        ChangeNotifierProvider<RestaurantMapController>.value(
          value: _restaurantMap,
        ),
        ChangeNotifierProvider<ScanController>.value(value: _scan),
        ChangeNotifierProvider<MapTileSourceController>.value(
          value: _mapTileSource,
        ),
        ChangeNotifierProvider<AccountController>.value(value: _account),
        ChangeNotifierProvider<PremiumController>.value(value: _premium),
        ChangeNotifierProvider<DietPreferencesController>.value(
          value: _dietPreferences,
        ),
        if (_historySync case final historySync?)
          ChangeNotifierProvider<HistorySyncController>.value(
            value: historySync,
          ),
      ],
      child: AnimatedBuilder(
        animation: Listenable.merge([_localeController, _themeModeController]),
        builder: (context, _) => MaterialApp(
          title: appName,
          onGenerateTitle: (_) => documentTitle(null),
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: _themeModeController.themeMode,
          locale: _localeController.locale,
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            // The SDK's delegate until the material_ui move; see
            // analysis_options.yaml.
            // ignore: deprecated_member_use
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            // The SDK's delegate, as above.
            // ignore: deprecated_member_use
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          // No routes here: a navigator MaterialApp builds keeps one browser
          // entry for the whole app, and Forward has nowhere to go (issue
          // #644, D67). The builder gets no child, and returns ours.
          builder: (context, _) => BrowserHistoryNavigator(
            navigatorKey: widget.dependencies.navigatorKey,
            onGenerateRoute: (settings) =>
                generateRoute(settings, widget.dependencies),
            // A web deep link opens on the map with its own route above it,
            // or a not-found page there when the path is not one of ours
            // (issue #595), never the map alone with no word of why.
            onGenerateInitialRoutes: (initialRoute) =>
                generateInitialRoutes(initialRoute, widget.dependencies),
            onUnknownRoute: notFoundRoute,
          ),
        ),
      ),
    );
  }
}

/// Builds the route for [requested] over [dependencies], or null when the path
/// is not one of ours.
///
/// Routes are parsed from the path rather than passed as arguments so that a
/// web deep link to a venue works (architecture.md §6.6): the menu route is
/// `/venue/{source}/{platformId}`, which is what `VenueSearchScreen` pushes.
/// An unparseable source or an empty id yields null rather than a screen built
/// on a bad reference.
///
/// The four tab-root routes (`/`, `/scan`, `/saved`, `/settings`, issue #11)
/// are each wrapped in [AppShell], which supplies the bottom navigation and
/// highlights the tab that matches. `/venue/{source}/{platformId}` is a
/// pushed detail route and is deliberately left unwrapped, matching the
/// artboards: `.design/Discovery.dc.html` and `.design/Settings.dc.html`
/// carry the nav bar; `.design/MenuDark.dc.html` and
/// `.design/WaiterCard.dc.html` do not.
///
/// Every route but the map, Explore and Scan creates its own controller, so
/// screen state does not outlive the screen and two visits to a venue
/// start clean. Those three are the exceptions (issues #233, #653, #932):
/// `/` reuses the single [RestaurantMapController], `/explore` the single
/// [VenueSearchController] and `/scan` the single [ScanController] that
/// `KetoClubApp` owns and provides above the
/// navigator, so switching tabs and coming back keeps the search, the
/// results, the filters, the view and a scan. That is a longer controller
/// lifetime, not a `Navigator` per tab, which would have to own `/settings` as one of its
/// children and break the direct deep link `generateRoute`'s own tests
/// assert.
///
/// The address is read as [canonicalRoutePath] writes it (issue #635): one
/// trailing slash and the capitals of a page's own address are forgiven,
/// and `/index.html` is the map. A route carries the address the app
/// writes, not the one it was asked for, so the browser shows that one.
///
/// Public and separately tested, because a silently unmatched route would
/// present as a blank screen.
Route<void>? generateRoute(
  RouteSettings requested,
  AppDependencies dependencies,
) {
  final asked = requested.name ?? '/';
  final name = canonicalRoutePath(asked);
  final settings = name == asked
      ? requested
      : RouteSettings(name: name, arguments: requested.arguments);

  if (name == '/' || name.isEmpty) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => _mapPage(dependencies),
    );
  }

  // The dietary preferences (D64), opened from Settings' first card. A
  // page of its own with no navigation bar, as the paywall is: Back and
  // Save both return to Settings. A build that does not offer them has no
  // such page.
  if (name == dietPreferencesRoutePath && dependencies.dietPreferencesEnabled) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => RouteTitle(
        page: AppLocalizations.of(context)!.dietPreferencesTitle,
        child: const DietPreferencesScreen(),
      ),
    );
  }

  // Explore, the first tab before the map (issue #653): a page under the
  // Map tab now, so Back returns to the map.
  if (name == exploreRoutePath) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) {
        final l10n = AppLocalizations.of(context)!;
        return AppShell(
          currentIndex: AppShell.mapIndex,
          pageTitle: l10n.navExplore,
          child: Scaffold(
            // Over the page's own column, wider than the other screens'.
            appBar: ContentAppBar(
              maxWidth: discoveryMaxWidth,
              appBar: AppBar(title: Text(l10n.navExplore)),
            ),
            // The app-lifetime VenueSearchController (issue #233).
            body: VenueSearchScreen(connectivity: dependencies.connectivity),
          ),
        );
      },
    );
  }

  final restaurant = restaurantRefFromPath(name);
  if (restaurant != null) {
    final hint = settings.arguments;
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => ChangeNotifierProvider<RestaurantPageController>(
        create: (_) => RestaurantPageController(
          dependencies.restaurantMapService,
          dependencies.menuRepository,
          dependencies.menuFacts,
        ),
        child: RestaurantScreen(
          ref: restaurant,
          hint: hint is Restaurant && hint.ref == restaurant ? hint : null,
          reportClient: dependencies.reportClient,
          suggestionClient: dependencies.suggestionClient,
        ),
      ),
    );
  }

  if (name == scanRoutePath) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => AppShell(
        currentIndex: AppShell.scanIndex,
        // The app-lifetime ScanController (D112).
        child: ScanScreen(
          pagePicker: dependencies.pagePicker,
          backendConfigured: dependencies.backendConfigured,
          photosProvider: dependencies.photosProvider,
        ),
      ),
    );
  }

  // `/recent` is the tab's name and so the address a person types (issue
  // #624); the route it opens is `/saved`, which the browser then shows.
  if (name == savedRoutePath || name == recentRoutePath) {
    return MaterialPageRoute<void>(
      settings: name == savedRoutePath
          ? settings
          : RouteSettings(name: savedRoutePath, arguments: settings.arguments),
      builder: (_) => AppShell(
        currentIndex: AppShell.savedIndex,
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<SavedController>(
              create: (context) => SavedController(
                dependencies.menuRepository,
                dependencies.visitHistory,
                dependencies.settingsStore,
                dependencies.menuFacts,
                context.read<DietPreferencesController>(),
              ),
            ),
            // The liked restaurants and marked dishes (issue #655).
            ChangeNotifierProvider<MyPlacesController>(
              create: (context) => MyPlacesController(
                dependencies.myPlaces,
                dependencies.visitHistory,
                context.read<HistorySyncController?>()?.received,
              ),
            ),
          ],
          child: PremiumPromptHost(
            linkOpener: dependencies.externalLinkOpener,
            child: const SavedScreen(),
          ),
        ),
      ),
    );
  }

  if (name == settingsRoutePath) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => AppShell(
        currentIndex: AppShell.settingsIndex,
        child: ChangeNotifierProvider<SettingsController>(
          create: (_) => SettingsController(
            dependencies.settingsStore,
            dependencies.menuRepository,
            dependencies.visitHistory,
            dependencies.myPlaces,
          ),
          child: SettingsScreen(
            appInfo: dependencies.appInfo,
            externalLinkOpener: dependencies.externalLinkOpener,
            backendConfigured: dependencies.backendConfigured,
            showSupport: dependencies.tipJar != null,
            showMySuggestions: dependencies.suggestionClient.isConfigured,
            showDietPreferences: dependencies.dietPreferencesEnabled,
            factsProvider: dependencies.factsProvider,
            photosProvider: dependencies.photosProvider,
          ),
        ),
      ),
    );
  }

  // Opened from Settings → About only (issue #676, D51), under the
  // Settings tab as the terms page is. A build that takes no tips has no
  // such page.
  final tipJar = dependencies.tipJar;
  if (name == supportRoutePath && tipJar != null) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => AppShell(
        currentIndex: AppShell.settingsIndex,
        pageTitle: AppLocalizations.of(context)!.supportTitle,
        child: ChangeNotifierProvider<SupportController>(
          create: (_) =>
              SupportController(tipJar, dependencies.externalLinkOpener),
          // The day's unasked paywall stays away once this page has shown
          // (D53); it records nothing about tips.
          child: const PremiumQuietDay(child: SupportScreen()),
        ),
      ),
    );
  }

  // The Komeet Premium paywall (issue #664, D53): opened by a gate, with
  // the gated feature as the route's arguments, or from Settings with none.
  // A page of its own, with no navigation bar, so the tab a gate opened it
  // from stays the one Back returns to. A build that sells no Premium has
  // no such page.
  if (name == premiumRoutePath && dependencies.entitlement.sellsPremium) {
    final reason = settings.arguments;
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => RouteTitle(
        page: AppLocalizations.of(context)!.premiumTitle,
        child: PaywallScreen(
          reason: reason is PremiumFeature ? reason : null,
          milestone: reason is PaywallMilestone ? reason : null,
        ),
      ),
    );
  }

  // The privacy policy and the terms of use (issue #604, D102), under the
  // Settings tab; Back returns to the page the link was on, and a deep link
  // to the map.
  for (final page in LegalPage.values) {
    if (name != page.path) continue;
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => AppShell(
        currentIndex: AppShell.settingsIndex,
        pageTitle: page.title(AppLocalizations.of(context)!),
        child: LegalScreen(page: page, operatorName: dependencies.operatorName),
      ),
    );
  }

  // The contact form (D102): open to anyone, and apart from the server.
  if (name == contactRoutePath) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => AppShell(
        currentIndex: AppShell.settingsIndex,
        pageTitle: AppLocalizations.of(context)!.contactTitle,
        child: ChangeNotifierProvider<ContactController>(
          create: (_) => ContactController(dependencies.contactClient),
          child: const ContactScreen(),
        ),
      ),
    );
  }

  // Opened from Settings → About (issue #611), under the Settings tab as
  // the terms page is.
  if (name == licencesRoutePath) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => AppShell(
        currentIndex: AppShell.settingsIndex,
        pageTitle: AppLocalizations.of(context)!.settingsAboutLicences,
        child: const LicencesScreen(),
      ),
    );
  }

  // The owner's review queue (issue #660), under the Settings tab. Reached
  // by its address, or a long press on About's version; a build with no
  // backend has no such page. Its controller, and the token it holds, go
  // when the page closes.
  final moderationClient = dependencies.moderationClient;
  if (name == moderationRoutePath && moderationClient.isConfigured) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => AppShell(
        currentIndex: AppShell.settingsIndex,
        pageTitle: AppLocalizations.of(context)!.moderationTitle,
        child: ChangeNotifierProvider<ModerationController>(
          create: (context) => ModerationController(
            client: moderationClient,
            onMapChanged: _mapReader(context),
          ),
          child: const ModerationScreen(),
        ),
      ),
    );
  }

  // The person's own suggestions (issue #662), under the Settings tab,
  // reached from the account group once signed in.
  final suggestionClient = dependencies.suggestionClient;
  if (name == mySuggestionsRoutePath && suggestionClient.isConfigured) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => AppShell(
        currentIndex: AppShell.settingsIndex,
        pageTitle: AppLocalizations.of(context)!.mySuggestionsTitle,
        child: MySuggestionsScreen(client: suggestionClient),
      ),
    );
  }

  if (name == drinksRoutePath) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => AppShell(
        currentIndex: AppShell.mapIndex,
        pageTitle: AppLocalizations.of(context)!.drinksGuideTitle,
        child: const DrinksGuideScreen(),
      ),
    );
  }

  final ref = venueRefFromPath(name);
  if (ref != null) {
    // What the opener already knew about the venue (issue #307); null on a
    // deep link.
    final arguments = settings.arguments;
    final hint = arguments is VenueOpenHint ? arguments : null;
    // Named as [venueRoutePath] writes it, whatever form the address came
    // in (issue #635): a website's address read back from the browser is
    // unescaped, and announced to the browser under that name it would be
    // decoded a second time, which a query string does not survive.
    final written = venueRoutePath(ref);
    return MaterialPageRoute<void>(
      settings: written == name
          ? settings
          : RouteSettings(name: written, arguments: arguments),
      builder: (context) => MultiProvider(
        providers: [
          ChangeNotifierProvider<MenuController>(
            create: (context) => MenuController(
              dependencies.menuRepository,
              dependencies.menuClassifier,
              dependencies.settingsStore,
              dependencies.notesStore,
              dependencies.visitHistory,
              dependencies.menuStoreClient,
              dependencies.menuFacts,
              context.read<DietPreferencesController>(),
              _mapReader(context),
            ),
          ),
          // The like, the marked dishes and the usual order (issue #655),
          // on the device, and with the sync on (D104) in the account too.
          ChangeNotifierProvider<PlaceMemoryController>(
            create: (context) => PlaceMemoryController(
              dependencies.myPlaces,
              dependencies.clock,
              syncedChanges: context.read<HistorySyncController?>()?.received,
            ),
          ),
          // How many diners each dish worked for, and the share that adds
          // one (issue #656); reads nothing until the menu is on the map.
          ChangeNotifierProvider<DishConfirmationController>(
            create: (context) => DishConfirmationController(
              dependencies.dishConfirmations,
              dependencies.settingsStore,
            ),
          ),
          // Follows the second pass over this menu's dishes while it is open
          // (D38); disposed with the route, so no timer outlives it.
          ChangeNotifierProvider<ScanImprovementWatcher>(
            create: (context) => ScanImprovementWatcher(
              client: dependencies.scanImprovementClient,
              clock: dependencies.clock,
              settingsStore: dependencies.settingsStore,
              scannedPages: dependencies.scannedPages,
            ),
          ),
        ],
        child: _VenueTitle(
          ref: ref,
          hintName: hint?.name,
          scannedPages: dependencies.scannedPages,
          // Records the milestones a menu reaches (D53); the paywall for
          // them waits for the map or Recent.
          child: PremiumMenuMilestones(
            myPlaces: dependencies.myPlaces,
            child: MenuScreen(
              ref: ref,
              // The Continue row, a Recent row or a map card passes the
              // name and city it already shows (see
              // VenueSearchScreen._openVenue); a deep link carries none.
              hint: hint,
              screenBrightness: dependencies.screenBrightness,
              connectivity: dependencies.connectivity,
              externalLinkOpener: dependencies.externalLinkOpener,
              menuSharer: dependencies.menuSharer,
              scannedPages: dependencies.scannedPages,
              namePlaceServices: _namePlaceServices(dependencies),
              reportClient: dependencies.reportClient,
            ),
          ),
        ),
      ),
    );
  }

  return null;
}

/// The Map tab's page, inside the navigation shell.
Widget _mapPage(AppDependencies dependencies) => AppShell(
  currentIndex: AppShell.mapIndex,
  // No provider here: the screen reads the app-lifetime
  // RestaurantMapController KetoClubApp provides (issue #653).
  // Premium's reminders and milestone paywall (D53) open only here
  // and on Recent, never on a menu or the Waiter Card.
  child: PremiumPromptHost(
    linkOpener: dependencies.externalLinkOpener,
    child: MapScreen(
      tiles: dependencies.mapTiles,
      placeSearchService: dependencies.placeSearchService,
      streetSearchThroughBackend: dependencies.backendConfigured,
      suggestionClient: dependencies.suggestionClient,
    ),
  ),
);

/// The routes the app starts on for [initialRoute] (issue #595): the map,
/// and above it the route [generateRoute] builds for that path, or
/// [notFoundRoute] when it builds none.
///
/// Flutter's default splits a deep link into every prefix of its path and
/// drops the whole link, silently opening the map, when the last prefix is
/// not a route. This keeps the map underneath, so Back still lands there,
/// and says when an address leads nowhere. A query string the path alone
/// would match (`/?utm_source=…`) is read as that path.
///
/// A tab's own address ([isTabRootPath]) opens that tab alone, exactly as
/// a tap on the navigation bar leaves it (issue #628): with the map under
/// it the tab's title row grew a Back arrow it does not have otherwise.
/// Back from it still lands on the map, which `AppShell` sees to (#262).
///
/// The path is read as [canonicalRoutePath] writes it (issue #635), so
/// `/recent/`, `/RECENT` and `/index.html` open what `/recent` and `/` do.
///
/// Started on the map itself, a build that offers dietary preferences asks
/// a fresh install for them first ([DietFirstRunGate], D64). Any other
/// address opens at once: a link is never held up by the question.
List<Route<dynamic>> generateInitialRoutes(
  String initialRoute,
  AppDependencies dependencies,
) {
  final home = generateRoute(const RouteSettings(name: '/'), dependencies)!;
  final asked = Uri.tryParse(initialRoute)?.path ?? initialRoute;
  final path = canonicalRoutePath(asked);
  if (path.isEmpty || path == '/') {
    if (!dependencies.dietPreferencesEnabled) return <Route<dynamic>>[home];
    return <Route<dynamic>>[
      MaterialPageRoute<void>(
        settings: home.settings,
        builder: (_) => DietFirstRunGate(child: _mapPage(dependencies)),
      ),
    ];
  }
  final settings = RouteSettings(name: initialRoute);
  final target =
      generateRoute(settings, dependencies) ??
      // The path as it was asked for: [generateRoute] reads it loosely
      // itself, and read loosely twice `/recent//` would be a tab.
      generateRoute(RouteSettings(name: asked), dependencies) ??
      notFoundRoute(settings);
  if (isTabRootPath(path)) return <Route<dynamic>>[target];
  return <Route<dynamic>>[home, target];
}

/// Whether [path] is the address of a tab other than the map: the Scan,
/// Recent (by either of its addresses, issue #624) or Settings tab's root
/// (issue #628). Opened by its address, such
/// a tab is the only route, as it is when chosen from the navigation bar.
bool isTabRootPath(String path) =>
    path == scanRoutePath ||
    path == savedRoutePath ||
    path == recentRoutePath ||
    path == settingsRoutePath;

/// The page shown for an address that is no route of ours (issue #595): a
/// tab-root page under the map, saying so, with a way back to the map.
Route<void> notFoundRoute(RouteSettings settings) => MaterialPageRoute<void>(
  settings: settings,
  builder: (context) => AppShell(
    currentIndex: AppShell.mapIndex,
    pageTitle: AppLocalizations.of(context)!.notFoundTitle,
    child: const NotFoundScreen(),
  ),
);

/// The Settings route path, pushed by the app bar action on every screen and
/// by the Settings tab.
const String settingsRoutePath = '/settings';

/// The Scan tab's route path (issue #11).
const String scanRoutePath = '/scan';

/// The Saved tab's route path (issue #11): the tab now called Recent.
const String savedRoutePath = '/saved';

/// The address the Recent tab is also reached at (issue #624): the tab's
/// name, where [savedRoutePath] keeps the name the tab had first.
const String recentRoutePath = '/recent';

/// The pages whose address is fixed: the map, the tabs and the pages under
/// them. [canonicalRoutePath] forgives capitals in exactly these.
const Set<String> _fixedRoutePaths = <String>{
  '/',
  exploreRoutePath,
  scanRoutePath,
  savedRoutePath,
  recentRoutePath,
  settingsRoutePath,
  termsRoutePath,
  privacyRoutePath,
  contactRoutePath,
  licencesRoutePath,
  drinksRoutePath,
  supportRoutePath,
  premiumRoutePath,
  moderationRoutePath,
  mySuggestionsRoutePath,
  dietPreferencesRoutePath,
};

/// [path] as the app writes it (issue #635): one trailing slash dropped,
/// which browsers and people add; a fixed page's address in lower case,
/// whatever case it was typed in; and `/index.html`, the file a web server
/// serves the app from, as the map's `/`. Any other path is returned as it
/// is but for the slash: a venue's reference is case-sensitive.
String canonicalRoutePath(String path) {
  final trimmed = path.length > 1 && path.endsWith('/')
      ? path.substring(0, path.length - 1)
      : path;
  final lower = trimmed.toLowerCase();
  if (lower == '/index.html') return '/';
  return _fixedRoutePaths.contains(lower) ? lower : trimmed;
}

/// Where a website menu's route begins; everything after it is the site's
/// address.
const String _websiteRoutePrefix = '/venue/website/';

/// A site's address standing unescaped in a route, as a browser's address
/// bar holds it: `https://` or `http://`, or either with one slash, which
/// is what a web server that merges slashes leaves of the two.
final RegExp _unescapedAddress = RegExp('^(https?):/+', caseSensitive: false);

/// A `%` that begins no percent escape, which `Uri.decodeComponent` would
/// throw on.
final RegExp _brokenEscape = RegExp('%(?![0-9A-Fa-f]{2})');

/// Parses `/venue/{source}/{platformId}` into a [VenueRef], or null.
///
/// Matched by string against [MenuSource] names, never by ordinal, so
/// reordering the enum cannot silently re-point a saved link.
///
/// **A website's menu (issue #635).** Its reference is the site's address,
/// which `venueRoutePath` writes as one percent-encoded segment. Flutter's
/// web engine decodes a route's name before it writes the browser's
/// address, so the address bar holds `/venue/website/https://cafe.co.il/
/// menu?lang=he`, and a reload, a bookmark or a shared link hands exactly
/// that back: more than three segments, with the site's query string as
/// the page's own. So everything after `/venue/website/` is read as the
/// site's address, in either form: unescaped, as the browser holds it
/// (taken as it stands, query string included, and never decoded again),
/// or as the one encoded segment the app writes. Either way the address is
/// then put in the form the app stores (`VenueRefResolver
/// .normaliseWebsiteUrl`), so one page is one menu however it was reached;
/// text that is no website address is kept as it is, and the menu screen
/// says the site cannot be read.
///
/// **A menu the map opened by its restaurant's place (issue #737).** Its
/// reference is the place's store key, `place/<id>` ([isPlaceRef]), and an
/// id holds slashes of its own (`osm:node/42`), so the browser's decoded
/// address of a scanned one is `/venue/scan/place/osm:node/42`: more than
/// three segments. Everything after `/venue/scan/` or `/venue/website/` that
/// begins `place/` is read as that key, in either form, as a website's
/// address is.
///
/// One trailing slash is forgiven on any other venue path.
///
/// Never throws (issue #461): a path that does not parse, or whose percent
/// escapes are not valid UTF-8 (a website-menu link cut mid-character), is
/// null like any other unknown path, so the app opens on its not-found
/// page (issue #595) rather than failing to build its first route.
///
/// A platform id of the wrong shape (a 10bis id that is not a number) is
/// kept: the 10bis adapter answers it `notFound` without a request, so the
/// menu screen tells the user the link is wrong (issue #693).
VenueRef? venueRefFromPath(String path) {
  for (final source in _placeSources) {
    final start = '/venue/${source.name}/';
    if (path.startsWith('$start${RestaurantPlace.storeKeyPrefix}')) {
      return _placeRefFrom(source, path.substring(start.length));
    }
  }
  if (path.startsWith(_websiteRoutePrefix)) {
    final address = _websiteAddressFrom(
      path.substring(_websiteRoutePrefix.length),
    );
    return address == null
        ? null
        : VenueRef(source: MenuSource.website, platformId: address);
  }
  final List<String> segments;
  try {
    segments = Uri.parse(path).pathSegments.toList();
  } on FormatException {
    return null;
  }
  if (segments.length == 4 && segments.last.isEmpty) segments.removeLast();
  if (segments.length != 3 || segments.first != 'venue') return null;
  final source = MenuSource.tryParse(segments[1]);
  if (source == null || segments[2].isEmpty) return null;
  return VenueRef(source: source, platformId: segments[2]);
}

/// The site's address in [rest], what follows `/venue/website/` in a
/// route, or null when there is none (see [venueRefFromPath]).
String? _websiteAddressFrom(String rest) {
  final String address;
  final scheme = _unescapedAddress.firstMatch(rest);
  if (scheme != null) {
    address = '${scheme.group(1)}://${rest.substring(scheme.end)}';
  } else {
    if (_brokenEscape.hasMatch(rest)) return null;
    try {
      address = Uri.decodeComponent(rest);
    } on FormatException {
      return null;
    }
  }
  if (address.isEmpty) return null;
  final uri = Uri.tryParse(address);
  final stored = uri == null ? null : VenueRefResolver.normaliseWebsiteUrl(uri);
  return stored ?? address;
}

/// The sources whose menus the map opens by their restaurant's place
/// ([isPlaceRef]): the two the shared menu store keeps.
const List<MenuSource> _placeSources = <MenuSource>[
  MenuSource.scan,
  MenuSource.website,
];

/// The [source] menu keyed by its restaurant's place that [rest], what
/// follows `/venue/<source>/` in a route and begins `place/`, names, read
/// whole (see [venueRefFromPath], issue #737); or null when its escapes
/// are not valid UTF-8 or no id follows `place/`. One trailing slash is
/// forgiven: no place id ends with one.
VenueRef? _placeRefFrom(MenuSource source, String rest) {
  final trimmed = rest.endsWith('/')
      ? rest.substring(0, rest.length - 1)
      : rest;
  if (_brokenEscape.hasMatch(trimmed)) return null;
  final String key;
  try {
    key = Uri.decodeComponent(trimmed);
  } on FormatException {
    return null;
  }
  final ref = VenueRef(source: source, platformId: key);
  if (!isPlaceRef(ref) || key.length == RestaurantPlace.storeKeyPrefix.length) {
    return null;
  }
  return ref;
}

/// Titles the venue route after the menu, by the one rule the menu header
/// names it by ([openMenuName], issues #312, #595, #609): the loaded
/// menu's own name, else the name the opener passed, else the name the
/// visit history remembers; else a pasted or scanned menu's first dishes,
/// a website's host or a platform's reference — never the bare app name,
/// and while a platform menu loads never a bare slug or a 10bis number
/// (issue #606). A menu that could not open is titled by what went wrong
/// instead (`fetchFailureTitle`, issues #606, #623), as its app bar is.
class _VenueTitle extends StatelessWidget {
  const new({
    required this.ref,
    required this.hintName,
    required this.scannedPages,
    required this.child,
  });

  /// The menu the route opens.
  final VenueRef ref;

  /// The name the opener passed, or null on a deep link.
  final String? hintName;

  /// The scans whose pages are still in memory: a scan whose pages are
  /// held is called a scan before its dishes load.
  final ScannedPagesRegistry scannedPages;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final name = context.select<MenuController, String>(
      // The controller holds the opener's name once it opened (#457), so
      // a rename replaces it here too.
      (c) {
        final named = openMenuName(
          c,
          ref,
          l10n,
          hintName: hintName,
          pagesHeld:
              ref.source == MenuSource.scan &&
              scannedPages.get(c.ref ?? ref) != null,
        );
        // While a platform menu with no name yet loads, the tab reads what
        // its link says, else the platform's brand: never a bare slug or a
        // 10bis number (issue #606).
        if (c.menu == null && named == ref.platformId) {
          return VenueRefResolver.nameFromLink(ref) ??
              menuSourceName(ref, l10n);
        }
        return named;
      },
    );
    // A menu that could not open is titled by what went wrong (issues
    // #606, #623), never after a bare slug.
    final failure = context.select<MenuController, MenuFetchFailureReason?>(
      (c) => c.menu == null ? c.fetchFailure : null,
    );
    final failureTitle = failure == null
        ? null
        : fetchFailureTitle(failure, l10n);
    return RouteTitle(page: failureTitle ?? name, child: child);
  }
}

/// Has the app's map read itself again (issue #830), for a screen that has
/// just changed what it shows.
VoidCallback _mapReader(BuildContext context) {
  final map = context.read<RestaurantMapController>();
  return () => unawaited(map.readAfterChange());
}

/// What the "Which restaurant is this?" step searches and checks with
/// (issue #651), or null when [dependencies] hold no restaurant search.
NamePlaceServices? _namePlaceServices(AppDependencies dependencies) {
  final restaurantSearch = dependencies.restaurantSearchService;
  if (restaurantSearch == null) return null;
  return NamePlaceServices(
    restaurantSearch: restaurantSearch,
    streetSearch: dependencies.placeSearchService,
    menuStore: dependencies.menuStoreClient,
    streetSearchThroughBackend: dependencies.backendConfigured,
  );
}
