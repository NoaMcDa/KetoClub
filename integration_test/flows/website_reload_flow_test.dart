// Flow test (FLOW_TEST_CONVENTIONS.md; issue #635): a restaurant's own
// site opened in a web browser, then the page reloaded.
//
// The address bar of a website menu holds the site's own address unescaped
// (`/venue/website/https://www.cafe-example.co.il/menu?lang=he`): Flutter's
// web engine decodes a route's name once before it writes the address
// (`test/app_test.dart` pins that rule against the engine's own
// expression). A reload, a bookmark or a link shared from the address bar
// starts the app at exactly that address, so the flow does the same: it
// opens the site from Explore, reads the address the menu's route carries,
// and starts the app again at the address a browser would show for it.
// The menu repository is the harness's fake, scripted with the site's
// menu; the venue search is told it cannot run, as in a browser.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/app.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/screens/not_found_screen.dart';
import 'package:ketoclub/screens/saved_screen.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// What the user types: a site's menu page, with a query string.
const String _typed = 'www.cafe-example.co.il/menu?lang=he';

/// The reference Explore makes of [_typed].
const VenueRef _site = VenueRef(
  source: MenuSource.website,
  platformId: 'https://www.cafe-example.co.il/menu?lang=he',
);

/// What the browser's address bar holds while that menu is open.
const String _address =
    '/venue/website/https://www.cafe-example.co.il/menu?lang=he';

/// The site's menu: two invented dishes.
Menu _menu() => Menu(
  venueRef: _site,
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  venueName: 'קפה לדוגמה',
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'mains',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: 'סלמון בגריל',
          description: 'עם ירקות ירוקים',
          price: 0,
          options: <DishOption>[],
        ),
        Dish(
          id: 'd2',
          name: 'סטייק אנטריקוט',
          description: 'עם חמאת עשבים',
          price: 0,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// Fakes wired as a browser, the site answering [result]. Explore lists no
/// restaurant on any platform since D61, so nothing else needs setting.
FakeAppDependencies _browser(MenuFetchResult result) {
  final fakes = FakeAppDependencies();
  fakes.repository.stub(_site, result);
  return fakes;
}

/// Types [_typed] into Explore's field and submits it from the keyboard.
Future<void> _openSite(WidgetTester tester) async {
  await enterText(tester, _typed);
  await tester.testTextInput.receiveAction(TextInputAction.go);
  await tester.pumpAndSettle();
}

/// The name of the route the menu screen sits on.
String _menuRouteName(WidgetTester tester) =>
    ModalRoute.of(tester.element(find.byType(MenuScreen)))!.settings.name!;

/// Starts the app afresh at [address] over the same [fakes], as a browser
/// does on a reload or on a link opened in a new tab.
Future<void> _reloadAt(
  WidgetTester tester,
  FakeAppDependencies fakes,
  String address,
) async {
  tester.binding.platformDispatcher.defaultRouteNameTestValue = address;
  addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
  await tester.pumpWidget(
    KetoClubApp(key: UniqueKey(), dependencies: fakes.dependencies),
  );
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('website menu reload flow', () {
    testWidgets("a website menu's address opens the same menu after a "
        'reload, and Back lands on the map', (tester) async {
      // Setup
      // Tall enough for both dishes: the menu's list is built lazily.
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fakes = _browser(MenuFetched(menu: _menu()));
      await pumpAppOnExplore(tester, fakes);

      // Act: open the site from Explore.
      await _openSite(tester);

      // Assert: its menu, on a route whose name the browser shows decoded
      // once: the site's own address, path and query string intact.
      expect(find.text('סלמון בגריל'), findsOneWidget);
      expect(Uri.decodeComponent(_menuRouteName(tester)), _address);

      // Act: reload the page at the address in the address bar.
      await _reloadAt(tester, fakes, _address);

      // Assert: the same menu, not "Page not found", under the address
      // the app writes.
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(tester.widget<MenuScreen>(find.byType(MenuScreen)).ref, _site);
      expect(find.text('סלמון בגריל'), findsOneWidget);
      expect(find.text('סטייק אנטריקוט'), findsOneWidget);
      expect(Uri.decodeComponent(_menuRouteName(tester)), _address);

      // Act: the browser's Back.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Assert: the first page was under it, the map since issue #653.
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(MenuScreen), findsNothing);
    });

    testWidgets('the page of a site that has no menu survives a reload '
        'too, and so does the link the app itself writes', (tester) async {
      // Setup
      final fakes = _browser(
        const MenuFetchFailed(reason: MenuFetchFailureReason.menuNotFound),
      );
      await pumpAppOnExplore(tester, fakes);
      await _openSite(tester);
      final written = _menuRouteName(tester);

      // Assert: the page that says no menu was found there.
      expect(find.text(_en.websiteMenuNotFoundTitle), findsWidgets);

      // Act: reload at the browser's address.
      await _reloadAt(tester, fakes, _address);

      // Assert
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(find.text(_en.websiteMenuNotFoundTitle), findsWidgets);
      expect(
        find.text(_en.websiteMenuNotFound('www.cafe-example.co.il')),
        findsOneWidget,
      );

      // Act: open the percent-encoded link the app writes, as "Copy link"
      // on a platform's page gives it.
      await _reloadAt(tester, fakes, written);

      // Assert
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(tester.widget<MenuScreen>(find.byType(MenuScreen)).ref, _site);
    });

    testWidgets('a tab address typed with a trailing slash or in capitals '
        'opens that tab, and /index.html opens the map', (tester) async {
      // Setup
      final fakes = _browser(MenuFetched(menu: _menu()));

      // Act / Assert
      await _reloadAt(tester, fakes, '/recent/');
      expect(find.byType(SavedScreen), findsOneWidget);
      expect(find.byType(NotFoundScreen), findsNothing);

      await _reloadAt(tester, fakes, '/RECENT');
      expect(find.byType(SavedScreen), findsOneWidget);

      await _reloadAt(tester, fakes, '/index.html');
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(NotFoundScreen), findsNothing);
    });
  });
}
