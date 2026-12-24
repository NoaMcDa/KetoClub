// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/app.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/waiter_card_sheet.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/dish_feedback_sheet.dart';

import '../fakes/fake_app_dependencies.dart';

final AppLocalizations _en = AppLocalizationsEn();

const VenueRef _ref = VenueRef(source: MenuSource.wolt, platformId: 'grill');

const Dish _steak = Dish(
  id: 'steak',
  name: 'Entrecote',
  description: 'With fries',
  price: 98,
  options: <DishOption>[],
);

const Dish _pasta = Dish(
  id: 'pasta',
  name: 'Pasta',
  description: '',
  price: 60,
  options: <DishOption>[],
);

final DateTime _t = DateTime.utc(2026, 12, 3, 20);

/// The app with [fakes], opened on the grill's menu: a yellow steak and
/// a red pasta.
Future<void> _openMenu(WidgetTester tester, FakeAppDependencies fakes) async {
  fakes.repository.stub(
    _ref,
    MenuFetched(
      menu: Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: _t,
        venueName: 'Example grill',
        categories: const [
          MenuCategory(id: 'c', name: 'Grill', dishes: [_steak, _pasta]),
        ],
      ),
    ),
  );
  fakes.classifier.respondWith(
    MenuAnalysed(
      dishes: const [
        AnalysedDish(
          dishId: 'steak',
          name: 'Entrecote',
          verdict: DishVerdict.modifiable,
          why: 'Comes with fries.',
          modification: 'Salad instead of fries.',
        ),
        AnalysedDish(
          dishId: 'pasta',
          name: 'Pasta',
          verdict: DishVerdict.nonKeto,
          why: 'Pasta.',
        ),
      ],
      unclassified: const <String>[],
      engine: const RulesEngine(
        reason: MenuAnalysisFailureReason.notConfigured,
      ),
      analysedAt: _t,
    ),
  );
  await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
  await tester.pumpAndSettle();
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .pushNamed(
        venueRoutePath(_ref),
        arguments: const VenueOpenHint(city: 'Tel Aviv'),
      );
  await tester.pumpAndSettle();
}

void main() {
  group('MenuScreen and My places (issue #655)', () {
    testWidgets('the heart likes the restaurant with its name and city, on '
        'the device, and unlikes it', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t);
      await _openMenu(tester, fakes);

      // Act
      await tester.tap(find.byTooltip(_en.myPlacesLikeAction));
      await tester.pumpAndSettle();

      // Assert
      final kept = await fakes.myPlaces.read(_ref);
      expect(kept!.liked, isTrue);
      expect(kept.name, 'Example grill');
      expect(kept.city, 'Tel Aviv');
      expect(find.byIcon(Icons.favorite), findsOneWidget);

      // Act
      await tester.tap(find.byTooltip(_en.myPlacesUnlikeAction));
      await tester.pumpAndSettle();

      // Assert
      expect(await fakes.myPlaces.read(_ref), isNull);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    });

    testWidgets('only the yellow dish offers feedback; the sheet starts '
        'from its waiter script and saves what was said', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t);
      await _openMenu(tester, fakes);
      expect(find.byTooltip(_en.myPlacesFeedbackAction), findsOneWidget);

      // Act
      await tester.tap(find.byTooltip(_en.myPlacesFeedbackAction));
      await tester.pumpAndSettle();

      // Assert: the line starts from the dish's own script.
      expect(
        tester
            .widget<TextField>(find.byKey(dishFeedbackWaiterFieldKey))
            .controller!
            .text,
        'Salad instead of fries.',
      );

      // Act
      await tester.tap(find.byKey(dishFeedbackDidNotWorkKey));
      await tester.pump();
      await tester.enterText(
        find.byKey(dishFeedbackNoteFieldKey),
        'The fries came anyway.',
      );
      await tester.ensureVisible(find.text(_en.myPlacesFeedbackSave));
      await tester.tap(find.text(_en.myPlacesFeedbackSave));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.myPlacesDishDidNotWork), findsOneWidget);
      final kept = await fakes.myPlaces.read(_ref);
      expect(kept!.dishes.single.worked, isFalse);
      expect(kept.dishes.single.note, 'The fries came anyway.');
      expect(kept.dishes.single.preferences, {DietProfile.keto});
      expect(kept.name, 'Example grill');
      // A dish that did not work leaves no "Last time".
      expect(find.byKey(const ValueKey('myPlacesLastTime')), findsNothing);

      // Act: open it again and forget the answer.
      await tester.tap(find.text(_en.myPlacesDishDidNotWork));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(_en.myPlacesFeedbackClear));
      await tester.tap(find.text(_en.myPlacesFeedbackClear));
      await tester.pumpAndSettle();

      // Assert
      expect(await fakes.myPlaces.read(_ref), isNull);
      expect(find.byTooltip(_en.myPlacesFeedbackAction), findsOneWidget);
    });

    testWidgets('a dish that worked last time shows in "Last time" and opens '
        'as a waiter card with the saved line', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t);
      fakes.myPlaces.seed(
        const PlaceMemory(ref: _ref).withDish(
          DishMemory(
            name: 'Entrecote',
            category: 'Grill',
            worked: true,
            markedAt: _t,
            waiterLine: 'Green salad, no fries.',
          ),
        ),
      );

      // Act
      await _openMenu(tester, fakes);

      // Assert
      expect(find.byKey(const ValueKey('myPlacesLastTime')), findsOneWidget);
      expect(find.text(_en.myPlacesLastTimeWorked('Entrecote')), findsOne);
      expect(find.text('Green salad, no fries.'), findsOneWidget);
      expect(find.text(_en.myPlacesDishWorked), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.myPlacesShowWorkedCard));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(WaiterCardSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(WaiterCardSheet),
          matching: find.textContaining('Green salad'),
        ),
        findsWidgets,
      );
    });

    testWidgets(
      "a line written for other preferences gives way to today's, and "
      'a dish that no longer suits offers no card',
      (tester) async {
        for (final (name, line, card) in [
          ('Entrecote', 'Salad instead of fries.', findsOneWidget),
          ('Pasta', _en.myPlacesLastTimeOtherPreferences, findsNothing),
        ]) {
          // Arrange
          final fakes = FakeAppDependencies(startedAt: _t);
          fakes.myPlaces.seed(
            const PlaceMemory(ref: _ref).withDish(
              DishMemory(
                name: name,
                category: 'Grill',
                worked: true,
                markedAt: _t,
                waiterLine: 'Without the cheese.',
                preferences: const <DietProfile>{DietProfile.vegan},
              ),
            ),
          );

          // Act
          await _openMenu(tester, fakes);

          // Assert
          final box = find.byKey(const ValueKey('myPlacesLastTime'));
          expect(find.text('Without the cheese.'), findsNothing);
          expect(
            find.descendant(of: box, matching: find.text(line)),
            findsOneWidget,
          );
          expect(find.text(_en.myPlacesShowWorkedCard), card);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );

    testWidgets('the usual order outranks the last dish that worked', (
      tester,
    ) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t);
      fakes.myPlaces.seed(
        const PlaceMemory(ref: _ref)
            .withDish(
              DishMemory(
                name: 'Lamb chops',
                category: 'Grill',
                worked: true,
                markedAt: _t,
              ),
            )
            .withUsual(
              UsualOrder(
                dishName: 'Entrecote',
                category: 'Grill',
                savedAt: _t.subtract(const Duration(days: 9)),
              ),
            ),
      );

      // Act
      await _openMenu(tester, fakes);

      // Assert
      expect(find.text(_en.myPlacesLastTimeWorked('Entrecote')), findsOne);
      expect(find.text(_en.myPlacesShowUsualCard), findsOneWidget);
    });
  });
}
