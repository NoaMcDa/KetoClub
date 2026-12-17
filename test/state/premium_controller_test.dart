import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/premium/premium_reminders.dart';
import 'package:ketoclub/services/storage/paywall_history_store.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:ketoclub/utils/premium_gates.dart';

import '../fakes/fake_entitlement.dart';

/// A controller over [entitlement], disposed when the test ends.
PremiumController _controller(Entitlement entitlement) {
  final controller = PremiumController(entitlement);
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group('PremiumController (issue #664)', () {
    test(
      'a build that sells nothing is never limited and asks nothing',
      () async {
        // Arrange
        final entitlement = FakeEntitlement(sellsPremium: false);
        final controller = _controller(entitlement);

        // Act
        await controller.ensureChecked();
        await controller.loadPrices();
        final bought = await controller.purchase(PremiumPlan.yearly);

        // Assert
        expect(controller.sellsPremium, isFalse);
        expect(controller.access, PremiumAccess.unlimited);
        expect(controller.access.limited, isFalse);
        expect(entitlement.refreshCallCount, 0);
        expect(entitlement.priceCalls, isEmpty);
        expect(entitlement.purchaseCalls, isEmpty);
        expect(
          bought,
          const EntitlementFailed(EntitlementFailureReason.notSold),
        );
      },
    );

    test(
      'reads the store once per session, however often it is asked',
      () async {
        // Arrange
        final entitlement = FakeEntitlement()
          ..refreshResult = const PremiumActive();
        final controller = _controller(entitlement);
        var notified = 0;
        controller.addListener(() => notified++);

        // Act
        await Future.wait([
          controller.ensureChecked(),
          controller.ensureChecked(),
        ]);
        await controller.ensureChecked();

        // Assert
        expect(entitlement.refreshCallCount, 1);
        expect(controller.isPremium, isTrue);
        expect(controller.access.limited, isFalse);
        expect(notified, greaterThan(0));
      },
    );

    test('is limited while Premium is sold and not active', () {
      final controller = _controller(FakeEntitlement());

      expect(controller.sellsPremium, isTrue);
      expect(controller.isPreview, isFalse);
      expect(
        controller.access,
        const PremiumAccess(sellsPremium: true, premium: false),
      );
      expect(controller.access.limited, isTrue);
    });

    test("loads each plan's store price, and forgets one that went", () async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..prices = <PremiumPlan, String>{
          PremiumPlan.yearly: '₪49.90',
          PremiumPlan.monthly: '₪9.90',
        };
      final controller = _controller(entitlement);

      // Act
      await controller.loadPrices();
      final yearly = controller.storePrice(PremiumPlan.yearly);
      entitlement.prices = <PremiumPlan, String>{PremiumPlan.yearly: '₪50'};
      await controller.loadPrices();

      // Assert
      expect(yearly, '₪49.90');
      expect(controller.storePrice(PremiumPlan.yearly), '₪50');
      expect(controller.storePrice(PremiumPlan.monthly), isNull);
    });

    test('a purchase is busy until the store answers, then remembers how it '
        'ended', () async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..hold = Completer<EntitlementResult>();
      final controller = _controller(entitlement);

      // Act
      final purchase = controller.purchase(PremiumPlan.monthly);

      // Assert: busy while the store has the sheet open.
      expect(controller.busy, isTrue);
      expect(controller.lastResult, isNull);

      // Act
      entitlement.hold!.complete(const PremiumActive());
      final result = await purchase;

      // Assert
      expect(result, isA<PremiumActive>());
      expect(controller.busy, isFalse);
      expect(controller.lastResult, isA<PremiumActive>());
      expect(controller.isPremium, isTrue);
      expect(entitlement.purchaseCalls, <PremiumPlan>[PremiumPlan.monthly]);
    });

    test('a double tap opens the store once', () async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..hold = Completer<EntitlementResult>();
      final controller = _controller(entitlement);

      // Act
      final first = controller.purchase(PremiumPlan.yearly);
      final second = controller.purchase(PremiumPlan.yearly);
      entitlement.hold!.complete(const PurchaseCancelled());

      // Assert
      expect(await first, isA<PurchaseCancelled>());
      expect(await second, isA<PurchaseCancelled>());
      expect(entitlement.purchaseCalls, hasLength(1));
    });

    test('restore answers what the store found, and clearResult forgets '
        'it', () async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..restoreResult = const PremiumActive();
      final controller = _controller(entitlement);

      // Act
      final restored = await controller.restore();

      // Assert
      expect(restored, isA<PremiumActive>());
      expect(controller.isPremium, isTrue);
      expect(entitlement.restoreCallCount, 1);

      // Act
      controller
        ..clearResult()
        ..clearResult();

      // Assert
      expect(controller.lastResult, isNull);
    });

    test('a change the store reports later reaches the listeners', () async {
      // Arrange
      final entitlement = FakeEntitlement();
      final controller = _controller(entitlement);
      var notified = 0;
      controller.addListener(() => notified++);

      // Act: a pending purchase is approved.
      entitlement.isPremium = true;
      await Future<void>.delayed(Duration.zero);

      // Assert
      expect(notified, 1);
      expect(controller.access.limited, isFalse);
    });

    test('says nothing once disposed', () async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..hold = Completer<EntitlementResult>();
      final controller = PremiumController(entitlement);
      final purchase = controller.purchase(PremiumPlan.yearly);

      // Act
      controller.dispose();
      entitlement.hold!.complete(const PremiumActive());

      // Assert: the late answer neither throws nor notifies.
      expect(await purchase, isA<PremiumActive>());
    });
  });
  group('PremiumController milestones and reminders (D53, 2026-12-17)', () {
    late _Clock clock;
    late MemoryPaywallHistoryStore history;

    PremiumController milestones(Entitlement entitlement) {
      final controller = PremiumController(
        entitlement,
        history: history,
        clock: clock,
      );
      addTearDown(controller.dispose);
      return controller;
    }

    setUp(() {
      clock = _Clock(DateTime(2027, 3, 1, 12));
      history = MemoryPaywallHistoryStore();
    });

    test('a build that sells nothing records and prompts nothing', () async {
      // Arrange
      final controller = milestones(FakeEntitlement(sellsPremium: false));

      // Act
      await controller.noteMilestone(PaywallMilestone.offlineMenuFailure);
      await controller.noteMenuOpened();
      await controller.noteTipShown();
      final prompt = await controller.takePrompt();

      // Assert
      expect(prompt, isNull);
      expect(history.history, PaywallHistory.empty);
    });

    test('the third menu day prompts its paywall once', () async {
      // Arrange
      final controller = milestones(FakeEntitlement());

      // Act: menus on three days, then two prompts.
      for (var day = 0; day < 3; day++) {
        await controller.noteMenuOpened();
        clock.advance(const Duration(days: 1));
      }
      final first = await controller.takePrompt();
      final second = await controller.takePrompt();

      // Assert
      expect(first, const MilestonePrompt(PaywallMilestone.thirdMenuDay));
      expect(second, isNull);
      expect(history.history.shown, {PaywallMilestone.thirdMenuDay});
      expect(history.history.shownAt, [clock.now()]);
    });

    test('a person with Premium is never shown a milestone', () async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..refreshResult = const PremiumActive();
      final controller = milestones(entitlement);
      await controller.noteMilestone(PaywallMilestone.offlineMenuFailure);

      // Act
      final prompt = await controller.takePrompt();

      // Assert
      expect(prompt, isNull);
    });

    test('no milestone paywall on a day the Support page was shown', () async {
      // Arrange
      final controller = milestones(FakeEntitlement());
      await controller.noteMilestone(PaywallMilestone.fifthSavedPlace);
      await controller.noteTipShown();

      // Act
      final today = await controller.takePrompt();
      clock.advance(const Duration(days: 1));
      final tomorrow = await controller.takePrompt();

      // Assert
      expect(today, isNull);
      expect(tomorrow, const MilestonePrompt(PaywallMilestone.fifthSavedPlace));
    });

    test('a trial ending is reminded once, before any milestone', () async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..refreshResult = const PremiumActive()
        ..subscription = PremiumSubscription(
          plan: PremiumPlan.yearly,
          renewsAt: clock.now().add(const Duration(days: 1)),
          inTrial: true,
        );
      final controller = milestones(entitlement);

      // Act
      final first = await controller.takePrompt();
      final second = await controller.takePrompt();

      // Assert
      expect(first, isA<ReminderPrompt>());
      expect(
        (first! as ReminderPrompt).reminder.kind,
        PremiumReminderKind.trialEnding,
      );
      expect(second, isNull);
      expect(controller.subscription, entitlement.subscription);
    });

    test('two screens asking at once share one prompt', () async {
      // Arrange
      final controller = milestones(FakeEntitlement());
      await controller.noteMilestone(PaywallMilestone.offlineMenuFailure);

      // Act
      final both = await Future.wait([
        controller.takePrompt(),
        controller.takePrompt(),
      ]);

      // Assert: the same one answer, recorded once.
      expect(both[0], both[1]);
      expect(history.history.shownAt, hasLength(1));
    });
  });
}

/// A clock the test moves by hand.
final class _Clock implements Clock {
  new(this._now);

  DateTime _now;

  @override
  DateTime now() => _now;

  /// Moves the time on by [by].
  void advance(Duration by) => _now = _now.add(by);
}
