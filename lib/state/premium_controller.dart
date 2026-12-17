import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/premium/premium_reminders.dart';
import 'package:ketoclub/services/storage/paywall_history_store.dart';
import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:ketoclub/utils/premium_gates.dart';

/// What the map or Recent should show on opening, unasked
/// ([PremiumController.takePrompt]): a reminder before a charge, or the
/// paywall for a milestone.
@immutable
sealed class PremiumPrompt {
  /// Const base constructor for the cases below.
  const new();
}

/// The paywall, opened for [milestone].
final class MilestonePrompt extends PremiumPrompt {
  /// Creates the prompt.
  const new(this.milestone);

  /// The milestone it opens for.
  final PaywallMilestone milestone;

  @override
  bool operator ==(Object other) =>
      other is MilestonePrompt && other.milestone == milestone;

  @override
  int get hashCode => milestone.hashCode;
}

/// A reminder before a charge.
final class ReminderPrompt extends PremiumPrompt {
  /// Creates the prompt.
  const new(this.reminder);

  /// The reminder.
  final PremiumReminder reminder;

  @override
  bool operator ==(Object other) =>
      other is ReminderPrompt && other.reminder == reminder;

  @override
  int get hashCode => reminder.hashCode;
}

/// App-lifetime state for KetoClub Premium (issue #664, architecture.md
/// D53): whether it is sold and active, the store's prices, and the
/// purchase and restore the paywall calls. `KetoClubApp` owns one and
/// provides it above every route, so a gate on any screen reads the same
/// answer.
///
/// The store is read once per app session, on the first gate or paywall
/// that needs it ([ensureChecked]), never at start-up: nothing here
/// performs I/O until a person reaches a gated action. A change the store
/// reports later (an approved pending purchase, a renewal) arrives through
/// [Entitlement.changes].
///
/// It also keeps the unasked paywall's milestones and the reminders before
/// a charge (D53, the owner's decisions of 2026-12-17): screens report
/// what happened ([noteMenuOpened], [noteMilestone], [noteTipShown]) and
/// the map and Recent ask [takePrompt] when they open. In a build that
/// sells nothing every one of these does nothing, with no I/O.
///
/// Never throws: the [Entitlement] answers results, never exceptions.
final class PremiumController extends ChangeNotifier {
  /// Creates the controller over [_entitlement], keeping the milestones in
  /// [history] and reading the time from `clock`.
  new(
    this._entitlement, {
    PaywallHistoryStore history = const NoPaywallHistoryStore(),
    this._clock = const SystemClock(),
  }) : _historyStore = history {
    _changes = _entitlement.changes.listen((_) => _notify());
  }

  final Entitlement _entitlement;
  final PaywallHistoryStore _historyStore;
  final Clock _clock;
  Future<PaywallHistory>? _history;
  Future<void> _updates = Future<void>.value();
  Future<PremiumPrompt?>? _prompting;

  StreamSubscription<bool>? _changes;
  Future<void>? _check;
  Future<EntitlementResult>? _inFlight;
  final Map<PremiumPlan, String> _prices = <PremiumPlan, String>{};
  bool _busy = false;
  EntitlementResult? _lastResult;
  bool _disposed = false;

  /// Whether this build sells Premium. False until the owner turns it on
  /// (D53): nothing is gated and no Premium surface shows.
  bool get sellsPremium => _entitlement.sellsPremium;

  /// Whether the store is a preview that charges nothing.
  bool get isPreview => _entitlement.isPreview;

  /// Whether Premium is active, as last read from the store.
  bool get isPremium => _entitlement.isPremium;

  /// The active subscription, as last read, or null.
  PremiumSubscription? get subscription => _entitlement.subscription;

  /// What the gates in [PremiumGates] decide with.
  PremiumAccess get access =>
      PremiumAccess(sellsPremium: sellsPremium, premium: isPremium);

  /// The store's own localized price for [plan], or null until [loadPrices]
  /// has an answer (or when the store has none).
  String? storePrice(PremiumPlan plan) => _prices[plan];

  /// Whether a purchase or a restore is in flight.
  bool get busy => _busy;

  /// What the last [purchase] or [restore] came to, for the paywall's
  /// message; null before either and after [clearResult].
  EntitlementResult? get lastResult => _lastResult;

  /// Reads the store's current record once per session, the first time a
  /// gate or the paywall needs it. A no-op when nothing is sold. Later
  /// calls answer the same future, so a person is never kept waiting on
  /// the store twice in one session.
  Future<void> ensureChecked() {
    if (!sellsPremium) return Future<void>.value();
    return _check ??= _entitlement.refresh().then((_) => _notify());
  }

  /// Asks the store for each plan's localized price, for the paywall.
  Future<void> loadPrices() async {
    if (!sellsPremium) return;
    for (final plan in PremiumPlan.values) {
      final price = await _entitlement.storePrice(plan);
      if (price == null) {
        _prices.remove(plan);
      } else {
        _prices[plan] = price;
      }
    }
    _notify();
  }

  /// Opens the store's purchase sheet for [plan] and answers how it ended.
  Future<EntitlementResult> purchase(PremiumPlan plan) =>
      _run(() => _entitlement.purchase(plan));

  /// Restores a purchase made on another device or before a reinstall.
  Future<EntitlementResult> restore() => _run(_entitlement.restore);

  /// Forgets [lastResult], when the paywall opens again.
  void clearResult() {
    if (_lastResult == null) return;
    _lastResult = null;
    _notify();
  }

  /// Records that a menu was opened now; the third separate day reaches
  /// [PaywallMilestone.thirdMenuDay].
  Future<void> noteMenuOpened() {
    final now = _clock.now();
    return _update((history) => PaywallPolicy.menuOpened(history, now));
  }

  /// Records that [milestone] was reached. Its paywall waits for the next
  /// time the map or Recent opens ([takePrompt]).
  Future<void> noteMilestone(PaywallMilestone milestone) =>
      _update((history) => PaywallPolicy.reach(history, milestone));

  /// Records that the Support KetoClub page was shown now: no unasked
  /// paywall opens for the rest of the day.
  Future<void> noteTipShown() {
    final now = _clock.now();
    return _update((history) => PaywallPolicy.tipShown(history, now));
  }

  /// What the map or Recent should show now, unasked, or null; once
  /// answered, it is recorded as shown. A reminder before a charge comes
  /// first; otherwise a milestone's paywall when [PaywallPolicy.due]
  /// allows one. Null in a build that sells nothing, with no I/O. Calls
  /// made while one is in flight join it, so two screens never show the
  /// same prompt.
  Future<PremiumPrompt?> takePrompt() {
    if (!sellsPremium) return Future<PremiumPrompt?>.value();
    return _prompting ??= _takePrompt().whenComplete(() => _prompting = null);
  }

  Future<PremiumPrompt?> _takePrompt() async {
    await ensureChecked();
    await _updates;
    final history = await _readHistory();
    final now = _clock.now();
    final reminder = PremiumReminders.due(
      _entitlement.subscription,
      now: now,
      reminded: history.reminded,
    );
    if (reminder != null) {
      await _update(
        (current) =>
            current.copyWith(reminded: {...current.reminded, reminder.key}),
      );
      return ReminderPrompt(reminder);
    }
    final milestone = PaywallPolicy.due(history, access: access, now: now);
    if (milestone == null) return null;
    await _update((current) => PaywallPolicy.shownFor(current, milestone, now));
    return MilestonePrompt(milestone);
  }

  Future<PaywallHistory> _readHistory() => _history ??= _historyStore.read();

  /// Applies [change] to the history and keeps it, one change at a time.
  /// A no-op in a build that sells nothing.
  Future<void> _update(PaywallHistory Function(PaywallHistory) change) {
    if (!sellsPremium) return Future<void>.value();
    return _updates = _updates.then((_) async {
      final before = await _readHistory();
      final after = change(before);
      if (after == before) return;
      _history = Future<PaywallHistory>.syncValue(after);
      await _historyStore.write(after);
    });
  }

  /// Runs [call] unless one is in flight already, which is then joined, so
  /// a double tap never opens the store twice.
  Future<EntitlementResult> _run(Future<EntitlementResult> Function() call) =>
      _inFlight ??= _runOnce(call).whenComplete(() => _inFlight = null);

  Future<EntitlementResult> _runOnce(
    Future<EntitlementResult> Function() call,
  ) async {
    _busy = true;
    _lastResult = null;
    _notify();
    final result = sellsPremium
        ? await call()
        : const EntitlementFailed(EntitlementFailureReason.notSold);
    _busy = false;
    _lastResult = result;
    _notify();
    return result;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_changes?.cancel());
    _changes = null;
    super.dispose();
  }
}
