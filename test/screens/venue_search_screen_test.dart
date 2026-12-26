// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/drinks_guide_screen.dart';
import 'package:ketoclub/screens/venue_search_screen.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/venue_search_controller.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/komeet_mark.dart';
import 'package:ketoclub/widgets/legal_links.dart';
import 'package:ketoclub/widgets/offline_banner.dart';
import 'package:provider/provider.dart';

import '../fakes/chosen_preferences.dart';
import '../fakes/fake_clock.dart';
import '../fakes/fake_connectivity.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

/// Gives the test a surface tall enough that the whole page is laid out,
/// the same helper `menu_screen_test.dart` uses.
void _useTallSurface(WidgetTester tester, {Size size = const Size(800, 2400)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Pumps the real [VenueSearchScreen] over a real
/// [VenueSearchController], recording every route name pushed via
/// [Navigator.pushNamed] into [pushedNames], and each push's arguments
/// into [pushedArguments] when given.
Future<void> _pump(
  WidgetTester tester, {
  required VenueSearchController controller,
  required List<String> pushedNames,
  List<Object?>? pushedArguments,
  Locale locale = const Locale('en'),
  Connectivity? connectivity,
  bool autofocusSearch = false,
  Size? surface,
  DietPreferencesController? preferences,
}) {
  if (surface == null) {
    _useTallSurface(tester);
  } else {
    _useTallSurface(tester, size: surface);
  }
  return tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<VenueSearchController>.value(value: controller),
        ChangeNotifierProvider<DietPreferencesController?>.value(
          value: preferences,
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: VenueSearchScreen(
          autofocusSearch: autofocusSearch,
          connectivity: connectivity ?? FakeConnectivity(),
        ),
        onGenerateRoute: (settings) {
          pushedNames.add(settings.name ?? '');
          pushedArguments?.add(settings.arguments);
          return MaterialPageRoute<void>(
            builder: (_) => const SizedBox.shrink(),
            settings: settings,
          );
        },
      ),
    ),
  );
}

/// Types [text] into the website field and lets the screen rebuild.
Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
}

/// The localised strings of the pumped screen.
AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(VenueSearchScreen)))!;

/// The Continue row's text for [name] in the English interface: the name
/// in an isolate of its own direction (issue #636).
String _continueWith(AppLocalizations l10n, String name) =>
    l10n.venueSearchContinueWith(isolateContent(name, TextDirection.ltr));

void main() {
  group('VenueSearchScreen', () {
    late FakeSettingsStore settingsStore;
    late FakeMenuRepository repository;
    late FakeVisitHistoryStore history;
    late VenueSearchController controller;
    late List<String> pushedNames;

    setUp(() {
      history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)));
      settingsStore = FakeSettingsStore();
      repository = FakeMenuRepository();
      controller = VenueSearchController(
        settingsStore,
        repository,
        visitHistory: history,
      );
      pushedNames = <String>[];
    });

    testWidgets('a fresh install shows no consent banner: using the app '
        'accepts the terms (issue #604)', (tester) async {
      // Arrange / Act: a virgin settings store.
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);

      // Assert: no banner, and nothing that asks about analysis.
      expect(find.byType(AppNotice), findsNothing);
      expect(find.text(l10n.settingsConsentTitle), findsNothing);
      expect(find.text(l10n.settingsConsentAccept), findsNothing);
    });

    testWidgets(
      'build renders the logo mark, the title and the website field',
      (tester) async {
        // Act
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        final l10n = _l10n(tester);

        // Assert: the brand is a logo mark, not a text label (#232).
        final handle = tester.ensureSemantics();
        expect(find.bySemanticsLabel(appName), findsOneWidget);
        expect(find.byType(KomeetMark), findsOneWidget);
        expect(find.text(appName), findsNothing);
        handle.dispose();
        expect(find.text(l10n.discoveryTitle), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        expect(find.text(l10n.venueSearchLabelWeb), findsOneWidget);
      },
    );

    testWidgets('build has no app bar: Settings is reached from the bottom nav '
        'shell, not a duplicate icon here', (tester) async {
      // Act
      await _pump(tester, controller: controller, pushedNames: pushedNames);

      // Assert
      expect(find.byType(AppBar), findsNothing);
      expect(find.byIcon(Icons.settings), findsNothing);
    });
    testWidgets('the drinks guide card sits under the ways in, '
        'below the field, and tapping it pushes /drinks (issue #257)', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);

      // Assert: the card sits below the field.
      expect(find.byIcon(Icons.local_bar), findsOneWidget);
      expect(find.text(l10n.discoveryDrinksGuideCard), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(l10n.discoveryDrinksGuideCard)).dy,
        greaterThan(tester.getBottomLeft(find.byType(TextField)).dy),
      );

      // Act
      await tester.tap(find.text(l10n.discoveryDrinksGuideCard));
      await tester.pumpAndSettle();

      // Assert
      expect(pushedNames, contains(drinksRoutePath));
    });
    testWidgets('links to the legal pages and the contact form (D102)', (
      tester,
    ) async {
      for (final (key, path) in [
        (legalPrivacyLinkKey, privacyRoutePath),
        (legalTermsLinkKey, termsRoutePath),
        (legalContactLinkKey, contactRoutePath),
      ]) {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await tester.pumpAndSettle();

        // Act
        await tester.ensureVisible(find.byKey(key));
        await tester.tap(find.byKey(key));
        await tester.pumpAndSettle();

        // Assert
        expect(pushedNames.last, path);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
    testWidgets('the drinks guide, which is about carbs, is offered only '
        'to someone who counts them (#791)', (tester) async {
      for (final (profiles, offered) in <(Set<DietProfile>, bool)>[
        ({DietProfile.keto}, true),
        ({DietProfile.lowCarb}, true),
        ({DietProfile.vegan, DietProfile.lowCarb}, true),
        ({DietProfile.vegan}, false),
        ({DietProfile.glutenFree, DietProfile.dairyFree}, false),
      ]) {
        // Act
        await _pump(
          tester,
          controller: controller,
          pushedNames: pushedNames,
          preferences: await chosenPreferences(profiles),
        );
        await tester.pumpAndSettle();

        // Assert
        expect(
          find.text(_l10n(tester).discoveryDrinksGuideCard),
          offered ? findsOneWidget : findsNothing,
          reason: '$profiles',
        );
      }
    });

    testWidgets(
      'typing a link that names nothing says the field wants a website',
      (tester) async {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);

        // Act
        await tester.enterText(
          find.byType(TextField),
          // A short link: what it opens is known only behind a redirect.
          'https://cafe.app.link/x',
        );
        await tester.pump();

        // Assert
        expect(find.text(_l10n(tester).venueSearchInvalidWeb), findsOneWidget);
      },
    );
    testWidgets('typing a Wolt link that names no venue shows no invalid '
        'message (issue #934)', (tester) async {
      // Arrange
      await _pump(tester, controller: controller, pushedNames: pushedNames);

      // Act: it opens the page that says Wolt is not read.
      await tester.enterText(find.byType(TextField), 'wolt.com/en/discovery');
      await tester.pump();

      // Assert
      expect(find.text(_l10n(tester).venueSearchInvalidWeb), findsNothing);
    });
    testWidgets('an empty field shows no invalid message', (tester) async {
      // Arrange
      await _pump(tester, controller: controller, pushedNames: pushedNames);

      // Assert: nothing typed yet.
      expect(find.text(_l10n(tester).venueSearchInvalidWeb), findsNothing);
    });
    testWidgets('a controller that already holds an address puts it back '
        'in the field (issue #233)', (tester) async {
      // Arrange: the app-lifetime controller, typed into before the screen
      // was last left.
      controller.setInput('www.mezcal.co.il');

      // Act
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      await tester.pumpAndSettle();

      // Assert
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'www.mezcal.co.il',
      );
      expect(find.byTooltip(_l10n(tester).venueSearchOpenLink), findsOneWidget);
    });

    testWidgets('there is no open arrow before a link, nor for a plain name', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, controller: controller, pushedNames: pushedNames);

      // Assert: nothing typed yet.
      expect(find.byTooltip(_l10n(tester).venueSearchOpenLink), findsNothing);

      // Act
      await _type(tester, 'pizza');

      // Assert: a bare word offers no open action either.
      expect(find.byTooltip(_l10n(tester).venueSearchOpenLink), findsNothing);
    });

    testWidgets('a hyphenated bare slug is a name: no open icon', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, controller: controller, pushedNames: pushedNames);

      // Act
      await _type(tester, 'vitrina-lilinblum');

      // Assert
      expect(find.byTooltip(_l10n(tester).venueSearchOpenLink), findsNothing);
    });

    testWidgets('a pasted link shows the open icon, which goes away when '
        'the text stops being a link', (tester) async {
      // Arrange
      await _pump(tester, controller: controller, pushedNames: pushedNames);

      // Act
      await _type(tester, 'wolt.com/en/isr/tel-aviv/restaurant/vitrina');

      // Assert
      final open = find.byTooltip(_l10n(tester).venueSearchOpenLink);
      expect(open, findsOneWidget);

      // Act
      await _type(tester, 'vitrina');

      // Assert
      expect(open, findsNothing);
    });

    testWidgets(
      'tapping the open icon pushes the venue route path for a Wolt link, '
      'whose page says Komeet does not open it (D61)',
      (tester) async {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await _type(
          tester,
          'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum',
        );

        // Act
        await tester.tap(find.byTooltip(_l10n(tester).venueSearchOpenLink));
        await tester.pumpAndSettle();

        // Assert
        expect(pushedNames, contains('/venue/wolt/vitrina-lilinblum'));
      },
    );

    testWidgets(
      'a pasted 10bis id resolves and pushes a tenbis venue route; the '
      "platformNotRead page it meets there is MenuScreen's job (D61)",
      (tester) async {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await tester.enterText(find.byType(TextField), '123456');
        await tester.pump();

        // Act
        await tester.tap(find.byTooltip(_l10n(tester).venueSearchOpenLink));
        await tester.pumpAndSettle();

        // Assert
        expect(pushedNames, contains('/venue/tenbis/123456'));
      },
    );

    testWidgets('submitting a pasted Wolt link from the keyboard opens it', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      await tester.enterText(
        find.byType(TextField),
        'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina',
      );

      // Act
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();

      // Assert
      expect(pushedNames, contains('/venue/wolt/vitrina'));
    });
    testWidgets(
      'build shows the offline banner while Connectivity reports offline '
      '(issue #68)',
      (tester) async {
        // Act
        await _pump(
          tester,
          controller: controller,
          pushedNames: pushedNames,
          connectivity: FakeConnectivity(online: false),
        );
        await tester.pumpAndSettle();
        final l10n = _l10n(tester);

        // Assert
        expect(find.byType(OfflineBanner), findsOneWidget);
        expect(find.text(l10n.offlineBannerMessage), findsOneWidget);
      },
    );

    testWidgets(
      'build shows no offline banner while Connectivity reports online '
      '(issue #68)',
      (tester) async {
        // Act
        await _pump(
          tester,
          controller: controller,
          pushedNames: pushedNames,
          connectivity: FakeConnectivity(),
        );
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_l10n(tester).offlineBannerMessage), findsNothing);
      },
    );
    testWidgets('no lastVenue stored shows no Continue row (issue #55)', (
      tester,
    ) async {
      // Act
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byIcon(Icons.history), findsNothing);
    });

    testWidgets(
      'launch with a stored lastVenue shows the Continue row and tapping '
      'it navigates to the venue route (issue #55)',
      (tester) async {
        // Arrange
        const ref = VenueRef(source: MenuSource.wolt, platformId: 'vitrina');
        await settingsStore.write(const AppSettings(lastVenue: ref));
        repository.seedCache(
          CachedMenu(
            menu: Menu(
              venueRef: ref,
              venueName: 'Vitrina',
              currency: 'ILS',
              fetchedAt: DateTime.utc(2026),
              categories: const <MenuCategory>[],
            ),
          ),
        );

        // Act
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await tester.pumpAndSettle();
        final l10n = _l10n(tester);

        // Assert: the row shows the cached venue name.
        expect(find.text(_continueWith(l10n, 'Vitrina')), findsOneWidget);

        // Act: tap it.
        await tester.tap(find.text(_continueWith(l10n, 'Vitrina')));
        await tester.pumpAndSettle();

        // Assert
        expect(pushedNames, contains('/venue/wolt/vitrina'));
      },
    );

    testWidgets('the Continue row and the drinks card show the focus ring '
        'and clip their tint to the rounded card (R5 T18)', (tester) async {
      // Arrange
      const ref = VenueRef(source: MenuSource.wolt, platformId: 'vitrina');
      await settingsStore.write(const AppSettings(lastVenue: ref));
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);

      for (final text in [
        _continueWith(l10n, 'Vitrina'),
        l10n.discoveryDrinksGuideCard,
      ]) {
        // Assert: the card clips, inside a focus ring.
        final card = find.ancestor(
          of: find.text(text),
          matching: find.byType(Card),
        );
        expect(tester.widget<Card>(card).clipBehavior, Clip.antiAlias);
        expect(
          find.ancestor(of: card, matching: find.byType(FocusRing)),
          findsOneWidget,
        );
      }
    });

    testWidgets('the Continue row holds to two lines, however long the '
        'name (issue #624)', (tester) async {
      // Arrange
      const ref = VenueRef(source: MenuSource.wolt, platformId: 'vitrina');
      const name =
          'A restaurant with a very long name that goes on and on, far '
          'past what two lines of a phone can hold, and then some more, '
          'and more again after that';
      await settingsStore.write(const AppSettings(lastVenue: ref));
      history.seed(
        VisitEntry(
          ref: ref,
          name: name,
          firstOpenedAt: DateTime.utc(2026),
          lastOpenedAt: DateTime.utc(2026),
          openCount: 1,
        ),
      );
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);

      // Act
      final row = find.text(_continueWith(l10n, name));
      final title = tester.widget<Text>(row);
      final style = DefaultTextStyle.of(tester.element(row)).style;

      // Assert: two lines of the row's own text, cut with an ellipsis.
      expect(title.maxLines, 2);
      expect(title.overflow, TextOverflow.ellipsis);
      expect(
        tester.getSize(row).height,
        lessThanOrEqualTo(2 * style.fontSize! * (style.height ?? 1.5) + 1),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Continue row names the venue from the visit history '
        'and passes its name and city to the route (issue #312)', (
      tester,
    ) async {
      // Arrange: no cached menu; only the history remembers the venue.
      const ref = VenueRef(source: MenuSource.wolt, platformId: 'vitrina');
      await settingsStore.write(const AppSettings(lastVenue: ref));
      history.seed(
        VisitEntry(
          ref: ref,
          name: 'Vitrina',
          city: 'Tel Aviv',
          firstOpenedAt: DateTime.utc(2026),
          lastOpenedAt: DateTime.utc(2026),
          openCount: 2,
        ),
      );
      final arguments = <Object?>[];
      await _pump(
        tester,
        controller: controller,
        pushedNames: pushedNames,
        pushedArguments: arguments,
      );
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);

      // Act
      await tester.tap(find.text(_continueWith(l10n, 'Vitrina')));
      await tester.pumpAndSettle();

      // Assert
      expect(pushedNames.last, '/venue/wolt/vitrina');
      expect(
        arguments.last,
        const VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv'),
      );
    });

    testWidgets('a Continue row known by its slug alone passes no name to '
        'the route (issue #312)', (tester) async {
      // Arrange
      const ref = VenueRef(source: MenuSource.wolt, platformId: 'vitrina');
      await settingsStore.write(const AppSettings(lastVenue: ref));
      final arguments = <Object?>[];
      await _pump(
        tester,
        controller: controller,
        pushedNames: pushedNames,
        pushedArguments: arguments,
      );
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);

      // Act
      await tester.tap(find.text(_continueWith(l10n, 'Vitrina')));
      await tester.pumpAndSettle();

      // Assert: the slug in words is shown (#695), never recorded as the
      // venue's name.
      expect(arguments.last, const VenueOpenHint());
    });

    testWidgets('the Continue row names the menu just left on the way back '
        'to Explore (issue #636)', (tester) async {
      // Arrange: menu A is the last one opened.
      const first = VenueRef(source: MenuSource.wolt, platformId: 'vitrina');
      const second = VenueRef(source: MenuSource.wolt, platformId: 'ember');
      await settingsStore.write(const AppSettings(lastVenue: first));
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      await tester.pumpAndSettle();
      final l10n = _l10n(tester);

      // Act: open A from the row; while it is open, B becomes the last menu
      // (the menu screen saves it), then come back.
      await tester.tap(find.text(_continueWith(l10n, 'Vitrina')));
      await tester.pumpAndSettle();
      await settingsStore.write(const AppSettings(lastVenue: second));
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_continueWith(l10n, 'Ember')), findsOneWidget);
      expect(find.text(_continueWith(l10n, 'Vitrina')), findsNothing);
    });

    testWidgets('the Continue row appears on the way back from the first '
        'menu opened (issue #636)', (tester) async {
      // Arrange: nothing opened yet.
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.history), findsNothing);

      // Act: a link pasted into the field opens its menu, which saves
      // itself as the last one; the user comes back.
      await _type(tester, 'https://wolt.com/en/isr/tel-aviv/restaurant/x1');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(pushedNames, ['/venue/wolt/x1']);
      await settingsStore.write(
        const AppSettings(
          lastVenue: VenueRef(source: MenuSource.wolt, platformId: 'x1'),
        ),
      );
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_continueWith(_l10n(tester), 'X1')), findsOneWidget);
    });

    testWidgets("a Hebrew menu's name stands in an isolate of its own in "
        'the English row, so its closing dots stay at its end '
        '(issue #636)', (tester) async {
      // Arrange
      const ref = VenueRef(source: MenuSource.scan, platformId: 'abc123');
      const name = 'סלט יווני גדול, חומוס / מסבחה עם פיתה חמה…';
      await settingsStore.write(const AppSettings(lastVenue: ref));
      history.seed(
        VisitEntry(
          ref: ref,
          name: name,
          firstOpenedAt: DateTime.utc(2026),
          lastOpenedAt: DateTime.utc(2026),
          openCount: 1,
        ),
      );

      // Act
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      await tester.pumpAndSettle();

      // Assert: right-to-left isolate, the name, pop directional isolate.
      expect(
        find.text(_l10n(tester).venueSearchContinueWith('\u2067$name\u2069')),
        findsOneWidget,
      );
    });
    group('content width on a wide window (issue #221)', () {
      /// The card under the way in titled [title].
      Rect card(WidgetTester tester, String title) => tester.getRect(
        find.ancestor(of: find.text(title), matching: find.byType(Card)),
      );

      testWidgets('at 1440px the column is no wider than its own cap and '
          'sits centred in the window (issue #222)', (tester) async {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        tester.view.physicalSize = const Size(1440, 2400);
        await tester.pumpAndSettle();
        final l10n = _l10n(tester);

        // Act
        final website = card(tester, l10n.discoveryWebWebsiteTitle);
        final scan = card(tester, l10n.discoveryWebScanTitle);

        // Assert: the column is capped at discoveryMaxWidth, not the
        // reading screens' 680, and centred, with the 20px gutters
        // inside it.
        const gutter = (1440 - discoveryMaxWidth) / 2 + 20;
        expect(scan.right - website.left, discoveryMaxWidth - 40);
        expect(scan.right - website.left, greaterThan(contentMaxWidth));
        expect(website.left, closeTo(gutter, 0.01));
        expect(scan.right, closeTo(1440 - gutter, 0.01));
        expect(tester.takeException(), isNull);
      });

      testWidgets('at 390px a way in spans the phone width inside the 20px '
          'gutters', (tester) async {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        tester.view.physicalSize = const Size(390, 2400);
        await tester.pumpAndSettle();

        // Act
        final website = card(tester, _l10n(tester).discoveryWebWebsiteTitle);

        // Assert
        expect(website.left, 20);
        expect(website.width, 350);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets("the screen's title is a heading for a screen reader "
        '(issue #594)', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();

      // Act
      await _pump(tester, controller: controller, pushedNames: pushedNames);
      await tester.pump();

      // Assert
      final title = _l10n(tester).discoveryTitle;
      expect(
        tester.getSemantics(find.text(title)),
        isSemantics(label: title, isHeader: true),
      );
      handle.dispose();
    });

    group('search autofocus (issue #264)', () {
      /// Whether the pumped screen's search field holds primary focus.
      bool searchFocused(WidgetTester tester) => tester
          .widget<TextField>(find.byType(TextField))
          .focusNode!
          .hasPrimaryFocus;

      testWidgets('takes focus on open when autofocusSearch is on', (
        tester,
      ) async {
        // Arrange & Act
        await _pump(
          tester,
          controller: controller,
          pushedNames: pushedNames,
          autofocusSearch: true,
        );
        await tester.pump();

        // Assert
        expect(searchFocused(tester), isTrue);
      });

      testWidgets('defaults to off, on the web build too (issue #594)', (
        tester,
      ) async {
        // Arrange & Act
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await tester.pump();

        // Assert
        expect(searchFocused(tester), isFalse);
      });
    });
    group('the ways in, on every device (issue #574, D61)', () {
      testWidgets('the address field reads left to right in the Hebrew '
          'interface (issue #636)', (tester) async {
        // Arrange & Act
        await _pump(
          tester,
          controller: controller,
          pushedNames: pushedNames,
          locale: const Locale('he'),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField),
          'www.cafe-example.co.il',
        );
        await tester.pump();

        // Assert: the text, its caret and the hint start at the left.
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.textDirection, TextDirection.ltr);
        expect(field.decoration!.hintTextDirection, TextDirection.ltr);
        final editable = tester.widget<EditableText>(find.byType(EditableText));
        expect(editable.textDirection, TextDirection.ltr);
        expect(
          Directionality.of(tester.element(find.byType(TextField))),
          TextDirection.rtl,
        );
      });

      testWidgets('says what works instead, and promises no location, name '
          'search or Wolt menu', (tester) async {
        // Arrange & Act
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await tester.pumpAndSettle();
        final l10n = _l10n(tester);

        // Assert: the line, then the two ways in, one control each (issue
        // #607): the field in the website card, the Scan tab's button in
        // the other.
        expect(find.text(l10n.discoveryWebBody), findsOneWidget);
        expect(find.text(l10n.discoveryWebWebsiteTitle), findsOneWidget);
        expect(find.text(l10n.discoveryWebScanTitle), findsOneWidget);
        expect(
          find.descendant(
            of: find.ancestor(
              of: find.text(l10n.discoveryWebWebsiteTitle),
              matching: find.byType(Card),
            ),
            matching: find.byType(TextField),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.ancestor(
              of: find.text(l10n.discoveryWebScanTitle),
              matching: find.byType(Card),
            ),
            matching: find.widgetWithText(FilledButton, l10n.actionOpenScan),
          ),
          findsOneWidget,
        );
        expect(find.byType(FilledButton), findsOneWidget);
        expect(find.byType(OutlinedButton), findsNothing);

        // Assert: no list, location or retry, on a phone as in a browser.
        expect(find.byTooltip(l10n.discoveryChooseLocation), findsNothing);
        expect(find.text(l10n.actionRetry), findsNothing);
        expect(find.text(l10n.venueSearchLabelWeb), findsOneWidget);
        expect(find.text(l10n.venueSearchHintWeb), findsOneWidget);
        expect(l10n.venueSearchHintWeb, isNot(contains('Wolt')));
        expect(l10n.venueSearchInvalidWeb, isNot(contains('Wolt')));
        expect(l10n.discoveryWebWebsiteTitle, isNot(contains('Wolt')));
        // The line names what is not opened, never the device.
        expect(l10n.discoveryWebBody, contains('Wolt'));
        expect(l10n.discoveryWebBody, isNot(contains('browser')));

        // The drinks guide is still there: it needs no list.
        expect(find.text(l10n.discoveryDrinksGuideCard), findsOneWidget);
      });

      testWidgets('"Paste or scan a menu" switches to the Scan tab', (
        tester,
      ) async {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await tester.pumpAndSettle();

        // Act
        await tester.tap(find.text(_l10n(tester).actionOpenScan));
        await tester.pumpAndSettle();

        // Assert
        expect(pushedNames, <String>['/scan']);
      });

      for (final (label, size, locale, sideBySide) in [
        ('a desktop window', const Size(1440, 900), 'en', true),
        ('a phone', const Size(390, 844), 'en', false),
        // From a 640px window, not from a 640px column (issue #624).
        ('a 640px window', const Size(640, 900), 'en', true),
        ('a 640px window in Hebrew', const Size(640, 900), 'he', true),
        ('a 639px window', const Size(639, 900), 'en', false),
        ('an 840px window in Hebrew', const Size(840, 900), 'he', true),
      ]) {
        testWidgets('on $label the two ways in sit '
            '${sideBySide ? 'side by side, of one height' : 'one above the '
                      'other'} (issues #607, #624)', (tester) async {
          // Arrange
          await _pump(
            tester,
            controller: controller,
            pushedNames: pushedNames,
            locale: Locale(locale),
          );
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();
          final l10n = _l10n(tester);

          // Act
          Rect card(String title) => tester.getRect(
            find.ancestor(of: find.text(title), matching: find.byType(Card)),
          );
          final website = card(l10n.discoveryWebWebsiteTitle);
          final scan = card(l10n.discoveryWebScanTitle);

          // Assert
          if (sideBySide) {
            expect(website.top, scan.top);
            expect(website.height, scan.height);
            expect(website.width, scan.width);
            // The website card comes first in reading order.
            if (locale == 'he') {
              expect(scan.right, lessThan(website.left));
            } else {
              expect(website.right, lessThan(scan.left));
            }
            // The column is used: the two cards span most of it.
            final column = size.width < discoveryMaxWidth
                ? size.width
                : discoveryMaxWidth;
            expect(website.width + scan.width, greaterThan(column - 80));
          } else {
            expect(website.bottom, lessThan(scan.top));
            expect(website.width, scan.width);
          }
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('a submitted website opens its menu, a bare domain too', (
        tester,
      ) async {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await tester.pumpAndSettle();

        // Act
        await tester.enterText(find.byType(TextField), 'mezcal.co.il');
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pumpAndSettle();

        // Assert
        expect(pushedNames, <String>[
          venueRoutePath(
            const VenueRef(
              source: MenuSource.website,
              platformId: 'https://mezcal.co.il',
            ),
          ),
        ]);
      });

      testWidgets('an opened address leaves the field empty, so the next '
          'one typed is not appended to it (issue #624)', (tester) async {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await tester.pumpAndSettle();
        final l10n = _l10n(tester);

        // Act: open a site, then come back from its page.
        await tester.enterText(find.byType(TextField), 'www.nanuchka.co.il');
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pumpAndSettle();
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();

        // Assert: nothing stale in the field or behind it, and no "Open
        // link" for an address already opened.
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.controller!.text, isEmpty);
        expect(controller.input, isEmpty);
        expect(controller.resolved, isNull);
        expect(find.byTooltip(l10n.venueSearchOpenLink), findsNothing);
        expect(find.text(l10n.venueSearchInvalidWeb), findsNothing);

        // Act: the next address opens as typed.
        await tester.enterText(find.byType(TextField), 'mezcal.co.il');
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pumpAndSettle();

        // Assert
        expect(
          pushedNames.last,
          venueRoutePath(
            const VenueRef(
              source: MenuSource.website,
              platformId: 'https://mezcal.co.il',
            ),
          ),
        );
      });

      testWidgets("the field's open arrow empties the field too (issue "
          '#624)', (tester) async {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await tester.pumpAndSettle();

        // Act
        await _type(tester, 'www.nanuchka.co.il');
        await tester.tap(find.byTooltip(_l10n(tester).venueSearchOpenLink));
        await tester.pumpAndSettle();

        // Assert: emptied under the page it opened.
        expect(pushedNames, hasLength(1));
        expect(controller.input, isEmpty);
        expect(
          tester
              .widget<TextField>(find.byType(TextField, skipOffstage: false))
              .controller!
              .text,
          isEmpty,
        );
      });

      testWidgets('a submitted name opens nothing and says the field wants '
          'a website, until the next keystroke', (tester) async {
        // Arrange
        await _pump(tester, controller: controller, pushedNames: pushedNames);
        await tester.pumpAndSettle();
        final l10n = _l10n(tester);

        // Act
        await tester.enterText(find.byType(TextField), 'pizza');
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(l10n.venueSearchInvalidWeb), findsNothing);
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(l10n.venueSearchInvalidWeb), findsOneWidget);
        expect(pushedNames, isEmpty);

        // Act
        await tester.enterText(find.byType(TextField), 'pizzas');
        await tester.pump();

        // Assert
        expect(find.text(l10n.venueSearchInvalidWeb), findsNothing);
      });

      testWidgets('a pasted Wolt link opens its route, which explains '
          'itself, with the link along to copy (issue #606, D61)', (
        tester,
      ) async {
        // Arrange
        final arguments = <Object?>[];
        await _pump(
          tester,
          controller: controller,
          pushedNames: pushedNames,
          pushedArguments: arguments,
        );
        await tester.pumpAndSettle();
        const link = 'https://wolt.com/he/isr/herzliya/restaurant/some-venue';

        // Act
        await tester.enterText(find.byType(TextField), ' $link ');
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pumpAndSettle();

        // Assert
        expect(pushedNames, <String>['/venue/wolt/some-venue']);
        expect(arguments, <Object?>[const VenueOpenHint(link: link)]);
      });

      testWidgets("the field's open arrow sends the link along too", (
        tester,
      ) async {
        // Arrange
        final arguments = <Object?>[];
        await _pump(
          tester,
          controller: controller,
          pushedNames: pushedNames,
          pushedArguments: arguments,
        );
        await tester.pumpAndSettle();

        // Act
        await _type(tester, 'wolt.com/he/isr/tel-aviv/restaurant/some-venue');
        await tester.tap(find.byTooltip(_l10n(tester).venueSearchOpenLink));
        await tester.pumpAndSettle();

        // Assert: a link with no scheme reads as https, as it opens.
        expect(arguments, <Object?>[
          const VenueOpenHint(
            link: 'https://wolt.com/he/isr/tel-aviv/restaurant/some-venue',
          ),
        ]);
      });

      testWidgets('under Hebrew the notice and the field read in Hebrew', (
        tester,
      ) async {
        // Arrange & Act
        await _pump(
          tester,
          controller: controller,
          pushedNames: pushedNames,
          locale: const Locale('he'),
        );
        await tester.pumpAndSettle();
        final l10n = _l10n(tester);

        // Assert
        expect(l10n.localeName, 'he');
        expect(find.text(l10n.discoveryWebBody), findsOneWidget);
        expect(find.text(l10n.discoveryWebWebsiteTitle), findsOneWidget);
        expect(find.text(l10n.discoveryWebScanTitle), findsOneWidget);
        expect(find.text(l10n.actionOpenScan), findsOneWidget);
        expect(find.text(l10n.venueSearchLabelWeb), findsOneWidget);
        expect(l10n.discoveryWebBody, contains('מ‑Wolt'));
      });
    });
  });
}
