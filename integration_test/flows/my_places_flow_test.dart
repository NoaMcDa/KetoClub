// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #655):
// a person likes a restaurant, marks a dish as having worked and keeps it
// as their usual order; reopening the menu shows "Last time" with a ready
// waiter card, and the My places tab lists the restaurant. Everything goes
// through the flow fake `MyPlacesStore`, on the device only.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/waiter_card_sheet.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/dish_feedback_sheet.dart';

import 'flow_support.dart';

/// The restaurant website the user pastes (D19). Until D61 it was a
/// Wolt link, which no device reads any more.
const String _siteUrl = 'https://example-grill.example';

/// The [VenueRef] [_siteUrl] resolves to, and the key the fakes below
/// are stubbed under.
const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: _siteUrl,
);

const String _dishName = 'Entrecote';

/// What the person said to the waiter.
const String _line = 'The entrecote with a green salad instead of the fries.';

final AppLocalizations _en = AppLocalizationsEn();

/// One menu with a single yellow dish, and its analysis.
({Menu menu, MenuAnalysed analysis}) _fixture() {
  const dish = Dish(
    id: 'entrecote',
    name: _dishName,
    description: 'With fries',
    price: 98,
    options: <DishOption>[],
  );
  final menu = Menu(
    venueRef: _ref,
    currency: 'ILS',
    fetchedAt: DateTime.utc(2026),
    venueName: 'Example grill',
    categories: const [
      MenuCategory(id: 'c1', name: 'Grill', dishes: [dish]),
    ],
  );
  final analysis = MenuAnalysed(
    dishes: const [
      AnalysedDish(
        dishId: 'entrecote',
        name: _dishName,
        verdict: DishVerdict.modifiable,
        why: 'Comes with fries.',
        modification: 'Replace the fries with a green salad.',
      ),
    ],
    unclassified: const <String>[],
    engine: const RulesEngine(reason: MenuAnalysisFailureReason.notConfigured),
    analysedAt: DateTime.utc(2026),
  );
  return (menu: menu, analysis: analysis);
}

Future<void> _openVenue(WidgetTester tester) async {
  await enterText(tester, _siteUrl);
  await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));
}

/// Brings [text] into view: on a short window the cards above the dishes
/// push them below the fold.
Future<void> _scrollTo(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text, skipOffstage: false));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('My places flow (issue #655)', () {
    testWidgets(
      'like a restaurant, mark a dish as your usual, reopen the menu and '
      'see it; the My places tab lists the restaurant',
      (tester) async {
        // Setup
        final fixture = _fixture();
        final fakes = FakeAppDependencies();
        fakes.repository.stub(_ref, MenuFetched(menu: fixture.menu));
        fakes.classifier.respondWith(fixture.analysis);
        await pumpAppOnExplore(tester, fakes);

        // Act: open the menu and like the restaurant.
        await _openVenue(tester);
        expect(find.text(_dishName), findsOneWidget);
        expect(find.byKey(const ValueKey('myPlacesLastTime')), findsNothing);
        await tapAndSettle(tester, find.byTooltip(_en.myPlacesLikeAction));

        // Assert: the heart is filled.
        expect(find.byTooltip(_en.myPlacesUnlikeAction), findsOneWidget);

        // Act: say how the dish went.
        await tapAndSettle(tester, find.byTooltip(_en.myPlacesFeedbackAction));
        expect(find.byType(DishFeedbackSheet), findsOneWidget);
        await tapAndSettle(tester, find.byKey(dishFeedbackWorkedKey));
        await tester.enterText(find.byKey(dishFeedbackWaiterFieldKey), _line);
        await tester.pumpAndSettle();
        await tapAndSettle(tester, find.byKey(dishFeedbackUsualKey));
        await tester.ensureVisible(find.text(_en.myPlacesFeedbackSave));
        await tapAndSettle(tester, find.text(_en.myPlacesFeedbackSave));

        // Assert: the card says it is the usual order here.
        expect(find.byType(DishFeedbackSheet), findsNothing);
        await _scrollTo(tester, _en.myPlacesDishUsual);
        expect(find.text(_en.myPlacesDishUsual), findsOneWidget);

        // Act: leave and reopen the same menu.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await _openVenue(tester);

        // Assert: still liked, "Last time" shows the usual order.
        expect(find.byTooltip(_en.myPlacesUnlikeAction), findsOneWidget);
        expect(find.byKey(const ValueKey('myPlacesLastTime')), findsOne);
        expect(find.text(_en.myPlacesLastTimeWorked(_dishName)), findsOne);
        await _scrollTo(tester, _en.myPlacesDishUsual);
        expect(find.text(_en.myPlacesDishUsual), findsOneWidget);

        // Act: show it as a waiter card.
        await _scrollTo(tester, _en.myPlacesShowUsualCard);
        await tapAndSettle(tester, find.text(_en.myPlacesShowUsualCard));

        // Assert: the card hands the waiter the saved line.
        expect(find.byType(WaiterCardSheet), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(WaiterCardSheet),
            matching: find.textContaining('green salad instead'),
          ),
          findsWidgets,
        );
        await tapAndSettle(tester, find.text(_en.waiterCardDone));

        // Act: to the My places tab.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapAndSettle(tester, navDestination(_en.navSaved));

        // Assert: it opens on Liked, with the restaurant and its usual.
        expect(
          find.text(_en.myPlacesLikedHeading(1).toUpperCase()),
          findsOneWidget,
        );
        expect(find.text('Example grill'), findsOneWidget);
        expect(
          find.text(
            _en.myPlacesUsualLine(isolateContent(_dishName, TextDirection.ltr)),
          ),
          findsOneWidget,
        );
        expect(find.text(_line), findsOneWidget);

        // Act: the dishes that worked.
        await tapAndSettle(tester, find.text(_en.myPlacesChipDishes));

        // Assert
        expect(find.text(_dishName), findsOneWidget);
        expect(find.text(_en.myPlacesSaidToWaiter(_line)), findsOneWidget);

        // Act: Recent still lists the menu opened.
        await tapAndSettle(tester, find.text(_en.myPlacesChipRecent));

        // Assert
        expect(find.text('Example grill'), findsOneWidget);
      },
    );
  });
}
