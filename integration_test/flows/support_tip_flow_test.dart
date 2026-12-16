// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #676,
// D51): Support KetoClub. A person opens it from Settings → About, reads
// the owner's story, leaves a tip and is thanked; and the one-time card
// the first dish that worked brings on a menu, which never comes back once
// closed. The store and the offer flag are the flow fakes.

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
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
import 'package:ketoclub/widgets/dish_feedback_sheet.dart';
import 'package:ketoclub/widgets/support_offer_card.dart';

import 'flow_support.dart';

/// The restaurant website the user pastes (D19). Until D61 it was a
/// Wolt link, which no device reads any more.
const String _siteUrl = 'https://support-grill.example';

/// The [VenueRef] [_siteUrl] resolves to, and the key the fakes below
/// are stubbed under.
const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: _siteUrl,
);

final AppLocalizations _en = AppLocalizationsEn();

/// Fakes for a phone build that sells tips in its store.
({
  FakeAppDependencies fakes,
  FlowFakeTipStore store,
  FlowFakeSupportOfferStore offers,
})
_tipping() {
  final store = FlowFakeTipStore();
  final offers = FlowFakeSupportOfferStore();
  final fakes = FakeAppDependencies()
    ..tipJar = TipJar(channel: StoreTipChannel(store), offers: offers);
  return (fakes: fakes, store: store, offers: offers);
}

/// Stubs a menu of two yellow dishes on [fakes].
void _stubMenu(FakeAppDependencies fakes) {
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
        fetchedAt: DateTime.utc(2026),
        venueName: 'Support grill',
        categories: const [
          MenuCategory(id: 'c1', name: 'Grill', dishes: [steak, burger]),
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
          modification: 'Replace the fries with a green salad.',
        ),
        AnalysedDish(
          dishId: 'burger',
          name: 'Burger',
          verdict: DishVerdict.modifiable,
          why: 'Comes in a bun.',
          modification: 'In a lettuce wrap, please.',
        ),
      ],
      unclassified: const <String>[],
      engine: const RulesEngine(
        reason: MenuAnalysisFailureReason.notConfigured,
      ),
      analysedAt: DateTime.utc(2026),
    ),
  );
}

/// Opens the menu from Explore by pasting its link.
Future<void> _openVenue(WidgetTester tester) async {
  await enterText(tester, _siteUrl);
  await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));
}

/// Says the first dish still unmarked worked for the person.
Future<void> _markWorked(WidgetTester tester) async {
  final action = find
      .byTooltip(_en.myPlacesFeedbackAction, skipOffstage: false)
      .first;
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  await tapAndSettle(tester, action);
  await tapAndSettle(tester, find.byKey(dishFeedbackWorkedKey));
  await tester.ensureVisible(find.text(_en.myPlacesFeedbackSave));
  await tapAndSettle(tester, find.text(_en.myPlacesFeedbackSave));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Support KetoClub flow (issue #676)', () {
    testWidgets('open Support from Settings, leave a tip, see thanks', (
      tester,
    ) async {
      // Setup
      final tipping = _tipping();
      await pumpApp(tester, tipping.fakes);

      // Act: Settings → About → Support KetoClub.
      await tapAndSettle(tester, navDestination(_en.navSettings));
      await tester.ensureVisible(find.byKey(aboutSupportKey));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, find.byKey(aboutSupportKey));

      // Assert: the story and the three tips, at the store's prices.
      expect(find.text(_en.supportStory), findsOneWidget);
      expect(find.text(_en.supportUnlocksNothing), findsOneWidget);
      expect(find.text('₪10.90'), findsOneWidget);

      // Act: the middle tip.
      await tester.ensureVisible(find.byKey(supportTipKey(TipSize.medium)));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, find.byKey(supportTipKey(TipSize.medium)));

      // Assert: thanked, and the store sold that one tip.
      expect(find.byKey(supportThanksKey), findsOneWidget);
      expect(find.text(_en.supportThanksTitle), findsOneWidget);
      expect(tipping.store.tipCalls, [TipSize.medium]);

      // A tip counts as the offer made: no card will follow.
      expect(tipping.offers.made, isTrue);

      // Cleanup: back to Settings, leaving nothing open for the next flow.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(aboutSupportKey), findsOneWidget);
    });

    testWidgets('the first dish that worked brings the card once; after '
        'Not now, the next one does not', (tester) async {
      // Setup
      final tipping = _tipping();
      _stubMenu(tipping.fakes);
      await pumpAppOnExplore(tester, tipping.fakes);

      // Act: open the menu, say the first dish worked.
      await _openVenue(tester);
      expect(find.byKey(supportOfferCardKey), findsNothing);
      await _markWorked(tester);

      // Assert: the card, with only the tip in it.
      expect(find.byKey(supportOfferCardKey), findsOneWidget);
      expect(find.text(_en.supportOfferBody), findsOneWidget);

      // Act: close it, then say the second dish worked too.
      await tapAndSettle(tester, find.text(_en.supportOfferDismiss));
      expect(find.byKey(supportOfferCardKey), findsNothing);
      await _markWorked(tester);

      // Assert: no card the second time.
      expect(find.byKey(supportOfferCardKey), findsNothing);

      // Act: leave and reopen the menu.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _openVenue(tester);

      // Assert: still no card; Support stays one row away in Settings.
      expect(find.byKey(supportOfferCardKey), findsNothing);
      expect(find.byType(SupportOfferCard), findsNothing);
      expect(tipping.offers.made, isTrue);

      // Cleanup
      await tester.pageBack();
      await tester.pumpAndSettle();
    });
  });
}
