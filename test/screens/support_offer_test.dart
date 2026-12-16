// The Support KetoClub entry points in the whole app (issue #676): the
// About row in Settings, the /support route, and the one-time card the
// first dish that worked brings on a menu.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/app.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/screens/support_screen.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/dish_feedback_sheet.dart';
import 'package:ketoclub/widgets/support_offer_card.dart';

import '../fakes/fake_app_dependencies.dart';
import '../fakes/fake_support_offer_store.dart';
import '../fakes/fake_tip_store.dart';

final AppLocalizations _en = AppLocalizationsEn();

const VenueRef _ref = VenueRef(source: MenuSource.wolt, platformId: 'grill');

final DateTime _t = DateTime.utc(2026, 12, 13, 20);

/// Fakes for a phone build that sells tips in its store.
({FakeAppDependencies fakes, FakeTipStore store, FakeSupportOfferStore offers})
_tipping() {
  final store = FakeTipStore();
  final offers = FakeSupportOfferStore();
  final fakes = FakeAppDependencies(startedAt: _t)
    ..tipJar = TipJar(channel: StoreTipChannel(store), offers: offers);
  return (fakes: fakes, store: store, offers: offers);
}

/// Pumps the app over [fakes] and pushes [route].
Future<void> _open(
  WidgetTester tester,
  FakeAppDependencies fakes,
  String route,
) async {
  await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
  await tester.pumpAndSettle();
  tester.state<NavigatorState>(find.byType(Navigator).first).pushNamed(route);
  await tester.pumpAndSettle();
}

/// Stubs the grill's menu, two yellow dishes, and opens it.
Future<void> _openMenu(WidgetTester tester, FakeAppDependencies fakes) async {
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
    _ref,
    MenuFetched(
      menu: Menu(
        venueRef: _ref,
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
  await _open(tester, fakes, venueRoutePath(_ref));
}

/// Marks the [index]th dish with feedback: worked or did not.
Future<void> _mark(
  WidgetTester tester, {
  required int index,
  required bool worked,
}) async {
  final action = find
      .byTooltip(_en.myPlacesFeedbackAction, skipOffstage: false)
      .at(index);
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  await tester.tap(action);
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(worked ? dishFeedbackWorkedKey : dishFeedbackDidNotWorkKey),
  );
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(_en.myPlacesFeedbackSave));
  await tester.tap(find.text(_en.myPlacesFeedbackSave));
  await tester.pumpAndSettle();
}

void main() {
  group('Settings → Support KetoClub (issue #676)', () {
    testWidgets('About offers the row in a build that takes tips, and it '
        'opens the Support page', (tester) async {
      // Arrange
      final tipping = _tipping();
      await _open(tester, tipping.fakes, '/settings');

      // Act
      await tester.ensureVisible(find.byKey(aboutSupportKey));
      await tester.tap(find.byKey(aboutSupportKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(SupportScreen), findsOneWidget);
      expect(find.text(_en.supportStory), findsOneWidget);
      expect(tipping.store.loadCallCount, 1);
    });

    testWidgets('a build that takes no tips has no row and no page', (
      tester,
    ) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t);
      await _open(tester, fakes, '/settings');

      // Assert
      expect(find.byKey(aboutSupportKey), findsNothing);
      expect(
        generateRoute(
          const RouteSettings(name: '/support'),
          fakes.dependencies,
        ),
        isNull,
      );
    });

    testWidgets('the app follows the store purchase updates once launched', (
      tester,
    ) async {
      // Arrange
      final tipping = _tipping();

      // Act
      await tester.pumpWidget(
        KetoClubApp(dependencies: tipping.fakes.dependencies),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(tipping.store.listenCallCount, 1);
    });

    testWidgets('/SUPPORT/ is read as the Support page', (tester) async {
      expect(canonicalRoutePath('/SUPPORT/'), supportRoutePath);
    });
  });

  group('The one-time Support card (issue #676)', () {
    testWidgets('the first dish that worked brings the card; Not now closes '
        'it for good', (tester) async {
      // Arrange
      final tipping = _tipping();
      await _openMenu(tester, tipping.fakes);
      expect(find.byKey(supportOfferCardKey), findsNothing);

      // Act
      await _mark(tester, index: 0, worked: true);

      // Assert
      expect(find.byKey(supportOfferCardKey), findsOneWidget);
      expect(find.text(_en.supportOfferTitle), findsOneWidget);
      expect(tipping.offers.made, isTrue);

      // Act: close it, and mark another dish.
      await tester.tap(find.text(_en.supportOfferDismiss));
      await tester.pumpAndSettle();
      // The marked dish's action is renamed, so the burger is now first.
      await _mark(tester, index: 0, worked: true);

      // Assert
      expect(find.byKey(supportOfferCardKey), findsNothing);
    });

    testWidgets('a dish that did not work brings no card', (tester) async {
      // Arrange
      final tipping = _tipping();
      await _openMenu(tester, tipping.fakes);

      // Act
      await _mark(tester, index: 0, worked: false);

      // Assert
      expect(find.byKey(supportOfferCardKey), findsNothing);
      expect(tipping.offers.made, isFalse);
    });

    testWidgets('an offer made before brings no card', (tester) async {
      // Arrange
      final tipping = _tipping();
      tipping.offers.made = true;
      await _openMenu(tester, tipping.fakes);

      // Act
      await _mark(tester, index: 0, worked: true);

      // Assert
      expect(find.byKey(supportOfferCardKey), findsNothing);
    });

    testWidgets('the card opens the Support page and goes away', (
      tester,
    ) async {
      // Arrange
      final tipping = _tipping();
      await _openMenu(tester, tipping.fakes);
      await _mark(tester, index: 0, worked: true);

      // Act
      await tester.tap(
        find.descendant(
          of: find.byKey(supportOfferCardKey),
          matching: find.text(_en.supportTitle),
        ),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(SupportScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(supportOfferCardKey), findsNothing);
    });

    testWidgets('a build that takes no tips never shows the card', (
      tester,
    ) async {
      // Arrange
      final fakes = FakeAppDependencies(startedAt: _t);
      await _openMenu(tester, fakes);

      // Act
      await _mark(tester, index: 0, worked: true);

      // Assert
      expect(find.byKey(supportOfferCardKey), findsNothing);
    });
  });
}
