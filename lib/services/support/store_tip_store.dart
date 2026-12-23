/// The [TipStore] over `in_app_purchase` (issue #676, architecture.md D51):
/// each tip is a consumable product in App Store Connect and Google Play
/// Console (`docs/TIPS_SETUP.md`).
///
/// The only file that imports the plugin. Why it catches `Exception`
/// rather than naming `PlatformException`: that type lives in
/// `package:flutter/services.dart`, which `services/` may not import
/// (architecture.md §5); it implements `Exception`, and every method here
/// promises never to throw across its boundary.
library;

import 'dart:async';

import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:ketoclub/services/support/tip_store.dart';

/// Sells tips through the platform's own store with `in_app_purchase`.
///
/// The plugin is reached through the `connect` function, called on first
/// use and never from the constructor, so `di.dart` builds this with no
/// plugin I/O.
///
/// A purchase answers on the plugin's purchase stream, not from the call
/// that starts it, so [tip] waits there for the update of its own product.
/// Every tip update is finished with `completePurchase` once the store asks
/// for it, including one left unfinished by an earlier session (iOS
/// redelivers it at launch, which [listen] catches); a tip unlocks nothing,
/// so there is nothing to deliver first.
final class StoreTipStore implements TipStore {
  /// Creates a store over the plugin [connect] returns on first use:
  /// `InAppPurchase.instance` unless a test passes its own.
  new({InAppPurchase Function()? connect})
    : _connect = connect ?? (() => InAppPurchase.instance);

  final InAppPurchase Function() _connect;

  InAppPurchase? _plugin;

  /// The plugin, connected on first use.
  InAppPurchase get _store => _plugin ??= _connect();

  /// The purchase stream, followed for the life of the app: the store
  /// lives as long as the app does, so there is no moment to cancel it.
  // ignore: cancel_subscriptions
  StreamSubscription<List<PurchaseDetails>>? _updates;

  /// The products the store last answered with, by id.
  final Map<String, ProductDetails> _products = <String, ProductDetails>{};

  /// The tips waiting for their update on the purchase stream, by product
  /// id.
  final Map<String, Completer<TipResult>> _waiting =
      <String, Completer<TipResult>>{};

  /// Subscribes to the store's purchase updates, once.
  ///
  /// Called after the app's first frame and again before every [load] and
  /// [tip], so a tip interrupted in an earlier session is finished as soon
  /// as the store redelivers it. Never throws.
  @override
  void listen() {
    if (_updates != null) return;
    try {
      _updates = _store.purchaseStream.listen(
        (updates) => unawaited(_onUpdates(updates)),
        // A broken stream ends every tip still waiting on it.
        onError: (Object _) =>
            _finishAll(const TipFailed(TipFailureReason.storeError)),
      );
    } on Exception {
      // No stream: [tip] answers from the calls that do work.
    }
  }

  @override
  Future<TipCatalogue> load() async {
    listen();
    try {
      if (!await _store.isAvailable()) return TipCatalogue.unavailable;
      final response = await _store.queryProductDetails(TipSize.productIds);
      final prices = <TipSize, String>{};
      for (final product in response.productDetails) {
        final size = TipSize.forProduct(product.id);
        if (size == null) continue;
        _products[product.id] = product;
        prices[size] = product.price;
      }
      return TipCatalogue(available: true, prices: prices);
    } on Exception {
      return TipCatalogue.unavailable;
    }
  }

  @override
  Future<TipResult> tip(TipSize size) async {
    final already = _waiting[size.productId];
    if (already != null) return await already.future;
    listen();
    try {
      if (!await _store.isAvailable()) return const TipUnavailable();
      final product = _products[size.productId] ?? await _query(size);
      if (product == null) {
        return const TipFailed(TipFailureReason.productMissing);
      }
      final waiting = _waiting[size.productId] = Completer<TipResult>();
      final bool started;
      try {
        started = await _store.buyConsumable(
          purchaseParam: PurchaseParam(productDetails: product),
        );
      } on Exception {
        _waiting.remove(size.productId);
        return const TipFailed(TipFailureReason.notStarted);
      }
      if (!started) {
        _waiting.remove(size.productId);
        return const TipFailed(TipFailureReason.notStarted);
      }
      return await waiting.future;
    } on Exception {
      _waiting.remove(size.productId);
      return const TipUnavailable();
    }
  }

  /// Asks the store for [size]'s product alone, or null when it has none.
  Future<ProductDetails?> _query(TipSize size) async {
    final response = await _store.queryProductDetails({size.productId});
    for (final product in response.productDetails) {
      if (product.id == size.productId) {
        _products[product.id] = product;
        return product;
      }
    }
    return null;
  }

  /// Finishes every tip update in [updates] and answers the tip waiting
  /// for it.
  Future<void> _onUpdates(List<PurchaseDetails> updates) async {
    for (final update in updates) {
      if (TipSize.forProduct(update.productID) == null) continue;
      final result = switch (update.status) {
        PurchaseStatus.pending => const TipPending(),
        PurchaseStatus.purchased ||
        PurchaseStatus.restored => const TipPurchased(),
        PurchaseStatus.canceled => const TipCancelled(),
        PurchaseStatus.error => const TipFailed(TipFailureReason.storeError),
      };
      if (update.pendingCompletePurchase) {
        try {
          await _store.completePurchase(update);
          // The store redelivers an unfinished purchase, and it is
          // finished then.
        } on Exception {
          // Nothing more to do now.
        }
      }
      _waiting.remove(update.productID)?.complete(result);
    }
  }

  /// Answers every waiting tip with [result].
  void _finishAll(TipResult result) {
    final waiting = _waiting.values.toList();
    _waiting.clear();
    for (final completer in waiting) {
      completer.complete(result);
    }
  }
}
