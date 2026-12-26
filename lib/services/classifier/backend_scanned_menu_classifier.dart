/// The scanned-menu classifier that sends a scan's pages to Komeet's
/// backend, `POST /v1/scan`, and reads back the menu and its analysis
/// (architecture.md D15, D25, `backend_plan.md` §3.3; issue #328).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/backend_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/utils/constants.dart';

/// [ScannedMenuClassifier] backed by Komeet's backend (architecture.md
/// D25, `backend_plan.md` §3.3): every page of one scan, base64-encoded,
/// in one `POST /v1/scan`, answered with the transcribed menu and its
/// analysis.
///
/// **One request for the whole scan** (D6), no retries, and no
/// pre-check: the call is the probe. Any exception sending or reading —
/// a socket or DNS failure, a TLS handshake failure, a socket closed
/// mid-body (issue #278) — is
/// [MenuAnalysisFailureReason.backendUnreachable]; exceeding [timeout] is
/// [MenuAnalysisFailureReason.timeout]; an error response is mapped
/// exactly as `BackendMenuClassifier` maps one
/// ([backendFailureReasonFrom]), so a backend without `/v1/scan` (404),
/// or one refusing the request (400), lets the device read the pages
/// instead (issue #471) — today nothing on the device does (D32) — and a
/// scan too large for the server (413) is
/// [MenuAnalysisFailureReason.tooLarge], which the Scan tab names as such
/// (D35). The Scan tab keeps every page under `maxScanPageBytes`, so a 413
/// means the app and the server disagree about the limit.
/// The server reads the pages with no tokens (D33, #506): a PDF's text
/// layer, else Tesseract, and classifies the read menu as it classifies a
/// pasted one (Keton, else its rule engine stamped with the reason), so a
/// 200 may carry either engine. A server with no Tesseract answers a scan
/// of photographs 503 `notConfigured`, which the Scan tab shows as "not
/// available yet". There is no rules fallback here: the device has no
/// reader.
///
/// **Pages leave the device only here.** Each page is sent as
/// `{mimeType, data}` with `data` the page's bytes in base64; nothing of
/// them is logged, cached or kept. The request carries
/// nothing about the person or the install, and never an `Authorization`
/// header. Calling the route is the consent (`backend_plan.md` §3.3), so
/// this class must sit behind a router that asks for consent first, as
/// `RoutingScannedMenuClassifier` does.
///
/// **A company that copies the photographs is named in the request**
/// (architecture.md D107): `provider` holds what [photosProvider] answers, the
/// company the person said photographs may go to. The server passes a
/// photograph on only when that is the company its own model belongs to, so a
/// request that names nobody keeps every page on Komeet's server.
///
/// A 200 may also name, in `tooSmallPages`, the pages whose photograph
/// was too small to read well (issue #565); they become
/// [ScannedMenuRead.tooSmallPages]; and in `unreadPages`, the pages
/// nothing was read from, which become [ScannedMenuRead.unreadPages]; and
/// in `doubtfulPages`, the pages a dish may be missing from (D106).
/// Older servers send none of these. A scan with no dish may say why
/// (issue #588): 422 `tooSmall`, `noText` or `noDishesFound` with
/// `notAMenu` (D111) become [MenuAnalysisFailureReason.noDishesFound] with a
/// [ScanReadProblem].
///
/// A read is checked before it is returned: its menu must be addressed
/// to [MenuSource.scan] and every verdict must name a dish of that menu,
/// the two promises [ScannedMenuRead] makes; a reply that breaks either is
/// [MenuAnalysisFailureReason.badResponse].
///
/// Announces no engine through [ClassificationOptions.onEngineStarted]:
/// the server's reader and Keton answer together, and the progress line
/// keeps its neutral wording while they work. Never throws.
@immutable
final class BackendScannedMenuClassifier implements ScannedMenuClassifier {
  /// Creates a classifier that posts to [baseUrl]'s `/v1/scan` through
  /// `client`.
  ///
  /// A null [baseUrl] means this build has no backend configured: every
  /// [classify] call then resolves to
  /// [MenuAnalysisFailureReason.notConfigured] without any I/O at all.
  const new({
    required this._client,
    required this.baseUrl,
    this.photosProvider,
    this.timeout = analysisRequestTimeout,
  });

  /// The route this classifier posts to.
  static const String path = '/v1/scan';

  /// Komeet's backend, or null when this build has none.
  final Uri? baseUrl;

  /// Answers, for each request, the company the person said may receive the
  /// photographs (D107), or null for none; null itself in a build whose
  /// photographs go to nobody. Must not throw.
  final Future<String?> Function()? photosProvider;

  /// How long the single HTTP request is given before it is abandoned.
  final Duration timeout;

  final http.Client _client;

  @override
  Future<ScannedMenuResult> classify(
    ScannedMenu scan, {
    required ClassificationOptions options,
  }) async {
    final baseUrl = this.baseUrl;
    if (baseUrl == null) {
      return const ScannedMenuFailed(
        reason: MenuAnalysisFailureReason.notConfigured,
      );
    }
    // Nothing to read: no request, and no call spent on an empty one.
    if (scan.pages.isEmpty) {
      return const ScannedMenuFailed(
        reason: MenuAnalysisFailureReason.noDishesFound,
      );
    }
    final company = await photosProvider?.call();
    final http.Response response;
    try {
      response = await _client
          .post(
            backendRouteUri(baseUrl, path),
            headers: <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(<String, Object?>{
              'pages': <Object?>[
                for (final page in scan.pages)
                  <String, Object?>{
                    'mimeType': page.mimeType,
                    'data': base64Encode(page.bytes),
                  },
              ],
              'options': backendOptionsJson(options),
              'provider': ?company,
            }),
          )
          .timeout(timeout);
    } on TimeoutException {
      return const ScannedMenuFailed(reason: MenuAnalysisFailureReason.timeout);
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped: a
      // TLS HandshakeException, a SocketException while the body is read
      // (issue #278).
      return const ScannedMenuFailed(
        reason: MenuAnalysisFailureReason.backendUnreachable,
      );
    }
    return _read(response, pageCount: scan.pages.length);
  }

  /// The read [response] carries, or the failure it names. [pageCount]
  /// bounds the page numbers `tooSmallPages` may name.
  static ScannedMenuResult _read(
    http.Response response, {
    required int pageCount,
  }) {
    final statusCode = response.statusCode;
    final decoded = decodeBackendBody(response);
    if (statusCode < 200 || statusCode >= 300) {
      return _noDishBecause(decoded, statusCode, pageCount) ??
          ScannedMenuFailed(
            reason: backendFailureReasonFrom(decoded, statusCode: statusCode),
          );
    }
    return _readFrom(decoded, pageCount: pageCount) ??
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.badResponse);
  }

  /// The scan's own 422s (issue #588): `tooSmall`, naming the pages in
  /// `tooSmallPages` and `unreadPages`, `noText`, and the `notAMenu` beside a
  /// `noDishesFound` (D111). Each is
  /// [MenuAnalysisFailureReason.noDishesFound] with its [ScanReadProblem],
  /// so everything that reads only the reason reads it as before. Null for
  /// any other answer, which [backendFailureReasonFrom] maps.
  static ScannedMenuFailed? _noDishBecause(
    Object? decoded,
    int statusCode,
    int pageCount,
  ) {
    if (statusCode != 422 || decoded is! Map<String, Object?>) return null;
    final problem = switch (decoded['reason']) {
      'tooSmall' => ScanReadProblem.tooSmall,
      'noText' => ScanReadProblem.noText,
      'noDishesFound' when decoded['notAMenu'] == true =>
        ScanReadProblem.notAMenu,
      _ => null,
    };
    if (problem == null) return null;
    return ScannedMenuFailed(
      reason: MenuAnalysisFailureReason.noDishesFound,
      problem: problem,
      tooSmallPages: scanPagesFrom(decoded['tooSmallPages'], pageCount),
      unreadPages: scanPagesFrom(decoded['unreadPages'], pageCount),
    );
  }

  /// The [ScannedMenuRead] a success body holds, or null when it holds no
  /// menu and analysis this client can read and trust.
  static ScannedMenuRead? _readFrom(Object? decoded, {required int pageCount}) {
    if (decoded is! Map<String, Object?>) return null;
    final rawMenu = decoded['menu'];
    final rawAnalysis = decoded['analysis'];
    if (rawMenu is! Map<String, Object?>) return null;
    if (rawAnalysis is! Map<String, Object?>) return null;
    final menu = Menu.tryFrom(rawMenu);
    final analysis = MenuAnalysed.tryFrom(rawAnalysis);
    if (menu == null || analysis == null) return null;
    if (menu.venueRef.source != MenuSource.scan) return null;
    final ids = <String>{for (final dish in menu.allDishes) dish.id};
    if (!analysis.dishes.every((dish) => ids.contains(dish.dishId))) {
      return null;
    }
    return ScannedMenuRead(
      menu: menu,
      analysis: analysis,
      tooSmallPages: scanPagesFrom(decoded['tooSmallPages'], pageCount),
      unreadPages: scanPagesFrom(decoded['unreadPages'], pageCount),
      doubtfulPages: scanPagesFrom(decoded['doubtfulPages'], pageCount),
      improvement: ScanImprovementTicket.tryFrom(decoded['improvement']),
    );
  }

  /// The pages a success body's optional `tooSmallPages`, `unreadPages` or
  /// `doubtfulPages` names (issue #565): the integers from 1 to [pageCount]
  /// in [raw], ascending and each once. The fields only advise, so an absent
  /// or malformed one, or an entry naming no page of this scan, is ignored
  /// rather than failing a read whose menu and analysis are sound.
  @visibleForTesting
  static List<int> scanPagesFrom(Object? raw, int pageCount) {
    if (raw is! List<Object?>) return const <int>[];
    final pages = <int>{
      for (final page in raw)
        if (page is int && page >= 1 && page <= pageCount) page,
    };
    return List<int>.unmodifiable(pages.toList()..sort());
  }
}
