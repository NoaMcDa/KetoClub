import 'dart:async';

import 'package:ketoclub/services/support/tip_store.dart';

/// A [TipStore] scripted by the test: [catalogue] is what [load] answers
/// and [result] what [tip] answers, unless [hold] keeps the tip waiting
/// until the test completes it.
final class FakeTipStore implements TipStore {
  /// What [load] answers.
  TipCatalogue catalogue = const TipCatalogue(
    available: true,
    prices: {
      TipSize.small: '₪5.90',
      TipSize.medium: '₪10.90',
      TipSize.large: '₪20.90',
    },
  );

  /// What [tip] answers.
  TipResult result = const TipPurchased();

  /// When set, [tip] waits for this completer instead of answering
  /// [result] at once.
  Completer<TipResult>? hold;

  /// How many times [listen] was called.
  int listenCallCount = 0;

  /// How many times [load] was called.
  int loadCallCount = 0;

  /// Every size [tip] was asked for, in call order.
  final List<TipSize> tipCalls = <TipSize>[];

  @override
  void listen() => listenCallCount++;

  @override
  Future<TipCatalogue> load() async {
    loadCallCount++;
    return catalogue;
  }

  @override
  Future<TipResult> tip(TipSize size) async {
    tipCalls.add(size);
    final held = hold;
    return held == null ? result : await held.future;
  }
}
