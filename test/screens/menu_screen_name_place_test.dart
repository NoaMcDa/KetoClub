// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/screens/name_place_screen.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/name_place_controller.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_connectivity.dart';
import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_menu_sharer.dart';
import '../fakes/fake_menu_store_client.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_restaurant_search_service.dart';
import '../fakes/fake_screen_brightness.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

final AppLocalizations _en = AppLocalizationsEn();

const VenueRef _scanRef = VenueRef(source: MenuSource.scan, platformId: 'a1');

const VenueRef _woltRef = VenueRef(source: MenuSource.wolt, platformId: 'w');

final DateTime _now = DateTime.utc(2026, 12, 10, 12);

const RestaurantPlace _vitrina = RestaurantPlace(
  id: 'osm:node/42',
  name: 'Vitrina',
  address: 'Herzl 10, Tel Aviv',
  city: 'Tel Aviv',
  latitude: 32.0625,
  longitude: 34.7698,
);

/// A one-dish menu at [ref], in Hebrew so an engine answers it (D40).
Menu _menu(VenueRef ref) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: _now,
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'd',
          name: 'Steak',
          description: 'סטייק על הגריל',
          price: 0,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// Everything the screen is pumped over.
final class _Rig {
  new() {
    repository
      ..stub(_scanRef, MenuFetched(menu: _menu(_scanRef)))
      ..stub(_woltRef, MenuFetched(menu: _menu(_woltRef)));
  }

  final FakeMenuRepository repository = FakeMenuRepository();
  final FakeVisitHistoryStore history = FakeVisitHistoryStore(FakeClock(_now));
  final FakeMenuStoreClient store = FakeMenuStoreClient();
  final FakeRestaurantSearchService restaurants = FakeRestaurantSearchService();

  Future<void> pump(
    WidgetTester tester, {
    VenueRef ref = _scanRef,
    bool withServices = true,
  }) async {
    tester.view
      ..physicalSize = const Size(800, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: ChangeNotifierProvider<MenuController>(
          create: (_) => MenuController(
            repository,
            FakeMenuClassifier(),
            FakeSettingsStore(),
            FakeNotesStore(),
            history,
            store,
          ),
          child: MenuScreen(
            ref: ref,
            screenBrightness: FakeScreenBrightness(),
            connectivity: FakeConnectivity(),
            externalLinkOpener: FakeExternalLinkOpener(),
            menuSharer: FakeMenuSharer(),
            namePlaceServices: withServices
                ? NamePlaceServices(
                    restaurantSearch: restaurants,
                    menuStore: store,
                  )
                : null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Finder get _card => find.byKey(const ValueKey('namePlaceCard'));

void main() {
  group('MenuScreen asks which restaurant a scan is (issue #651)', () {
    testWidgets('a scan with no place shows the card', (tester) async {
      // Arrange
      final rig = _Rig();

      // Act
      await rig.pump(tester);

      // Assert
      expect(_card, findsOneWidget);
      expect(find.text(_en.namePlaceCardBody), findsOneWidget);
      expect(find.text(_en.namePlaceCardAction), findsOneWidget);
    });

    testWidgets('an English menu, which the map does not take yet, is '
        'offered a name on this device only (#785)', (tester) async {
      // Arrange
      final rig = _Rig();
      final english = Menu(
        venueRef: _scanRef,
        currency: 'ILS',
        fetchedAt: _now,
        categories: const <MenuCategory>[
          MenuCategory(
            id: 'c',
            name: 'Mains',
            dishes: <Dish>[
              Dish(
                id: 'd1',
                name: 'Grilled salmon with lemon',
                description: 'Served with a green salad and olive oil',
                price: 0,
                options: <DishOption>[],
              ),
            ],
          ),
        ],
      );
      rig.repository.stub(_scanRef, MenuFetched(menu: english));

      // Act
      await rig.pump(tester);

      // Assert
      expect(_card, findsOneWidget);
      expect(find.text(_en.namePlaceCardBodyKept), findsOneWidget);
      expect(find.text(_en.namePlaceCardBody), findsNothing);

      // Act
      await tester.tap(find.text(_en.namePlaceCardAction));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.namePlaceIntroKept(1)), findsOneWidget);
      expect(find.text(_en.namePlaceShareUnavailable), findsOneWidget);
    });

    testWidgets('a Wolt menu, or a build with no step, shows none', (
      tester,
    ) async {
      // Arrange
      final rig = _Rig();

      // Act
      await rig.pump(tester, ref: _woltRef);

      // Assert: a Wolt menu never goes to the map (D39).
      expect(_card, findsNothing);

      // Act
      await rig.pump(tester, withServices: false);

      // Assert
      expect(_card, findsNothing);
    });

    testWidgets('naming the place shares it and says so', (tester) async {
      // Arrange
      final rig = _Rig()..restaurants.queueFound([_vitrina]);
      await rig.pump(tester);

      // Act: open the step, search, pick and put it on the map.
      await tester.tap(find.text(_en.namePlaceCardAction));
      await tester.pumpAndSettle();
      expect(find.byType(NamePlaceScreen), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('namePlaceName')),
        'Vitrina',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('namePlaceSearch')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('namePlaceResult-osm:node/42')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('namePlaceSubmit')));
      await tester.pumpAndSettle();

      // Assert: back on the menu, which is on the map at the place.
      expect(find.byType(NamePlaceScreen), findsNothing);
      expect(find.text(_en.namePlaceDoneShared('Vitrina')), findsOneWidget);
      expect(
        find.text(_en.namePlaceCardShared('Vitrina, Herzl 10, Tel Aviv')),
        findsOneWidget,
      );
      final upload = rig.store.uploads.single;
      expect(upload.place, _vitrina);
      expect(upload.toJson()['latitude'], 32.0625);
      expect(upload.toJson()['place_id'], 'osm:node/42');
    });

    testWidgets('a scan already placed says where, with a change action', (
      tester,
    ) async {
      // Arrange
      final rig = _Rig();
      rig.history.seed(
        VisitEntry(
          ref: _scanRef,
          firstOpenedAt: _now,
          lastOpenedAt: _now,
          openCount: 1,
          place: _vitrina,
        ),
      );

      // Act
      await rig.pump(tester);

      // Assert: kept on the device, not shared.
      expect(
        find.text(_en.namePlaceCardKept('Vitrina, Herzl 10, Tel Aviv')),
        findsOneWidget,
      );
      expect(find.text(_en.namePlaceCardChange), findsOneWidget);
      expect(rig.store.uploads, isEmpty);
    });
  });
}
