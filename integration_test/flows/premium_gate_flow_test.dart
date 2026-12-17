// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #664,
// D53): KetoClub Premium in a build that sells it. A person on the free
// plan reaches a gate (Recent's Keep, Premium's offline use), sees the
// paywall, and continues as free with nothing kept; then subscribes and
// the same Keep goes ahead. The store is the app's own preview, which
// charges nothing. A build that sells nothing keeps with no paywall, which
// `saved_tab_flow_test.dart` already drives.

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/paywall_screen.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/premium/preview_entitlement.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:ketoclub/widgets/premium_prompts.dart';

import 'flow_support.dart';

/// The menu on the Recent list.
const VenueRef _ref = VenueRef(
  source: MenuSource.wolt,
  platformId: 'premium-grill',
);

final AppLocalizations _en = AppLocalizationsEn();

/// Fakes for a build that previews Premium, with one menu on Recent,
/// opened and cached a moment ago.
FakeAppDependencies _previewWithRecentMenu() {
  final menu = Menu(
    venueRef: _ref,
    currency: 'ILS',
    fetchedAt: DateTime.now(),
    venueName: 'Premium grill',
    categories: const [
      MenuCategory(
        id: 'c1',
        name: 'Grill',
        dishes: [
          Dish(
            id: 'steak',
            name: 'סטייק אנטריקוט',
            description: '',
            price: 98,
            options: <DishOption>[],
          ),
        ],
      ),
    ],
  );
  final fakes = FakeAppDependencies()..entitlement = PreviewEntitlement();
  fakes.repository
    ..stub(_ref, MenuFetched(menu: menu))
    ..seedCache(CachedMenu(menu: menu));
  fakes.visitHistory.seed(
    VisitEntry(
      ref: _ref,
      name: 'Premium grill',
      firstOpenedAt: DateTime.utc(2026),
      lastOpenedAt: DateTime.utc(2026),
      openCount: 1,
    ),
  );
  return fakes;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Premium gate flow (issue #664)', () {
    testWidgets('reach a gate, see the paywall, continue as free', (
      tester,
    ) async {
      // Setup
      await pumpApp(tester, _previewWithRecentMenu());
      await tapAndSettle(tester, navDestination(_en.navSaved));
      expect(find.text('Premium grill'), findsOneWidget);

      // Act: keep the menu to open offline.
      await tapAndSettle(tester, find.text(_en.savedKeep));

      // Assert: the paywall, saying why, that it charges nothing, and
      // what stays free.
      expect(find.byType(PaywallScreen), findsOneWidget);
      expect(find.text(_en.paywallReasonOffline), findsOneWidget);
      expect(find.text(_en.paywallPreview), findsOneWidget);
      expect(find.byKey(paywallFreeForeverKey), findsOneWidget);

      // Act: continue on the free plan.
      await tester.ensureVisible(find.byKey(paywallContinueFreeKey));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, find.byKey(paywallContinueFreeKey));

      // Assert: back on Recent, with nothing kept.
      expect(find.byType(PaywallScreen), findsNothing);
      expect(find.text('Premium grill'), findsOneWidget);
      expect(find.text(_en.savedKeep), findsOneWidget);
      expect(find.text(_en.savedKept), findsNothing);
    });

    testWidgets('subscribe on the paywall, and the Keep that opened it goes '
        'ahead', (tester) async {
      // Setup
      await pumpApp(tester, _previewWithRecentMenu());
      await tapAndSettle(tester, navDestination(_en.navSaved));

      // Act: Keep, then subscribe to the yearly plan.
      await tapAndSettle(tester, find.text(_en.savedKeep));
      await tester.ensureVisible(find.byKey(paywallSubscribeKey));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, find.byKey(paywallSubscribeKey));

      // Assert: the paywall closed itself and the menu is kept.
      expect(find.byType(PaywallScreen), findsNothing);
      expect(find.text(_en.savedKept), findsOneWidget);

      // Act: Settings now says Premium is on, in its seven-day trial.
      await tapAndSettle(tester, navDestination(_en.navSettings));
      await tester.ensureVisible(find.byKey(settingsManageSubscriptionKey));
      await tester.pumpAndSettle();

      // Assert: when the trial ends, and where to cancel it.
      expect(
        find.text(
          _en.premiumSettingsTrialEnds(
            premiumDate(_en, DateTime.now().add(const Duration(days: 7))),
          ),
        ),
        findsOneWidget,
      );
      expect(find.byKey(settingsManageSubscriptionKey), findsOneWidget);
    });

    testWidgets('a milestone reached earlier opens the paywall unasked, '
        'once, and never again (D53)', (tester) async {
      // Setup: a menu failed to load offline in an earlier session.
      final fakes = _previewWithRecentMenu();
      fakes.paywallHistory.history = PaywallPolicy.reach(
        PaywallHistory.empty,
        PaywallMilestone.offlineMenuFailure,
      );

      // Act: the app opens on the map.
      await pumpApp(tester, fakes);

      // Assert: the paywall, saying which moment opened it.
      expect(find.byType(PaywallScreen), findsOneWidget);
      expect(find.text(_en.paywallMilestoneOffline), findsOneWidget);
      expect(find.byKey(paywallTrialTermsKey), findsOneWidget);

      // Act: continue on the free plan, then visit Recent and the map.
      await tester.ensureVisible(find.byKey(paywallContinueFreeKey));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, find.byKey(paywallContinueFreeKey));
      await tapAndSettle(tester, navDestination(_en.navSaved));
      await tapAndSettle(tester, navDestination(_en.mapNavLabel));

      // Assert: it was shown once, and is not shown again.
      expect(find.byType(PaywallScreen), findsNothing);
      expect(fakes.paywallHistory.history.shown, {
        PaywallMilestone.offlineMenuFailure,
      });
    });
  });
}
