import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/premium/premium_reminders.dart';

final DateTime _renews = DateTime.utc(2027, 6, 1, 9);

PremiumSubscription _subscription(PremiumPlan plan, {bool inTrial = false}) =>
    PremiumSubscription(plan: plan, renewsAt: _renews, inTrial: inTrial);

PremiumReminder? _due(
  PremiumSubscription? subscription,
  Duration before, {
  Set<String> reminded = const <String>{},
}) => PremiumReminders.due(
  subscription,
  now: _renews.subtract(before),
  reminded: reminded,
);

void main() {
  group('PremiumReminders.due (D53, owner 2026-12-17)', () {
    test('a trial is reminded from two days before it ends', () {
      final trial = _subscription(PremiumPlan.yearly, inTrial: true);

      expect(_due(trial, const Duration(days: 2, minutes: 1)), isNull);
      expect(
        _due(trial, const Duration(days: 2))?.kind,
        PremiumReminderKind.trialEnding,
      );
      expect(
        _due(trial, const Duration(hours: 1))?.kind,
        PremiumReminderKind.trialEnding,
      );
    });

    test('a yearly renewal is reminded from 60 days before it', () {
      final yearly = _subscription(PremiumPlan.yearly);

      expect(_due(yearly, const Duration(days: 61)), isNull);
      expect(
        _due(yearly, const Duration(days: 60))?.kind,
        PremiumReminderKind.yearlyRenewal,
      );
      expect(
        _due(yearly, const Duration(days: 30))?.kind,
        PremiumReminderKind.yearlyRenewal,
      );
    });

    test('a monthly renewal, no subscription and a passed charge are not '
        'reminded', () {
      expect(_due(_subscription(PremiumPlan.monthly), Duration.zero), isNull);
      expect(_due(null, const Duration(days: 1)), isNull);
      expect(
        PremiumReminders.due(
          _subscription(PremiumPlan.yearly),
          now: _renews.add(const Duration(minutes: 1)),
          reminded: const <String>{},
        ),
        isNull,
      );
    });

    test('each reminder is given once per charge', () {
      // Arrange
      final yearly = _subscription(PremiumPlan.yearly);
      final first = _due(yearly, const Duration(days: 45))!;

      // Act
      final again = _due(
        yearly,
        const Duration(days: 40),
        reminded: {first.key},
      );
      final nextYear = PremiumReminders.due(
        PremiumSubscription(
          plan: PremiumPlan.yearly,
          renewsAt: _renews.add(const Duration(days: 365)),
          inTrial: false,
        ),
        now: _renews.add(const Duration(days: 320)),
        reminded: {first.key},
      );

      // Assert
      expect(again, isNull);
      expect(nextYear?.kind, PremiumReminderKind.yearlyRenewal);
    });
  });

  test('manageSubscriptionUri names each store, and nothing elsewhere', () {
    expect(manageSubscriptionUri(TargetPlatform.iOS)?.host, 'apps.apple.com');
    expect(
      manageSubscriptionUri(TargetPlatform.android)?.host,
      'play.google.com',
    );
    expect(manageSubscriptionUri(TargetPlatform.windows), isNull);
  });
}
