import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/storage/support_offer_store.dart';

/// The behaviour every [SupportOfferStore] that keeps the flag shares
/// (issue #676): a fresh install has not seen the offer, and once it is
/// marked it stays marked.
void runSupportOfferStoreContract(
  String name,
  SupportOfferStore Function() build,
) {
  group('$name (SupportOfferStore contract)', () {
    test('a fresh store has not made the offer', () async {
      // Arrange
      final store = build();

      // Act
      final offered = await store.offered();

      // Assert
      expect(offered, isFalse);
    });

    test('once marked, the offer stays made', () async {
      // Arrange
      final store = build();

      // Act
      await store.markOffered();
      await store.markOffered();

      // Assert
      expect(await store.offered(), isTrue);
    });
  });
}
