import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/premium/preview_entitlement.dart';

void main() {
  group('PremiumPlan (issue #664)', () {
    test('holds the owner-confirmed prices: ₪49.90 a year (the store point '
        'nearest ₪49), ₪9.90 a month', () {
      expect(PremiumPlan.yearly.plannedAgorot, 4990);
      expect(PremiumPlan.monthly.plannedAgorot, 990);
      expect(PremiumPlan.yearly.plannedShekels, closeTo(49.9, 1e-9));
      expect(PremiumPlan.monthly.plannedShekels, closeTo(9.9, 1e-9));
    });

    test('names one distinct product id per plan, in the tips scheme', () {
      final ids = {for (final plan in PremiumPlan.values) plan.productId};

      expect(ids, hasLength(PremiumPlan.values.length));
      expect(ids, everyElement(startsWith('ketoclub.premium.')));
    });

    test('finds a plan by its product id, and none for any other id', () {
      for (final plan in PremiumPlan.values) {
        expect(PremiumPlan.forProduct(plan.productId), plan);
      }
      expect(PremiumPlan.forProduct('ketoclub.tip.small'), isNull);
      expect(PremiumPlan.forProduct(''), isNull);
    });
  });

  group('EntitlementFailed', () {
    test('is equal by reason, and says which', () {
      const a = EntitlementFailed(EntitlementFailureReason.storeError);
      const b = EntitlementFailed(EntitlementFailureReason.storeError);
      const c = EntitlementFailed(EntitlementFailureReason.notSold);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a.toString(), contains('storeError'));
    });
  });

  group('NullEntitlement (D53)', () {
    const entitlement = NullEntitlement();

    test('sells nothing, is no preview and is never premium', () {
      expect(entitlement.sellsPremium, isFalse);
      expect(entitlement.isPreview, isFalse);
      expect(entitlement.isPremium, isFalse);
    });

    test('answers without a store: inactive, no price, not sold', () async {
      expect(await entitlement.refresh(), isA<PremiumInactive>());
      expect(await entitlement.storePrice(PremiumPlan.yearly), isNull);
      expect(
        await entitlement.purchase(PremiumPlan.monthly),
        const EntitlementFailed(EntitlementFailureReason.notSold),
      );
      expect(
        await entitlement.restore(),
        const EntitlementFailed(EntitlementFailureReason.notSold),
      );
    });

    test('announces no change', () async {
      expect(await entitlement.changes.isEmpty, isTrue);
    });
  });

  group('PreviewEntitlement (D53)', () {
    test('sells Premium as a preview, starting without it', () async {
      final entitlement = PreviewEntitlement();

      expect(entitlement.sellsPremium, isTrue);
      expect(entitlement.isPreview, isTrue);
      expect(entitlement.isPremium, isFalse);
      expect(await entitlement.refresh(), isA<PremiumInactive>());
      expect(await entitlement.restore(), isA<PremiumInactive>());
    });

    test('has no store price, so the paywall shows the planned one', () async {
      final entitlement = PreviewEntitlement();

      for (final plan in PremiumPlan.values) {
        expect(await entitlement.storePrice(plan), isNull);
      }
    });

    test('a purchase turns Premium on at once and announces it once', () async {
      // Arrange
      final entitlement = PreviewEntitlement();
      final changes = <bool>[];
      final subscription = entitlement.changes.listen(changes.add);
      addTearDown(subscription.cancel);

      // Act
      final first = await entitlement.purchase(PremiumPlan.yearly);
      final second = await entitlement.purchase(PremiumPlan.monthly);
      await Future<void>.delayed(Duration.zero);

      // Assert
      expect(first, isA<PremiumActive>());
      expect(second, isA<PremiumActive>());
      expect(entitlement.isPremium, isTrue);
      expect(changes, <bool>[true]);
      expect(await entitlement.refresh(), isA<PremiumActive>());
      expect(await entitlement.restore(), isA<PremiumActive>());
    });

    test('a yearly purchase starts the seven-day trial, a monthly one its '
        'first month (owner, 2026-12-17)', () async {
      // Arrange
      final now = DateTime.utc(2027, 2, 3);
      final yearly = PreviewEntitlement(clock: _FixedClock(now));
      final monthly = PreviewEntitlement(clock: _FixedClock(now));

      // Act
      await yearly.purchase(PremiumPlan.yearly);
      await monthly.purchase(PremiumPlan.monthly);

      // Assert
      expect(PremiumPlan.yearly.trialDays, 7);
      expect(PremiumPlan.monthly.trialDays, 0);
      expect(
        yearly.subscription,
        PremiumSubscription(
          plan: PremiumPlan.yearly,
          renewsAt: now.add(const Duration(days: 7)),
          inTrial: true,
        ),
      );
      expect(
        monthly.subscription,
        PremiumSubscription(
          plan: PremiumPlan.monthly,
          renewsAt: now.add(const Duration(days: 30)),
          inTrial: false,
        ),
      );
      expect(PreviewEntitlement().subscription, isNull);
      expect(const NullEntitlement().subscription, isNull);
    });

    test('a new instance, as after a restart, has forgotten it', () async {
      await PreviewEntitlement().purchase(PremiumPlan.yearly);

      expect(PreviewEntitlement().isPremium, isFalse);
    });
  });
}

/// A clock stopped at [_now].
final class _FixedClock implements Clock {
  new(this._now);

  final DateTime _now;

  @override
  DateTime now() => _now;
}
