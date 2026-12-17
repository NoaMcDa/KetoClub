import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:intl/intl.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/services/platform/external_link_opener.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/premium/premium_reminders.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/place_memory_controller.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:ketoclub/utils/price_format.dart';
import 'package:ketoclub/widgets/premium_gate.dart';
import 'package:provider/provider.dart';

/// The reminder dialog's "Manage subscription" button.
const Key premiumReminderManageKey = Key('premiumReminderManage');

/// The reminder dialog's dismiss button.
const Key premiumReminderDismissKey = Key('premiumReminderDismiss');

/// The date of [at] as the UI writes it, for a reminder or Settings.
String premiumDate(AppLocalizations l10n, DateTime at) =>
    DateFormat.yMMMd(l10n.localeName).format(at.toLocal());

/// [plan]'s price for a reminder: the store's own once it has answered,
/// else the owner's planned price.
String premiumPlanPrice(
  PremiumController premium,
  PremiumPlan plan,
  String localeTag,
) =>
    premium.storePrice(plan) ??
    formatPrice(plan.plannedShekels, localeTag: localeTag);

/// Opens the store's own subscriptions page, where Premium is managed and
/// cancelled, and says so when it cannot.
Future<void> openManageSubscription(
  BuildContext context,
  ExternalLinkOpener opener,
) async {
  final uri = manageSubscriptionUri(Theme.of(context).platform);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final failed = AppLocalizations.of(context)!.premiumManageFailed;
  final opened = uri != null && await opener.open(uri);
  if (!opened) messenger?.showSnackBar(SnackBar(content: Text(failed)));
}

/// Asks, once its screen has opened, whether KetoClub Premium has anything
/// to show unasked (architecture.md D53, the owner's decisions of
/// 2026-12-17): a reminder before a charge, or the paywall for a
/// milestone ([PremiumController.takePrompt], which applies the limits).
///
/// Wraps only the map and Recent, so nothing unasked ever opens on a menu
/// or the Waiter Card. With no [PremiumController] above it, or in a build
/// that sells nothing, it shows its [child] and does nothing else.
class PremiumPromptHost extends StatefulWidget {
  /// Creates the host around [child]; [linkOpener] opens the store's
  /// subscriptions page from a reminder.
  const new({required this.child, required this.linkOpener, super.key});

  /// The screen.
  final Widget child;

  /// Opens the store's subscriptions page.
  final ExternalLinkOpener linkOpener;

  @override
  State<PremiumPromptHost> createState() => _PremiumPromptHostState();
}

class _PremiumPromptHostState extends State<PremiumPromptHost> {
  @override
  void initState() {
    super.initState();
    // After the first frame, so opening the screen starts no store call.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_ask()));
  }

  Future<void> _ask() async {
    if (!mounted) return;
    final premium = Provider.of<PremiumController?>(context, listen: false);
    if (premium == null || !premium.sellsPremium) return;
    final prompt = await premium.takePrompt();
    if (!mounted || prompt == null) return;
    // Only from the screen on top: a prompt never covers a menu pushed
    // over the map while the store was answering.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    switch (prompt) {
      case MilestonePrompt(:final milestone):
        await Navigator.of(context)
            .pushNamed(premiumRoutePath, arguments: milestone);
      case ReminderPrompt(:final reminder):
        await _remind(premium, reminder);
    }
  }

  Future<void> _remind(
    PremiumController premium,
    PremiumReminder reminder,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final subscription = reminder.subscription;
    final date = premiumDate(l10n, subscription.renewsAt);
    final price = premiumPlanPrice(premium, subscription.plan, localeTag);
    final trial = reminder.kind == PremiumReminderKind.trialEnding;
    final manage = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          trial
              ? l10n.premiumReminderTrialTitle(date)
              : l10n.premiumReminderRenewalTitle(date),
        ),
        content: Text(
          trial
              ? l10n.premiumReminderTrialBody(price)
              : l10n.premiumReminderRenewalBody(price),
        ),
        actions: [
          TextButton(
            key: premiumReminderManageKey,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.premiumManageSubscription),
          ),
          FilledButton(
            key: premiumReminderDismissKey,
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.premiumReminderDismiss),
          ),
        ],
      ),
    );
    if (manage == true && mounted) {
      await openManageSubscription(context, widget.linkOpener);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Records, on a menu's route, the milestones a menu reaches (D53): a menu
/// opened (the third separate day is a milestone), a menu that could not
/// load offline, and the fifth liked restaurant. Records only: the paywall
/// for them waits for the map or Recent ([PremiumPromptHost]).
///
/// Reads the [MenuController] and [PlaceMemoryController] of its route and
/// the app's [PremiumController]; with no controller, or in a build that
/// sells nothing, it records nothing.
class PremiumMenuMilestones extends StatefulWidget {
  /// Creates the recorder around [child], counting liked restaurants in
  /// [myPlaces].
  const new({required this.child, required this.myPlaces, super.key});

  /// The menu screen.
  final Widget child;

  /// Where the liked restaurants are kept.
  final MyPlacesStore myPlaces;

  @override
  State<PremiumMenuMilestones> createState() => _PremiumMenuMilestonesState();
}

class _PremiumMenuMilestonesState extends State<PremiumMenuMilestones> {
  PremiumController? _premium;
  MenuController? _menu;
  PlaceMemoryController? _memory;
  bool _openedNoted = false;
  bool _offlineNoted = false;
  bool? _liked;

  @override
  void initState() {
    super.initState();
    final premium = Provider.of<PremiumController?>(context, listen: false);
    if (premium == null || !premium.sellsPremium) return;
    _premium = premium;
    _menu = Provider.of<MenuController?>(context, listen: false)
      ?..addListener(_onMenu);
    _memory = Provider.of<PlaceMemoryController?>(context, listen: false)
      ?..addListener(_onMemory);
    _onMenu();
    _liked = _memory?.liked;
  }

  void _onMenu() {
    final menu = _menu;
    final premium = _premium;
    if (menu == null || premium == null) return;
    if (!_openedNoted && menu.menu != null) {
      _openedNoted = true;
      unawaited(premium.noteMenuOpened());
    }
    if (!_offlineNoted &&
        menu.menu == null &&
        !menu.isLoading &&
        menu.fetchFailure == MenuFetchFailureReason.offline) {
      _offlineNoted = true;
      unawaited(premium.noteMilestone(PaywallMilestone.offlineMenuFailure));
    }
  }

  void _onMemory() {
    final liked = _memory?.liked;
    final was = _liked;
    _liked = liked;
    if (liked != true || was == true) return;
    unawaited(_countLiked());
  }

  Future<void> _countLiked() async {
    final premium = _premium;
    final ref = _memory?.ref;
    if (premium == null || ref == null) return;
    // The like just given may not be kept yet: the others are counted
    // from the store, and this one added.
    final entries = await widget.myPlaces.entries();
    final others = entries
        .where((entry) => entry.liked && entry.ref != ref)
        .length;
    final liked = others + 1;
    if (liked >= PaywallPolicy.savedPlacesForMilestone) {
      await premium.noteMilestone(PaywallMilestone.fifthSavedPlace);
    }
  }

  @override
  void dispose() {
    _menu?.removeListener(_onMenu);
    _memory?.removeListener(_onMemory);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Records that the Support KetoClub page was shown today (D53): no
/// unasked paywall opens on the same day. Records only that the page
/// opened, never whether anyone tipped (D51).
class PremiumQuietDay extends StatefulWidget {
  /// Creates the recorder around [child].
  const new({required this.child, super.key});

  /// The Support page.
  final Widget child;

  @override
  State<PremiumQuietDay> createState() => _PremiumQuietDayState();
}

class _PremiumQuietDayState extends State<PremiumQuietDay> {
  @override
  void initState() {
    super.initState();
    final premium = Provider.of<PremiumController?>(context, listen: false);
    if (premium != null && premium.sellsPremium) {
      unawaited(premium.noteTipShown());
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
