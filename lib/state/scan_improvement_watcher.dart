import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/scan_improvement_client.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';

/// How often the menu screen asks how a scan's better reading is going
/// (issue #568). The server's better reader takes minutes a page on a
/// CPU (#561), so a quicker poll would only spend requests; a slower one
/// would leave the first reading up longer than it needs to be.
const Duration scanImprovementPollInterval = Duration(seconds: 20);

/// The longest the app follows a scan's better reading, counted from when
/// the scan was answered (issue #568). The server's longest job: Surya
/// reads a page in 200 to 490 s on 8 desktop cores (#561), and a scan holds
/// a few pages, so a reading not done in half an hour is not coming; the
/// first one stays and the line goes away.
const Duration scanImprovementLongestWait = Duration(minutes: 30);

/// Called with the better reading of a scan once it is done; answers
/// whether the menu on screen was replaced.
typedef ImprovedScanHandler = Future<bool> Function(
  Menu menu,
  MenuAnalysed analysis,
);

/// Follows the better reading the server is making of the scan on the menu
/// screen (issue #568), while that screen is open.
///
/// [watch] starts following the job the pages registry holds for a scan's
/// reference: it asks the [ScanImprovementClient] every [pollInterval],
/// and stops at a finished reading (better, or the first one kept), a
/// failed job, a job the server does not know (404), a check that can
/// never succeed (no backend, an answer it cannot read), or
/// [longestWait] after the scan was answered, read from the [Clock]. A
/// check that failed for a passing reason (unreachable, a timeout, the
/// rate limit, a server error) is tried again at the next interval.
///
/// Nothing is followed without the user's consent to analysis, read from
/// the [SettingsStore] before every check: the job id goes to the same
/// server the pages did. While a job is followed [improving] is true and
/// the menu screen shows one quiet line. A better reading is handed to the
/// [ImprovedScanHandler] (the menu controller, which puts it in place);
/// when that replaced the menu, [improved] turns true and the screen says
/// so once. Any other end changes nothing but [improving].
///
/// One timer at a time, armed only after the last check answered, so
/// checks never overlap. [dispose] cancels it: nothing outlives the
/// screen. Never throws.
final class ScanImprovementWatcher extends ChangeNotifier {
  /// Creates a watcher asking `client`, following the jobs
  /// `scannedPages` holds, under the consent `settingsStore` reads and the
  /// time `clock` reports.
  new({
    required this._client,
    required this._clock,
    required this._settingsStore,
    required this._scannedPages,
    this.pollInterval = scanImprovementPollInterval,
    this.longestWait = scanImprovementLongestWait,
  });

  /// How long between two checks.
  final Duration pollInterval;

  /// How long after the scan was answered the reading is followed.
  final Duration longestWait;

  final ScanImprovementClient _client;
  final Clock _clock;
  final SettingsStore _settingsStore;
  final ScannedPagesRegistry _scannedPages;

  Timer? _timer;
  bool _disposed = false;
  bool _watching = false;
  bool _improving = false;
  bool _improved = false;

  /// Whether a better reading of the open scan is being made and followed:
  /// the job is queued or running, as far as the last check knew.
  bool get improving => _improving;

  /// Whether the open menu was replaced by the better reading.
  bool get improved => _improved;

  /// Starts following the better reading of [ref]'s scan, handing it to
  /// [onImproved] when it is done.
  ///
  /// A no-op when the registry holds no job for [ref] (the scan's answer
  /// named none, or the app restarted), when the user withholds consent,
  /// when the job is older than [longestWait], and on a second call.
  Future<void> watch(
    VenueRef ref, {
    required ImprovedScanHandler onImproved,
  }) async {
    if (_disposed || _watching) return;
    final pending = _scannedPages.improvementFor(ref);
    if (pending == null) return;
    _watching = true;
    if (_expired(pending)) {
      _scannedPages.removeImprovement(ref);
      return;
    }
    if (!await _consentGiven()) return;
    if (_disposed) return;
    _improving = true;
    notifyListeners();
    _schedule(ref, pending, onImproved);
  }

  bool _expired(PendingImprovement pending) =>
      _clock.now().difference(pending.since) >= longestWait;

  Future<bool> _consentGiven() async =>
      (await _settingsStore.read()).estimationConsentGiven;

  void _schedule(
    VenueRef ref,
    PendingImprovement pending,
    ImprovedScanHandler onImproved,
  ) {
    _timer = Timer(
      pollInterval,
      () => unawaited(_check(ref, pending, onImproved)),
    );
  }

  Future<void> _check(
    VenueRef ref,
    PendingImprovement pending,
    ImprovedScanHandler onImproved,
  ) async {
    if (_disposed) return;
    if (!await _consentGiven()) {
      // Consent withdrawn in Settings: nothing more is sent. The job stays
      // in the registry, so a later visit with consent can follow it.
      _stop();
      return;
    }
    if (_disposed) return;
    final status = await _client.check(pending.id);
    if (_disposed) return;
    switch (status) {
      case ScanImprovementPending():
      case ScanImprovementCheckFailed(
        reason: ScanImprovementCheckFailure.backendUnreachable ||
            ScanImprovementCheckFailure.timeout ||
            ScanImprovementCheckFailure.rateLimited ||
            ScanImprovementCheckFailure.serverError,
      ):
        if (_expired(pending)) {
          _finish(ref);
        } else {
          _schedule(ref, pending, onImproved);
        }
      case ScanImprovementCheckFailed(
        reason: ScanImprovementCheckFailure.notConfigured ||
            ScanImprovementCheckFailure.badResponse,
      ):
      case ScanImprovementKeptFirst():
      case ScanImprovementJobFailed():
      case ScanImprovementUnknown():
        _finish(ref);
      case ScanImprovementImproved(:final menu, :final analysis):
        // The pages were read once; they belong to the better reading now.
        _scannedPages.move(ref, menu.venueRef);
        final replaced = await onImproved(menu, analysis);
        if (_disposed) return;
        _improved = replaced;
        _finish(ref);
    }
  }

  /// Stops following the job for good: it is over, one way or another.
  void _finish(VenueRef ref) {
    _scannedPages.removeImprovement(ref);
    _stop();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _improving = false;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
