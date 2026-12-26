// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart'
    show
        AppBar,
        BackButton,
        LicensePage,
        MaterialApp,
        NavigationBar,
        TextDirection,
        TextField,
        ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/app.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/contact_screen.dart';
import 'package:ketoclub/screens/drinks_guide_screen.dart' show drinksRoutePath;
import 'package:ketoclub/screens/legal_screen.dart';
import 'package:ketoclub/screens/licences_screen.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/screens/moderation_screen.dart';
import 'package:ketoclub/screens/my_suggestions_screen.dart';
import 'package:ketoclub/screens/not_found_screen.dart';
import 'package:ketoclub/screens/paywall_screen.dart';
import 'package:ketoclub/screens/saved_screen.dart';
import 'package:ketoclub/screens/scan_screen.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/screens/venue_search_screen.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';
import 'package:ketoclub/state/app_dependencies.dart';
import 'package:ketoclub/state/scan_controller.dart';
import 'package:ketoclub/state/settings_controller.dart';
import 'package:ketoclub/state/venue_search_controller.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/premium_gates.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/app_shell.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/komeet_mark.dart';
import 'package:ketoclub/widgets/legal_links.dart';
import 'package:ketoclub/widgets/premium_gate.dart';
import 'package:ketoclub/widgets/route_title.dart';
import 'package:provider/provider.dart';

import 'fakes/fake_app_dependencies.dart';
import 'fakes/fake_entitlement.dart';
import 'fakes/fake_moderation_client.dart';
import 'fakes/fake_suggestion_client.dart';

/// The English strings this file reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// What a reload hands the app once it has announced [routeName] to a
/// browser (issue #635).
///
/// Flutter's web engine writes the address with the expression below
/// (`routeInformationUpdated` in its `window.dart`, copied here): the
/// route's name, decoded once. A reload then starts the app at that
/// address's path and query string; a fragment is the page's own and is
/// not handed back.
String _browserAddress(String routeName) {
  final uri = Uri.parse(routeName);
  final written = Uri.decodeComponent(
    Uri(
      path: uri.path.isEmpty ? '/' : uri.path,
      queryParameters: uri.queryParametersAll.isEmpty
          ? null
          : uri.queryParametersAll,
      fragment: uri.fragment.isEmpty ? null : uri.fragment,
    ).toString(),
  );
  final fragment = written.indexOf('#');
  return fragment == -1 ? written : written.substring(0, fragment);
}

/// Settles the app and opens Explore from the map (issue #653), as a
/// person does: the link on the map's no-restaurants card.
Future<void> _openExplore(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.tap(find.text(_en.mapExploreLink));
  await tester.pumpAndSettle();
  expect(find.byType(VenueSearchScreen), findsOneWidget);
}

void main() {
  group('KetoClubApp', () {
    testWidgets('opens on the restaurant map (issue #653)', (tester) async {
      // Arrange / Act
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(VenueSearchScreen), findsNothing);
    });

    testWidgets('Explore shows the logo mark, labelled with the app name', (
      tester,
    ) async {
      // Arrange: the real app on top of faked services, Explore opened
      // from the map (issue #653).
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await _openExplore(tester);
      // Assert: the logo mark (#232) carries the name as its label.
      final handle = tester.ensureSemantics();
      expect(find.bySemanticsLabel(appName), findsOneWidget);
      expect(find.byType(KomeetMark), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the Map tab is selected on launch', (tester) async {
      // Arrange / Act
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();

      // Assert
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.selectedIndex, equals(AppShell.mapIndex));
    });

    testWidgets('renders RTL once a stored Hebrew language tag has loaded', (
      tester,
    ) async {
      // Arrange: pre-seeding the store the way a completed
      // `SettingsController.setLanguage('he')` write would leave it, so
      // this exercises `LocaleController.load` without driving the
      // Settings screen (issue #8).
      final fakes = FakeAppDependencies();
      await fakes.settingsStore.write(const AppSettings(languageTag: 'he'));

      // Act
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();

      // Assert: the navigation bar is a stable anchor to read the ambient
      // direction from.
      final context = tester.element(find.byType(NavigationBar));
      expect(Directionality.of(context), TextDirection.rtl);
    });

    testWidgets('renders LTR once a stored English language tag has loaded', (
      tester,
    ) async {
      // Arrange
      final fakes = FakeAppDependencies();
      await fakes.settingsStore.write(const AppSettings(languageTag: 'en'));

      // Act
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();

      // Assert
      final context = tester.element(find.byType(NavigationBar));
      expect(Directionality.of(context), TextDirection.ltr);
    });

    testWidgets('uses ThemeMode.system before any mode has loaded', (
      tester,
    ) async {
      // Arrange / Act: the very first frame, before
      // `ThemeModeController.load` has resolved — mirrors the locale
      // test above (issue #8, #58).
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );

      // Assert
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, equals(ThemeMode.system));
    });

    testWidgets('applies a previously stored dark theme mode on launch', (
      tester,
    ) async {
      // Arrange: pre-seeding the store the way a completed
      // `SettingsController.setThemeMode(AppThemeMode.dark)` write would
      // leave it, exactly as the stored-locale tests above do.
      final fakes = FakeAppDependencies();
      await fakes.settingsStore.write(
        const AppSettings(themeMode: AppThemeMode.dark),
      );

      // Act
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();

      // Assert
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, equals(ThemeMode.dark));
    });

    testWidgets('choosing Dark in Settings changes MaterialApp.themeMode', (
      tester,
    ) async {
      // Arrange: a real navigation into Settings, the same way the
      // direct-route test below reaches it.
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();
      final navigatorFinder = find.byType(Navigator).first;
      tester
          .state<NavigatorState>(navigatorFinder)
          .pushReplacementNamed(settingsRoutePath);
      await tester.pumpAndSettle();

      // Act: scoped to the appearance segmented control, so a label the
      // language and appearance sections happen to share can never make
      // this finder ambiguous (settings_screen.dart's
      // `appearanceRadioGroupKey`).
      final dark = find.descendant(
        of: find.byKey(appearanceRadioGroupKey),
        matching: find.text(_en.settingsAppearanceDark),
      );
      await tester.ensureVisible(dark);
      await tester.tap(dark);
      await tester.pumpAndSettle();

      // Assert
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, equals(ThemeMode.dark));
    });

    testWidgets('Explore shows the ways in and fetches no menu on any '
        'device (D61)', (tester) async {
      // Arrange: the real Explore route over faked services, so this
      // checks the wiring in generateRoute, not a screen built by hand.
      final fakes = FakeAppDependencies();
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));

      // Act
      await _openExplore(tester);

      // Assert: the line saying what Komeet does not open, the website
      // field, the way to the Scan tab, and no menu fetched or classified.
      expect(find.text(_en.discoveryWebBody), findsOneWidget);
      expect(find.text(_en.venueSearchLabelWeb), findsOneWidget);
      expect(find.text(_en.actionOpenScan), findsOneWidget);
      expect(fakes.repository.loadCalls, isEmpty);
      expect(fakes.classifier.calls, isEmpty);
    });

    testWidgets('the Explore controller and its field survive a tab switch '
        'and the route rebuild it causes (issue #233)', (tester) async {
      // Arrange: an address typed on Explore, not yet opened.
      final fakes = FakeAppDependencies();
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await _openExplore(tester);
      VenueSearchController explore() => Provider.of<VenueSearchController>(
        tester.element(find.byType(VenueSearchScreen)),
        listen: false,
      );
      final before = explore();
      await tester.enterText(find.byType(TextField), 'www.ember.co.il');
      await tester.pumpAndSettle();

      // Act: away to Saved, which disposes the Explore route, and back.
      Finder tab(String label) => find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      );
      await tester.tap(tab(_en.navSaved));
      await tester.pumpAndSettle();
      expect(find.byType(VenueSearchScreen), findsNothing);
      await tester.tap(tab(_en.mapNavLabel));
      await _openExplore(tester);

      // Assert: the same controller, its text in a new field, nothing
      // opened.
      expect(explore(), same(before));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'www.ember.co.il',
      );
      expect(fakes.repository.loadCalls, isEmpty);
    });

    testWidgets('a direct route to /settings lands on the Settings tab', (
      tester,
    ) async {
      // Arrange: a real navigation, not a call to generateRoute in
      // isolation, so this exercises the same Navigator the app bar's
      // settings action and the bottom nav both use.
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();
      final navigatorFinder = find.byType(Navigator).first;

      // Act
      tester
          .state<NavigatorState>(navigatorFinder)
          .pushReplacementNamed(settingsRoutePath);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(AppShell), findsOneWidget);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.selectedIndex, equals(AppShell.settingsIndex));
    });
  });

  group('state across the 840px breakpoint (issue #287)', () {
    /// Sizes the window to [width] logical pixels, restored at the end.
    void setWidth(WidgetTester tester, double width) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.reset);
    }

    testWidgets('the Scan tab keeps its pages, its text and its way in when '
        'another tab was open (#932)', (tester) async {
      // Arrange
      setWidth(tester, 600);
      final fakes = FakeAppDependencies()..backendConfigured = true;
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();
      Future<void> go(String label) async {
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(label),
          ),
        );
        await tester.pumpAndSettle();
      }

      await go(_en.navScan);
      final page = ScannedPage(
        mimeType: ScannedPage.jpeg,
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
      );
      Provider.of<ScanController>(
        tester.element(find.byType(ScanScreen)),
        listen: false,
      ).addPages(<ScannedPage>[page]);
      await tester.tap(find.text(_en.scanScreenModePaste));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Grilled salmon');

      // Act
      await go(_en.navSaved);
      expect(find.byType(ScanScreen), findsNothing);
      await go(_en.navScan);

      // Assert
      expect(find.text('Grilled salmon'), findsOneWidget);
      await tester.tap(find.text(_en.scanScreenModePages));
      await tester.pumpAndSettle();
      expect(find.text(_en.scanScreenPageCount(1, 6)), findsOneWidget);
    });

    for (final (from, to) in <(double, double)>[(600, 1000), (1000, 600)]) {
      testWidgets('the Scan tab keeps its pages and pasted text from '
          '${from.toInt()}px to ${to.toInt()}px', (tester) async {
        // Arrange: a page photographed and text pasted on the Scan tab.
        setWidth(tester, from);
        final fakes = FakeAppDependencies();
        await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
        await tester.pumpAndSettle();
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .pushNamed(scanRoutePath);
        await tester.pumpAndSettle();
        ScanController scan() => Provider.of<ScanController>(
          tester.element(find.byType(ScanScreen)),
          listen: false,
        );
        final before = scan();
        final page = ScannedPage(
          mimeType: ScannedPage.jpeg,
          bytes: Uint8List.fromList(<int>[1, 2, 3]),
        );
        before
          ..addPages(<ScannedPage>[page])
          ..text = 'Grilled salmon';
        await tester.pumpAndSettle();

        // Act: an iPad rotates, or a browser window is resized.
        setWidth(tester, to);
        await tester.pumpAndSettle();

        // Assert: the same controller, its page and its text.
        expect(scan(), same(before));
        expect(scan().pages, <ScannedPage>[page]);
        expect(scan().text, 'Grilled salmon');
      });

      testWidgets('the Settings tab keeps its controller and screen state '
          'from ${from.toInt()}px to ${to.toInt()}px', (tester) async {
        // Arrange
        setWidth(tester, from);
        await tester.pumpWidget(
          KetoClubApp(dependencies: FakeAppDependencies().dependencies),
        );
        await tester.pumpAndSettle();
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .pushReplacementNamed(settingsRoutePath);
        await tester.pumpAndSettle();
        SettingsController settings() => Provider.of<SettingsController>(
          tester.element(find.byType(SettingsScreen)),
          listen: false,
        );
        final controller = settings();
        final state = tester.state(find.byType(SettingsScreen));

        // Act
        setWidth(tester, to);
        await tester.pumpAndSettle();

        // Assert
        expect(settings(), same(controller));
        expect(tester.state(find.byType(SettingsScreen)), same(state));
      });
    }
  });

  group('route stack (issue #262, audit G8)', () {
    /// The bottom-navigation destination labelled [label].
    Finder tab(String label) => find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );

    testWidgets('browser Back after switching to Saved lands on the map', (
      tester,
    ) async {
      // Arrange
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();
      await tester.tap(tab(_en.navSaved));
      await tester.pumpAndSettle();
      expect(find.byType(MapScreen), findsNothing);

      // Act: what the engine sends for the browser's Back button.
      final handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Assert
      expect(handled, isTrue);
      expect(find.byType(MapScreen), findsOneWidget);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.selectedIndex, equals(AppShell.mapIndex));
    });

    testWidgets('menu, its Settings action, then Explore leaves no menu '
        'under the stack (audit G8)', (tester) async {
      // Arrange: a venue menu opened from Explore, then Settings from its
      // app bar.
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();
      final navigator =
          tester.state<NavigatorState>(find.byType(Navigator).first)..pushNamed(
            '/venue/wolt/inventa',
            arguments: const VenueOpenHint(name: 'Inventa'),
          );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(_en.actionOpenSettings));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      // Act
      await tester.tap(tab(_en.mapNavLabel));
      await tester.pumpAndSettle();

      // Assert: Explore alone, with no menu kept beneath it.
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(MenuScreen, skipOffstage: false), findsNothing);
      expect(navigator.canPop(), isFalse);
    });

    testWidgets("the browser's Forward opens a menu again as it was opened, "
        'and is given its address alone (issue #644)', (tester) async {
      // Arrange: what the app tells the browser of each page.
      final states = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = SystemChannels.navigation;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'routeInformationUpdated') {
          states.add((call.arguments as Map<Object?, Object?>)['state']);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      // What the engine sends when the browser lands on a history entry.
      Future<void> land(String location, Object? state) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall('pushRouteInformation', <String, Object?>{
              'location': location,
              'state': state,
            }),
          ),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();
      final map = states.last;
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(
            '/venue/wolt/inventa',
            arguments: const VenueOpenHint(name: 'Inventa', city: 'Tel Aviv'),
          );
      await tester.pumpAndSettle();
      final menu = states.last;

      // Act / Assert: Back, then Forward.
      await land('/', map);
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(MenuScreen), findsNothing);
      await land('/venue/wolt/inventa', menu);
      final screen = tester.widget<MenuScreen>(find.byType(MenuScreen));
      expect(
        screen.hint,
        const VenueOpenHint(name: 'Inventa', city: 'Tel Aviv'),
      );

      // Assert
      expect(menu, <String, Object?>{
        'index': 2,
        'pages': ['/', '/venue/wolt/inventa'],
      });
    });

    testWidgets("Back from the menu's Settings returns to the menu", (
      tester,
    ) async {
      // Arrange: the Settings tab pushed over a venue menu.
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(
            '/venue/wolt/inventa',
            arguments: const VenueOpenHint(name: 'Inventa'),
          );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(_en.actionOpenSettings));
      await tester.pumpAndSettle();

      // Act
      final handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Assert
      expect(handled, isTrue);
      expect(find.byType(MenuScreen), findsOneWidget);
      expect(find.byType(SettingsScreen), findsNothing);
    });
  });

  group('wide windows', () {
    testWidgets("Explore's bar lines up with the page under it on a wide "
        'window (#798)', (tester) async {
      // Arrange
      tester.view
        ..physicalSize = const Size(1440, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();

      // Act
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(exploreRoutePath)
          .ignore();
      await tester.pumpAndSettle();

      // Assert: the same column, and the page's content starts inside it.
      final bar = tester.getRect(
        find.ancestor(
          of: find.text(_en.navExplore),
          matching: find.byType(AppBar),
        ),
      );
      final page = tester.getRect(
        find
            .descendant(
              of: find.byType(VenueSearchScreen),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      expect(bar.left, page.left);
      expect(bar.right, page.right);
    });
  });

  group('browser tab title (issue #226)', () {
    testWidgets('follows the route: tab label, drinks guide, then back', (
      tester,
    ) async {
      // Arrange: record what the app tells the platform the title is.
      final titles = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method ==
                'SystemChrome.setApplicationSwitcherDescription') {
              final args = call.arguments as Map<Object?, Object?>;
              titles.add(args['label']! as String);
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );

      // Assert: the Explore tab names itself.
      expect(titles.last, documentTitle(_en.mapNavLabel));

      // Act / Assert: a pushed tab root, then the drinks guide.
      navigator.pushReplacementNamed(settingsRoutePath);
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.navSettings));
      navigator.pushNamed(drinksRoutePath);
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.drinksGuideTitle));
      navigator.pop();
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.navSettings));

      // Act / Assert: the terms page names itself (issue #604).
      navigator.pushNamed(termsRoutePath);
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.termsTitle));
      navigator.pop();
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.navSettings));

      // Act / Assert: a venue route is titled with the name the card passed.
      navigator.pushNamed(
        '/venue/wolt/inventa',
        arguments: const VenueOpenHint(name: 'Inventa'),
      );
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle('Inventa'));
      navigator.pop();
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.navSettings));

      // Act / Assert: the licences page names itself (issue #611).
      navigator.pushNamed(licencesRoutePath);
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.settingsAboutLicences));
      navigator.pop();
      await tester.pumpAndSettle();

      // Act / Assert: a scan or paste no longer on this device is titled
      // after its source, never the bare app name (issues #595, #609).
      navigator.pushNamed('/venue/scan/abc123');
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.sourceScanOrPaste));
      navigator.pop();
      await tester.pumpAndSettle();

      // Act / Assert: so is a website menu, after its host.
      navigator.pushNamed(
        venueRoutePath(
          const VenueRef(
            source: MenuSource.website,
            platformId: 'https://cafe-noir.co.il/menu',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle('cafe-noir.co.il'));
    });

    testWidgets('a page that could not show its menu is titled as the page '
        'is, never by the link (issue #606)', (tester) async {
      // Arrange
      final titles = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method ==
                'SystemChrome.setApplicationSwitcherDescription') {
              final args = call.arguments as Map<Object?, Object?>;
              titles.add(args['label']! as String);
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      const blocked = VenueRef(
        source: MenuSource.wolt,
        platformId: 'some-venue',
      );
      const gone = VenueRef(source: MenuSource.scan, platformId: 'abc123');
      final fakes = FakeAppDependencies();
      fakes.repository
        ..stub(
          blocked,
          const MenuFetchFailed(reason: MenuFetchFailureReason.platformNotRead),
        )
        ..stub(
          gone,
          const MenuFetchFailed(reason: MenuFetchFailureReason.scanNotSaved),
        );
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );

      // Act / Assert: while it loads the tab reads the name the link
      // spells, then the page's own title; never the slug.
      expect(titles.last, documentTitle(_en.mapNavLabel));
      navigator.pushNamed(venueRoutePath(blocked));
      await tester.pump();
      expect(titles.last, documentTitle('Some Venue'));
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.fetchFailedPlatformNotReadTitle));
      expect(titles, isNot(contains(documentTitle('some-venue'))));
      navigator.pop();
      await tester.pumpAndSettle();
      navigator.pushNamed(venueRoutePath(gone));
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.fetchFailedScanNotSavedTitle));
    });

    testWidgets('a menu opened from a map pin is titled by the stored name, '
        'never by its place key (issue #722)', (tester) async {
      // Arrange
      final titles = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method ==
                'SystemChrome.setApplicationSwitcherDescription') {
              final args = call.arguments as Map<Object?, Object?>;
              titles.add(args['label']! as String);
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      const named = VenueRef(
        source: MenuSource.website,
        platformId: 'place/overture:0b5e1c',
      );
      const unnamed = VenueRef(
        source: MenuSource.website,
        platformId: 'place/osm:node/42',
      );
      final fakes = FakeAppDependencies();
      for (final ref in [named, unnamed]) {
        fakes.repository.stub(
          ref,
          MenuFetched(
            menu: Menu(
              venueRef: ref,
              currency: 'ILS',
              fetchedAt: DateTime.utc(2026, 12),
              categories: const <MenuCategory>[],
            ),
          ),
        );
      }
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );

      expect(titles.last, documentTitle(_en.mapNavLabel));

      // Act / Assert: the name the pin passed.
      navigator.pushNamed(
        venueRoutePath(named),
        arguments: const VenueOpenHint(name: 'Example grill'),
      );
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle('Example grill'));
      navigator.pop();
      await tester.pumpAndSettle();

      // Act / Assert: with no name anywhere, as its pin calls it.
      navigator.pushNamed(venueRoutePath(unnamed));
      await tester.pumpAndSettle();
      expect(titles.last, documentTitle(_en.mapUnnamedRestaurant));
      expect(titles.where((title) => title.contains('place/')), isEmpty);
    });
  });

  group('/privacy, /terms and /contact (D102)', () {
    for (final (path, page, title) in <(String, Type, String)>[
      (privacyRoutePath, LegalScreen, _en.privacyTitle),
      (termsRoutePath, LegalScreen, _en.termsTitle),
      (contactRoutePath, ContactScreen, _en.contactTitle),
    ]) {
      testWidgets('$path opens for anyone, under the Settings tab', (
        tester,
      ) async {
        // Arrange: nobody is signed in, and there is no backend.
        final fakes = FakeAppDependencies();
        await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
        await tester.pumpAndSettle();

        // Act
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .pushNamed(path);
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(page), findsOneWidget);
        expect(
          find.descendant(of: find.byType(AppBar), matching: find.text(title)),
          findsOneWidget,
        );
        final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(bar.selectedIndex, AppShell.settingsIndex);
        expect(fakes.authService.signInCalls, isEmpty);
      });

      testWidgets('a deep link to $path opens it over the map', (tester) async {
        // Act
        final routes = generateInitialRoutes(
          path,
          FakeAppDependencies().dependencies,
        );

        // Assert
        expect(routes, hasLength(2));
        expect(routes.last.settings.name, path);
      });
    }
  });

  group('/premium (issue #664, D53)', () {
    test('a build that sells nothing has no paywall route', () {
      // Arrange
      final dependencies = FakeAppDependencies().dependencies;

      // Act
      final route = generateRoute(
        const RouteSettings(name: premiumRoutePath),
        dependencies,
      );

      // Assert
      expect(route, isNull);
    });

    testWidgets('a build that sells Premium opens the paywall for the gate '
        'that asked, and Back returns', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies()..entitlement = FakeEntitlement();
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();

      // Act
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(
            premiumRoutePath,
            arguments: PremiumFeature.advancedFilters,
          );
      await tester.pumpAndSettle();

      // Assert: the paywall, saying why, with no navigation bar.
      expect(find.byType(PaywallScreen), findsOneWidget);
      expect(find.text(_en.paywallReasonFilters), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      // Act
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(PaywallScreen), findsNothing);
    });

    test('is a fixed page, forgiving its capitals', () {
      expect(canonicalRoutePath('/PREMIUM/'), premiumRoutePath);
    });

    test('a deep link with no gate opens it as from Settings', () {
      // Arrange
      final fakes = FakeAppDependencies()..entitlement = FakeEntitlement();

      // Act
      final routes = generateInitialRoutes(
        premiumRoutePath,
        fakes.dependencies,
      );

      // Assert
      expect(routes, hasLength(2));
      expect(routes.last.settings.name, premiumRoutePath);
    });
  });

  group('one name per menu (issue #609)', () {
    testWidgets('an unnamed paste is titled by its first dishes, as the '
        'Recent list names it', (tester) async {
      // Arrange
      final titles = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method ==
                'SystemChrome.setApplicationSwitcherDescription') {
              final args = call.arguments as Map<Object?, Object?>;
              titles.add(args['label']! as String);
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      const ref = VenueRef(source: MenuSource.scan, platformId: 'feed');
      final fakes = FakeAppDependencies();
      fakes.repository.seedCache(
        CachedMenu(
          menu: Menu(
            venueRef: ref,
            currency: 'ILS',
            fetchedAt: DateTime.now().toUtc(),
            categories: const [
              MenuCategory(
                id: 'c1',
                name: 'תפריט שהודבק',
                dishes: [
                  Dish(
                    id: 'a',
                    name: 'סלט יווני',
                    description: '',
                    price: 0,
                    options: [],
                  ),
                  Dish(
                    id: 'b',
                    name: 'חומוס',
                    description: '',
                    price: 0,
                    options: [],
                  ),
                  Dish(
                    id: 'c',
                    name: 'שניצל',
                    description: '',
                    price: 0,
                    options: [],
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();

      // Act
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(venueRoutePath(ref));
      await tester.pumpAndSettle();

      // Assert: the tab and the header say the same name, and the label
      // under it names the source, not the name again.
      const name = 'סלט יווני, חומוס…';
      expect(titles.last, documentTitle(name));
      expect(find.text(name), findsOneWidget);
      expect(find.textContaining('${_en.sourcePasted} · '), findsOneWidget);
      expect(find.text(_en.sourcePasted), findsNothing);
    });
  });

  group('/licences (issue #611)', () {
    testWidgets('opens the themed licences page under the Settings tab', (
      tester,
    ) async {
      // Arrange
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();

      // Act
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(licencesRoutePath);
      await tester.pumpAndSettle();

      // Assert: the page, its tab, and the title the Settings entry uses.
      expect(find.byType(LicencesScreen), findsOneWidget);
      expect(find.byType(LicensePage), findsNothing);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.selectedIndex, AppShell.settingsIndex);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text(_en.settingsAboutLicences),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a deep link to /licences opens it over Explore', (
      tester,
    ) async {
      // Arrange
      final dependencies = FakeAppDependencies().dependencies;

      // Act
      final routes = generateInitialRoutes(licencesRoutePath, dependencies);

      // Assert
      expect(routes, hasLength(2));
      expect(routes.last.settings.name, licencesRoutePath);
    });
  });

  group('/admin (issue #660)', () {
    test('a build with no backend has no review queue page', () {
      final dependencies = FakeAppDependencies().dependencies;

      expect(
        generateRoute(
          const RouteSettings(name: moderationRoutePath),
          dependencies,
        ),
        isNull,
      );
    });

    testWidgets('opens the token form under the Settings tab, and a long '
        "press on About's version leads there", (tester) async {
      // Arrange
      final fakes = FakeAppDependencies()
        ..backendConfigured = true
        ..moderationClient = FakeModerationClient();
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(settingsRoutePath);
      await tester.pumpAndSettle();

      // Act
      await tester.scrollUntilVisible(find.byKey(aboutVersionKey), 200);
      await tester.longPress(find.byKey(aboutVersionKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(ModerationScreen), findsOneWidget);
      expect(find.byKey(moderationTokenKey), findsOneWidget);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.selectedIndex, AppShell.settingsIndex);
      expect(fakes.moderationClient.tokens, isEmpty);
    });

    test('a deep link to /ADMIN/ opens it over the map', () {
      final fakes = FakeAppDependencies()
        ..moderationClient = FakeModerationClient();

      final routes = generateInitialRoutes('/ADMIN/', fakes.dependencies);

      expect(routes, hasLength(2));
      expect(routes.last.settings.name, moderationRoutePath);
    });
  });

  group('/my-suggestions (issue #662)', () {
    test('a build with no backend has no such page', () {
      final dependencies = FakeAppDependencies().dependencies;

      expect(
        generateRoute(
          const RouteSettings(name: mySuggestionsRoutePath),
          dependencies,
        ),
        isNull,
      );
    });

    testWidgets('signed in, Settings leads to it under the Settings tab', (
      tester,
    ) async {
      // Arrange
      final fakes = FakeAppDependencies()
        ..backendConfigured = true
        ..suggestionClient = FakeSuggestionClient();
      fakes.accountHints.signedIn = true;
      fakes.authService.restorable = const AuthUser('uid-fake');
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(settingsRoutePath);
      await tester.pumpAndSettle();

      // Act
      await tester.scrollUntilVisible(
        find.byKey(mySuggestionsRowKey),
        200,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(mySuggestionsRowKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(MySuggestionsScreen), findsOneWidget);
      expect(find.text(_en.mySuggestionsEmpty), findsOneWidget);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.selectedIndex, AppShell.settingsIndex);
    });

    testWidgets('signed out, Settings does not offer it', (tester) async {
      final fakes = FakeAppDependencies()
        ..backendConfigured = true
        ..suggestionClient = FakeSuggestionClient();
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(settingsRoutePath);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.byKey(aboutVersionKey), 200);

      expect(find.byKey(mySuggestionsRowKey), findsNothing);
    });
  });

  group('desktop alignment (issue #593)', () {
    for (final (path, title) in <(String, String)>[
      (settingsRoutePath, _en.settingsTitle),
      (savedRoutePath, _en.myPlacesTitle),
      (scanRoutePath, _en.scanTitle),
    ]) {
      testWidgets('at 1440 px the $path title sits over its column', (
        tester,
      ) async {
        // Arrange
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1440, 900);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          KetoClubApp(dependencies: FakeAppDependencies().dependencies),
        );
        await tester.pumpAndSettle();

        // Act
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .pushReplacementNamed(path);
        await tester.pumpAndSettle();

        // Assert: the column is centred beside the rail, and the title
        // starts within a few pixels of its left edge, not at x≈100.
        final column = tester.getRect(
          find
              .descendant(
                of: find.byType(ContentWidth),
                matching: find.byType(ConstrainedBox),
              )
              .first,
        );
        expect(column.width, contentMaxWidth);
        final heading = tester.getRect(
          find.descendant(of: find.byType(AppBar), matching: find.text(title)),
        );
        expect(heading.left, greaterThanOrEqualTo(column.left));
        expect(heading.left, lessThan(column.left + 24));
      });
    }
  });

  group('unknown addresses (issue #595)', () {
    /// Starts the app as a browser would on [path].
    Future<void> launchAt(WidgetTester tester, String path) async {
      tester.binding.platformDispatcher.defaultRouteNameTestValue = path;
      addTearDown(
        tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
      );
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();
    }

    for (final path in ['/nonsense', '/venue/foo/bar', '/venue/wolt']) {
      testWidgets('a link to $path opens the not-found page, whose way home '
          'is named for the map it opens (issue #792)', (tester) async {
        // Act
        await launchAt(tester, path);

        // Assert
        expect(find.byType(NotFoundScreen), findsOneWidget);
        expect(find.text(_en.notFoundTitle), findsOneWidget);
        expect(find.text(_en.notFoundBody), findsOneWidget);
        expect(find.byType(MapScreen), findsNothing);

        // Act: its one action goes home.
        await tester.tap(find.text(_en.notFoundAction));
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(NotFoundScreen), findsNothing);
        expect(find.byType(MapScreen), findsOneWidget);
        for (final l10n in [_en, AppLocalizationsHe()]) {
          expect(
            l10n.notFoundAction.toLowerCase(),
            contains(l10n.mapNavLabel.toLowerCase()),
          );
          expect(l10n.notFoundAction, isNot(contains(l10n.navExplore)));
        }
      });
    }

    testWidgets('a link to /recent opens the Recent tab, which lives at '
        '/saved (issue #624)', (tester) async {
      // Act
      await launchAt(tester, recentRoutePath);

      // Assert: the tab itself, under its own address, and alone as any
      // tab opened by its address is (issue #628).
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(find.byType(SavedScreen), findsOneWidget);
      final route = ModalRoute.of(tester.element(find.byType(SavedScreen)))!;
      expect(route.settings.name, savedRoutePath);
      expect(route.isFirst, isTrue);
    });

    test(
      'generateRoute answers /recent with the /saved route (issue #624)',
      () {
        // Arrange
        final dependencies = FakeAppDependencies().dependencies;

        // Act
        final route = generateRoute(
          const RouteSettings(name: recentRoutePath),
          dependencies,
        );

        // Assert
        expect(route, isNotNull);
        expect(route!.settings.name, savedRoutePath);
      },
    );

    testWidgets('Back from the not-found page lands on Explore', (
      tester,
    ) async {
      // Arrange
      await launchAt(tester, '/nonsense');

      // Act
      final handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Assert
      expect(handled, isTrue);
      expect(find.byType(MapScreen), findsOneWidget);
    });

    testWidgets('a known deep link still opens its own route', (tester) async {
      // Act
      await launchAt(tester, settingsRoutePath);

      // Assert
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(NotFoundScreen), findsNothing);
    });

    testWidgets('a query string on the home page is still the home page', (
      tester,
    ) async {
      // Act
      await launchAt(tester, '/?utm_source=x');

      // Assert
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(NotFoundScreen), findsNothing);
    });

    testWidgets('pushing an unknown name in the app opens the not-found '
        'page', (tester) async {
      // Arrange
      await launchAt(tester, '/');

      // Act
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed('/nope');
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(NotFoundScreen), findsOneWidget);
    });

    test('generateInitialRoutes keeps Explore under a deep link to a page', () {
      // Arrange
      final dependencies = FakeAppDependencies().dependencies;

      // Act
      final home = generateInitialRoutes('/', dependencies);
      final menu = generateInitialRoutes('/venue/wolt/x', dependencies);
      final unknown = generateInitialRoutes('/x/y', dependencies);
      final terms = generateInitialRoutes(termsRoutePath, dependencies);

      // Assert
      expect(home.map((r) => r.settings.name), ['/']);
      expect(menu.map((r) => r.settings.name), ['/', '/venue/wolt/x']);
      expect(unknown.map((r) => r.settings.name), ['/', '/x/y']);
      expect(terms.map((r) => r.settings.name), ['/', termsRoutePath]);
    });

    test("generateInitialRoutes opens a tab's own address as that tab "
        'alone (#628)', () {
      // Arrange
      final dependencies = FakeAppDependencies().dependencies;

      for (final path in [scanRoutePath, savedRoutePath, settingsRoutePath]) {
        // Act
        final routes = generateInitialRoutes(path, dependencies);
        final withQuery = generateInitialRoutes('$path?x=1', dependencies);

        // Assert
        expect(isTabRootPath(path), isTrue, reason: path);
        expect(routes.map((r) => r.settings.name), [path], reason: path);
        expect(withQuery, hasLength(1), reason: '$path?x=1');
      }
      expect(isTabRootPath('/'), isFalse);
      expect(isTabRootPath(termsRoutePath), isFalse);
      expect(isTabRootPath('/venue/wolt/x'), isFalse);
    });

    test('generateInitialRoutes opens /recent as the Recent tab alone, at '
        '/saved (#624, #628)', () {
      // Arrange
      final dependencies = FakeAppDependencies().dependencies;

      // Act
      final routes = generateInitialRoutes(recentRoutePath, dependencies);

      // Assert
      expect(isTabRootPath(recentRoutePath), isTrue);
      expect(routes.map((r) => r.settings.name), [savedRoutePath]);
    });

    for (final (path, screen, index) in <(String, Type, int)>[
      (scanRoutePath, ScanScreen, AppShell.scanIndex),
      (savedRoutePath, SavedScreen, AppShell.savedIndex),
      (settingsRoutePath, SettingsScreen, AppShell.settingsIndex),
    ]) {
      testWidgets('$path opened by its address has no Back arrow, as from '
          'the navigation bar, and Back lands on Explore (#628)', (
        tester,
      ) async {
        // Act: as a browser does on that address, or on a reload there.
        await launchAt(tester, path);

        // Assert: the tab, selected, with nothing to go back to in its
        // title row.
        expect(find.byType(screen), findsOneWidget);
        expect(find.byType(BackButton), findsNothing);
        expect(find.byTooltip('Back'), findsNothing);
        final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(bar.selectedIndex, index);
        final navigator = tester.state<NavigatorState>(
          find.byType(Navigator).first,
        );
        expect(navigator.canPop(), isFalse);

        // Act: the browser's Back.
        final handled = await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // Assert: Explore, not out of the app.
        expect(handled, isTrue);
        expect(find.byType(MapScreen), findsOneWidget);
        expect(find.byType(screen), findsNothing);
      });
    }

    testWidgets('a deep link to a page under a tab keeps its Back arrow '
        '(#628)', (tester) async {
      // Act
      await launchAt(tester, termsRoutePath);

      // Assert: the terms page is no tab root: Back goes to Explore.
      expect(find.byType(LegalScreen), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
    });
  });

  group('venueRefFromPath', () {
    test('parses a venue path into a ref', () {
      // Act
      final ref = venueRefFromPath('/venue/wolt/vitrina-lilinblum');

      // Assert
      expect(
        ref,
        const VenueRef(
          source: MenuSource.wolt,
          platformId: 'vitrina-lilinblum',
        ),
      );
    });

    test('matches the source by name, not by ordinal', () {
      // Assert: a saved link must survive a reordering of MenuSource.
      expect(
        venueRefFromPath('/venue/tenbis/12345')?.source,
        MenuSource.tenbis,
      );
      expect(venueRefFromPath('/venue/0/12345'), isNull);
    });

    test('keeps a non-numeric 10bis id, so the menu says it was not found '
        '(#693)', () {
      // Assert: the adapters answer notFound for it without a request;
      // dropping it here would open Explore with no word about the link.
      expect(
        venueRefFromPath('/venue/tenbis/abc'),
        const VenueRef(source: MenuSource.tenbis, platformId: 'abc'),
      );
    });

    test('reads back a website ref, whose URL is one encoded segment', () {
      // Arrange
      const ref = VenueRef(
        source: MenuSource.website,
        platformId: 'https://cafe-noir.co.il/menu?lang=he',
      );

      // Act
      final path = venueRoutePath(ref);

      // Assert
      expect(path, startsWith('/venue/website/https%3A%2F%2F'));
      expect(venueRefFromPath(path), ref);
      expect(
        venueRoutePath(
          const VenueRef(source: MenuSource.wolt, platformId: 'a-b'),
        ),
        '/venue/wolt/a-b',
      );
    });

    test('rejects a path that is not a venue route', () {
      // Assert
      expect(venueRefFromPath('/'), isNull);
      expect(venueRefFromPath('/settings'), isNull);
      expect(venueRefFromPath('/venue/wolt'), isNull);
      expect(venueRefFromPath('/venue/wolt/'), isNull);
      expect(venueRefFromPath('/venue/nosuch/slug'), isNull);
    });

    test('is null, never a throw, for a percent escape that is not UTF-8 '
        '(issue #461)', () {
      // Act and assert
      expect(venueRefFromPath('/venue/wolt/%E0%A4'), isNull);
      expect(
        venueRefFromPath('/venue/website/https%3A%2F%2Fcafe.co.il%2F%D7'),
        isNull,
      );
      expect(
        venueRefFromPath('/venue/website/https%3A%2F%2Fcafe.co.il%2'),
        isNull,
      );
      expect(venueRefFromPath('/venue/website/caf%'), isNull);
    });

    test('forgives one trailing slash on a venue path (issue #635)', () {
      // Assert
      expect(
        venueRefFromPath('/venue/wolt/hamosad/'),
        const VenueRef(source: MenuSource.wolt, platformId: 'hamosad'),
      );
      expect(venueRefFromPath('/venue/wolt/hamosad//'), isNull);
      expect(venueRefFromPath('/venue/wolt/a/b'), isNull);
    });
  });

  group("a website menu's address (issue #635)", () {
    /// The site addresses a person might paste: a path, a query string,
    /// escapes inside one, a fragment, a port, Hebrew letters, a bare host.
    const sites = <String>[
      'https://cafe-example.co.il/menu',
      'https://cafe-example.co.il/menu?lang=he&table=4',
      'https://cafe-example.co.il/menu?q=a%26b%3Dc&next=%2Fhome%3Fx',
      'https://cafe-example.co.il/menu#lunch',
      'https://cafe-example.co.il:443/menu/',
      'http://cafe-example.co.il:80/menu?lang=he',
      'https://cafe-example.co.il/תפריט/צהריים?שם=ערב',
      'https://cafe-example.co.il/a%2Fb/50%25-off',
      'https://cafe-example.co.il',
      'https://WWW.Cafe-Example.co.il/Menu.pdf',
    ];

    for (final site in sites) {
      test('$site is read back from the route the app writes and from the '
          'address the browser shows', () {
        // Arrange: the reference Explore's field makes of it.
        final ref = VenueRefResolver.resolve(site)!;
        expect(ref.source, MenuSource.website);

        // Act
        final written = venueRoutePath(ref);
        final shown = _browserAddress(written);

        // Assert: both forms name the same menu, and the browser's is the
        // site's address unescaped, which is why it has to be read whole.
        expect(venueRefFromPath(written), ref, reason: written);
        expect(venueRefFromPath(shown), ref, reason: shown);
        expect(shown, '/venue/website/${ref.platformId}');
      });
    }

    test('the address in the browser keeps the path and the query string of '
        'the site', () {
      // Act
      final shown = _browserAddress(
        venueRoutePath(
          const VenueRef(
            source: MenuSource.website,
            platformId: 'https://cafe-example.co.il/menu?lang=he&q=a%26b',
          ),
        ),
      );

      // Assert
      expect(
        shown,
        '/venue/website/https://cafe-example.co.il/menu?lang=he&q=a%26b',
      );
      expect(
        venueRefFromPath(shown)?.platformId,
        'https://cafe-example.co.il/menu?lang=he&q=a%26b',
      );
    });

    test('an address typed by hand is stored as Explore stores it', () {
      // Assert: a trailing slash, capitals in the host, a default port and
      // a fragment name the same page.
      for (final typed in <String>[
        '/venue/website/https://cafe-example.co.il/menu/',
        '/venue/website/https://Cafe-Example.co.il/menu',
        '/venue/website/HTTPS://cafe-example.co.il:443/menu#top',
        // What a web server that merges slashes leaves of `https://`.
        '/venue/website/https:/cafe-example.co.il/menu',
      ]) {
        expect(
          venueRefFromPath(typed)?.platformId,
          'https://cafe-example.co.il/menu',
          reason: typed,
        );
      }
    });

    test('text that is no website address is kept, so the menu screen can '
        'say the site cannot be read', () {
      // Assert
      expect(
        venueRefFromPath('/venue/website/not-a-site'),
        const VenueRef(source: MenuSource.website, platformId: 'not-a-site'),
      );
      expect(
        venueRefFromPath('/venue/website/https://localhost/menu')?.platformId,
        'https://localhost/menu',
      );
      expect(venueRefFromPath('/venue/website/'), isNull);
      expect(venueRefFromPath('/venue/website'), isNull);
    });

    test('generateRoute names the route as the app writes it, whichever '
        'form it was asked in', () {
      // Arrange
      final dependencies = FakeAppDependencies().dependencies;
      const ref = VenueRef(
        source: MenuSource.website,
        platformId: 'https://cafe-example.co.il/menu?q=a%26b',
      );
      final written = venueRoutePath(ref);
      const hint = VenueOpenHint(name: 'Cafe');

      // Act
      final fromApp = generateRoute(
        RouteSettings(name: written, arguments: hint),
        dependencies,
      );
      final fromBrowser = generateRoute(
        RouteSettings(name: _browserAddress(written), arguments: hint),
        dependencies,
      );

      // Assert: announced under this name, the browser shows the same
      // address again; under the unescaped one it would decode `%26`.
      expect(fromApp!.settings.name, written);
      expect(fromBrowser!.settings.name, written);
      expect(fromBrowser.settings.arguments, hint);
      expect(
        _browserAddress(fromBrowser.settings.name!),
        isNot(contains('&b')),
      );
    });

    testWidgets('a reload at the address the browser shows opens the same '
        'menu over Explore', (tester) async {
      // Arrange: a site whose menu the repository knows.
      const ref = VenueRef(
        source: MenuSource.website,
        platformId: 'https://cafe-example.co.il/menu?lang=he',
      );
      final fakes = FakeAppDependencies();
      fakes.repository.stub(
        ref,
        const MenuFetchFailed(reason: MenuFetchFailureReason.menuNotFound),
      );
      tester.binding.platformDispatcher.defaultRouteNameTestValue =
          '/venue/website/https://cafe-example.co.il/menu?lang=he';
      addTearDown(
        tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
      );

      // Act
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();

      // Assert: the menu screen for that site, not the not-found page, and
      // Explore under it.
      expect(find.byType(NotFoundScreen), findsNothing);
      final screen = tester.widget<MenuScreen>(find.byType(MenuScreen));
      expect(screen.ref, ref);
      expect(find.text(_en.websiteMenuNotFoundTitle), findsWidgets);
      final route = ModalRoute.of(tester.element(find.byType(MenuScreen)))!;
      expect(route.settings.name, venueRoutePath(ref));
      expect(route.isFirst, isFalse);
    });
  });

  group("a map restaurant's menu address (issue #737)", () {
    /// The store keys a pin opens a menu by: a place OpenStreetMap knows as
    /// a node, a way or a relation, one Overture knows, and one added by
    /// hand (D46, D49).
    const keys = <String>[
      'place/osm:node/42',
      'place/osm:way/123456789',
      'place/osm:relation/7',
      'place/overture:08f2a100d2c3a5ad03ffd9c6fd0d2e8c',
      'place/hand:32.08000,34.78000:0a1b2c3d',
    ];

    for (final source in <MenuSource>[MenuSource.scan, MenuSource.website]) {
      for (final key in keys) {
        test('${source.name} $key is read back from the route the app '
            'writes and from the address the browser shows', () {
          // Arrange
          final ref = VenueRef(source: source, platformId: key);

          // Act
          final written = venueRoutePath(ref);
          final shown = _browserAddress(written);

          // Assert: the browser shows the key's own slashes, so both forms,
          // and the shown one with a slash added, must be read whole.
          expect(shown, '/venue/${source.name}/$key');
          expect(venueRefFromPath(written), ref, reason: written);
          expect(venueRefFromPath(shown), ref, reason: shown);
          expect(venueRefFromPath('$shown/'), ref, reason: '$shown/');
        });
      }
    }

    test('a place key escaped by halves is read as the whole key', () {
      // Assert
      expect(
        venueRefFromPath('/venue/scan/place/osm%3Anode%2F42'),
        const VenueRef(
          source: MenuSource.scan,
          platformId: 'place/osm:node/42',
        ),
      );
    });

    test('a place key with no id, or with an escape that is not UTF-8, is no '
        'menu', () {
      // Assert
      expect(venueRefFromPath('/venue/scan/place/'), isNull);
      expect(venueRefFromPath('/venue/website/place/'), isNull);
      expect(venueRefFromPath('/venue/scan/place/osm%E0%A4'), isNull);
      expect(venueRefFromPath('/venue/scan/place/osm%'), isNull);
    });

    test('a scan that is not keyed by a place still needs one segment', () {
      // Assert: a fingerprint has no slash, so more segments name nothing.
      expect(
        venueRefFromPath('/venue/scan/ab12cd'),
        const VenueRef(source: MenuSource.scan, platformId: 'ab12cd'),
      );
      expect(venueRefFromPath('/venue/scan/ab12cd/more'), isNull);
    });

    testWidgets("a reload at the address the browser shows opens a scan pin's "
        'menu over the map', (tester) async {
      // Arrange: a scanned menu the map opened by its place, which this
      // device keeps.
      const ref = VenueRef(
        source: MenuSource.scan,
        platformId: 'place/osm:node/42',
      );
      final fakes = FakeAppDependencies();
      fakes.repository.stub(
        ref,
        MenuFetched(
          fromCache: true,
          menu: Menu(
            venueRef: ref,
            currency: 'ILS',
            fetchedAt: DateTime.utc(2026, 12),
            venueName: 'Example grill',
            categories: const <MenuCategory>[],
          ),
        ),
      );
      tester.binding.platformDispatcher.defaultRouteNameTestValue =
          _browserAddress(venueRoutePath(ref));
      addTearDown(
        tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
      );

      // Act
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();

      // Assert: that menu, not the not-found page, under the address the
      // app writes, with the map under it.
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(tester.widget<MenuScreen>(find.byType(MenuScreen)).ref, ref);
      expect(fakes.repository.loadCalls.map((call) => call.ref), [ref]);
      final route = ModalRoute.of(tester.element(find.byType(MenuScreen)))!;
      expect(route.settings.name, venueRoutePath(ref));
      expect(route.isFirst, isFalse);
    });
  });

  group('addresses typed loosely (issue #635)', () {
    test('canonicalRoutePath drops one trailing slash and the capitals of a '
        "page's own address", () {
      // Assert
      expect(canonicalRoutePath('/'), '/');
      expect(canonicalRoutePath(''), '');
      expect(canonicalRoutePath('/recent/'), recentRoutePath);
      expect(canonicalRoutePath('/RECENT'), recentRoutePath);
      expect(canonicalRoutePath('/Settings/'), settingsRoutePath);
      expect(canonicalRoutePath('/SCAN'), scanRoutePath);
      expect(canonicalRoutePath('/Saved'), savedRoutePath);
      expect(canonicalRoutePath('/Terms/'), termsRoutePath);
      expect(canonicalRoutePath('/DRINKS'), drinksRoutePath);
      expect(canonicalRoutePath('/index.html'), '/');
      expect(canonicalRoutePath('/INDEX.HTML'), '/');
      // One slash only, and nothing else is touched: a venue's reference
      // is case-sensitive.
      expect(canonicalRoutePath('/recent//'), '/recent/');
      expect(canonicalRoutePath('/venue/scan/AbC/'), '/venue/scan/AbC');
      expect(canonicalRoutePath('/Nonsense'), '/Nonsense');
    });

    test('generateInitialRoutes opens a tab typed with a slash or in '
        'capitals as that tab alone', () {
      // Arrange
      final dependencies = FakeAppDependencies().dependencies;

      for (final (typed, path) in <(String, String)>[
        ('/recent/', savedRoutePath),
        ('/RECENT', savedRoutePath),
        ('/Saved/', savedRoutePath),
        ('/settings/', settingsRoutePath),
        ('/SETTINGS', settingsRoutePath),
        ('/scan/', scanRoutePath),
        ('/SCAN', scanRoutePath),
        ('/scan/?x=1', scanRoutePath),
      ]) {
        // Act
        final routes = generateInitialRoutes(typed, dependencies);

        // Assert
        expect(routes.map((r) => r.settings.name), [path], reason: typed);
      }
    });

    test('generateInitialRoutes opens /index.html as Explore alone, and a '
        'page typed loosely over Explore', () {
      // Arrange
      final dependencies = FakeAppDependencies().dependencies;

      // Act
      final index = generateInitialRoutes('/index.html', dependencies);
      final terms = generateInitialRoutes('/Terms/', dependencies);
      final menu = generateInitialRoutes('/venue/wolt/x/', dependencies);
      final twice = generateInitialRoutes('/recent//', dependencies);

      // Assert
      expect(index.map((r) => r.settings.name), ['/']);
      expect(terms.map((r) => r.settings.name), ['/', termsRoutePath]);
      expect(menu.map((r) => r.settings.name), ['/', '/venue/wolt/x']);
      expect(twice.map((r) => r.settings.name), ['/', '/recent//']);
    });

    /// Starts the app as a browser would on [path].
    Future<void> launchAt(WidgetTester tester, String path) async {
      tester.binding.platformDispatcher.defaultRouteNameTestValue = path;
      addTearDown(
        tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
      );
      await tester.pumpWidget(
        KetoClubApp(dependencies: FakeAppDependencies().dependencies),
      );
      await tester.pumpAndSettle();
    }

    for (final (path, screen) in <(String, Type)>[
      ('/recent/', SavedScreen),
      ('/RECENT', SavedScreen),
      ('/settings/', SettingsScreen),
      ('/Scan', ScanScreen),
      ('/index.html', MapScreen),
    ]) {
      testWidgets('$path opens its page, not the not-found page', (
        tester,
      ) async {
        // Act
        await launchAt(tester, path);

        // Assert: the page, alone, with nothing to go back to.
        expect(find.byType(NotFoundScreen), findsNothing);
        expect(find.byType(screen), findsOneWidget);
        expect(find.byType(BackButton), findsNothing);
      });
    }

    testWidgets('an address with two trailing slashes is still not found', (
      tester,
    ) async {
      // Act
      await launchAt(tester, '/recent//');

      // Assert
      expect(find.byType(NotFoundScreen), findsOneWidget);
    });
  });

  group('generateRoute', () {
    test('builds a route for the home, settings and venue paths', () {
      // Arrange
      final dependencies = FakeAppDependencies().dependencies;

      // Assert
      for (final path in <String>[
        '/',
        scanRoutePath,
        savedRoutePath,
        settingsRoutePath,
        '/venue/wolt/vitrina-lilinblum',
      ]) {
        expect(
          generateRoute(RouteSettings(name: path), dependencies),
          isNotNull,
          reason: 'no route for $path',
        );
      }
    });

    testWidgets('the scan route hands ScanController the scanned-menu '
        'classifier and the pages registry from the dependencies '
        '(issue #89)', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies();
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();

      // Act
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(scanRoutePath);
      await tester.pumpAndSettle();

      // Assert
      final controller = Provider.of<ScanController>(
        tester.element(find.byType(ScanScreen)),
        listen: false,
      );
      expect(controller.classifier, same(fakes.scannedMenuClassifier));
      // The registry is private; a read proves it is the dependencies' one,
      // which the menu screen reads for "View pages".
      final page = ScannedPage(
        mimeType: ScannedPage.jpeg,
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
      );
      controller.addPages(<ScannedPage>[page]);
      final ref = await controller.analysePages();
      expect(ref, isNotNull);
      expect(
        fakes.scannedPages.get(ref!),
        ScannedMenu(pages: <ScannedPage>[page]),
      );
    });

    testWidgets('the scan route hands ScanController the QR scanner '
        '(issue #182)', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies();
      fakes.qrScanner.queuePayload('Table 12');
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();

      // Act
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamed(scanRoutePath);
      await tester.pumpAndSettle();
      final controller = Provider.of<ScanController>(
        tester.element(find.byType(ScanScreen)),
        listen: false,
      );
      await controller.scanQr();

      // Assert
      expect(controller.qrScanner, same(fakes.qrScanner));
      expect(fakes.qrScanner.scanCallCount, 1);
    });

    testWidgets('the navigator uses the key from the dependencies '
        '(issue #182)', (tester) async {
      // Arrange
      final key = GlobalKey<NavigatorState>();
      final base = FakeAppDependencies().dependencies;
      final dependencies = AppDependencies(
        menuRepository: base.menuRepository,
        menuClassifier: base.menuClassifier,
        settingsStore: base.settingsStore,
        notesStore: base.notesStore,
        clock: base.clock,
        logger: base.logger,
        connectivity: base.connectivity,
        externalLinkOpener: base.externalLinkOpener,
        menuSharer: base.menuSharer,
        locationService: base.locationService,
        scannedPages: base.scannedPages,
        navigatorKey: key,
      );

      // Act
      await tester.pumpWidget(KetoClubApp(dependencies: dependencies));
      await tester.pumpAndSettle();

      // Assert
      expect(key.currentState, isNotNull);
      expect(
        key.currentState,
        same(tester.state<NavigatorState>(find.byType(Navigator).first)),
      );
    });

    test('returns null for an unknown path rather than a blank screen', () {
      // Arrange
      final dependencies = FakeAppDependencies().dependencies;

      // Assert
      expect(
        generateRoute(const RouteSettings(name: '/nope'), dependencies),
        isNull,
      );
    });
  });
}
