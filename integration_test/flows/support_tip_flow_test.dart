// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #676,
// D51): Support KetoClub. A person opens it from Settings → About, reads
// the owner's story, leaves a tip and is thanked. About is the only way in:
// the app never offers a tip on its own (owner's decision, 2026-12-16). The
// store is the flow fake.

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/screens/support_screen.dart';
import 'package:ketoclub/services/support/tip_store.dart';

import 'flow_support.dart';

final AppLocalizations _en = AppLocalizationsEn();

/// Fakes for a phone build that sells tips in its store.
({FakeAppDependencies fakes, FlowFakeTipStore store}) _tipping() {
  final store = FlowFakeTipStore();
  final fakes = FakeAppDependencies()
    ..tipJar = TipJar(channel: StoreTipChannel(store));
  return (fakes: fakes, store: store);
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

      // Cleanup: back to Settings, leaving nothing open for the next flow.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(aboutSupportKey), findsOneWidget);
    });
  });
}
