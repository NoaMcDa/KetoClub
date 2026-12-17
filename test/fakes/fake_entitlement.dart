import 'dart:async';

import 'package:ketoclub/services/premium/entitlement.dart';

/// An [Entitlement] scripted by the test (issue #664): [sellsPremium],
/// [isPreview] and [isPremium] are set directly; [refreshResult],
/// [purchaseResult] and [restoreResult] are what the calls answer, and an
/// answer of [PremiumActive] turns [isPremium] on, [PremiumInactive] off.
/// [prices] is what [storePrice] answers per plan. [hold] keeps a purchase
/// waiting until the test completes it.
final class FakeEntitlement implements Entitlement {
  /// Creates the fake: selling Premium, not a preview, without Premium.
  new({this.sellsPremium = true, this.isPreview = false});

  @override
  bool sellsPremium;

  @override
  bool isPreview;

  bool _premium = false;

  final StreamController<bool> _changes = StreamController<bool>.broadcast();

  /// What [refresh] answers; null answers the current state.
  EntitlementResult? refreshResult;

  /// What [purchase] answers.
  EntitlementResult purchaseResult = const PremiumActive();

  /// What [restore] answers.
  EntitlementResult restoreResult = const PremiumInactive();

  /// What [storePrice] answers, per plan; a plan absent answers null.
  Map<PremiumPlan, String> prices = <PremiumPlan, String>{};

  /// When set, [purchase] waits for this completer instead of answering
  /// [purchaseResult] at once.
  Completer<EntitlementResult>? hold;

  /// How many times [refresh] was called.
  int refreshCallCount = 0;

  /// How many times [restore] was called.
  int restoreCallCount = 0;

  /// Every plan [purchase] was asked for, in call order.
  final List<PremiumPlan> purchaseCalls = <PremiumPlan>[];

  /// Every plan [storePrice] was asked for, in call order.
  final List<PremiumPlan> priceCalls = <PremiumPlan>[];

  @override
  bool get isPremium => _premium;

  /// What [subscription] answers; set directly by the test.
  @override
  PremiumSubscription? subscription;

  /// Sets [isPremium] as the store would report it, announcing the change
  /// on [changes] (a renewal, a lapse, an approved pending purchase).
  set isPremium(bool value) {
    if (_premium == value) return;
    _premium = value;
    _changes.add(value);
  }

  @override
  Stream<bool> get changes => _changes.stream;

  @override
  Future<EntitlementResult> refresh() async {
    refreshCallCount++;
    final result =
        refreshResult ??
        (_premium ? const PremiumActive() : const PremiumInactive());
    _apply(result);
    return result;
  }

  @override
  Future<String?> storePrice(PremiumPlan plan) async {
    priceCalls.add(plan);
    return prices[plan];
  }

  @override
  Future<EntitlementResult> purchase(PremiumPlan plan) async {
    purchaseCalls.add(plan);
    final held = hold;
    final result = held == null ? purchaseResult : await held.future;
    _apply(result);
    return result;
  }

  @override
  Future<EntitlementResult> restore() async {
    restoreCallCount++;
    _apply(restoreResult);
    return restoreResult;
  }

  void _apply(EntitlementResult result) {
    if (result is PremiumActive) isPremium = true;
    if (result is PremiumInactive) isPremium = false;
  }
}
