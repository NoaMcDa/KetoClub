// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/screens/paywall_screen.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:ketoclub/utils/premium_gates.dart';
import 'package:ketoclub/utils/price_format.dart';
import 'package:ketoclub/widgets/legal_links.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_entitlement.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));
final AppLocalizations _he = lookupAppLocalizations(const Locale('he'));

/// The text of the button that opens the paywall in [_pump]'s home page.
const String _open = 'open paywall';

/// One pumped paywall's world: the fake store, the controller over it and
/// every route pushed by name.
final class _Harness {
  new(this.entitlement) : controller = PremiumController(entitlement);

  final FakeEntitlement entitlement;
  final PremiumController controller;
  final List<String> pushed = <String>[];
}

/// Pumps an app whose home opens a [PaywallScreen] for [reason], then
/// opens it, as a gate (a reason) or Settings (none) does.
Future<_Harness> _pump(
  WidgetTester tester, {
  FakeEntitlement? entitlement,
  PremiumFeature? reason,
  PaywallMilestone? milestone,
  Locale locale = const Locale('en'),
  ThemeData? theme,
}) async {
  tester.view.physicalSize = const Size(420, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = _Harness(entitlement ?? FakeEntitlement());
  addTearDown(harness.controller.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider<PremiumController>.value(
      value: harness.controller,
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      PaywallScreen(reason: reason, milestone: milestone),
                ),
              ),
              child: const Text(_open),
            ),
          ),
        ),
        onGenerateRoute: (settings) {
          harness.pushed.add(settings.name ?? '');
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => Scaffold(body: Text('page ${settings.name}')),
          );
        },
      ),
    ),
  );
  await tester.tap(find.text(_open));
  await tester.pumpAndSettle();
  return harness;
}

/// [plan]'s planned price line, as the paywall writes it in [locale].
String _planned(AppLocalizations l10n, PremiumPlan plan, String locale) =>
    paywallPlanPrice(l10n, plan, storePrice: null, localeTag: locale);

void main() {
  group('PaywallScreen (issue #664)', () {
    testWidgets('lists what Premium adds, what stays free and both plans at '
        "the owner's prices", (tester) async {
      // Arrange and act
      await _pump(tester);

      // Assert
      expect(find.text(_en.premiumTitle), findsOneWidget);
      expect(find.text(_en.paywallIntro), findsOneWidget);
      expect(find.text(_en.paywallFeatureSync), findsOneWidget);
      expect(find.text(_en.paywallFeatureOffline), findsOneWidget);
      expect(find.text(_en.paywallFeatureFilters), findsOneWidget);
      // Sync waits for accounts (#658), so it is announced, not sold.
      expect(find.text(_en.paywallFeatureSoon), findsOneWidget);
      expect(find.text(_en.paywallFreeForever), findsOneWidget);
      expect(
        find.text(
          _en.paywallTrialThenPerYear(7, formatPrice(49.9, localeTag: 'en')),
        ),
        findsOneWidget,
      );
      // The trial's terms sit under the plans (owner, 2026-12-17).
      expect(find.byKey(paywallTrialTermsKey), findsOneWidget);
      expect(find.text(_en.paywallTrialTerms), findsOneWidget);
      expect(
        find.text(_en.paywallPricePerMonth(formatPrice(9.9, localeTag: 'en'))),
        findsOneWidget,
      );
      expect(find.byKey(paywallSubscribeKey), findsOneWidget);
      expect(find.byKey(paywallRestoreKey), findsOneWidget);
      expect(find.byKey(paywallContinueFreeKey), findsOneWidget);
      expect(find.text(_en.paywallBilling), findsOneWidget);
      expect(find.byKey(paywallTermsKey), findsOneWidget);
      expect(find.byKey(paywallPrivacyKey), findsOneWidget);
      // Not a preview, opened from Settings, and never a word of tips.
      expect(find.byKey(paywallPreviewKey), findsNothing);
      expect(find.byKey(paywallReasonKey), findsNothing);
      expect(find.text(_en.supportTitle), findsNothing);
    });

    testWidgets('reads in Hebrew, right to left', (tester) async {
      // Arrange and act
      await _pump(tester, locale: const Locale('he'));

      // Assert
      expect(find.text(_he.premiumTitle), findsOneWidget);
      expect(find.text(_he.paywallFreeForever), findsOneWidget);
      expect(
        find.text(_planned(_he, PremiumPlan.yearly, 'he')),
        findsOneWidget,
      );
      expect(find.text(_he.paywallSubscribe), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.byType(PaywallScreen))),
        TextDirection.rtl,
      );
    });

    for (final (name, theme) in [
      ('light', AppTheme.light()),
      ('dark', AppTheme.dark()),
    ]) {
      testWidgets("in $name each plan's name and price are drawn in the "
          "button's own text colour (#789)", (tester) async {
        // Arrange and act
        await _pump(tester, theme: theme);

        // Assert
        final scheme = theme.colorScheme;
        for (final (plan, colour) in [
          (PremiumPlan.yearly, scheme.onSecondaryContainer),
          (PremiumPlan.monthly, scheme.onSurface),
        ]) {
          final name = find.text(paywallPlanName(_en, plan));
          final lines = tester.widgetList<RichText>(
            find.descendant(
              of: find.ancestor(of: name, matching: find.byType(Column)).first,
              matching: find.byType(RichText),
            ),
          );
          expect(lines, hasLength(2), reason: plan.name);
          expect(
            lines.map((line) => line.text.style?.color),
            everyElement(colour),
            reason: plan.name,
          );
        }
      });
    }

    testWidgets("the store's own price replaces the planned one", (
      tester,
    ) async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..prices = <PremiumPlan, String>{PremiumPlan.yearly: '€12.99'};

      // Act
      await _pump(tester, entitlement: entitlement);

      // Assert
      expect(
        find.text(_en.paywallTrialThenPerYear(7, '€12.99')),
        findsOneWidget,
      );
      expect(
        find.text(_planned(_en, PremiumPlan.monthly, 'en')),
        findsOneWidget,
      );
    });

    testWidgets('a preview build says nothing is charged', (tester) async {
      // Arrange and act
      await _pump(tester, entitlement: FakeEntitlement(isPreview: true));

      // Assert
      expect(find.byKey(paywallPreviewKey), findsOneWidget);
      expect(find.text(_en.paywallPreview), findsOneWidget);
    });

    for (final reason in PremiumFeature.values) {
      testWidgets('opened by the ${reason.name} gate, says why', (
        tester,
      ) async {
        // Arrange and act
        await _pump(tester, reason: reason);

        // Assert
        expect(find.byKey(paywallReasonKey), findsOneWidget);
        expect(find.text(paywallReasonText(_en, reason)), findsOneWidget);
      });
    }

    for (final milestone in PaywallMilestone.values) {
      testWidgets('opened at the ${milestone.name} milestone, says why', (
        tester,
      ) async {
        // Arrange and act
        await _pump(tester, milestone: milestone);

        // Assert
        expect(find.text(paywallMilestoneText(_en, milestone)), findsOneWidget);
      });
    }

    testWidgets("Subscribe buys the chosen plan, and a gate's paywall closes "
        'once Premium is on', (tester) async {
      // Arrange
      final harness = await _pump(
        tester,
        reason: PremiumFeature.advancedFilters,
      );

      // Act
      await tester.tap(find.text(_en.paywallPlanMonthly));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(paywallSubscribeKey));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.entitlement.purchaseCalls, <PremiumPlan>[
        PremiumPlan.monthly,
      ]);
      expect(harness.controller.isPremium, isTrue);
      expect(find.byType(PaywallScreen), findsNothing);
      expect(find.text(_open), findsOneWidget);
    });

    testWidgets('opened from Settings, it stays and says Premium is on', (
      tester,
    ) async {
      // Arrange
      final harness = await _pump(tester);

      // Act
      await tester.tap(find.byKey(paywallSubscribeKey));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.entitlement.purchaseCalls, <PremiumPlan>[
        PremiumPlan.yearly,
      ]);
      expect(find.byType(PaywallScreen), findsOneWidget);
      expect(find.text(_en.paywallActive), findsOneWidget);
      expect(find.byKey(paywallSubscribeKey), findsNothing);
      expect(find.byKey(paywallContinueFreeKey), findsNothing);
    });

    testWidgets('Continue with the free plan closes it with nothing bought', (
      tester,
    ) async {
      // Arrange
      final harness = await _pump(tester, reason: PremiumFeature.offlineUse);

      // Act
      await tester.tap(find.byKey(paywallContinueFreeKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(PaywallScreen), findsNothing);
      expect(harness.entitlement.purchaseCalls, isEmpty);
      expect(harness.controller.isPremium, isFalse);
    });

    testWidgets('a cancelled purchase says so and stays', (tester) async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..purchaseResult = const PurchaseCancelled();
      await _pump(
        tester,
        entitlement: entitlement,
        reason: PremiumFeature.offlineUse,
      );

      // Act
      await tester.tap(find.byKey(paywallSubscribeKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(PaywallScreen), findsOneWidget);
      expect(find.text(_en.paywallCancelled), findsOneWidget);
    });

    testWidgets('a store failure is a warning with its own words', (
      tester,
    ) async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..purchaseResult = const EntitlementFailed(
          EntitlementFailureReason.productNotFound,
        );
      await _pump(tester, entitlement: entitlement);

      // Act
      await tester.tap(find.byKey(paywallSubscribeKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.paywallFailedProductNotFound), findsOneWidget);
    });

    testWidgets('Restore says when nothing was found', (tester) async {
      // Arrange
      final harness = await _pump(tester);

      // Act
      await tester.tap(find.byKey(paywallRestoreKey));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.entitlement.restoreCallCount, 1);
      expect(find.text(_en.paywallRestoredNone), findsOneWidget);
    });

    testWidgets('the Terms of use and Privacy policy links open their pages', (
      tester,
    ) async {
      // Arrange
      final harness = await _pump(tester);

      // Act
      await tester.tap(find.byKey(paywallTermsKey));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('page $termsRoutePath'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(paywallPrivacyKey));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.pushed, <String>[termsRoutePath, privacyRoutePath]);
    });

    test('every outcome, failure and reason has its own words, in both '
        'languages', () {
      final results = <EntitlementResult>[
        const PremiumActive(),
        const PremiumInactive(),
        const PurchaseCancelled(),
        const PurchasePending(),
        for (final reason in EntitlementFailureReason.values)
          EntitlementFailed(reason),
      ];
      for (final l10n in [_en, _he]) {
        final outcomes = {
          for (final result in results) paywallResultText(l10n, result),
        };
        final reasons = {
          for (final reason in PremiumFeature.values)
            paywallReasonText(l10n, reason),
        };
        final features = {
          for (final feature in PremiumFeature.values)
            paywallFeatureText(l10n, feature),
        };
        final plans = {
          for (final plan in PremiumPlan.values) paywallPlanName(l10n, plan),
        };

        expect(outcomes, hasLength(results.length));
        expect(reasons, hasLength(PremiumFeature.values.length));
        final milestones = {
          for (final milestone in PaywallMilestone.values)
            paywallMilestoneText(l10n, milestone),
        };
        expect(milestones, hasLength(PaywallMilestone.values.length));
        expect(features, hasLength(PremiumFeature.values.length));
        expect(plans, hasLength(PremiumPlan.values.length));
      }
    });

    test('synced history is built only where the build offers it', () {
      List<PremiumFeature> missing({required bool syncOffered}) => [
        for (final feature in PremiumFeature.values)
          if (!premiumFeatureBuilt(feature, syncOffered: syncOffered)) feature,
      ];

      expect(missing(syncOffered: false), [PremiumFeature.syncedHistory]);
      expect(missing(syncOffered: true), isEmpty);
    });
  });
}
