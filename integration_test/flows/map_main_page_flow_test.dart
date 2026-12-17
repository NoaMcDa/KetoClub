// Flow test (FLOW_TEST_CONVENTIONS.md; issues #653, #654, #661): the
// restaurant map is the first tab. A diner sees the stored restaurants as
// pins scored by band, taps one, opens its stored menu, switches to the
// List and back, narrows the pins by keto score and clears the filter, and
// opens a restaurant's page.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/screens/restaurant_screen.dart';
import 'package:ketoclub/widgets/map_pin.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The restaurant whose menu the flow opens.
const VenueRef _grillRef = VenueRef(
  source: MenuSource.scan,
  platformId: 'map-flow-grill',
);

/// The one dish on the grill's stored menu.
const String _dishName = 'Ribeye with salad';

/// A restaurant at [latitude], [longitude], scored [score].
Restaurant _restaurant(
  String id,
  String name,
  double score, {
  required double latitude,
  required double longitude,
  int green = 3,
}) => Restaurant(
  ref: VenueRef(source: MenuSource.scan, platformId: id),
  name: name,
  city: 'Israel',
  latitude: latitude,
  longitude: longitude,
  score: score,
  counts: RestaurantCounts(
    green: green,
    yellow: 2,
    hiddenCarbYellow: 0,
    red: 1,
  ),
  dishCount: 6,
  lastSeenAt: DateTime.utc(2026, 12),
);

/// Three restaurants far enough apart that their pins never overlap in
/// the map's first view: Tel Aviv, Haifa and Be'er Sheva.
final List<Restaurant> _restaurants = <Restaurant>[
  _restaurant(
    _grillRef.platformId,
    'Example grill',
    8.6,
    latitude: 32.08,
    longitude: 34.78,
  ),
  _restaurant(
    'map-flow-pasta',
    'Pasta place',
    3.4,
    latitude: 32.8,
    longitude: 35,
    green: 0,
  ),
  _restaurant(
    'map-flow-sushi',
    'Sushi bar',
    6.4,
    latitude: 31.25,
    longitude: 34.79,
  ),
];

/// The grill's stored menu and its analysis.
RestaurantDetail _grillDetail() => RestaurantDetail(
  restaurant: _restaurants.first,
  menu: Menu(
    venueRef: _grillRef,
    currency: 'ILS',
    fetchedAt: DateTime.utc(2026, 12),
    venueName: 'Example grill',
    categories: const <MenuCategory>[
      MenuCategory(
        id: 'mains',
        name: 'Mains',
        dishes: <Dish>[
          Dish(
            id: 'd1',
            name: _dishName,
            description: '',
            price: 98,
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
        name: _dishName,
        verdict: DishVerdict.orderAsIs,
        why: 'Protein and leaves.',
      ),
    ],
    unclassified: const <String>[],
    engine: const ModelEngine(model: 'keton', version: '1'),
    analysedAt: DateTime.utc(2026, 12),
    schemaVersion: MenuAnalysed.currentSchemaVersion,
  ),
);

/// The pin showing [score].
Finder _pin(String score) =>
    find.descendant(of: find.byType(MapPin), matching: find.text(score));

/// [text] on the card the selected pin opened, not on a List row beside
/// the map in a wide window.
Finder _onMapCard(String text) => find.descendant(
  of: find.byKey(ValueKey<String>('mapCard:${_grillRef.cacheKey}')),
  matching: find.text(text),
);

/// Pumps the app over a map service holding [_restaurants], and lets the
/// map's first read arrive.
Future<FlowFakeRestaurantMapService> _pumpMap(WidgetTester tester) async {
  final service = FlowFakeRestaurantMapService(
    restaurants: _restaurants,
    details: <VenueRef, RestaurantDetail>{_grillRef: _grillDetail()},
  );
  final fakes = FakeAppDependencies()
    ..backendConfigured = true
    ..restaurantMapService = service;
  await pumpApp(tester, fakes);
  // The map asks for its area once a move has rested.
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
  return service;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map main page flow', () {
    testWidgets(
      'user launches on the map, taps a pin and opens its stored menu',
      (tester) async {
        // Setup
        final service = await _pumpMap(tester);

        // Assert: the map is the first page, with a pin per restaurant.
        expect(find.byType(MapScreen), findsOneWidget);
        expect(service.areas, isNotEmpty);
        expect(_pin('8.6'), findsOneWidget);
        expect(_pin('3.4'), findsOneWidget);
        expect(_pin('6.4'), findsOneWidget);

        // Act
        await tapAndSettle(tester, _pin('8.6'));

        // Assert
        expect(_onMapCard('Example grill'), findsOneWidget);

        // Act
        await tapAndSettle(tester, _onMapCard(_en.mapOpenMenu));

        // Assert: the menu screen, with the stored menu's dish.
        expect(find.byType(MenuScreen), findsOneWidget);
        expect(find.text(_dishName), findsWidgets);
        expect(service.reads, [_grillRef]);
      },
    );

    testWidgets(
      'user narrows the pins to a keto score of 7 or more, then clears it',
      (tester) async {
        // Setup
        await _pumpMap(tester);

        // Act
        await tapAndSettle(tester, find.text(_en.mapFiltersButton));
        await tapAndSettle(
          tester,
          find.bySemanticsLabel(_en.mapFiltersScoreSemantic(7)),
        );
        await tapAndSettle(tester, find.text(_en.mapFiltersApply(1)));

        // Assert
        expect(_pin('8.6'), findsOneWidget);
        expect(_pin('3.4'), findsNothing);
        expect(_pin('6.4'), findsNothing);

        // Act: the chip's own remove button.
        final remove = find.byTooltip(_en.mapChipRemove(_en.mapChipScore(7)));
        await tester.ensureVisible(remove);
        await tester.pumpAndSettle();
        await tapAndSettle(tester, remove);

        // Assert
        expect(find.byType(MapPin), findsNWidgets(3));
      },
    );

    testWidgets(
      "user opens a restaurant's page from its card and sees its counts",
      (tester) async {
        // Setup
        await _pumpMap(tester);

        // Act
        await tapAndSettle(tester, _pin('8.6'));
        await tapAndSettle(tester, _onMapCard(_en.mapAboutPlace));

        // Assert
        expect(find.byType(RestaurantScreen), findsOneWidget);
        expect(find.text(_en.mapRestaurantOpenFullMenu(6)), findsOneWidget);

        // Act
        await tapAndSettle(tester, find.text(_en.mapRestaurantOpenFullMenu(6)));

        // Assert
        expect(find.byType(MenuScreen), findsOneWidget);
        expect(find.text(_dishName), findsWidgets);
      },
    );

    testWidgets('user switches to the List on a phone, and back to the map', (
      tester,
    ) async {
      // Setup: a phone-sized window, where the List replaces the map.
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pumpMap(tester);
      expect(
        MediaQuery.sizeOf(tester.element(find.byType(MapScreen))).width,
        lessThan(mapSidePanelBreakpoint),
      );

      // Act
      await tapAndSettle(tester, find.text(_en.mapShowList));

      // Assert
      expect(find.byType(MapPin), findsNothing);
      expect(find.text('Pasta place'), findsOneWidget);
      expect(find.text('Sushi bar'), findsOneWidget);

      // Act
      // The toggle, not the Map tab of the same name.
      await tapAndSettle(
        tester,
        find.descendant(
          of: find.byType(MapScreen),
          matching: find.text(_en.mapShowMap),
        ),
      );

      // Assert
      expect(find.byType(MapPin), findsNWidgets(3));
    });
  });
}
