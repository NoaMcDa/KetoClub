// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/restaurant_screen.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/state/restaurant_page_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';
import 'package:ketoclub/widgets/map_filters_sheet.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';
import 'package:provider/provider.dart';

import '../fakes/chosen_preferences.dart';
import '../fakes/fake_location_service.dart';
import '../fakes/fake_menu_facts_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_restaurant_map_service.dart';
import '../fakes/fake_settings_store.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));
final AppLocalizations _he = lookupAppLocalizations(const Locale('he'));

const Set<DietProfile> _chosen = <DietProfile>{
  DietProfile.lowCarb,
  DietProfile.dairyFree,
};

/// The mockup's bistro, a place where little fits, and one whose dishes the
/// server has not judged; each with a keto score that must not show.
final List<Restaurant> _places = <Restaurant>[
  sampleRestaurant(
    'bistro',
    name: 'Example bistro',
    score: 8.6,
    fit: fitOf(_chosen, suitable: 18, withChange: 9, notSuitable: 3),
  ),
  sampleRestaurant(
    'pasta',
    name: 'Pasta place',
    score: 3.4,
    city: 'Haifa',
    latitude: 32.8,
    longitude: 35,
    fit: fitOf(_chosen, suitable: 2, notSuitable: 7),
  ),
  sampleRestaurant(
    'new',
    name: 'New place',
    score: 6.4,
    city: 'Jerusalem',
    latitude: 31.77,
    longitude: 35.21,
  ),
];

Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

/// The menu of the place the server has not judged, half of which suits
/// [_chosen].
final CachedMenu _judgedMenu = CachedMenu(
  menu: Menu(
    venueRef: _places[2].ref,
    currency: 'ILS',
    fetchedAt: DateTime.utc(2026, 12),
    categories: <MenuCategory>[
      MenuCategory(
        id: 'c',
        name: 'עיקריות',
        dishes: <Dish>[
          for (final id in ['fish', 'pasta'])
            Dish(
              id: id,
              name: 'מנה $id',
              description: '',
              price: 0,
              options: const <DishOption>[],
            ),
        ],
      ),
    ],
  ),
);

FakeMenuFactsService _judgedFacts() => FakeMenuFactsService(
  MenuFactsRead(
    menuFacts({
      'fish': dishFacts(groups: {FactGroup.fishSeafood: FactRole.core}),
      'pasta': dishFacts(groups: {FactGroup.dairy: FactRole.core}),
    }),
  ),
);

/// Pumps [home] for someone who chose [profiles], with a map controller
/// that follows the choice as `KetoClubApp` has it follow.
Future<
  ({
    RestaurantMapController map,
    DietPreferencesController preferences,
    List<String?> pushed,
    FakeMenuRepository repository,
  })
>
_pump(
  WidgetTester tester, {
  Set<DietProfile> profiles = _chosen,
  Widget home = const MapScreen(tiles: null),
  Locale locale = const Locale('en'),
  double textScale = 1,
  FakeMenuFactsService? facts,
  List<Restaurant>? places,
}) async {
  tester.view.physicalSize = const Size(390, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final service = FakeRestaurantMapService(restaurants: places ?? _places);
  final repository = FakeMenuRepository();
  final preferences = await chosenPreferences(profiles);
  final map = RestaurantMapController(
    service,
    FakeSettingsStore(),
    FakeLocationService(),
    repository,
    debounce: Duration.zero,
    facts: facts ?? const NoMenuFactsService(),
  )..judgeBy(preferences.profiles);
  preferences.addListener(() => map.judgeBy(preferences.profiles));
  addTearDown(map.dispose);
  final pushed = <String?>[];
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<RestaurantMapController>.value(value: map),
        ChangeNotifierProvider<DietPreferencesController>.value(
          value: preferences,
        ),
        ChangeNotifierProvider<RestaurantPageController>(
          create: (_) => RestaurantPageController(
            service,
            repository,
            facts ?? const NoMenuFactsService(),
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
        onGenerateRoute: (settings) {
          pushed.add(settings.name);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => Scaffold(body: Text('page ${settings.name}')),
          );
        },
      ),
    ),
  );
  await _settle(tester);
  return (
    map: map,
    preferences: preferences,
    pushed: pushed,
    repository: repository,
  );
}

Finder _pin(String text) =>
    find.descendant(of: find.byType(MapPin), matching: find.text(text));

Finder _inSheet(Finder finder) =>
    find.descendant(of: find.byType(MapFiltersSheet), matching: finder);

Future<void> _openFilters(WidgetTester tester) async {
  await tester.tap(find.text(_en.mapFiltersButton));
  await tester.pumpAndSettle();
}

void main() {
  group('The map by the chosen preferences (D64)', () {
    testWidgets('pins show what fits, and never the keto score', (
      tester,
    ) async {
      await _pump(tester);

      expect(_pin('60%'), findsOneWidget);
      expect(_pin('22%'), findsOneWidget);
      expect(_pin('–'), findsOneWidget);
      expect(_pin('8.6'), findsNothing);
      expect(find.text(_en.mapFitPinsNote), findsOneWidget);
      expect(
        find.bySemanticsLabel(_en.mapPinFitSemantic('Example bistro', 60)),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(_en.mapPinNoFitSemantic('New place')),
        findsOneWidget,
      );
    });

    testWidgets('keto alone leaves the map as it was', (tester) async {
      await _pump(tester, profiles: const {DietProfile.keto});

      expect(_pin('8.6'), findsOneWidget);
      expect(find.text(_en.mapFitPinsNote), findsNothing);
      expect(find.text(_en.mapFitsMe), findsNothing);
      await _openFilters(tester);
      expect(
        _inSheet(find.text(_en.mapFiltersScoreHeading.toUpperCase())),
        findsOneWidget,
      );
      expect(_inSheet(find.text(_en.mapFiltersMatchTitle)), findsNothing);
    });

    testWidgets('keto alone reads its score from the tally where facts '
        'answer it, and keeps the old one with no tally (D82)', (tester) async {
      const keto = {DietProfile.keto};
      final rig = await _pump(
        tester,
        profiles: keto,
        facts: FakeMenuFactsService()..answersKeto = true,
        places: <Restaurant>[
          sampleRestaurant(
            'low',
            name: 'Scored low once',
            score: 1.2,
            fit: fitOf(keto, suitable: 6, withChange: 2, notSuitable: 2),
          ),
          _places[2],
        ],
      );

      // 10 * (6 + 0.5 * 2) / 10, and New place's own 6.4 after it.
      expect(_pin('7.0'), findsOneWidget);
      expect(_pin('6.4'), findsOneWidget);
      expect(_pin('1.2'), findsNothing);
      expect(rig.map.restaurants.first.ref.platformId, 'low');
      expect(rig.map.restaurants.first.counts?.yellow, 2);
      expect(find.text(_en.mapFitsMe), findsNothing);

      rig.map.setFilters(const MapFilters(minScore: 7));
      expect(rig.map.visible.single.ref.platformId, 'low');
    });

    testWidgets('a tapped pin opens the card the mockup draws', (tester) async {
      await _pump(tester);

      await tester.tap(_pin('60%'));
      await tester.pump();

      final card = find.byType(RestaurantCard);
      Finder on(String text) =>
          find.descendant(of: card, matching: find.text(text));
      expect(on('60%'), findsOneWidget);
      expect(on(_en.dietFitLabel.toUpperCase()), findsOneWidget);
      expect(on('18 dishes fit you · 9 with a change'), findsOneWidget);
      expect(on(_en.dietVerdictSuitable), findsOneWidget);
      expect(on(_en.dietVerdictWithChange), findsOneWidget);
      expect(on(_en.dietVerdictNotSuitable), findsOneWidget);
      expect(on('Counted for Low carb + Dairy-free.'), findsOneWidget);
      expect(on('8.6'), findsNothing);
      expect(on(_en.verdictNonKeto), findsNothing);
    });

    testWidgets('a place not checked yet says so', (tester) async {
      await _pump(tester);

      await tester.tap(_pin('–'));
      await tester.pump();

      expect(find.text(_en.mapFitUnknown), findsOneWidget);
      expect(find.text(_en.mapFitUnknownBody), findsOneWidget);
      expect(find.text(_en.verdictOrderAsIs), findsNothing);
    });

    testWidgets('back from a menu that was judged, its pin and card show '
        'the result (issue #779)', (tester) async {
      final rig = await _pump(tester, facts: _judgedFacts());
      await tester.tap(_pin('–'));
      await tester.pump();
      // Opening the menu keeps it on the device.
      rig.repository.seedCache(_judgedMenu);
      await tester.tap(find.text(_en.mapOpenMenu));
      await tester.pumpAndSettle();
      expect(find.byType(MapPin), findsNothing);

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      expect(_pin('50%'), findsOneWidget);
      expect(_pin('–'), findsNothing);
      final card = find.byType(RestaurantCard);
      expect(
        find.descendant(of: card, matching: find.text('50%')),
        findsOneWidget,
      );
      expect(find.text(_en.mapFitUnknownBody), findsNothing);
    });

    testWidgets('"Fits me" keeps only places with something to eat', (
      tester,
    ) async {
      final rig = await _pump(tester);

      await tester.tap(find.text(_en.mapFitsMe));
      await tester.pump();
      expect(find.byType(MapPin), findsNWidgets(2));
      expect(rig.map.filters, const MapFilters(fitsMeOnly: true));

      await tester.tap(find.text(_en.mapFitsMe));
      await tester.pump();
      expect(find.byType(MapPin), findsNWidgets(3));
    });

    testWidgets('"Fits me" says how many places nobody checked, and shows '
        'them when asked (issue #780)', (tester) async {
      final rig = await _pump(tester);
      expect(find.text(_en.mapUncheckedHidden(1)), findsNothing);

      await tester.tap(find.text(_en.mapFitsMe));
      await tester.pump();
      expect(find.text(_en.mapUncheckedHidden(1)), findsOneWidget);

      await tester.tap(find.text(_en.mapUncheckedShow));
      await tester.pump();
      expect(_pin('–'), findsOneWidget);
      expect(find.byType(MapPin), findsNWidgets(3));
      expect(find.text(_en.mapUncheckedHidden(1)), findsNothing);
      // Still the one filter, and off means off.
      expect(rig.map.filters.activeCount, 1);
      await tester.tap(find.text(_en.mapFitsMe));
      await tester.pump();
      expect(rig.map.filters, MapFilters.none);

      // The List says so too, with what matches first.
      await tester.tap(find.text(_en.mapFitsMe));
      await tester.tap(find.text(_en.mapShowList));
      await tester.pump();
      expect(find.text(_en.mapUncheckedHidden(1)), findsOneWidget);
    });

    testWidgets('never says that none match when nobody checked them', (
      tester,
    ) async {
      final rig = await _pump(tester);

      rig.map.setFilters(const MapFilters(minFit: 80));
      await tester.pump();
      expect(find.text(_en.mapNoMatchesUnchecked(1)), findsOneWidget);

      rig.map.setQuery('Jerusalem');
      await tester.pump();
      expect(find.text(_en.mapNoMatches), findsNothing);
      expect(rig.map.visible, isEmpty);

      rig.map.setQuery('bistro');
      await tester.pump();
      expect(find.text(_en.mapNoMatches), findsOneWidget);
    });

    testWidgets('with nothing checked, says only that', (tester) async {
      await _pump(tester, places: _places.sublist(2));
      await tester.tap(find.text(_en.mapFitsMe));
      await tester.pump();

      expect(find.byType(MapPin), findsNothing);
      expect(find.text(_en.mapUncheckedHidden(1)), findsOneWidget);
      expect(find.text(_en.mapUncheckedShow), findsOneWidget);

      // Nor does the filter sheet's button say it (issue #783).
      await tester.tap(find.text(_en.mapFiltersButtonCount(1)));
      await tester.pumpAndSettle();
      expect(find.text(_en.mapFiltersApply(0)), findsNothing);
      expect(find.text(_en.mapFiltersApplyUncounted), findsOneWidget);
    });

    testWidgets('the sheet filters by the share that fits', (tester) async {
      final rig = await _pump(tester);
      await _openFilters(tester);

      expect(_inSheet(find.text('Low carb')), findsOneWidget);
      expect(_inSheet(find.text(_en.mapFiltersFitCaption)), findsOneWidget);
      // The keto score and "order as-is" say nothing about these.
      expect(
        _inSheet(find.text(_en.mapFiltersScoreHeading.toUpperCase())),
        findsNothing,
      );
      expect(_inSheet(find.text(_en.mapFiltersOrderAsIs)), findsNothing);

      await tester.tap(_inSheet(find.text('40%+')));
      await tester.pump();
      await tester.tap(find.text(_en.mapFiltersApply(1)));
      await tester.pumpAndSettle();

      expect(rig.map.filters, const MapFilters(minFit: 40));
      expect(find.byType(MapPin), findsOneWidget);
      // The chip over the map takes it off again.
      expect(find.text(_en.mapChipFit(40)), findsOneWidget);
      final remove = find.byTooltip(_en.mapChipRemove(_en.mapChipFit(40)));
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pump();
      expect(rig.map.filters, MapFilters.none);
    });

    testWidgets('the switch on the sheet is the same filter as the chip', (
      tester,
    ) async {
      final rig = await _pump(tester);
      await _openFilters(tester);

      await tester.tap(_inSheet(find.text(_en.mapFiltersMatchTitle)));
      await tester.pump();
      await tester.tap(find.text(_en.mapFiltersApply(2)));
      await tester.pumpAndSettle();

      expect(rig.map.filters, const MapFilters(fitsMeOnly: true));
    });

    testWidgets('Edit opens the preferences; a sheet left behind by another '
        'choice applies only what still means something', (tester) async {
      final rig = await _pump(tester);
      await _openFilters(tester);
      await tester.tap(_inSheet(find.text('40%+')));
      await tester.pump();

      await tester.tap(_inSheet(find.text(_en.dietEditAction)));
      await tester.pumpAndSettle();
      expect(rig.pushed, [dietPreferencesRoutePath]);
      await rig.preferences.save({DietProfile.keto});
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      expect(_inSheet(find.text(_en.mapFiltersMatchTitle)), findsNothing);
      await tester.tap(_inSheet(find.byType(FilledButton)));
      await tester.pumpAndSettle();
      expect(rig.map.filters, MapFilters.none);
      expect(_pin('8.6'), findsOneWidget);
    });

    testWidgets('the List orders by what fits, in Hebrew too', (tester) async {
      await _pump(tester, locale: const Locale('he'));
      await tester.tap(find.text(_he.mapShowList));
      await tester.pump();

      expect(find.text(_he.mapFitCounts(18, 9)), findsOneWidget);
      expect(
        find.text(
          _he.mapFitCountedFor(
            '${dietProfileName(_he, DietProfile.lowCarb)} + '
            '${dietProfileName(_he, DietProfile.dairyFree)}',
          ),
        ),
        findsWidgets,
      );
      expect(
        tester.getTopLeft(find.text('Example bistro')).dy,
        lessThan(tester.getTopLeft(find.text('Pasta place')).dy),
      );
    });

    testWidgets('nothing overflows at a large text size', (tester) async {
      await _pump(tester, locale: const Locale('he'), textScale: 2);
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_he.mapFiltersClose));
      await tester.pumpAndSettle();
      await tester.tap(_pin('60%'));
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });

  group("A restaurant's page by the chosen preferences (D64)", () {
    testWidgets('shows what fits, and what it was counted for', (tester) async {
      await _pump(
        tester,
        home: RestaurantScreen(ref: _places[0].ref, hint: _places[0]),
      );

      expect(find.text('60%'), findsOneWidget);
      expect(find.text(_en.mapFitCaption), findsOneWidget);
      expect(find.text('Counted for Low carb + Dairy-free.'), findsOneWidget);
      expect(find.text('8.6'), findsNothing);
      expect(find.text(_en.mapRestaurantScoreCaption), findsNothing);
    });

    testWidgets('back from the menu, shows how it was judged (issue #779)', (
      tester,
    ) async {
      final rig = await _pump(
        tester,
        facts: _judgedFacts(),
        home: RestaurantScreen(ref: _places[2].ref, hint: _places[2]),
      );
      expect(find.text(_en.mapFitUnknownBody), findsOneWidget);

      rig.repository.seedCache(_judgedMenu);
      final navigator = find.byType(Navigator);
      tester.state<NavigatorState>(navigator).pushNamed<void>('/venue/x');
      await tester.pumpAndSettle();
      tester.state<NavigatorState>(navigator).pop();
      await tester.pumpAndSettle();

      expect(find.text('50%'), findsOneWidget);
      expect(find.text(_en.mapFitUnknownBody), findsNothing);
    });

    testWidgets('keto alone counts from the tally where facts answer it '
        '(D82)', (tester) async {
      const keto = {DietProfile.keto};
      final place = sampleRestaurant(
        'low',
        name: 'Scored low once',
        score: 1.2,
        fit: fitOf(keto, suitable: 6, withChange: 2, notSuitable: 2),
      );
      await _pump(
        tester,
        profiles: keto,
        facts: FakeMenuFactsService()..answersKeto = true,
        home: RestaurantScreen(ref: place.ref, hint: place),
      );

      expect(find.text('7.0'), findsOneWidget);
      expect(find.text('1.2'), findsNothing);
      expect(find.text(_en.mapRestaurantScoreCaption), findsOneWidget);
    });

    testWidgets('with nothing judged, says to open the menu', (tester) async {
      await _pump(
        tester,
        home: RestaurantScreen(ref: _places[2].ref, hint: _places[2]),
      );

      expect(find.text(_en.mapFitUnknownBody), findsOneWidget);
      expect(
        find.text(_en.mapRestaurantCountsHeading.toUpperCase()),
        findsNothing,
      );
      expect(find.text('6.4'), findsNothing);
    });
  });
}
