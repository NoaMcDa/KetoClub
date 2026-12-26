// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/saved_screen.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/my_places_controller.dart';
import 'package:ketoclub/state/saved_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/menu_name.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/my_places_lists.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_my_places_store.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

const VenueRef _grill = VenueRef(source: MenuSource.wolt, platformId: 'grill');
const VenueRef _sushi = VenueRef(source: MenuSource.wolt, platformId: 'sushi');
final DateTime _t = DateTime.utc(2026, 12, 3, 20);

DishMemory _dish(
  String name, {
  bool worked = true,
  String? line,
  String? note,
}) => DishMemory(
  name: name,
  category: 'Mains',
  worked: worked,
  markedAt: _t,
  waiterLine: line,
  note: note,
);

/// Pumps the tab with its two controllers, or with the Recent list's
/// alone when [places] is null; records any route pushed.
Future<void> _pump(
  WidgetTester tester, {
  required FakeVisitHistoryStore history,
  FakeMyPlacesStore? places,
  Locale locale = const Locale('en'),
  List<RouteSettings>? pushed,
  FakeMenuRepository? menus,
  Set<DietProfile>? chosen,
}) async {
  final saved = SavedController(menus ?? FakeMenuRepository(), history);
  final myPlaces = places == null ? null : MyPlacesController(places, history);
  Widget screen = ChangeNotifierProvider<SavedController>.value(
    value: saved,
    child: const SavedScreen(),
  );
  if (myPlaces != null) {
    screen = ChangeNotifierProvider<MyPlacesController>.value(
      value: myPlaces,
      child: screen,
    );
  }
  if (chosen != null) {
    final diet = DietPreferencesController(
      FakeSettingsStore(),
      history,
      enabled: true,
    );
    await diet.save(chosen);
    screen = ChangeNotifierProvider<DietPreferencesController>.value(
      value: diet,
      child: screen,
    );
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) {
          if (settings.name == '/') return screen;
          pushed?.add(settings);
          return Text('pushed:${settings.name}');
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late FakeVisitHistoryStore history;

  setUp(() => history = FakeVisitHistoryStore(FakeClock(_t)));

  group('My places tab (issue #655)', () {
    testWidgets('with nothing kept it opens on Recent, the list it always '
        'showed, under the My places title and chips', (tester) async {
      // Act
      await _pump(tester, history: history, places: FakeMyPlacesStore());

      // Assert
      expect(find.text(_en.myPlacesTitle), findsOneWidget);
      expect(find.text(_en.myPlacesIntro), findsOneWidget);
      expect(find.text(_en.myPlacesChipLiked), findsOneWidget);
      expect(find.text(_en.myPlacesChipDishes), findsOneWidget);
      expect(find.text(_en.myPlacesChipRecent), findsOneWidget);
      expect(find.text(_en.savedPlaceholderBody), findsOneWidget);
    });

    testWidgets('without a My places controller it is the Recent list alone', (
      tester,
    ) async {
      await _pump(tester, history: history);
      expect(find.byType(MyPlacesChips), findsNothing);
      expect(find.text(_en.savedPlaceholderBody), findsOneWidget);
    });

    testWidgets('a liked place opens on Liked: its name, city, visits, score '
        'and usual order, then the dishes that did not work', (tester) async {
      // Arrange
      final places = FakeMyPlacesStore()
        ..seed(
          const PlaceMemory(ref: _grill)
              .withLiked(_t, name: 'Example grill', city: 'Tel Aviv')
              .withDish(_dish('Entrecote', line: 'Salad, no fries.'))
              .withDish(
                _dish('Kebab skewers', worked: false, note: 'Breadcrumbs.'),
              )
              .withUsual(
                UsualOrder(
                  dishName: 'Entrecote',
                  category: 'Mains',
                  savedAt: _t,
                  waiterLine: 'Salad, no fries.',
                ),
              ),
        );
      history.seed(
        VisitEntry(
          ref: _grill,
          firstOpenedAt: _t,
          lastOpenedAt: _t,
          openCount: 3,
          score: 8.6,
        ),
      );

      // Act
      await _pump(tester, history: history, places: places);

      // Assert
      expect(
        find.text(_en.myPlacesLikedHeading(1).toUpperCase()),
        findsOneWidget,
      );
      // The card, and the dish that did not work there.
      expect(find.text('Example grill'), findsNWidgets(2));
      expect(find.text('Tel Aviv · ${_en.myPlacesVisits(3)}'), findsOneWidget);
      expect(find.text('8.6'), findsOneWidget);
      expect(
        find.text(
          _en.myPlacesUsualLine(isolateContent('Entrecote', TextDirection.ltr)),
        ),
        findsOne,
      );
      expect(find.text('Salad, no fries.'), findsOne);
      expect(find.text(_en.myPlacesLastTimeOtherPreferences), findsNothing);
      expect(
        find.text(_en.myPlacesDidNotWorkHeading.toUpperCase()),
        findsOneWidget,
      );
      expect(find.text('Kebab skewers'), findsOneWidget);
      expect(find.text(_en.myPlacesNoteLine('Breadcrumbs.')), findsOneWidget);
    });

    for (final (locale, l10n) in [
      (const Locale('en'), _en),
      (const Locale('he'), _he),
    ]) {
      for (final asUsual in [true, false]) {
        testWidgets(
          'in ${locale.languageCode} the ${asUsual ? 'usual' : 'last'}'
          ' order names its dish, and says when the preferences were others '
          'in place of the line (issue #934)',
          (tester) async {
            // Arrange: a keto line, then a vegan person.
            const dish = 'סלט חלומי';
            const line = 'בלי קרוטונים, בבקשה.';
            var memory = const PlaceMemory(ref: _grill)
                .withLiked(_t, name: 'Example grill')
                .withDish(
                  DishMemory(
                    name: dish,
                    category: 'Mains',
                    worked: true,
                    markedAt: _t,
                    waiterLine: line,
                    preferences: const {DietProfile.keto},
                  ),
                );
            if (asUsual) {
              memory = memory.withUsual(
                UsualOrder(
                  dishName: dish,
                  category: 'Mains',
                  savedAt: _t,
                  waiterLine: line,
                  preferences: const {DietProfile.keto},
                ),
              );
            }
            final named = isolateContent(dish, TextDirection.ltr);
            final heading = asUsual
                ? l10n.myPlacesUsualLine(named)
                : l10n.myPlacesWorkedLine(named);

            // Act
            await _pump(
              tester,
              history: history,
              places: FakeMyPlacesStore()..seed(memory),
              locale: locale,
              chosen: const {DietProfile.vegan},
            );

            // Assert
            expect(find.text(heading), findsOneWidget);
            expect(find.text(line), findsNothing);
            expect(find.text(l10n.myPlacesLastTimeOtherPreferences), findsOne);

            // Act: the same person eating keto.
            await tester.pumpWidget(const SizedBox());
            await _pump(
              tester,
              history: history,
              places: FakeMyPlacesStore()..seed(memory),
              locale: locale,
              chosen: const {DietProfile.keto},
            );

            // Assert
            expect(find.text(heading), findsOneWidget);
            expect(find.text(line), findsOneWidget);
            expect(
              find.text(l10n.myPlacesLastTimeOtherPreferences),
              findsNothing,
            );
          },
        );
      }
    }

    testWidgets('"Dishes that worked" lists them with the line said to the '
        'waiter, and Recent goes back to the history', (tester) async {
      // Arrange
      final places = FakeMyPlacesStore()
        ..seed(
          const PlaceMemory(ref: _sushi)
              .withDish(_dish('Sashimi', line: 'No rice, please.')),
        );

      // Act: with no like, the tab opens on the dishes.
      await _pump(tester, history: history, places: places);

      // Assert
      expect(
        find.text(_en.myPlacesWorkedHeading(1).toUpperCase()),
        findsOneWidget,
      );
      expect(find.text('Sashimi'), findsOneWidget);
      expect(find.text(_en.myPlacesSaidToWaiter('No rice, please.')), findsOne);

      // Act
      await tester.tap(find.text(_en.myPlacesChipLiked));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.myPlacesLikedEmpty), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.myPlacesChipRecent));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedPlaceholderBody), findsOneWidget);
    });

    testWidgets('a liked place opens its menu with its name and city', (
      tester,
    ) async {
      // Arrange
      final pushed = <RouteSettings>[];
      final places = FakeMyPlacesStore()
        ..seed(
          const PlaceMemory(ref: _grill)
              .withLiked(_t, name: 'Example grill', city: 'Tel Aviv'),
        );
      await _pump(tester, history: history, places: places, pushed: pushed);

      // Act
      await tester.tap(find.text('Example grill'));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed.single.name, venueRoutePath(_grill));
      final hint = pushed.single.arguments! as VenueOpenHint;
      expect(hint.name, 'Example grill');
      expect(hint.city, 'Tel Aviv');
    });

    testWidgets('an empty dishes view says how to add one', (tester) async {
      // Arrange
      final places = FakeMyPlacesStore()
        ..seed(const PlaceMemory(ref: _grill).withLiked(_t));
      await _pump(tester, history: history, places: places);

      // Act
      await tester.tap(find.text(_en.myPlacesChipDishes));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.myPlacesDishesEmpty), findsOneWidget);
      // A place with no name is named by its reference, a Wolt slug in
      // words (#695).
      await tester.tap(find.text(_en.myPlacesChipLiked));
      await tester.pumpAndSettle();
      expect(find.text('Grill'), findsOneWidget);
    });

    testWidgets('a liked scan with no name is "a menu you opened"', (
      tester,
    ) async {
      final places = FakeMyPlacesStore()
        ..seed(
          const PlaceMemory(
            ref: VenueRef(source: MenuSource.scan, platformId: 'ab'),
          ).withLiked(_t),
        );
      await _pump(tester, history: history, places: places);
      expect(find.text(_en.myPlacesUnknownPlace), findsOneWidget);
    });

    testWidgets('a liked paste with no name goes by its first dishes, as the '
        'Recent list names it, on its own card and on its dishes', (
      tester,
    ) async {
      // Arrange
      const paste = VenueRef(source: MenuSource.scan, platformId: 'ab');
      final places = FakeMyPlacesStore()
        ..seed(
          const PlaceMemory(ref: paste)
              .withLiked(_t)
              .withDish(_dish('Kebab skewers', worked: false)),
        );
      final menus = FakeMenuRepository()
        ..seedCache(
          CachedMenu(
            menu: Menu(
              venueRef: paste,
              currency: 'ILS',
              fetchedAt: _t,
              categories: [
                MenuCategory(
                  id: 'c1',
                  name: 'Mains',
                  dishes: [
                    for (final name in ['Kebab skewers', 'Greek salad'])
                      Dish(
                        id: name,
                        name: name,
                        description: '',
                        price: 10,
                        options: const [],
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      history.seed(
        VisitEntry(
          ref: paste,
          firstOpenedAt: _t,
          lastOpenedAt: _t,
          openCount: 1,
        ),
      );

      // Act
      await _pump(tester, history: history, places: places, menus: menus);

      // Assert
      final name = dishesTitle(['Kebab skewers', 'Greek salad'], dishCount: 2)!;
      expect(find.text(name), findsWidgets);
      expect(find.textContaining(name), findsNWidgets(2));
      expect(find.textContaining(_en.myPlacesUnknownPlace), findsNothing);
    });

    testWidgets('a liked restaurant from a map pin is named by its stored '
        'name, or as an unnamed restaurant, never by its place key (issue '
        '#722)', (tester) async {
      // Arrange
      final places = FakeMyPlacesStore()
        ..seed(
          const PlaceMemory(
            ref: VenueRef(
              source: MenuSource.website,
              platformId: 'place/overture:0b5e1c',
            ),
          ).withLiked(_t, name: 'Example grill'),
        )
        ..seed(
          const PlaceMemory(
            ref: VenueRef(
              source: MenuSource.scan,
              platformId: 'place/osm:node/42',
            ),
          ).withLiked(_t),
        );

      // Act
      await _pump(tester, history: history, places: places);

      // Assert
      expect(find.text('Example grill'), findsOneWidget);
      expect(find.text(_en.mapUnnamedRestaurant), findsOneWidget);
      expect(find.text(_en.myPlacesUnknownPlace), findsNothing);
      expect(find.textContaining('place/'), findsNothing);
    });

    testWidgets('in Hebrew on a phone the chips read right to left and a '
        'long liked place lays out without overflow', (tester) async {
      // Arrange
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final places = FakeMyPlacesStore()
        ..seed(
          const PlaceMemory(ref: _grill)
              .withLiked(_t, name: 'מסעדת הגריל הגדולה של תל אביב והסביבה')
              .withDish(
                _dish(
                  'אנטריקוט 300 גרם עם תוספת ירקות',
                  worked: false,
                  note: 'היה פירורי לחם בתערובת, לא להזמין שוב.',
                ),
              ),
        );
      history.seed(
        VisitEntry(
          ref: _grill,
          firstOpenedAt: _t,
          lastOpenedAt: _t,
          openCount: 12,
          score: 7.8,
        ),
      );

      // Act
      await _pump(
        tester,
        history: history,
        places: places,
        locale: const Locale('he'),
      );
      expect(tester.takeException(), isNull);

      // Assert
      expect(find.text(_he.myPlacesTitle), findsOneWidget);
      final liked = tester.getCenter(find.text(_he.myPlacesChipLiked));
      final recent = tester.getCenter(find.text(_he.myPlacesChipRecent));
      expect(liked.dx, greaterThan(recent.dx));
    });
  });
}
