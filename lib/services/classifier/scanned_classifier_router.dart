/// The scan path's router: the consent rule the text router applies, in
/// front of Komeet's server's page reader, with no rules fallback behind it
/// (architecture.md §6.2, D33; issue #89).
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/platform/connectivity.dart';

/// Decides, per scan, whether Komeet's server may be asked to read it
/// at all (architecture.md §6.2).
///
/// In order, as `RoutingMenuClassifier` does:
///
/// 1. **No consent.** When the user has not allowed analysis,
///    [MenuAnalysisFailureReason.consentWithheld] — [_reader] is not
///    consulted, so no page leaves the device.
/// 2. **The reader**, whose result — a read, or a failure named by a
///    [MenuAnalysisFailureReason], [MenuAnalysisFailureReason.noDishesFound]
///    for a read with no dish — is returned as it is. Only a request that
///    got no answer from a device that looks offline is named
///    [MenuAnalysisFailureReason.offline] instead (issue #845).
///
/// Unlike the text router there is no rules fallback: the heuristic needs
/// dish text, and a photograph has none until the server reads it. Every
/// failure therefore reaches the caller as a [ScannedMenuFailed], whose
/// copy `failure_copy.dart` already has.
@immutable
final class RoutingScannedMenuClassifier implements ScannedMenuClassifier {
  /// Creates a router in front of `reader` that asks `connectivity` only
  /// after a request got no answer.
  const new({required this._reader, required this._connectivity});

  final ScannedMenuClassifier _reader;
  final Connectivity _connectivity;

  @override
  Future<ScannedMenuResult> classify(
    ScannedMenu scan, {
    required ClassificationOptions options,
  }) async {
    if (!options.estimationConsentGiven) {
      // Rule 1 (§6.2, §11): the pages may not leave the device.
      return const ScannedMenuFailed(
        reason: MenuAnalysisFailureReason.consentWithheld,
      );
    }
    final result = await _reader.classify(scan, options: options);
    if (result case ScannedMenuFailed(:final reason)
        when isNoAnswer(reason) && !await _connectivity.isOnline()) {
      return const ScannedMenuFailed(reason: MenuAnalysisFailureReason.offline);
    }
    return result;
  }
}
