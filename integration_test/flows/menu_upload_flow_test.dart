// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #312,
// D24, D39): opening a Discovery card records the visit under the card's
// name and city, and sends nothing to the shared menu store, even with
// AI-analysis consent on. The store keeps no Wolt or 10bis menu and the
// app uploads none (D39); a scan's upload is `scan_rename_flow_test.dart`'s.

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/venue/venue_search_service.dart';
import 'package:ketoclub/widgets/venue_card.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The one venue the nearby search finds.
const Venue _venue = Venue(
  ref: VenueRef(source: MenuSource.wolt, platformId: 'salt-stone'),
  name: 'Salt & Stone',
  city: 'Haifa',
);

/// The venue's menu, which names no venue, as every real Wolt menu.
final Menu _menu = Menu(
  venueRef: _venue.ref,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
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
    testWidgets('with consent on, opening a card records it under the '
        "card's name and city and uploads nothing", (tester) async {
      // Setup: one nearby venue whose menu is stubbed. Consent to analysis
      // is on by default, which is what used to send the menu (D24).
      final fakes = FakeAppDependencies();
      await fakes.settingsStore.write(const AppSettings(disclosureSeen: true));
      fakes.locationService.result = const LocationFound(
        latitude: 32.794,
        longitude: 34.9896,
        accuracyMetres: 20,
      );
      fakes.venueSearchService.result = const VenuesFound(<Venue>[_venue]);
      fakes.repository.stub(_venue.ref, MenuFetched(menu: _menu));
      await pumpApp(tester, fakes);

      // Act: locate, and open the card.
      await tapAndSettle(tester, find.byTooltip(_en.discoveryUseLocation));
      await showVenueList(tester);
      final card = find.widgetWithText(VenueCard, _venue.name);
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tapAndSettle(tester, card);

      // Assert: the menu screen names the venue, and the visit is recorded
      // as the card named and placed it.
      expect(find.text(_venue.name), findsWidgets);
      final visit = (await fakes.visitHistory.read(_venue.ref))!;
      expect(visit.name, _venue.name);
      expect(visit.city, _venue.city);

      // Assert: a Wolt menu never leaves the device for the store (D39).
      expect(fakes.menuStoreClient.uploads, isEmpty);
    });
  });
}
