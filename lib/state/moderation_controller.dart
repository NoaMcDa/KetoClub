import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/services/community/moderation_client.dart';

/// Where the operator's review queue stands (issue #660).
enum ModerationPhase {
  /// No token yet: the screen asks for one and shows nothing else.
  locked,

  /// Reading the queue.
  loading,

  /// The queue is on screen.
  ready,

  /// The queue could not be read; [ModerationController.failure] says why.
  failed,
}

/// The operator's review queue screen (issue #660): the token, the queue,
/// the actions and the log.
///
/// **The token lives in this object's memory only.** It is never written
/// to the device, a log or the widget tree, and it is dropped when the
/// screen closes or the backend refuses it, so a person who picks up the
/// device later finds the queue locked.
class ModerationController extends ChangeNotifier {
  /// A controller over `client`, telling `onMapChanged` after an approval,
  /// which can take a restaurant off the map or change its menu or name.
  new({required this._client, this._onMapChanged});

  final ModerationClient _client;
  final VoidCallback? _onMapChanged;

  String? _token;
  ModerationPhase _phase = ModerationPhase.locked;
  ModerationFailureReason? _failure;
  ModerationFailureReason? _actionFailure;
  ModerationQueue? _queue;
  List<ModerationLogEntry>? _log;
  ModerationFailureReason? _logFailure;
  List<TrustedAccount>? _trusted;
  ModerationFailureReason? _trustFailure;
  String? _passCode;
  ModerationFailureReason? _passCodeFailure;
  bool _makingPassCode = false;
  final Set<String> _busy = <String>{};
  bool _disposed = false;

  /// Whether this build has a backend to moderate.
  bool get isAvailable => _client.isConfigured;

  /// Where the queue stands.
  ModerationPhase get phase => _phase;

  /// Why the queue could not be read, or, while [phase] is
  /// [ModerationPhase.locked], why the last token was refused.
  ModerationFailureReason? get failure => _failure;

  /// Why the last action did not happen, if it did not.
  ModerationFailureReason? get actionFailure => _actionFailure;

  /// The queue, once read.
  ModerationQueue? get queue => _queue;

  /// The log, once read.
  List<ModerationLogEntry>? get log => _log;

  /// Why the log could not be read, if it could not.
  ModerationFailureReason? get logFailure => _logFailure;

  /// The accounts the owner marked trusted (D62), once read.
  List<TrustedAccount>? get trusted => _trusted;

  /// Why the trusted accounts could not be read or changed, if not.
  ModerationFailureReason? get trustFailure => _trustFailure;

  /// The last code made for a pass (D103), in this object's memory alone.
  String? get passCode => _passCode;

  /// Why the last code was not made, if it was not.
  ModerationFailureReason? get passCodeFailure => _passCodeFailure;

  /// Whether a code is being made.
  bool get isMakingPassCode => _makingPassCode;

  /// Whether an action on [itemId] is on its way.
  bool isBusy(String itemId) => _busy.contains(itemId);

  /// Opens the queue with [token]: reads it, and keeps the token only if
  /// the backend accepts it.
  Future<void> unlock(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) return;
    _token = trimmed;
    await refresh();
  }

  /// Makes a code that opens a pass of [kind] (D103), as [passCode].
  Future<void> makePassCode(PassKind kind) async {
    final token = _token;
    if (token == null || _makingPassCode) return;
    _makingPassCode = true;
    _passCode = null;
    _passCodeFailure = null;
    _notify();
    final result = await _client.makePassCode(token, kind);
    _makingPassCode = false;
    if (_disposed || _token != token) return;
    switch (result) {
      case ModerationDone(:final value):
        _passCode = value;
      case ModerationFailed(:final reason) when _refusesToken(reason):
        _refuse(reason);
      case ModerationFailed(:final reason):
        _passCodeFailure = reason;
    }
    _notify();
  }

  /// Drops the token and everything read with it.
  void lock() {
    _token = null;
    _passCode = null;
    _passCodeFailure = null;
    _queue = null;
    _log = null;
    _trusted = null;
    _trustFailure = null;
    _failure = null;
    _actionFailure = null;
    _logFailure = null;
    _phase = ModerationPhase.locked;
    _notify();
  }

  /// Reads the queue again.
  Future<void> refresh() async {
    final token = _token;
    if (token == null) return;
    _phase = ModerationPhase.loading;
    _failure = null;
    _notify();
    final result = await _client.queue(token);
    if (_disposed || _token != token) return;
    switch (result) {
      case ModerationDone(:final value):
        _queue = value;
        _phase = ModerationPhase.ready;
      case ModerationFailed(:final reason) when _refusesToken(reason):
        _refuse(reason);
      case ModerationFailed(:final reason):
        _failure = reason;
        _phase = ModerationPhase.failed;
    }
    _notify();
  }

  /// Applies [action] to [item], with [note] for the log; on success the
  /// item leaves the queue (or, for an edit, shows its new words). True
  /// when the backend took the action.
  Future<bool> review(
    ModerationItem item,
    ReviewAction action, {
    String? note,
    Map<String, Object?>? content,
  }) async {
    final token = _token;
    if (token == null || _busy.contains(item.id)) return false;
    _busy.add(item.id);
    _actionFailure = null;
    _notify();
    final result = await _client.review(
      token,
      item.id,
      action,
      note: note,
      content: content,
    );
    if (_disposed) return false;
    _busy.remove(item.id);
    final bool done;
    switch (result) {
      case ModerationDone(:final value):
        _replace(item.id, value);
        done = true;
        if (action == ReviewAction.approve) _onMapChanged?.call();
      case ModerationFailed(:final reason) when _refusesToken(reason):
        _refuse(reason);
        done = false;
      case ModerationFailed(:final reason):
        _actionFailure = reason;
        done = false;
    }
    // The log is out of date after any action.
    _log = null;
    _notify();
    return done;
  }

  /// Reads the log, newest first.
  Future<void> loadLog() async {
    final token = _token;
    if (token == null) return;
    _logFailure = null;
    _notify();
    final result = await _client.log(token);
    if (_disposed || _token != token) return;
    switch (result) {
      case ModerationDone(:final value):
        _log = value;
      case ModerationFailed(:final reason) when _refusesToken(reason):
        _refuse(reason);
      case ModerationFailed(:final reason):
        _logFailure = reason;
    }
    _notify();
  }

  /// Marks (or, with [trusted] false, un-marks) the account that sent
  /// [item] trusted (D62): its suggestions and menu replacements then skip
  /// the queue. Reads the queue and the trusted accounts again after. True
  /// when the backend took it.
  Future<bool> setAuthorTrust(
    ModerationItem item, {
    required bool trusted,
  }) async {
    final token = _token;
    if (token == null || _busy.contains(item.id)) return false;
    _busy.add(item.id);
    _trustFailure = null;
    _notify();
    final result = await _client.setAuthorTrust(
      token,
      item.id,
      trusted: trusted,
    );
    if (_disposed) return false;
    _busy.remove(item.id);
    return await _afterTrust(result);
  }

  /// Un-marks the trusted [account] (D62). True when the backend took it.
  Future<bool> untrust(TrustedAccount account) async {
    final token = _token;
    if (token == null) return false;
    _trustFailure = null;
    _notify();
    final result = await _client.untrust(token, account.handle);
    if (_disposed) return false;
    return await _afterTrust(result);
  }

  /// Reads the trusted accounts (D62).
  Future<void> loadTrusted() async {
    final token = _token;
    if (token == null) return;
    _trustFailure = null;
    _notify();
    final result = await _client.trustedAccounts(token);
    if (_disposed || _token != token) return;
    switch (result) {
      case ModerationDone(:final value):
        _trusted = value;
      case ModerationFailed(:final reason) when _refusesToken(reason):
        _refuse(reason);
      case ModerationFailed(:final reason):
        _trustFailure = reason;
    }
    _notify();
  }

  Future<bool> _afterTrust(ModerationResult<TrustedAccount> result) async {
    switch (result) {
      case ModerationDone():
        _log = null;
        await refresh();
        await loadTrusted();
        return true;
      case ModerationFailed(:final reason) when _refusesToken(reason):
        _refuse(reason);
        _notify();
        return false;
      case ModerationFailed(:final reason):
        _trustFailure = reason;
        _notify();
        return false;
    }
  }

  /// Puts [updated] where the item [id] was, or takes it out of the queue
  /// when it no longer waits.
  void _replace(String id, ModerationItem updated) {
    final queue = _queue;
    if (queue == null) return;
    final waits = updated.status == ContributionStatus.pending;
    final items = <ModerationItem>[
      for (final item in queue.items)
        if (item.id != id) item else if (waits) updated,
    ];
    _queue = ModerationQueue(
      items: List<ModerationItem>.unmodifiable(items),
      more: queue.more,
      reviewHours: queue.reviewHours,
    );
  }

  /// Locks the queue again because the backend refused the token for
  /// [reason], which the token form then shows.
  void _refuse(ModerationFailureReason reason) {
    _token = null;
    _passCode = null;
    _passCodeFailure = null;
    _queue = null;
    _log = null;
    _trusted = null;
    _actionFailure = null;
    _logFailure = null;
    _busy.clear();
    _phase = ModerationPhase.locked;
    _failure = reason;
  }

  static bool _refusesToken(ModerationFailureReason reason) =>
      reason == ModerationFailureReason.tokenRejected ||
      reason == ModerationFailureReason.tooManyAttempts;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _token = null;
    super.dispose();
  }
}
