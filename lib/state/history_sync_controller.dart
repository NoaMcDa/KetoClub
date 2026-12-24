import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/history_client.dart';
import 'package:ketoclub/services/storage/history_journal.dart';
import 'package:ketoclub/services/storage/synced_history_stores.dart';
import 'package:ketoclub/state/account_controller.dart';

/// The parts of a build that can sync the history (architecture.md D104).
/// `AppDependencies` holds one, or null in a build that does not offer it.
@immutable
final class HistorySync {
  /// Creates the set. [places] and [notes] are the stores the rest of the app
  /// uses too.
  const new({
    required this.client,
    required this.journal,
    required this.places,
    required this.notes,
  });

  /// Talks to the backend.
  final HistoryClient client;

  /// What is still to send.
  final HistoryJournal journal;

  /// My places.
  final SyncedMyPlacesStore places;

  /// The notes.
  final SyncedNotesStore notes;
}

/// Keeps a person's own history the same on their devices (architecture.md
/// D104, issue #658): the restaurants they liked, the dishes that worked or
/// did not, their usual orders and their notes. The only file that both reads
/// those and can send them.
///
/// **Nothing is sent until the person switches it on** ([turnOn]), and only
/// while they are signed in. The list of opened menus and the dietary
/// preferences are never part of it.
///
/// One sync sends what the journal holds, or only reads when it holds
/// nothing, and takes in what other devices changed. It runs when the app
/// starts, when a signed-out person signs in again, a short while after a
/// change ([settle], so that a meal's marks are one write) and when the app
/// goes to the background ([flush]). Signing out only pauses it; deleting the
/// account switches it off.
///
/// Never throws.
class HistorySyncController extends ChangeNotifier {
  /// Creates the controller for [_account]'s person. [settle] is how long it
  /// waits after a change.
  new(
    this._sync,
    this._account, {
    this.settle = const Duration(seconds: 20),
    this.onSecondDevice,
  }) {
    _additions = _sync.journal.additions.listen((_) => _soon());
    _account.addListener(_onAccount);
  }

  /// The most bytes of changes in one request; the backend takes 512 KiB.
  static const int maxRequestBytes = 400 * 1024;

  final HistorySync _sync;
  final AccountController _account;

  /// How long after a change it is sent.
  final Duration settle;

  /// Called when switching on shows that the account already syncs with
  /// another device.
  final VoidCallback? onSecondDevice;

  late final StreamSubscription<void> _additions;
  Timer? _timer;
  Future<void>? _running;
  bool _again = false;
  bool _wasSignedIn = false;
  bool _isOn = false;
  bool _isBusy = false;
  bool _disposed = false;
  AccountFailureReason? _failure;
  bool _synced = false;
  final ValueNotifier<int> _received = ValueNotifier<int>(0);

  /// Whether the person switched the sync on, on this device.
  bool get isOn => _isOn;

  /// Whether a switch or a sync is under way.
  bool get isBusy => _isBusy || _running != null;

  /// Why the last sync did not succeed, or null when it did.
  AccountFailureReason? get failure => _failure;

  /// Whether the last sync since the app started succeeded.
  bool get isUpToDate => _isOn && _synced && _failure == null;

  /// Changes each time another device's changes reached the stores.
  Listenable get received => _received;

  /// Reads whether the sync is on, and syncs when it is. Asks for the
  /// remembered session only then, so a person who never switched it on
  /// starts nothing.
  Future<void> start() async {
    _isOn = await _sync.journal.link() != null;
    _notify();
    if (!_isOn) return;
    // Signing in starts the sync ([_onAccount]); this covers a person whom
    // another screen signed in first.
    await _account.restore();
    if (!_synced) await (_running ?? sync());
  }

  /// Switches the sync on for the signed-in person and sends what this device
  /// already keeps. Answers null when it worked, else why not, and then the
  /// sync stays off.
  Future<AccountFailureReason?> turnOn() async {
    if (_isOn) return null;
    if (!_account.isSignedIn) return AccountFailureReason.signedOut;
    _isBusy = true;
    _failure = null;
    _notify();
    await _sync.journal.open();
    await _addEverything();
    final mine = (await _sync.journal.pending()).keys.toSet();
    final failure = await _exchange(start: true);
    if (failure != null) {
      await _sync.journal.close();
    } else {
      _isOn = true;
      if (_seen.any((id) => !mine.contains(id))) onSecondDevice?.call();
    }
    _seen = const <String>{};
    _failure = failure;
    _isBusy = false;
    _notify();
    return failure;
  }

  /// Switches the sync off on this device, which keeps everything it has.
  /// With [deleteCopy], deletes the account's copy first, which stops the
  /// person's other devices too, and works while the sync is off here as
  /// well. Answers null when it worked, else why not, and then nothing
  /// changed.
  Future<AccountFailureReason?> turnOff({bool deleteCopy = false}) async {
    _timer?.cancel();
    if (deleteCopy) {
      _isBusy = true;
      _notify();
      await _running;
      final failure = await _sync.client.deleteCopy();
      _isBusy = false;
      if (failure != null) {
        _failure = failure;
        _notify();
        return failure;
      }
    }
    await _switchedOff(null);
    return null;
  }

  /// Syncs now, or once more after the sync under way.
  Future<void> sync() {
    _timer?.cancel();
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    if (!_isOn || !_account.isSignedIn) return Future<void>.value();
    final next = _syncUntilDone();
    _running = next;
    _notify();
    return next;
  }

  /// Sends a change that is still waiting for [settle], as the app goes to
  /// the background.
  Future<void> flush() async {
    if (_timer?.isActive ?? false) await sync();
  }

  Future<void> _syncUntilDone() async {
    do {
      _again = false;
      final failure = await _exchange();
      if (!_isOn) break;
      _failure = failure;
      if (failure != null) break;
    } while (_again && _account.isSignedIn && !_disposed);
    _running = null;
    _notify();
  }

  /// The ids the account held in the answers of one [_exchange].
  Set<String> _seen = const <String>{};

  /// Sends everything pending, in as many requests as it takes, and takes in
  /// each answer. Answers null when it all worked, else why not.
  Future<AccountFailureReason?> _exchange({bool start = false}) async {
    var starting = start;
    var refused = false;
    _seen = <String>{};
    while (true) {
      final link = await _sync.journal.link();
      if (link == null) return start ? AccountFailureReason.badResponse : null;
      final batch = refused
          ? const <HistoryItem>[]
          : _batch((await _sync.journal.pending()).values);
      final result = batch.isEmpty && !starting
          ? await _sync.client.read()
          : await _sync.client.send(
              batch,
              account: link.account,
              start: starting,
            );
      switch (result) {
        case HistoryFailed(reason: AccountFailureReason.passRequired)
            when !start:
          // Nothing is taken after a pass ended, and the copy can still be
          // read.
          refused = true;
          continue;
        case HistoryFailed(reason: AccountFailureReason.otherAccount)
            when !start:
          await _switchedOff(AccountFailureReason.otherAccount);
          return AccountFailureReason.otherAccount;
        case HistoryFailed(:final reason):
          return reason;
        case HistoryLoaded(:final copy):
          final known = link.account;
          if (known != null && known != copy.account) {
            await _switchedOff(AccountFailureReason.otherAccount);
            return AccountFailureReason.otherAccount;
          }
          if (copy.stopped) {
            await _switchedOff(null);
            return null;
          }
          starting = false;
          await _sync.journal.sent(batch);
          await _sync.journal.remember(
            HistoryLink(account: copy.account, copyId: copy.copyId),
          );
          if (link.copyId != null && link.copyId != copy.copyId) {
            // The copy this device knew is gone: the account has only what
            // was sent since. Send everything again.
            await _addEverything();
          }
          _seen.addAll(copy.items.map((item) => item.id));
          await _takeIn(copy.items);
          if (refused) return AccountFailureReason.passRequired;
          if ((await _sync.journal.pending()).isEmpty) {
            _synced = true;
            return null;
          }
      }
    }
  }

  /// As many of [items] as one request takes, and at least one.
  static List<HistoryItem> _batch(Iterable<HistoryItem> items) {
    final batch = <HistoryItem>[];
    var bytes = 0;
    for (final item in items) {
      bytes += utf8.encode(jsonEncode(item.toJson())).length + 1;
      if (batch.isNotEmpty && bytes > maxRequestBytes) break;
      if (batch.length == 1000) break;
      batch.add(item);
    }
    return batch;
  }

  /// Puts everything this device keeps in the journal, each with the time it
  /// was last changed, so that a newer change of another device still wins.
  Future<void> _addEverything() async {
    final waiting = await _sync.journal.pending();
    await _sync.journal.add(
      <HistoryItem>[
        for (final memory in await _sync.places.entries())
          ...historyItemsOf(memory),
        ...await _sync.notes.historyItems(),
      ].where((item) => !waiting.containsKey(item.id)),
    );
  }

  /// Puts what other devices changed in the stores.
  Future<void> _takeIn(List<HistoryItem> items) async {
    final byPlace = <VenueRef, List<HistoryItem>>{};
    var changed = false;
    for (final item in items) {
      if (item.kind == HistoryKind.note) {
        changed = await _sync.notes.takeIn(item) || changed;
      } else {
        (byPlace[item.ref] ??= <HistoryItem>[]).add(item);
      }
    }
    for (final MapEntry(key: ref, value: placeItems) in byPlace.entries) {
      changed = await _sync.places.takeIn(ref, placeItems) || changed;
    }
    if (changed && !_disposed) _received.value++;
  }

  Future<void> _switchedOff(AccountFailureReason? failure) async {
    _timer?.cancel();
    await _sync.journal.close();
    _isOn = false;
    _synced = false;
    _failure = failure;
    _notify();
  }

  void _soon() {
    // While switching on, [turnOn] sends what it adds itself.
    if (!_isOn || _running != null) {
      _again = _isOn;
      return;
    }
    _timer?.cancel();
    _timer = Timer(settle, () => unawaited(sync()));
  }

  void _onAccount() {
    final signedIn = _account.isSignedIn;
    if (signedIn == _wasSignedIn) return;
    _wasSignedIn = signedIn;
    if (!signedIn) _timer?.cancel();
    if (_account.wasDeleted && _isOn) {
      // The copy went with the account.
      unawaited(_switchedOff(null));
    } else if (signedIn && _isOn) {
      unawaited(sync());
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_additions.cancel());
    _account.removeListener(_onAccount);
    _received.dispose();
    super.dispose();
  }
}
