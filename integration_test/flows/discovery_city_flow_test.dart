// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #549):
// live Wolt sends every venue's `city` as an empty string, so the city is
// read from the end of its address. A venue opened from Discovery shows
// that city in the Recent tab, and the shared menu store's upload (D24)
// carries it.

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
import 'package:ketoclub/services/venue/wolt/wolt_venue_mapper.dart';
import 'package:ketoclub/widgets/venue_card.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The city the address names, which Wolt's own `city` does not.
const String _city = 'הרצליה';

/// The one venue of a discovery page shaped as live Wolt sends it: an
/// empty `city` and a Hebrew address ending in the city. Mapped by the
/// real mapper, so the card carries what the app would carry.
final Venue _venue = WoltVenueMapper.map(<String, Object?>{
  'sections': <Object?>[
    <String, Object?>{
      'items': <Object?>[
        <String, Object?>{
          'venue': <String, Object?>{
            'slug': 'cedar-grill',
            'name': 'Cedar Grill',
            'country': 'ISR',
            'city': '',
            'address': 'הסדנאות 10, $_city',
            'product_line': 'restaurant',
          },
        },
      ],
    },
  ],
})!.single;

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
          name: 'Grilled Entrecote',
          description: '',
          price: 110,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Discovery city flow', () {
    testWidgets('a venue opened from Discovery shows the city its address '
        'names in the Recent tab, and uploads it', (tester) async {
      // Setup: consent on, one nearby venue whose menu is stubbed.
      final fakes = FakeAppDependencies();
      await fakes.settingsStore.write(
        // Consent to AI analysis is on by default; the upload needs it.
        const AppSettings(disclosureSeen: true),
      );
      fakes.locationService.result = const LocationFound(
        latitude: 32.1663,
        longitude: 34.8436,
        accuracyMetres: 20,
      );
      fakes.venueSearchService.result = VenuesFound(<Venue>[_venue]);
      fakes.repository.stub(_venue.ref, MenuFetched(menu: _menu));
      await pumpApp(tester, fakes);
      expect(_venue.city, _city);

      // Act: locate, and open the card.
      await tapAndSettle(tester, find.byTooltip(_en.discoveryUseLocation));
      await showVenueList(tester);
      final card = find.widgetWithText(VenueCard, _venue.name);
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tapAndSettle(tester, card);

      // Assert: the visit and the upload both carry the city.
      expect((await fakes.visitHistory.read(_venue.ref))!.city, _city);
      expect(fakes.menuStoreClient.uploads.single.city, _city);

      // Act: back to Explore, then to Recent.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapAndSettle(tester, navDestination(_en.navSaved));

      // Assert: Recent names the venue and its city.
      expect(find.text(_venue.name), findsOneWidget);
      expect(
        find.textContaining(_en.sourceWithCity('Wolt', _city)),
        findsOneWidget,
      );
    });
  });
}
