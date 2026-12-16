// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #312):
// opening a restaurant's website records the visit under the name its menu
// gives, opening it again inside the same window counts the same visit
// (issue #591), and once the cached menu is gone the "Continue with…" row
// still names the venue from the visit history. Removing that menu in
// Recent takes the row away too (R5 T3). (The menu was opened from an
// Explore card until D61 removed Explore's list.)

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/widgets/content_direction.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The restaurant website the user opens.
const String _site = 'https://ember-vine.example';

/// The [VenueRef] [_site] resolves to.
const VenueRef _ref = VenueRef(source: MenuSource.website, platformId: _site);

/// The name the site's menu gives the restaurant.
const String _name = 'Ember & Vine';

/// The site's menu, which names the restaurant, as a website's can.
final Menu _menu = Menu(
  venueRef: _ref,
  venueName: _name,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'dish-1',
          name: 'Grilled Halloumi Salad',
          description: '',
          price: 56,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Visit history flow', () {
    testWidgets(
      "opening a website records its menu's name, a second open counts the "
      'same visit, and Continue names the venue once the cache is gone',
      (tester) async {
        // Setup: the site's menu is stubbed.
        final fakes = FakeAppDependencies();
        fakes.repository.stub(_ref, MenuFetched(menu: _menu));
        await pumpAppOnExplore(tester, fakes);

        // Act: open the website.
        await openLinkOnExplore(tester, _site);

        // Assert: the header names the venue, and the visit is recorded
        // under that name.
        expect(find.text(_name), findsWidgets);
        final first = await fakes.visitHistory.read(_ref);
        expect(first, isNotNull);
        expect(first!.name, _name);
        expect(first.openCount, 1);

        // Act: back to Explore, and open the same website again.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await openLinkOnExplore(tester, _site);

        // Assert: the same visit, since the clock has not moved past the
        // window a reload or a second pass stays inside (issue #591); the
        // name kept.
        final second = await fakes.visitHistory.read(_ref);
        expect(second!.openCount, 1);
        expect(second.name, _name);

        // Act: back, forget every cached menu, and return to Explore so its
        // "Continue with…" row is read again.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await fakes.repository.clearCache();
        await tapAndSettle(tester, navDestination(_en.navSettings));
        await backToExplore(tester);

        // Assert: the row still names the venue, from the history alone.
        expect(await fakes.repository.savedMenus(), isEmpty);
        expect(
          find.text(
            _en.venueSearchContinueWith(
              isolateContent(_name, TextDirection.ltr),
            ),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      "removing the last opened menu in Recent takes it out of Explore's "
      '"Continue with…" row too (R5 T3)',
      (tester) async {
        // Setup: the site's menu is stubbed, and opened once.
        final fakes = FakeAppDependencies();
        fakes.repository.stub(_ref, MenuFetched(menu: _menu));
        await pumpAppOnExplore(tester, fakes);
        await openLinkOnExplore(tester, _site);
        await tester.pageBack();
        await tester.pumpAndSettle();
        final continueRow = find.text(
          _en.venueSearchContinueWith(isolateContent(_name, TextDirection.ltr)),
        );
        expect(continueRow, findsOneWidget);

        // Act: remove the menu in Recent, then return to Explore.
        await tapAndSettle(tester, navDestination(_en.navSaved));
        await tapAndSettle(
          tester,
          find.bySemanticsLabel(_en.savedRemoveSemanticLabel(_name)),
        );
        await backToExplore(tester);

        // Assert: no row offers the removed menu back.
        expect(continueRow, findsNothing);
        expect((await fakes.settingsStore.read()).lastVenue, isNull);
      },
    );
  });
}
