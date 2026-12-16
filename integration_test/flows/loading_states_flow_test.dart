// Flow test (FLOW_TEST_CONVENTIONS.md; issues #450, #451): a menu's wait.
// The user opens a restaurant's website and, while its menu is read, sees
// the steak, the egg and the lettuce circling beside "Reading the menu…"
// and a line of kitchen talk that changes as the wait goes on, over
// placeholder dish cards. When the menu answers, its dishes replace all of
// it and nothing is left moving.
//
// This flow watched Explore's first wait, for the device's location, until
// D61 removed Explore's list and that wait with it; the menu's own wait is
// of the same designed family (D29).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/widgets/keto_foods.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/skeletons.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The restaurant website the user opens.
const String _site = 'https://chalas.example';

/// The [VenueRef] [_site] resolves to.
const VenueRef _ref = VenueRef(source: MenuSource.website, platformId: _site);

/// The one dish on the site's menu.
const String _dishName = 'Grilled Salmon';

/// The site's menu.
final Menu _menu = Menu(
  venueRef: _ref,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: _dishName,
          description: '',
          price: 44,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Loading states flow', () {
    testWidgets('while a menu is read the foods circle with what is '
        'happening, and its dishes replace them', (tester) async {
      // Setup: a menu that answers only when the flow says so.
      final fakes = FakeAppDependencies();
      final gate = Completer<void>();
      fakes.repository
        ..gate = gate.future
        ..stub(_ref, MenuFetched(menu: _menu));
      await pumpAppOnExplore(tester, fakes);

      // Act: open the website, and wait on its menu. The orbit repeats
      // forever, so single frames are pumped while it shows (D29).
      await enterText(tester, _site);
      await tester.tap(find.byTooltip(_en.venueSearchOpenLink));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // Assert: the orbit and its three foods, the status, kitchen talk,
      // and the placeholder dishes under them.
      expect(find.byType(KetoOrbit), findsOneWidget);
      expect(find.byType(KetoFoodIcon), findsNWidgets(3));
      expect(find.text(_en.menuLoading), findsOneWidget);
      expect(find.text(_en.loadingTalkCarbs), findsOneWidget);
      expect(
        find.byType(DishCardSkeleton, skipOffstage: false),
        findsNWidgets(3),
      );

      // Act: the wait goes on.
      await tester.pump(kitchenTalkPeriod);
      await tester.pump(const Duration(milliseconds: 300));

      // Assert: the kitchen talk has moved on; the status has not.
      expect(find.text(_en.loadingTalkCarbs), findsNothing);
      expect(find.text(_en.loadingTalkSauces), findsOneWidget);
      expect(find.text(_en.menuLoading), findsOneWidget);

      // Act: the menu answers.
      gate.complete();
      await tester.pumpAndSettle();

      // Assert: the dish, and no loader left behind.
      expect(find.byType(KetoOrbit), findsNothing);
      expect(find.byType(DishCardSkeleton), findsNothing);
      expect(find.text(_dishName), findsOneWidget);
    });
  });
}
