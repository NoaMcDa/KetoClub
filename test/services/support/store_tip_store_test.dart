import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:ketoclub/services/support/store_tip_store.dart';
import 'package:ketoclub/services/support/tip_store.dart';

/// A stand-in for the `in_app_purchase` plugin: answers from fields the
/// test sets, and puts purchase updates on its stream when told to.
final class _FakePlugin implements InAppPurchase {
  final StreamController<List<PurchaseDetails>> updates =
      StreamController<List<PurchaseDetails>>.broadcast();

  bool available = true;

  /// The products the store knows, by id.
  Set<String> known = TipSize.productIds;

  /// What [buyConsumable] answers; null makes it throw.
  bool? startAnswer = true;

  /// The update [buyConsumable] puts on the stream after it answers, or
  /// null for none.
  PurchaseStatus? then = PurchaseStatus.purchased;

  bool throwOnQuery = false;
  bool throwOnComplete = false;

  final List<Set<String>> queries = <Set<String>>[];
  final List<String> bought = <String>[];
  final List<String> completed = <String>[];
  int listens = 0;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream {
    listens++;
    return updates.stream;
  }

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async {
    queries.add(identifiers);
    if (throwOnQuery) throw Exception('store down');
    return ProductDetailsResponse(
      productDetails: [
        for (final id in identifiers)
          if (known.contains(id)) _product(id),
      ],
      notFoundIDs: [
        for (final id in identifiers)
          if (!known.contains(id)) id,
      ],
    );
  }

  @override
  Future<bool> buyConsumable({
    required PurchaseParam purchaseParam,
    bool autoConsume = true,
  }) async {
    final id = purchaseParam.productDetails.id;
    bought.add(id);
    final answer = startAnswer;
    if (answer == null) throw Exception('a purchase is already pending');
    final status = then;
    if (answer && status != null) {
      scheduleMicrotask(() => send(id, status));
    }
    return answer;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    if (throwOnComplete) throw Exception('not finished');
    completed.add(purchase.productID);
  }

  /// Puts one update for [productId] in [status] on the stream.
  void send(String productId, PurchaseStatus status) {
    updates.add([_purchase(productId, status)]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProductDetails _product(String id) => ProductDetails(
  id: id,
  title: id,
  description: '',
  price: 'ILS ${TipSize.forProduct(id)?.shekels}.90',
  rawPrice: 5.9,
  currencyCode: 'ILS',
);

PurchaseDetails _purchase(String id, PurchaseStatus status) =>
    PurchaseDetails(
        productID: id,
        verificationData: PurchaseVerificationData(
          localVerificationData: '',
          serverVerificationData: '',
          source: 'test',
        ),
        transactionDate: null,
        status: status,
      )
      ..pendingCompletePurchase =
          status == PurchaseStatus.purchased ||
          status == PurchaseStatus.canceled;

void main() {
  late _FakePlugin plugin;
  late StoreTipStore store;
  late int connects;

  setUp(() {
    plugin = _FakePlugin();
    connects = 0;
    store = StoreTipStore(
      connect: () {
        connects++;
        return plugin;
      },
    );
  });

  tearDown(() => plugin.updates.close());

  group('StoreTipStore (issue #676)', () {
    test('connects to the plugin on first use, never when built', () async {
      // Assert: building it touched nothing.
      expect(connects, 0);

      // Act
      store
        ..listen()
        ..listen();
      await store.load();

      // Assert: one connection, one subscription.
      expect(connects, 1);
      expect(plugin.listens, 1);
    });

    test('load answers the store price of each tip it sells', () async {
      // Arrange
      plugin.known = {TipSize.small.productId, TipSize.large.productId};

      // Act
      final catalogue = await store.load();

      // Assert
      expect(catalogue.available, isTrue);
      expect(catalogue.priceOf(TipSize.small), 'ILS 5.90');
      expect(catalogue.priceOf(TipSize.medium), isNull);
      expect(catalogue.priceOf(TipSize.large), 'ILS 20.90');
      expect(plugin.queries.single, TipSize.productIds);
    });

    test('load answers unavailable when the store cannot be reached', () async {
      // Arrange
      plugin.available = false;

      // Act
      final catalogue = await store.load();

      // Assert
      expect(catalogue.available, isFalse);
      expect(plugin.queries, isEmpty);
    });

    test('load answers unavailable when the query throws', () async {
      // Arrange
      plugin.throwOnQuery = true;

      // Act + Assert
      expect((await store.load()).available, isFalse);
    });

    test(
      'a tip that goes through is finished and answered purchased',
      () async {
        // Act
        final result = await store.tip(TipSize.medium);

        // Assert
        expect(result, isA<TipPurchased>());
        expect(plugin.bought, [TipSize.medium.productId]);
        expect(plugin.completed, [TipSize.medium.productId]);
      },
    );

    test(
      'a tip reuses the product load found, asking the store once',
      () async {
        // Arrange
        await store.load();

        // Act
        await store.tip(TipSize.small);

        // Assert
        expect(plugin.queries, hasLength(1));
      },
    );

    test('each store status answers its own result', () async {
      for (final (status, expected) in [
        (PurchaseStatus.canceled, isA<TipCancelled>()),
        (PurchaseStatus.pending, isA<TipPending>()),
        (PurchaseStatus.restored, isA<TipPurchased>()),
        (
          PurchaseStatus.error,
          equals(const TipFailed(TipFailureReason.storeError)),
        ),
      ]) {
        // Arrange
        plugin.then = status;

        // Act
        final result = await store.tip(TipSize.small);

        // Assert
        expect(result, expected, reason: '$status');
      }
    });

    test('a store that cannot be reached answers unavailable', () async {
      // Arrange
      plugin.available = false;

      // Act + Assert
      expect(await store.tip(TipSize.small), isA<TipUnavailable>());
      expect(plugin.bought, isEmpty);
    });

    test('a product the store does not sell answers productMissing', () async {
      // Arrange
      plugin.known = <String>{};

      // Act
      final result = await store.tip(TipSize.large);

      // Assert
      expect(result, const TipFailed(TipFailureReason.productMissing));
      expect(plugin.bought, isEmpty);
    });

    test('a purchase the store will not start answers notStarted', () async {
      // Arrange
      plugin.startAnswer = false;

      // Act + Assert
      expect(
        await store.tip(TipSize.small),
        const TipFailed(TipFailureReason.notStarted),
      );
    });

    test('a purchase that throws on start answers notStarted', () async {
      // Arrange
      plugin.startAnswer = null;

      // Act + Assert
      expect(
        await store.tip(TipSize.small),
        const TipFailed(TipFailureReason.notStarted),
      );
    });

    test('a query that throws during a tip answers unavailable', () async {
      // Arrange
      plugin.throwOnQuery = true;

      // Act + Assert
      expect(await store.tip(TipSize.small), isA<TipUnavailable>());
    });

    test('a second tap on the same tip waits for the same answer', () async {
      // Arrange: the store answers only when the test says so.
      plugin.then = null;

      // Act
      final first = store.tip(TipSize.small);
      await pumpEventQueue();
      final second = store.tip(TipSize.small);
      plugin.send(TipSize.small.productId, PurchaseStatus.purchased);

      // Assert
      expect(await first, isA<TipPurchased>());
      expect(await second, isA<TipPurchased>());
      expect(plugin.bought, hasLength(1));
    });

    test('a tip an earlier session left unfinished is finished', () async {
      // Arrange
      store.listen();

      // Act: the store redelivers it at launch, with no tip waiting.
      plugin.send(TipSize.large.productId, PurchaseStatus.purchased);
      await pumpEventQueue();

      // Assert
      expect(plugin.completed, [TipSize.large.productId]);
    });

    test('an update for another product is left alone', () async {
      // Arrange
      store.listen();

      // Act
      plugin.send('someone.else.product', PurchaseStatus.purchased);
      await pumpEventQueue();

      // Assert
      expect(plugin.completed, isEmpty);
    });

    test('a purchase that cannot be finished still answers', () async {
      // Arrange
      plugin.throwOnComplete = true;

      // Act + Assert
      expect(await store.tip(TipSize.small), isA<TipPurchased>());
    });

    test('a plugin that cannot connect answers unavailable', () async {
      // Arrange
      final broken = StoreTipStore(
        connect: () => throw Exception('no plugin here'),
      );

      // Act
      expect(broken.listen, returnsNormally);

      // Assert
      expect((await broken.load()).available, isFalse);
      expect(await broken.tip(TipSize.small), isA<TipUnavailable>());
    });

    test('a broken purchase stream ends the waiting tip', () async {
      // Arrange
      plugin.then = null;
      final waiting = store.tip(TipSize.small);
      await pumpEventQueue();

      // Act
      plugin.updates.addError(Exception('stream broke'));

      // Assert
      expect(await waiting, const TipFailed(TipFailureReason.storeError));
    });
  });
}
