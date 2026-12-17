// Flow test (FLOW_TEST_CONVENTIONS.md; issue #738, architecture.md D44,
// D46, D48): someone sends a diner the link to a map restaurant's menu, and
// the diner opens it on a device that has never opened that menu.
//
// Such a link names the menu by its place's store key,
// `/venue/{website|scan}/place/<id>`, the address the menu screen writes
// in a browser (#737). The device keeps nothing for it, so the menu is
// read from KetoClub's shared store and named by the store's name; with no
// store in the build, or no stored menu, the page says so in its own
// words. The menu repository is the real `CachedMenuRepository` over the
// stored-menu adapters `di.dart` registers, and an empty cache.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/app.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/screens/not_found_screen.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/stored_menu_adapter.dart';
import 'package:ketoclub/services/restaurant/backend_restaurant_map_service.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The restaurant's name as the store keeps it.
const String _stored = 'Example grill';

/// The dish on the stored menu.
const String _dish = 'סטייק אנטריקוט';

/// A restaurant seeded from its own website, keyed by an Overture place.
const VenueRef _websitePin = VenueRef(
  source: MenuSource.website,
  platformId: 'place/overture:0b5e1c',
);

/// A restaurant a diner photographed, keyed by an OpenStreetMap node.
const VenueRef _scanPin = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/osm:node/42',
);

/// The address a browser shows for [ref]'s menu, which is what a shared
/// link carries: the route's name decoded once (#635, #737).
String _linkTo(VenueRef ref) => '/venue/${ref.source.name}/${ref.platformId}';

/// The one-dish menu the store holds for [ref], sent under [sentAs] and
/// naming no venue, as a scan never does.
RestaurantDetail _detail(VenueRef ref, VenueRef sentAs) => RestaurantDetail(
  restaurant: Restaurant(
    ref: ref,
    name: _stored,
    latitude: 32.075,
    longitude: 34.78,
    score: 8.6,
    dishCount: 1,
    lastSeenAt: DateTime.utc(2025, 12, 31),
  ),
  menu: Menu(
    venueRef: sentAs,
    currency: 'ILS',
    fetchedAt: DateTime.utc(2025, 12, 31),
    categories: const <MenuCategory>[
      MenuCategory(
        id: 'mains',
        name: 'עיקריות',
        dishes: <Dish>[
          Dish(
            id: 'd1',
            name: _dish,
            description: 'על הגריל',
            price: 0,
            options: <DishOption>[],
          ),
        ],
      ),
    ],
  ),
  analysis: MenuAnalysed(
    dishes: const <AnalysedDish>[
      AnalysedDish(
        dishId: 'd1',
        name: _dish,
        verdict: DishVerdict.orderAsIs,
        why: 'Protein from the grill.',
      ),
    ],
    unclassified: const <String>[],
    engine: const ModelEngine(model: 'keton', version: '1'),
    analysedAt: DateTime.utc(2025, 12, 31),
    schemaVersion: MenuAnalysed.currentSchemaVersion,
  ),
);

/// Fakes wired as `di.dart` wires a build: the stored-menu adapters first,
/// over [store], and a cache that holds nothing.
FakeAppDependencies _wired(RestaurantMapService store) {
  final fakes = FakeAppDependencies()
    ..backendConfigured = store.isConfigured
    ..restaurantMapService = store;
  fakes.repositoryOverride = CachedMenuRepository(
    adapters: [...storedMenuAdapters(store), ...flowUnreadPlatformAdapters],
    cache: FlowMemoryMenuCache(),
    clock: fakes.clock,
  );
  return fakes;
}

/// Starts the app at [address], as a browser does for a link opened in a
/// new tab.
Future<void> _openLink(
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

  group('Map pin menu shared link flow', () {
    for (final (pin, sentAs) in <(VenueRef, VenueRef)>[
      (
        _websitePin,
        const VenueRef(
          source: MenuSource.website,
          platformId: 'https://example-grill.co.il/menu',
        ),
      ),
      (_scanPin, const VenueRef(source: MenuSource.scan, platformId: 'ab12')),
    ]) {
      testWidgets('user opens a shared link to a ${pin.source.name} pin menu '
          'on a fresh device and sees the stored menu, named', (tester) async {
        // Setup: the store holds the restaurant; the device, nothing.
        final store = FlowFakeRestaurantMapService(
          restaurants: const <Restaurant>[],
          details: <VenueRef, RestaurantDetail>{pin: _detail(pin, sentAs)},
        );
        final fakes = _wired(store);

        // Act
        await _openLink(tester, fakes, _linkTo(pin));

        // Assert: the stored menu with its own verdict, under the store's
        // name, read once by its place; nothing classified on the device.
        expect(find.byType(NotFoundScreen), findsNothing);
        expect(tester.widget<MenuScreen>(find.byType(MenuScreen)).ref, pin);
        expect(store.reads, [pin]);
        expect(find.text(_dish), findsWidgets);
        expect(
          tester.widget<Text>(find.byKey(menuHeaderTitleKey)).data,
          _stored,
        );
        expect(find.text(_en.mapUnnamedRestaurant), findsNothing);
        expect(find.textContaining('place/'), findsNothing);
        expect(fakes.classifier.calls, isEmpty);
      });
    }

    testWidgets('user opens a shared link to a pin whose menu the store no '
        'longer holds and is told so, not "Page not found"', (tester) async {
      // Setup: the store holds nothing.
      final store = FlowFakeRestaurantMapService(
        restaurants: const <Restaurant>[],
      );
      final fakes = _wired(store);

      // Act
      await _openLink(tester, fakes, _linkTo(_scanPin));

      // Assert: the store was asked, and its answer is the page's.
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(store.reads, [_scanPin]);
      expect(find.text(_en.fetchFailedPlaceMenuNotFoundTitle), findsWidgets);
      expect(find.text(_en.fetchFailedPlaceMenuNotFound), findsOneWidget);
      expect(find.text(_en.fetchFailedScanNotSaved), findsNothing);
      expect(find.text(_en.actionRetry), findsNothing);
      expect(find.text(_en.actionOpenScan), findsOneWidget);
      expect(find.textContaining('place/'), findsNothing);
    });

    testWidgets('user opens a shared link to a pin in a build with no '
        "backend and is told this version cannot open KetoClub's map", (
      tester,
    ) async {
      // Setup: the real restaurants service with no backend address, over
      // an HTTP client that fails the test if anything is sent.
      final sent = <http.BaseRequest>[];
      final store = BackendRestaurantMapService(
        client: MockClient((request) async {
          sent.add(request);
          return http.Response('', 500);
        }),
        baseUrl: null,
        installIdStore: FlowFakeInstallIdStore(),
      );
      final fakes = _wired(store);

      // Act
      await _openLink(tester, fakes, _linkTo(_websitePin));

      // Assert: nothing sent, and the page names why.
      expect(sent, isEmpty);
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(find.text(_en.fetchFailedPlaceMenuNoServerTitle), findsWidgets);
      expect(find.text(_en.fetchFailedPlaceMenuNoServer), findsOneWidget);
      expect(find.text(_en.fetchFailedUnsupportedSource), findsNothing);
      expect(find.text(_en.actionRetry), findsNothing);
      expect(find.textContaining('place/'), findsNothing);
    });
  });
}
