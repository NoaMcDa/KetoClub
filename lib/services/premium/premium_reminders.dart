/// The reminders before KetoClub Premium charges (architecture.md D53, the
/// owner's decisions of 2026-12-17), as pure decisions.
///
/// Two, each given once for the charge it announces: before a free trial
/// turns into a paid subscription, and before a yearly subscription
/// renews. Neither is a paywall: neither counts towards the unasked
/// paywall's limits, and both show whatever those limits say. Like the
/// unasked paywall they show only on the map or Recent, never on a menu
/// or the Waiter Card.
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/services/premium/entitlement.dart';

/// Which reminder.
enum PremiumReminderKind {
  /// A free trial ends and the first charge follows.
  trialEnding,

  /// A yearly subscription renews.
  yearlyRenewal,
}

/// A reminder due now: what it is about and the charge it announces.
@immutable
final class PremiumReminder {
  /// Creates the reminder.
  const new({required this.kind, required this.subscription});

  /// Which reminder.
  final PremiumReminderKind kind;

  /// The subscription whose next charge it announces.
  final PremiumSubscription subscription;

  /// The key it is remembered under once given: its kind and the charge's
  /// time, so the next trial or the next year's renewal is reminded again.
  String get key =>
      '${kind.name}@${subscription.renewsAt.toUtc().toIso8601String()}';

  @override
  bool operator ==(Object other) =>
      other is PremiumReminder &&
      other.kind == kind &&
      other.subscription == subscription;

  @override
  int get hashCode => Object.hash(kind, subscription);
}

/// When each reminder is due.
abstract final class PremiumReminders {
  /// A free trial is reminded from this long before it ends: two days, so
  /// there is a full day to cancel.
  static const Duration beforeTrialEnds = Duration(days: 2);

  /// A yearly renewal is reminded from this long before it: 60 days, the
  /// far end of the owner's 30–60 days. A person who first opens the app
  /// later than that is still reminded, up to the renewal itself.
  static const Duration beforeYearlyRenewal = Duration(days: 60);

  /// The latest a yearly renewal reminder is meant to come: 30 days before
  /// the renewal. Not enforced (a late reminder beats none); written here
  /// as the owner's window.
  static const Duration yearlyRenewalTarget = Duration(days: 30);

  /// The reminder due at [now] for [subscription], or null: none due, no
  /// subscription, or the one due already given ([reminded] holds its
  /// [PremiumReminder.key]).
  static PremiumReminder? due(
    PremiumSubscription? subscription, {
    required DateTime now,
    required Set<String> reminded,
  }) {
    if (subscription == null) return null;
    if (!now.isBefore(subscription.renewsAt)) return null;
    final PremiumReminder reminder;
    final Duration lead;
    if (subscription.inTrial) {
      reminder = PremiumReminder(
        kind: PremiumReminderKind.trialEnding,
        subscription: subscription,
      );
      lead = beforeTrialEnds;
    } else if (subscription.plan == PremiumPlan.yearly) {
      reminder = PremiumReminder(
        kind: PremiumReminderKind.yearlyRenewal,
        subscription: subscription,
      );
      lead = beforeYearlyRenewal;
    } else {
      // A monthly renewal is not reminded: the store's receipt each month
      // is the notice, and the owner asked for the yearly one only.
      return null;
    }
    if (now.isBefore(subscription.renewsAt.subtract(lead))) return null;
    if (reminded.contains(reminder.key)) return null;
    return reminder;
  }
}

/// Where a person manages or cancels their subscription: the store's own
/// page, which the stores require the app to link to. Null on a platform
/// that sells no Premium.
Uri? manageSubscriptionUri(TargetPlatform platform) => switch (platform) {
  TargetPlatform.iOS || TargetPlatform.macOS => Uri.parse(
    'https://apps.apple.com/account/subscriptions',
  ),
  TargetPlatform.android => Uri.parse(
    'https://play.google.com/store/account/subscriptions',
  ),
  _ => null,
};
