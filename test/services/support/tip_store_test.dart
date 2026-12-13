import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/storage/support_offer_store.dart';
import 'package:ketoclub/services/support/tip_store.dart';

import '../../fakes/fake_tip_store.dart';

void main() {
  group('TipSize (issue #676)', () {
    test('the owner chose ₪5, ₪10 and ₪20', () {
      expect(TipSize.values.map((size) => size.shekels), [5, 10, 20]);
    });

    test('each size is its own consumable product', () {
      expect(TipSize.productIds, {
        'ketoclub.tip.small',
        'ketoclub.tip.medium',
        'ketoclub.tip.large',
      });
    });

    test('forProduct finds a size by its product, and nothing else', () {
      for (final size in TipSize.values) {
        expect(TipSize.forProduct(size.productId), size);
      }
      expect(TipSize.forProduct('ketoclub.premium.yearly'), isNull);
    });
  });

  group('TipCatalogue', () {
    test('an unavailable store prices nothing', () {
      expect(TipCatalogue.unavailable.available, isFalse);
      expect(TipCatalogue.unavailable.priceOf(TipSize.small), isNull);
    });
  });

  group('TipFailed', () {
    test('is equal by reason', () {
      const a = TipFailed(TipFailureReason.storeError);
      expect(a, const TipFailed(TipFailureReason.storeError));
      expect(a, isNot(const TipFailed(TipFailureReason.notStarted)));
      expect(a.hashCode, TipFailureReason.storeError.hashCode);
      expect(a.toString(), contains('storeError'));
    });
  });

  group('TipJar', () {
    test('holds the channel and the offer flag it was given', () {
      final store = FakeTipStore();
      const offers = NoSupportOfferStore();
      final jar = TipJar(channel: StoreTipChannel(store), offers: offers);
      expect((jar.channel as StoreTipChannel).store, same(store));
      expect(jar.offers, same(offers));
      final page = Uri.parse('https://buymeacoffee.com/example');
      expect(TipPageChannel(page).page, page);
    });
  });
}
