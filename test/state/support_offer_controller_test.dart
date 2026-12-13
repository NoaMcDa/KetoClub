import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/state/support_offer_controller.dart';

import '../fakes/fake_support_offer_store.dart';

void main() {
  late FakeSupportOfferStore offers;

  setUp(() => offers = FakeSupportOfferStore());

  group('SupportOfferController (issue #676)', () {
    test('the first dish that worked shows the card and marks it', () async {
      // Arrange
      final controller = SupportOfferController(offers);
      var notified = 0;
      controller.addListener(() => notified++);

      // Act
      await controller.dishWorked();

      // Assert
      expect(controller.showing, isTrue);
      expect(offers.made, isTrue);
      expect(notified, 1);
    });

    test('an offer already made never shows the card', () async {
      // Arrange
      offers.made = true;
      final controller = SupportOfferController(offers);

      // Act
      await controller.dishWorked();

      // Assert
      expect(controller.showing, isFalse);
      expect(offers.markCallCount, 0);
    });

    test('a second dish on the same menu does not ask again', () async {
      // Arrange
      final controller = SupportOfferController(offers);
      await controller.dishWorked();
      controller.dismiss();

      // Act
      await controller.dishWorked();

      // Assert
      expect(controller.showing, isFalse);
      expect(offers.markCallCount, 1);
    });

    test('after dismissal, the next menu shows no card', () async {
      // Arrange
      final first = SupportOfferController(offers);
      await first.dishWorked();
      first.dismiss();

      // Act
      final next = SupportOfferController(offers);
      await next.dishWorked();

      // Assert
      expect(first.showing, isFalse);
      expect(next.showing, isFalse);
    });

    test('dismiss with no card does nothing', () {
      // Arrange
      var notified = 0;

      // Act
      SupportOfferController(offers)
        ..addListener(() => notified++)
        ..dismiss();

      // Assert
      expect(notified, 0);
    });

    test(
      'a card that resolves after the menu closed notifies no one',
      () async {
        // Arrange
        final controller = SupportOfferController(offers);
        final asking = controller.dishWorked();

        // Act
        controller.dispose();

        // Assert
        await expectLater(asking, completes);
      },
    );
  });
}
