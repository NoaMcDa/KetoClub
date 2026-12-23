// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; D64): the map
// for someone who eats dairy-free. Each pin shows the share of that place's
// dishes that fit them, "Fits me" hides the place with nothing to eat, and
// a pin's card says what was counted. In Settings they go back to keto, and
// the same pins show the keto score again. A place the server has not judged
// takes the numbers of its menu once it was opened here.

import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/stored_menu_adapter.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/utils/geohash.dart';
import 'package:ketoclub/widgets/map_pin.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Two pins as the server's tiles route sends them: 6 of the grill's 10
/// dishes suit a dairy-free choice (bit 4), and none of the pizzeria's 5.
final List<TilePin> _pins = <TilePin>[
  for (final json in <Map<String, Object?>>[
    {
      'id': 'place_grill',
      'name': 'Example grill',
      'lat': 32.075,
      'lng': 34.78,
      'score': 8.6,
      'green': 6,
      'source': 'scan',
      'fit': {
        'v': 3,
        'dishes': {'16': 6, '0': 3, '131072': 1},
      },
    },
    {
      'id': 'place_pizza',
      'name': 'Example pizzeria',
      'lat': 32.08,
      'lng': 34.785,
      'score': 1.2,
      'green': 0,
      'source': 'website',
      'fit': {
        'v': 3,
        'dishes': {'131072': 5},
      },
    },
  ])
    TilePin.tryFrom(json)!,
];

/// A pin whose dishes the server has not judged, and its stored menu.
final TilePin _unjudged = TilePin.tryFrom(<String, Object?>{
  'id': 'place_new',
  'name': 'Example bistro',
  'lat': 32.0775,
  'lng': 34.7825,
  'score': 5.2,
  'green': 1,
  'source': 'website',
})!;

final RestaurantDetail _unjudgedDetail = RestaurantDetail(
  restaurant: Restaurant(
    ref: _unjudged.toRestaurant().ref,
    name: _unjudged.name,
    latitude: _unjudged.latitude,
    longitude: _unjudged.longitude,
    dishCount: 4,
    lastSeenAt: DateTime.utc(2026, 12, 20),
  ),
  menu: Menu(
    venueRef: _unjudged.toRestaurant().ref,
    currency: 'ILS',
    fetchedAt: DateTime.utc(2026, 12, 20),
    categories: <MenuCategory>[
      MenuCategory(
        id: 'c',
        name: 'עיקריות',
        dishes: <Dish>[
          for (final id in ['1', '2', '3', '4'])
            Dish(
              id: id,
              name: 'מנה לדוגמה $id',
              description: '',
              price: 0,
              options: const <DishOption>[],
            ),
        ],
      ),
    ],
  ),
  analysis: null,
);

/// The server's facts, kept on the device once read as the app keeps
/// them: without consent only a kept answer is given. Three of the four
/// dishes hold no dairy.
final class _FlowFakeMenuFactsService implements MenuFactsService {
  @override
  bool get answersKeto => false;

  /// The requests that reached the server.
  int requests = 0;

  @override
  Future<MenuFactsResult> factsOf(
    Menu menu, {
    required bool consentGiven,
  }) async {
    if (requests == 0) {
      if (!consentGiven) {
        return const MenuFactsFailed(MenuFactsFailureReason.consentWithheld);
      }
      requests++;
    }
    return MenuFactsRead(
      MenuFacts(
        model: 'flow-reader',
        dishes: <String, DishFacts>{
          for (final dish in menu.allDishes)
            dish.id: DishFacts(
              itemType: DishItemType.dish,
              groups: <FactGroup, FactRole>{
                for (final group in FactGroup.values)
                  group: group == FactGroup.dairy && dish.id == '4'
                      ? FactRole.core
                      : FactRole.none,
              },
              dairyKind: dish.id == '4' ? DairyKind.other : DairyKind.none,
              proteinLevel: ProteinLevel.high,
              carbLoad: CarbLoad.trace,
              carbFacts: const <CarbFact>{},
              carbFlags: const <CarbFlag>{},
            ),
        },
      ),
    );
  }
}

/// A [MapTileService] over [_pins] and [_unjudged]. Kept in this file: a
/// flow's imports must be same-directory or `package:`.
final class _FlowFakeMapTileService implements MapTileService {
  const new([this._held = const <TilePin>[]]);

  final List<TilePin> _held;

  @override
  bool get isConfigured => true;

  @override
  Future<PinTileResult> pins(String cell) async => PinTileRead(
    PinTile(
      cell: cell,
      pins: <TilePin>[
        for (final pin in [..._pins, ..._held])
          if (geohashEncode(pin.latitude, pin.longitude, 5) == cell) pin,
      ],
    ),
  );

  @override
  Future<ClusterTileResult> clusters(String cell) async =>
      ClusterTileRead(ClusterTile(cell: cell, clusters: const <MapCluster>[]));
}

Finder _pin(String text) =>
    find.descendant(of: find.byType(MapPin), matching: find.text(text));

Future<void> _reachAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tapAndSettle(tester, finder);
}

/// Lets the map rest past its debounce, and what it then reads arrive.
Future<void> _restOnMap(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map by preferences flow (D64)', () {
    testWidgets('A dairy-free person sees where they can eat, and keto brings '
        'the keto score back', (tester) async {
      // Setup: a phone-sized window, where a tapped pin's card is the only
      // one on screen (from [mapSidePanelBreakpoint] up, the List is beside
      // the map and shows the same counts).
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Someone who chose dairy-free before, looking round a street, close
      // enough for pins.
      final fakes = FakeAppDependencies()
        ..dietPreferencesEnabled = true
        ..mapTileService = const _FlowFakeMapTileService();

      await fakes.settingsStore.update(
        (latest) => latest.copyWith(
          dietProfiles: const <DietProfile>{DietProfile.dairyFree},
          discoveryStreet: const StreetPlace(
            label: 'Example street',
            latitude: 32.0775,
            longitude: 34.7825,
          ),
        ),
      );

      // Step 1: The app opens on the map, round that street.
      await pumpApp(tester, fakes);
      await _restOnMap(tester);

      // Step 2: The pins say how much of each menu fits.
      expect(_pin('60%'), findsOneWidget);
      expect(_pin('0%'), findsOneWidget);
      expect(_pin('8.6'), findsNothing);

      // Step 3: "Fits me" hides the place with nothing to eat.
      await tapAndSettle(tester, find.text(_en.mapFitsMe));
      expect(find.byType(MapPin), findsOneWidget);

      // Step 4: The card says what was counted, and for what.
      await tapAndSettle(tester, _pin('60%'));
      expect(find.text(_en.mapFitCounts(6, 3)), findsOneWidget);
      expect(
        find.text(_en.mapFitCountedFor(_en.dietProfileDairyFree)),
        findsOneWidget,
      );

      // Step 5: Back to keto in Settings, and the map is as it always was.
      await tapAndSettle(tester, find.text(_en.navSettings));
      await _reachAndTap(tester, find.text(_en.settingsDietChange));
      for (final profile in [DietProfile.dairyFree, DietProfile.keto]) {
        await _reachAndTap(tester, find.byKey(dietProfileRowKey(profile)));
      }
      await _reachAndTap(tester, find.byKey(dietPreferencesDoneKey));
      await tapAndSettle(tester, find.text(_en.mapNavLabel));
      await _restOnMap(tester);
      expect(_pin('8.6'), findsOneWidget);
      expect(_pin('1.2'), findsOneWidget);
      expect(find.text(_en.mapFitsMe), findsNothing);
    });

    testWidgets('A place nobody checked shows how it fits once its menu was '
        'opened and judged (issue #779)', (tester) async {
      // Setup: a phone, someone dairy-free, and a third pin the server has
      // no answer for.
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final facts = _FlowFakeMenuFactsService();
      final store = FlowFakeRestaurantMapService(
        restaurants: const <Restaurant>[],
        details: <VenueRef, RestaurantDetail>{
          _unjudgedDetail.restaurant.ref: _unjudgedDetail,
        },
      );
      final fakes = FakeAppDependencies()
        ..dietPreferencesEnabled = true
        ..backendConfigured = true
        ..menuFacts = facts
        ..mapTileService = _FlowFakeMapTileService(<TilePin>[_unjudged])
        ..restaurantMapService = store;
      fakes.repositoryOverride = CachedMenuRepository(
        adapters: storedMenuAdapters(store),
        cache: FlowMemoryMenuCache(),
        clock: fakes.clock,
      );
      await fakes.settingsStore.update(
        (latest) => latest.copyWith(
          dietProfiles: const <DietProfile>{DietProfile.dairyFree},
          estimationConsentGiven: true,
          discoveryStreet: const StreetPlace(
            label: 'Example street',
            latitude: 32.0775,
            longitude: 34.7825,
          ),
        ),
      );
      await pumpApp(tester, fakes);
      await _restOnMap(tester);

      // Step 1: Its pin has no number, and its card says why.
      await tapAndSettle(tester, _pin('–'));
      expect(find.text(_en.mapFitUnknownBody), findsOneWidget);
      expect(facts.requests, 0);

      // Step 2: Its menu is opened and judged.
      await tapAndSettle(tester, find.text(_en.mapOpenMenu));
      expect(find.byType(MenuScreen), findsOneWidget);
      expect(facts.requests, 1);

      // Step 3: Back on the map, the pin and the card say what the menu
      // said, with no second request.
      await tester.binding.handlePopRoute();
      await _restOnMap(tester);
      expect(_pin('75%'), findsOneWidget);
      expect(_pin('–'), findsNothing);
      expect(find.text(_en.mapFitCounts(3, 0)), findsOneWidget);
      expect(facts.requests, 1);
    });
  });
}
