// "I ordered this and it worked", shared as a count (issue #656), on the
// menu screen: the counts a menu on the map shows, and the share switch on
// "How was the dish?" that adds one.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/app.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_report.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/dish_confirmation_client.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/dish_feedback_sheet.dart';
import 'package:ketoclub/widgets/dish_report_sheet.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_app_dependencies.dart';
import '../fakes/fake_dish_confirmation_client.dart';
import '../fakes/fake_menu_facts_service.dart';
import '../fakes/fake_report_client.dart';

final AppLocalizations _en = AppLocalizationsEn();

/// A restaurant on the map, opened from its pin.
const VenueRef _pin = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/osm:node/42',
);

/// A pasted menu the person kept to themselves.
const VenueRef _pasted = VenueRef(source: MenuSource.scan, platformId: 'ab12');

final DateTime _t = DateTime.utc(2026, 12, 16, 20);

/// The two diners who shared before: one dish each, the steak twice.
const DishConfirmations _earlier = DishConfirmations(
  diners: 2,
  dishes: <String, int>{'grill\nentrecote': 2},
);

/// Stubs [ref]'s menu, two yellow dishes, and opens it.
Future<void> _openMenu(
  WidgetTester tester,
  FakeAppDependencies fakes, {
  VenueRef ref = _pin,
}) async {
  const steak = Dish(
    id: 'steak',
    name: 'Entrecote',
    description: 'With fries',
    price: 98,
    options: <DishOption>[],
  );
  const burger = Dish(
    id: 'burger',
    name: 'Burger',
    description: 'With a bun',
    price: 72,
    options: <DishOption>[],
  );
  fakes.repository.stub(
    ref,
    MenuFetched(
      menu: Menu(
        venueRef: ref,
        currency: 'ILS',
        fetchedAt: _t,
        venueName: 'Example grill',
        categories: const [
          MenuCategory(id: 'c', name: 'Grill', dishes: [steak, burger]),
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
          dishId: 'burger',
          name: 'Burger',
          verdict: DishVerdict.modifiable,
          why: 'Comes in a bun.',
          modification: 'In a lettuce wrap.',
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
      .pushNamed(venueRoutePath(ref));
  await tester.pumpAndSettle();
}

/// Opens "How was the dish?" on the [index]th dish and chooses "It
/// worked".
Future<void> _openWorked(WidgetTester tester, {required int index}) async {
  final action = find
      .byTooltip(_en.myPlacesFeedbackAction, skipOffstage: false)
      .at(index);
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  await tester.tap(action);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(dishFeedbackWorkedKey));
  await tester.pumpAndSettle();
}

/// Turns the share switch on and saves.
Future<void> _shareAndSave(WidgetTester tester) async {
  // The switch starts on (D54); it is only tapped if a test left it off.
  await tester.ensureVisible(find.byKey(dishFeedbackShareKey));
  final share = tester.widget<SwitchListTile>(find.byKey(dishFeedbackShareKey));
  if (!share.value) {
    await tester.tap(find.byKey(dishFeedbackShareKey));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.text(_en.myPlacesFeedbackSave));
  await tester.tap(find.text(_en.myPlacesFeedbackSave));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a dish of a menu on the map is reported with its menu, once '
      '(issue #543)', (tester) async {
    // Arrange
    final fakes = FakeAppDependencies(startedAt: _t)
      ..reportClient = FakeReportClient();
    await _openMenu(tester, fakes);
    final flag = find
        .byTooltip(_en.dishReportAction, skipOffstage: false)
        .first;
    await tester.ensureVisible(flag);
    await tester.pumpAndSettle();

    // Act
    await tester.tap(flag);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.dishReportWaiterLine));
    await tester.pump();
    await tester.ensureVisible(find.byKey(dishReportSendKey));
    await tester.tap(find.byKey(dishReportSendKey));
    await tester.pumpAndSettle();

    // Assert
    expect(fakes.reportClient.dishReports, const <DishReport>[
      DishReport(
        name: 'Entrecote',
        description: 'With fries',
        category: 'Grill',
        restaurant: _pin,
        shown: DishVerdict.modifiable,
        reason: DishReportReason.waiterLine,
      ),
    ]);
    expect(find.text(_en.reportSent), findsOneWidget);
    expect(find.byTooltip(_en.dishReportDone), findsOneWidget);
  });

  group('The counts are keto alone (issue #929, D110)', () {
    /// A build that offers the preferences, whose person chose [profiles].
    Future<FakeAppDependencies> choosing(Set<DietProfile> profiles) async {
      final fakes = FakeAppDependencies(startedAt: _t)
        ..dietPreferencesEnabled = true
        ..menuFacts = FakeMenuFactsService(
          MenuFactsRead(
            menuFacts({'steak': dishFacts(), 'burger': dishFacts()}),
          ),
        )
        ..dishConfirmations = (FakeDishConfirmationClient()
          ..seed(_pin, _earlier));
      await fakes.settingsStore.write(AppSettings(dietProfiles: profiles));
      return fakes;
    }

    for (final profiles in const [
      {DietProfile.vegan},
      {DietProfile.keto, DietProfile.glutenFree},
    ]) {
      final names = profiles.map((one) => one.wire).join(' and ');
      testWidgets('$names: no count is asked for or shown, and a dish that '
          'worked stays on the device', (tester) async {
        // Arrange
        final fakes = await choosing(profiles);

        // Act
        await _openMenu(tester, fakes);

        // Assert
        expect(find.text('Entrecote'), findsOneWidget);
        expect(find.byKey(const ValueKey('menuSharedDiners')), findsNothing);
        expect(
          find.byKey(
            const ValueKey('dishCardConfirmations'),
            skipOffstage: false,
          ),
          findsNothing,
        );

        // Act
        await _openWorked(tester, index: 0);
        expect(find.byKey(dishFeedbackShareKey), findsNothing);
        expect(find.text(_en.myPlacesFeedbackPrivacy), findsOneWidget);
        await tester.ensureVisible(find.text(_en.myPlacesFeedbackSave));
        await tester.tap(find.text(_en.myPlacesFeedbackSave));
        await tester.pumpAndSettle();

        // Assert
        expect(fakes.dishConfirmations.reads, isEmpty);
        expect(fakes.dishConfirmations.confirms, isEmpty);
        expect(fakes.myPlaces.writeCalls, isNotEmpty);
      });
    }

    testWidgets('keto alone sees them, and loses them on choosing another '
        'preference', (tester) async {
      // Arrange
      final fakes = await choosing(const {DietProfile.keto});
      await _openMenu(tester, fakes);
      expect(find.text(_en.menuConfirmedDiners(2)), findsOneWidget);
      expect(find.text(_en.dishConfirmedCount(2)), findsOneWidget);

      // Act
      await tester
          .element(find.text(_en.menuConfirmedDiners(2)))
          .read<DietPreferencesController>()
          .save(const {DietProfile.vegan});
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.menuConfirmedDiners(2)), findsNothing);
      expect(find.text(_en.dishConfirmedCount(2)), findsNothing);
      expect(fakes.dishConfirmations.reads, [_pin]);
    });

    testWidgets('a build with the preferences off shows them, whatever is '
        'stored', (tester) async {
      // Arrange
      final fakes = await choosing(const {DietProfile.vegan});
      fakes.dietPreferencesEnabled = false;

      // Act
      await _openMenu(tester, fakes);

      // Assert
      expect(find.text(_en.menuConfirmedDiners(2)), findsOneWidget);
    });
  });

  group('Menu screen confirmations (issue #656)', () {
    testWidgets("a pin's menu shows the restaurant's and each dish's count, "
        'read once', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t)
        ..dishConfirmations = (FakeDishConfirmationClient()
          ..seed(_pin, _earlier));

      // Act
      await _openMenu(tester, fakes);

      // Assert
      expect(fakes.dishConfirmations.reads, [_pin]);
      expect(find.text(_en.menuConfirmedDiners(2)), findsOneWidget);
      expect(find.text(_en.dishConfirmedCount(2)), findsOneWidget);
      expect(find.text(_en.dishConfirmedCount(1)), findsNothing);
    });

    testWidgets('sharing a dish that worked counts it, says thanks and '
        'moves both counts', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t)
        ..dishConfirmations = (FakeDishConfirmationClient()
          ..seed(_pin, _earlier));
      await _openMenu(tester, fakes);

      // Act: the burger, second on the menu.
      await _openWorked(tester, index: 1);
      await _shareAndSave(tester);

      // Assert
      expect(fakes.dishConfirmations.confirms.single, (
        restaurant: _pin,
        category: 'Grill',
        dishName: 'Burger',
      ));
      expect(find.text(_en.dishConfirmCounted), findsOneWidget);
      expect(find.text(_en.dishConfirmedCount(1)), findsOneWidget);
      // The restaurant's line sits under its name, at the top.
      await tester.fling(find.byType(ListView), const Offset(0, 2000), 2000);
      await tester.pumpAndSettle();
      expect(find.text(_en.menuConfirmedDiners(3)), findsOneWidget);
      // Kept on the device as well, as without sharing.
      expect(fakes.myPlaces.writeCalls, isNotEmpty);
    });

    testWidgets('sharing the same dish again says it counts once', (
      tester,
    ) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t)
        ..dishConfirmations = FakeDishConfirmationClient();
      await _openMenu(tester, fakes);
      await _openWorked(tester, index: 0);
      await _shareAndSave(tester);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();

      // Act: the marked dish opens from its outcome row now.
      await tester.tap(find.text(_en.myPlacesDishWorked).first);
      await tester.pumpAndSettle();
      await _shareAndSave(tester);

      // Assert
      expect(fakes.dishConfirmations.confirms, hasLength(2));
      expect(find.text(_en.dishConfirmRepeat), findsOneWidget);
      expect(find.text(_en.dishConfirmedCount(1)), findsOneWidget);
    });

    testWidgets('a share the server refuses says why, and moves no count', (
      tester,
    ) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t)
        ..dishConfirmations = (FakeDishConfirmationClient()
          ..confirmFailure = DishConfirmationFailureReason.dishNotFound);
      await _openMenu(tester, fakes);

      // Act
      await _openWorked(tester, index: 0);
      await _shareAndSave(tester);

      // Assert
      expect(find.text(_en.dishConfirmFailureDishNotFound), findsOneWidget);
      expect(find.text(_en.dishConfirmedCount(1)), findsNothing);
    });

    testWidgets('a build with no backend reads nothing and offers no '
        'share switch', (tester) async {
      // Arrange: the fake dependencies' default, unconfigured.
      final fakes = FakeAppDependencies(startedAt: _t);
      await _openMenu(tester, fakes);

      // Act
      await _openWorked(tester, index: 0);

      // Assert
      expect(find.byKey(dishFeedbackShareKey), findsNothing);
      expect(fakes.dishConfirmations.reads, isEmpty);
    });

    testWidgets('a pasted menu the person named after a place and shared '
        "is counted under the place's key", (tester) async {
      // Arrange
      const place = RestaurantPlace(
        id: 'osm:node/42',
        name: 'Example grill',
        latitude: 32.0625,
        longitude: 34.7698,
      );
      final fakes = FakeAppDependencies(startedAt: _t)
        ..dishConfirmations = (FakeDishConfirmationClient()
          ..seed(_pin, _earlier));
      fakes.visitHistory.seed(
        VisitEntry(
          ref: _pasted,
          firstOpenedAt: _t,
          lastOpenedAt: _t,
          openCount: 1,
          name: 'Example grill',
          place: place,
          placeShared: true,
        ),
      );

      // Act
      await _openMenu(tester, fakes, ref: _pasted);
      await _openWorked(tester, index: 0);
      await _shareAndSave(tester);

      // Assert
      expect(fakes.dishConfirmations.reads, [_pin]);
      expect(fakes.dishConfirmations.confirms.single.restaurant, _pin);
      expect(find.text(_en.dishConfirmCounted), findsOneWidget);
      expect(find.text(_en.dishConfirmedCount(3)), findsOneWidget);
    });

    testWidgets('a menu the person kept to themselves is never named to '
        'the server', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t)
        ..dishConfirmations = FakeDishConfirmationClient();
      await _openMenu(tester, fakes, ref: _pasted);

      // Act
      await _openWorked(tester, index: 0);

      // Assert
      expect(find.byKey(dishFeedbackShareKey), findsNothing);
      expect(fakes.dishConfirmations.reads, isEmpty);
      expect(fakes.dishConfirmations.confirms, isEmpty);
    });
  });
}
