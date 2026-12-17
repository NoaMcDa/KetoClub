// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #312,
// D24, D39, D61): a Wolt menu this device read before D61, still fresh in
// its cache, opens again from Recent under the name and city its visit
// recorded, and sends nothing to the shared menu store, even with
// AI-analysis consent on. The store keeps no Wolt or 10bis menu and the
// app uploads none (D39); a scan's upload is `scan_rename_flow_test.dart`'s.
//
// The menu repository is the real `CachedMenuRepository` over the adapters
// `di.dart` registers for Wolt and 10bis since D61, which read nothing: the
// menu can only have come from the cache. (Until D61 this flow opened the
// menu from an Explore card.)

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Wolt venue opened before D61.
const VenueRef _ref = VenueRef(
  source: MenuSource.wolt,
  platformId: 'salt-stone',
);

/// The name its visit recorded, from the Explore card it was opened from.
const String _name = 'Salt & Stone';

/// The city its visit recorded.
const String _city = 'Haifa';

/// The venue's menu, which names no venue, as no Wolt menu does; read at
/// the flow clock's time, so the cache still counts it fresh.
final Menu _menu = Menu(
  venueRef: _ref,
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'dish-1',
          name: 'Ribeye',
          // Hebrew, so the menu is in a language an engine answers (D40):
          // only its source keeps it from the store.
          description: 'אנטריקוט על הגריל',
          price: 120,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Menu upload flow', () {
    testWidgets('with consent on, a cached Wolt menu opened from Recent keeps '
        'its name and city and uploads nothing', (tester) async {
      // Setup: the menu in the cache and its visit in the history, as an
      // earlier version left them. Consent to analysis is on by default,
      // which is what used to send a menu (D24).
      final fakes = FakeAppDependencies();
      final cache = FlowMemoryMenuCache();
      await cache.write(CachedMenu(menu: _menu));
      wireUnreadPlatforms(fakes, cache: cache);
      final now = FlowFakeClock().now();
      fakes.visitHistory.seed(
        VisitEntry(
          ref: _ref,
          name: _name,
          city: _city,
          firstOpenedAt: now,
          lastOpenedAt: now,
          openCount: 1,
        ),
      );
      await pumpApp(tester, fakes);

      // Act: open it from Recent.
      await tapAndSettle(tester, navDestination(_en.navSaved));
      await tapAndSettle(tester, find.text(_name));

      // Assert: the menu screen shows the cached dish under the venue's
      // name, and the visit keeps the name and city it had.
      expect(find.text('Ribeye'), findsOneWidget);
      expect(find.text(_name), findsWidgets);
      final visit = (await fakes.visitHistory.read(_ref))!;
      expect(visit.name, _name);
      expect(visit.city, _city);

      // Assert: a Wolt menu never leaves the device for the store (D39).
      await tester.pumpAndSettle();
      expect(fakes.menuStoreClient.uploads, isEmpty);
    });
  });
}
