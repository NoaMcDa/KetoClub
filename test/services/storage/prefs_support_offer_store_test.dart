import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/storage/support_offer_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../fakes/fake_support_offer_store.dart';
import 'support_offer_store_contract.dart';

/// A fresh [PrefsSupportOfferStore] over empty mocked preferences.
PrefsSupportOfferStore _buildStore() {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  return PrefsSupportOfferStore(load: SharedPreferences.getInstance);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  runSupportOfferStoreContract('PrefsSupportOfferStore', _buildStore);
  runSupportOfferStoreContract(
    'FakeSupportOfferStore',
    FakeSupportOfferStore.new,
  );

  group('PrefsSupportOfferStore (issue #676)', () {
    test('the mark survives a new store over the same preferences', () async {
      // Arrange
      await _buildStore().markOffered();

      // Act
      final again = PrefsSupportOfferStore(load: SharedPreferences.getInstance);

      // Assert
      expect(await again.offered(), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(supportOfferedStorageKey), isTrue);
    });

    test('a corrupt stored value counts as the offer made', () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{
        supportOfferedStorageKey: 'yes',
      });
      final store = PrefsSupportOfferStore(load: SharedPreferences.getInstance);

      // Act
      final offered = await store.offered();

      // Assert: an unreadable flag never brings the card back.
      expect(offered, isTrue);
    });

    test('a stored false reads as not yet offered', () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{
        supportOfferedStorageKey: false,
      });
      final store = PrefsSupportOfferStore(load: SharedPreferences.getInstance);

      // Act + Assert
      expect(await store.offered(), isFalse);
    });

    test('a broken loader reads as offered and drops the write', () async {
      // Arrange
      final store = PrefsSupportOfferStore(
        load: () async => throw Exception('no preferences'),
      );

      // Act
      await store.markOffered();

      // Assert
      expect(await store.offered(), isTrue);
    });

    test('the loader is not called before first use', () {
      // Arrange
      var loads = 0;

      // Act
      PrefsSupportOfferStore(
        load: () {
          loads++;
          return SharedPreferences.getInstance();
        },
      );

      // Assert
      expect(loads, 0);
    });

    test('NoSupportOfferStore always counts the offer as made', () async {
      // Arrange
      const store = NoSupportOfferStore();

      // Act
      await store.markOffered();

      // Assert
      expect(await store.offered(), isTrue);
    });
  });
}
