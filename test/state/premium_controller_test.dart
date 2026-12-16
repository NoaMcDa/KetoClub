import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/state/premium_controller.dart';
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
}
