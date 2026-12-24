import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/screens/terms_screen.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:ketoclub/utils/premium_gates.dart';
import 'package:ketoclub/utils/price_format.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/word_wrap_label.dart';
import 'package:provider/provider.dart';

/// The paywall's line naming why it opened.
const Key paywallReasonKey = Key('paywallReason');

/// The paywall's notice that it is a preview and charges nothing.
const Key paywallPreviewKey = Key('paywallPreview');

/// The paywall's plan choice.
const Key paywallPlansKey = Key('paywallPlans');

/// The paywall's subscribe button.
const Key paywallSubscribeKey = Key('paywallSubscribe');

/// The paywall's restore button.
const Key paywallRestoreKey = Key('paywallRestore');

/// The paywall's "Continue with the free plan" button.
const Key paywallContinueFreeKey = Key('paywallContinueFree');

/// The paywall's line about what is always free.
const Key paywallFreeForeverKey = Key('paywallFreeForever');

/// The paywall's message about the last purchase or restore.
const Key paywallMessageKey = Key('paywallMessage');

/// The paywall's "Terms of use" link.
const Key paywallTermsKey = Key('paywallTerms');

/// The paywall's "Privacy" link.
const Key paywallPrivacyKey = Key('paywallPrivacy');

/// The copy for [result] on the paywall, one distinct line per case.
String paywallResultText(AppLocalizations l10n, EntitlementResult result) =>
    switch (result) {
      PremiumActive() => l10n.paywallActive,
      PremiumInactive() => l10n.paywallRestoredNone,
      PurchaseCancelled() => l10n.paywallCancelled,
      PurchasePending() => l10n.paywallPending,
      EntitlementFailed(:final reason) => switch (reason) {
        EntitlementFailureReason.notSold => l10n.paywallFailedNotSold,
        EntitlementFailureReason.storeUnavailable =>
          l10n.paywallFailedStoreUnavailable,
        EntitlementFailureReason.productNotFound =>
          l10n.paywallFailedProductNotFound,
        EntitlementFailureReason.storeError => l10n.paywallFailedStoreError,
      },
    };

/// The line naming why a gate opened the paywall for [reason].
String paywallReasonText(AppLocalizations l10n, PremiumFeature reason) =>
    switch (reason) {
      PremiumFeature.syncedHistory => l10n.paywallReasonSync,
      PremiumFeature.offlineUse => l10n.paywallReasonOffline,
      PremiumFeature.advancedFilters => l10n.paywallReasonFilters,
    };

/// The line naming the milestone that opened the paywall unasked.
String paywallMilestoneText(
  AppLocalizations l10n,
  PaywallMilestone milestone,
) => switch (milestone) {
  PaywallMilestone.secondDeviceSignIn => l10n.paywallMilestoneSecondDevice,
  PaywallMilestone.thirdMenuDay => l10n.paywallMilestoneThirdMenuDay,
  PaywallMilestone.fifthSavedPlace => l10n.paywallMilestoneFifthPlace,
  PaywallMilestone.offlineMenuFailure => l10n.paywallMilestoneOffline,
};

/// The paywall's line about the free trial.
const Key paywallTrialTermsKey = Key('paywallTrialTerms');

/// What Premium adds, one line per [PremiumFeature], in the paywall's order.
String paywallFeatureText(AppLocalizations l10n, PremiumFeature feature) =>
    switch (feature) {
      PremiumFeature.syncedHistory => l10n.paywallFeatureSync,
      PremiumFeature.offlineUse => l10n.paywallFeatureOffline,
      PremiumFeature.advancedFilters => l10n.paywallFeatureFilters,
    };

/// Whether [feature] exists in the app yet; one that does not is listed
/// with "Coming soon". Synced history does only in a build that offers the
/// sync ([syncOffered], architecture.md D104).
bool premiumFeatureBuilt(PremiumFeature feature, {required bool syncOffered}) =>
    feature != PremiumFeature.syncedHistory || syncOffered;

/// The name of [plan] on the paywall.
String paywallPlanName(AppLocalizations l10n, PremiumPlan plan) =>
    switch (plan) {
      PremiumPlan.yearly => l10n.paywallPlanYearly,
      PremiumPlan.monthly => l10n.paywallPlanMonthly,
    };

/// [plan]'s price line: the store's own [storePrice] once it has answered,
/// else the owner's planned price in the UI's own format. A plan with a
/// free trial says so first, as the stores require: how long it is free,
/// then what it costs.
String paywallPlanPrice(
  AppLocalizations l10n,
  PremiumPlan plan, {
  required String? storePrice,
  required String localeTag,
}) {
  final price =
      storePrice ?? formatPrice(plan.plannedShekels, localeTag: localeTag);
  return switch (plan) {
    PremiumPlan.yearly when plan.trialDays > 0 => l10n.paywallTrialThenPerYear(
      plan.trialDays,
      price,
    ),
    PremiumPlan.yearly => l10n.paywallPricePerYear(price),
    PremiumPlan.monthly => l10n.paywallPricePerMonth(price),
  };
}

/// The Komeet Premium paywall (issue #664, architecture.md D53). Its
/// copy is a draft until the owner signs it off.
///
/// Top to bottom: a preview notice in a build that charges nothing, why it
/// opened (when a gate opened it), what Premium adds, what is always free
/// (the owner's public promise), the two plans with their prices,
/// Subscribe, Restore purchases, "Continue with the free plan", the
/// renewal terms and the Terms of use and Privacy links the stores ask
/// for. Never a word about tips (D51): the two never share a prompt.
///
/// A plan's price is the store's localized string once it answers, and
/// the owner's planned price ([PremiumPlan.plannedAgorot]) until then.
/// Reads the app-lifetime [PremiumController] from the nearest provider.
///
/// Opened by a gate ([reason] set), it closes itself once Premium is
/// active, so the action that opened it goes ahead; opened from Settings
/// or at a [milestone] it stays and says so.
class PaywallScreen extends StatefulWidget {
  /// Creates the paywall, opened for [reason], at [milestone], or from
  /// Settings (both null).
  const new({this.reason, this.milestone, super.key});

  /// The gate that opened the paywall, or null.
  final PremiumFeature? reason;

  /// The milestone that opened the paywall unasked, or null.
  final PaywallMilestone? milestone;

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  /// The plan Subscribe buys; the yearly plan first, as the business plan
  /// leads with it.
  PremiumPlan _plan = PremiumPlan.yearly;

  @override
  void initState() {
    super.initState();
    // After the first frame, so building the screen starts no store call.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final premium = context.read<PremiumController>()..clearResult();
      unawaited(premium.loadPrices());
      unawaited(premium.ensureChecked());
    });
  }

  Future<void> _run(Future<EntitlementResult> Function() call) async {
    final result = await call();
    if (!mounted) return;
    if (result is PremiumActive && widget.reason != null) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final premium = context.watch<PremiumController>();
    final result = premium.lastResult;
    final reason = widget.reason;
    final milestone = widget.milestone;
    final busy = premium.busy;
    final active = premium.isPremium;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    return Scaffold(
      appBar: ContentAppBar(appBar: AppBar(title: Text(l10n.premiumTitle))),
      body: ContentWidth(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (premium.isPreview) ...[
                AppNotice.info(
                  key: paywallPreviewKey,
                  icon: Icons.science_outlined,
                  message: l10n.paywallPreview,
                ),
                const SizedBox(height: 16),
              ],
              if (reason != null || milestone != null) ...[
                Text(
                  reason != null
                      ? paywallReasonText(l10n, reason)
                      : paywallMilestoneText(l10n, milestone!),
                  key: paywallReasonKey,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
              ],
              Text(l10n.paywallIntro, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 20),
              _Heading(l10n.paywallFeaturesHeading),
              for (final feature in PremiumFeature.values)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.check),
                  title: Text(paywallFeatureText(l10n, feature)),
                  subtitle:
                      premiumFeatureBuilt(
                        feature,
                        syncOffered:
                            context.read<HistorySyncController?>() != null,
                      )
                      ? null
                      : Text(l10n.paywallFeatureSoon),
                ),
              const SizedBox(height: 8),
              AppNotice.info(
                key: paywallFreeForeverKey,
                icon: Icons.lock_open_outlined,
                message: l10n.paywallFreeForever,
              ),
              const SizedBox(height: 24),
              if (!active) ...[
                _Heading(l10n.paywallPlansHeading),
                _PlanChoice(
                  selected: _plan,
                  priceOf: (plan) => paywallPlanPrice(
                    l10n,
                    plan,
                    storePrice: premium.storePrice(plan),
                    localeTag: localeTag,
                  ),
                  onChanged: busy
                      ? null
                      : (plan) => setState(() => _plan = plan),
                ),
                if (PremiumPlan.values.any((plan) => plan.trialDays > 0)) ...[
                  const SizedBox(height: 8),
                  Text(
                    l10n.paywallTrialTerms,
                    key: paywallTrialTermsKey,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  key: paywallSubscribeKey,
                  onPressed: busy
                      ? null
                      : () => unawaited(_run(() => premium.purchase(_plan))),
                  child: Text(l10n.paywallSubscribe),
                ),
                const SizedBox(height: 4),
                TextButton(
                  key: paywallContinueFreeKey,
                  onPressed: busy ? null : () => Navigator.of(context).pop(),
                  child: Text(l10n.paywallContinueFree),
                ),
              ],
              TextButton(
                key: paywallRestoreKey,
                onPressed: busy ? null : () => unawaited(_run(premium.restore)),
                child: Text(l10n.paywallRestore),
              ),
              if (busy) ...[
                const SizedBox(height: 16),
                const Center(child: CircularProgressIndicator()),
              ] else if (result != null) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: result is EntitlementFailed
                      ? AppNotice.warning(
                          key: paywallMessageKey,
                          message: paywallResultText(l10n, result),
                        )
                      : AppNotice.info(
                          key: paywallMessageKey,
                          message: paywallResultText(l10n, result),
                        ),
                ),
              ] else if (active) ...[
                const SizedBox(height: 16),
                AppNotice.info(
                  key: paywallMessageKey,
                  icon: Icons.check_circle_outline,
                  message: l10n.paywallActive,
                ),
              ],
              const SizedBox(height: 16),
              Text(l10n.paywallBilling, style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    key: paywallTermsKey,
                    onPressed: () =>
                        Navigator.of(context).pushNamed(termsRoutePath),
                    child: Text(l10n.termsTitle),
                  ),
                  // No privacy policy page exists yet (#659); the terms
                  // page is where the app says what leaves the device.
                  TextButton(
                    key: paywallPrivacyKey,
                    onPressed: () =>
                        Navigator.of(context).pushNamed(termsRoutePath),
                    child: Text(l10n.settingsAboutPrivacy),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The two plans, side by side, each its name over its price.
class _PlanChoice extends StatelessWidget {
  const new({
    required this.selected,
    required this.priceOf,
    required this.onChanged,
  });

  final PremiumPlan selected;
  final String Function(PremiumPlan plan) priceOf;
  final ValueChanged<PremiumPlan>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final change = onChanged;
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<PremiumPlan>(
        key: paywallPlansKey,
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        ),
        segments: [
          for (final plan in PremiumPlan.values)
            ButtonSegment<PremiumPlan>(
              value: plan,
              label: Semantics(
                label: l10n.paywallPlanLabel(
                  paywallPlanName(l10n, plan),
                  priceOf(plan),
                ),
                excludeSemantics: true,
                child: FocusedSegmentLabel(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // No style of its own: a theme style carries `ink`,
                      // which cannot be read on the selected plan (#789).
                      Text(paywallPlanName(l10n, plan)),
                      const SizedBox(height: 2),
                      WordWrapLabel(priceOf(plan), textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ),
            ),
        ],
        selected: <PremiumPlan>{selected},
        onSelectionChanged: change == null
            ? null
            : (selection) => change(selection.first),
      ),
    );
  }
}

/// A section heading on the page, announced as one.
class _Heading extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        header: true,
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}
