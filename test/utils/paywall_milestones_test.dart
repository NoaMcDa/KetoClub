import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:ketoclub/utils/premium_gates.dart';

/// A person on the free plan of a build that sells Premium.
const PremiumAccess _free = PremiumAccess(sellsPremium: true, premium: false);

final DateTime _now = DateTime(2027, 3, 10, 12);

/// A history with [milestone] reached and nothing shown.
PaywallHistory _waiting(PaywallMilestone milestone) =>
    PaywallPolicy.reach(PaywallHistory.empty, milestone);

void main() {
  group('PaywallMilestone (D53, owner 2026-12-17)', () {
    test('is exactly the four milestones the owner named', () {
      expect(PaywallMilestone.values, [
        PaywallMilestone.secondDeviceSignIn,
        PaywallMilestone.thirdMenuDay,
        PaywallMilestone.fifthSavedPlace,
        PaywallMilestone.offlineMenuFailure,
      ]);
    });
  });

  group('PaywallPolicy.due', () {
    test('answers a waiting milestone on the free plan', () {
      // Arrange
      final history = _waiting(PaywallMilestone.offlineMenuFailure);

      // Act
      final due = PaywallPolicy.due(history, access: _free, now: _now);

      // Assert
      expect(due, PaywallMilestone.offlineMenuFailure);
    });

    test('answers nothing when Premium is not sold or already active', () {
      final history = _waiting(PaywallMilestone.offlineMenuFailure);

      expect(
        PaywallPolicy.due(history, access: PremiumAccess.unlimited, now: _now),
        isNull,
      );
      expect(
        PaywallPolicy.due(
          history,
          access: const PremiumAccess(sellsPremium: true, premium: true),
          now: _now,
        ),
        isNull,
      );
    });

    test('answers nothing with no milestone waiting', () {
      expect(
        PaywallPolicy.due(PaywallHistory.empty, access: _free, now: _now),
        isNull,
      );
    });

    test('shows each milestone once ever', () {
      // Arrange
      final shown = PaywallPolicy.shownFor(
        _waiting(PaywallMilestone.thirdMenuDay),
        PaywallMilestone.thirdMenuDay,
        _now,
      );

      // Act: a year and more later, reached again.
      final again = PaywallPolicy.reach(shown, PaywallMilestone.thirdMenuDay);
      final due = PaywallPolicy.due(
        again,
        access: _free,
        now: _now.add(const Duration(days: 400)),
      );

      // Assert
      expect(due, isNull);
    });

    test('keeps at least 14 days between two unasked paywalls', () {
      // Arrange: one shown now, another waiting.
      final history = PaywallPolicy.reach(
        PaywallPolicy.shownFor(
          _waiting(PaywallMilestone.thirdMenuDay),
          PaywallMilestone.thirdMenuDay,
          _now,
        ),
        PaywallMilestone.fifthSavedPlace,
      );

      // Act and assert
      expect(
        PaywallPolicy.due(
          history,
          access: _free,
          now: _now.add(const Duration(days: 13, hours: 23)),
        ),
        isNull,
      );
      expect(
        PaywallPolicy.due(
          history,
          access: _free,
          now: _now.add(const Duration(days: 14)),
        ),
        PaywallMilestone.fifthSavedPlace,
      );
    });

    test('opens at most three times in any 365 days', () {
      // Arrange: three shown, 20 days apart, and a fourth waiting.
      var history = PaywallHistory.empty;
      const shown = [
        PaywallMilestone.secondDeviceSignIn,
        PaywallMilestone.thirdMenuDay,
        PaywallMilestone.fifthSavedPlace,
      ];
      for (var i = 0; i < shown.length; i++) {
        history = PaywallPolicy.shownFor(
          PaywallPolicy.reach(history, shown[i]),
          shown[i],
          _now.add(Duration(days: 20 * i)),
        );
      }
      history = PaywallPolicy.reach(
        history,
        PaywallMilestone.offlineMenuFailure,
      );

      // Act and assert: blocked until the first is a year old.
      expect(
        PaywallPolicy.due(
          history,
          access: _free,
          now: _now.add(const Duration(days: 364)),
        ),
        isNull,
      );
      expect(
        PaywallPolicy.due(
          history,
          access: _free,
          now: _now.add(const Duration(days: 365)),
        ),
        PaywallMilestone.offlineMenuFailure,
      );
    });

    test('never on a day the Support page was shown', () {
      // Arrange
      final history = PaywallPolicy.tipShown(
        _waiting(PaywallMilestone.offlineMenuFailure),
        _now,
      );

      // Act and assert: not today, but tomorrow.
      expect(PaywallPolicy.due(history, access: _free, now: _now), isNull);
      expect(
        PaywallPolicy.due(
          history,
          access: _free,
          now: _now.add(const Duration(days: 1)),
        ),
        PaywallMilestone.offlineMenuFailure,
      );
    });

    test('two waiting together show in the order of the enum', () {
      final history = PaywallPolicy.reach(
        _waiting(PaywallMilestone.offlineMenuFailure),
        PaywallMilestone.thirdMenuDay,
      );

      expect(
        PaywallPolicy.due(history, access: _free, now: _now),
        PaywallMilestone.thirdMenuDay,
      );
    });
  });

  group('PaywallPolicy.menuOpened', () {
    test('the third separate day reaches the milestone, not the third menu '
        'of one day', () {
      // Arrange
      var history = PaywallHistory.empty;

      // Act: three menus on one day, then two more days.
      for (var i = 0; i < 3; i++) {
        history = PaywallPolicy.menuOpened(
          history,
          _now.add(Duration(minutes: i)),
        );
      }
      final afterOneDay = history;
      history = PaywallPolicy.menuOpened(
        history,
        _now.add(const Duration(days: 1)),
      );
      final afterTwoDays = history;
      history = PaywallPolicy.menuOpened(
        history,
        _now.add(const Duration(days: 5)),
      );

      // Assert
      expect(afterOneDay.menuDays, hasLength(1));
      expect(afterOneDay.reached, isEmpty);
      expect(afterTwoDays.reached, isEmpty);
      expect(history.reached, {PaywallMilestone.thirdMenuDay});
    });

    test('keeps no more than three days', () {
      var history = PaywallHistory.empty;
      for (var i = 0; i < 10; i++) {
        history = PaywallPolicy.menuOpened(
          history,
          _now.add(Duration(days: i)),
        );
      }

      expect(history.menuDays, hasLength(3));
    });
  });

  group('PaywallHistory JSON', () {
    test('round-trips', () {
      // Arrange
      final history = PaywallHistory(
        reached: const {PaywallMilestone.thirdMenuDay},
        shown: const {PaywallMilestone.thirdMenuDay},
        shownAt: [DateTime.utc(2027, 3, 10, 12)],
        menuDays: const {'2027-03-08', '2027-03-09', '2027-03-10'},
        tipDay: '2027-03-01',
        reminded: const {'trialEnding@2027-03-17T12:00:00.000Z'},
      );

      // Act
      final read = PaywallHistory.fromJson(history.toJson());

      // Assert
      expect(read, history);
      expect(read.hashCode, history.hashCode);
    });

    test('a damaged record shows nothing: every milestone counts as shown', () {
      for (final damaged in <Object?>[
        null,
        'text',
        <String, Object?>{'reached': 'nope'},
        <String, Object?>{
          'reached': ['noSuchMilestone'],
          'shown': <Object?>[],
          'shownAt': <Object?>[],
          'menuDays': <Object?>[],
          'reminded': <Object?>[],
        },
      ]) {
        final read = PaywallHistory.fromJson(damaged);

        expect(read.waiting, isEmpty, reason: '$damaged');
        expect(read.shown, PaywallMilestone.values.toSet());
      }
    });
  });

  test('dayOf writes the local calendar day', () {
    expect(dayOf(DateTime(2027, 1, 5, 23, 59)), '2027-01-05');
  });
}
