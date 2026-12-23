import 'dart:convert';

import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the device keeps its [PaywallHistory] (architecture.md D53): the
/// milestones reached and shown, when the unasked paywall opened, and the
/// reminders given. On the device only; never sent anywhere.
abstract interface class PaywallHistoryStore {
  /// The history kept, or [PaywallHistory.empty] when there is none.
  Future<PaywallHistory> read();

  /// Keeps [history] in place of the one kept.
  Future<void> write(PaywallHistory history);
}

/// The shared_preferences key the history is stored under.
const String paywallHistoryKey = 'ketoclub_paywall_history';

/// A [PaywallHistoryStore] over `shared_preferences`, loaded on first use
/// through [load] (never at construction: `di.dart` performs no plugin
/// I/O). A preferences failure reads as a history that shows nothing (see
/// [PaywallHistory.fromJson]) and drops the write: the paywall can only be
/// quieter for it.
final class PrefsPaywallHistoryStore implements PaywallHistoryStore {
  /// A store whose preferences come from [load] on first use.
  new({required this.load});

  /// Loads the backing preferences; invoked at most once.
  final Future<SharedPreferences> Function() load;

  Future<SharedPreferences>? _prefs;

  Future<SharedPreferences> _preferences() => _prefs ??= load();

  @override
  Future<PaywallHistory> read() async {
    try {
      final raw = (await _preferences()).getString(paywallHistoryKey);
      if (raw == null) return PaywallHistory.empty;
      return PaywallHistory.fromJson(jsonDecode(raw));
    } on Object {
      return PaywallHistory.fromJson(null);
    }
  }

  @override
  Future<void> write(PaywallHistory history) async {
    try {
      await (await _preferences()).setString(
        paywallHistoryKey,
        jsonEncode(history.toJson()),
      );
    } on Exception {
      // A lost write shows a milestone or a reminder once more at worst.
    }
  }
}

/// A [PaywallHistoryStore] held in memory: the default when nothing is
/// sold, and the tests' store.
final class MemoryPaywallHistoryStore implements PaywallHistoryStore {
  /// A store starting from [history].
  new([this.history = PaywallHistory.empty]);

  /// What the store holds.
  PaywallHistory history;

  @override
  Future<PaywallHistory> read() async => history;

  @override
  Future<void> write(PaywallHistory history) async {
    this.history = history;
  }
}

/// A [PaywallHistoryStore] that keeps nothing and does no I/O: the default
/// of a build that sells no Premium, where nothing reads it.
final class NoPaywallHistoryStore implements PaywallHistoryStore {
  /// The store that keeps nothing.
  const new();

  @override
  Future<PaywallHistory> read() async => PaywallHistory.empty;

  @override
  Future<void> write(PaywallHistory history) async {}
}
