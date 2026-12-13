import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/state/support_controller.dart';

import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_support_offer_store.dart';
import '../fakes/fake_tip_store.dart';

void main() {
  late FakeTipStore store;
  late FakeSupportOfferStore offers;
  late FakeExternalLinkOpener opener;

  setUp(() {
    store = FakeTipStore();
    offers = FakeSupportOfferStore();
    opener = FakeExternalLinkOpener();
  });

  SupportController storeController() => SupportController(
    TipJar(channel: StoreTipChannel(store), offers: offers),
    opener,
  );

  final page = Uri.parse('https://buymeacoffee.com/example');

  SupportController pageController() => SupportController(
    TipJar(channel: TipPageChannel(page), offers: offers),
    opener,
  );

  group('SupportController (issue #676)', () {
    test('load reads the store prices', () async {
      // Arrange
      final controller = storeController();
      var notified = 0;
      controller.addListener(() => notified++);

      // Act
      await controller.load();

      // Assert
      expect(controller.storePrice(TipSize.small), '₪5.90');
      expect(notified, 1);
    });

    test('before load, no store price is known', () {
      expect(storeController().storePrice(TipSize.large), isNull);
    });

    test('a tip that goes through thanks and marks the offer made', () async {
      // Arrange
      final controller = storeController();

      // Act
      await controller.tip(TipSize.medium);

      // Assert
      expect(store.tipCalls, [TipSize.medium]);
      expect(controller.thanked, isTrue);
      expect(controller.outcome, isA<TipPurchased>());
      expect(offers.made, isTrue);
    });

    test('a tip shows which size is being bought until it ends', () async {
      // Arrange
      final controller = storeController();
      final hold = store.hold = Completer<TipResult>();

      // Act
      final tipping = controller.tip(TipSize.large);

      // Assert: busy on that size; a second tap does nothing.
      expect(controller.buying, TipSize.large);
      await controller.tip(TipSize.small);
      expect(store.tipCalls, [TipSize.large]);

      hold.complete(const TipCancelled());
      await tipping;
      expect(controller.buying, isNull);
      expect(controller.outcome, isA<TipCancelled>());
    });

    test('a tip that does not go through leaves the offer unmarked', () async {
      for (final result in const <TipResult>[
        TipCancelled(),
        TipPending(),
        TipUnavailable(),
        TipFailed(TipFailureReason.storeError),
      ]) {
        // Arrange
        store.result = result;
        final controller = storeController();

        // Act
        await controller.tip(TipSize.small);

        // Assert
        expect(controller.thanked, isFalse, reason: '$result');
        expect(controller.outcome, result);
        expect(offers.made, isFalse, reason: '$result');
      }
    });

    test('a page build loads nothing and opens the page', () async {
      // Arrange
      final controller = pageController();

      // Act
      await controller.load();
      await controller.tip(TipSize.small);
      final opened = await controller.openTipPage();

      // Assert
      expect(store.loadCallCount, 0);
      expect(store.tipCalls, isEmpty);
      expect(opened, isTrue);
      expect(opener.openCalls, [page]);
      expect(offers.made, isTrue);
      expect(controller.channel, isA<TipPageChannel>());
    });

    test('a store build has no page to open', () async {
      // Act
      final opened = await storeController().openTipPage();

      // Assert
      expect(opened, isFalse);
      expect(opener.openCalls, isEmpty);
    });

    test('a tip that ends after the page closed notifies no one', () async {
      // Arrange
      final controller = storeController();
      final hold = store.hold = Completer<TipResult>();
      final tipping = controller.tip(TipSize.small);

      // Act
      controller.dispose();
      hold.complete(const TipPurchased());

      // Assert: no "used after dispose" error.
      await expectLater(tipping, completes);
    });
  });
}
