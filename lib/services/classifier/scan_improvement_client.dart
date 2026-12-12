/// The client that asks KetoClub's backend how the better reading of a
/// scan is going, `GET /v1/scan/improvements/{id}` (issue #568).
///
/// The server answers a photographed scan at once with its quick reader
/// and, when it can, queues a slower, better reading of the same pages in
/// the background; the `POST /v1/scan` answer then carries a
/// `ScanImprovementTicket`. This file is the one that names the status
/// route, as the network-boundary test in
/// `test/architecture/import_rules_test.dart` requires.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/backend_menu_classifier.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';

/// Why a [ScanImprovementClient.check] learned nothing about the job
/// (issue #568). Each is distinct; none of them is shown to the user, who
/// is never told that a better reading failed.
enum ScanImprovementCheckFailure {
  /// This build has no backend: nothing was sent.
  notConfigured,

  /// The request could not be sent or its answer read: no route to the
  /// server, a DNS or TLS failure, a socket closed mid-body.
  backendUnreachable,

  /// The server did not answer within the client's timeout.
  timeout,

  /// The server refused the request for its rate limit (429).
  rateLimited,

  /// The server answered with an error status other than 404 or 429.
  serverError,

  /// The server answered 200 with a body this client cannot read or
  /// trust: an unknown state, or a finished job whose menu or analysis
  /// cannot be read, or whose verdicts name dishes its menu does not have.
  badResponse,
}

/// What one [ScanImprovementClient.check] learned (issue #568).
///
/// Sealed, so a caller's `switch` must handle every outcome.
@immutable
sealed class ScanImprovementStatus {
  /// Lets the outcomes be `const`.
  const new();
}

/// The job is waiting for the reader ([running] false) or being read
/// ([running] true), [pagesDone] of [pagesTotal] pages so far.
final class ScanImprovementPending extends ScanImprovementStatus {
  /// Creates a pending status.
  const new({
    required this.running,
    required this.pagesDone,
    required this.pagesTotal,
  });

  /// Whether the reader has started on the pages (`running`), rather
  /// than the job still waiting its turn (`queued`).
  final bool running;

  /// How many pages the better reader has finished.
  final int pagesDone;

  /// How many pages the job holds.
  final int pagesTotal;

  @override
  bool operator ==(Object other) =>
      other is ScanImprovementPending &&
      other.running == running &&
      other.pagesDone == pagesDone &&
      other.pagesTotal == pagesTotal;

  @override
  int get hashCode => Object.hash(running, pagesDone, pagesTotal);

  @override
  String toString() =>
      'ScanImprovementPending(${running ? 'running' : 'queued'}, '
      '$pagesDone/$pagesTotal)';
}

/// The better reading is done and differs from the first: [menu] and
/// [analysis], in exactly the shape a `POST /v1/scan` answer carries them.
final class ScanImprovementImproved extends ScanImprovementStatus {
  /// Creates a finished, better reading.
  const new({required this.menu, required this.analysis});

  /// The dishes the better reader transcribed, addressed to
  /// [MenuSource.scan] by their own content fingerprint; or, for a job
  /// judging the dishes past the server's limit (D38), the same menu that
  /// was classified, under its own reference.
  final Menu menu;

  /// The verdicts for [menu]'s dishes.
  final MenuAnalysed analysis;

  @override
  bool operator ==(Object other) =>
      other is ScanImprovementImproved &&
      other.menu == menu &&
      other.analysis == analysis;

  @override
  int get hashCode => Object.hash(menu, analysis);

  @override
  String toString() => 'ScanImprovementImproved(${menu.venueRef.cacheKey})';
}

/// The better reading is done, and the server kept the first one: it was
/// no better (`keptFirst`).
final class ScanImprovementKeptFirst extends ScanImprovementStatus {
  /// Creates the status.
  const new();

  @override
  bool operator ==(Object other) => other is ScanImprovementKeptFirst;

  @override
  int get hashCode => (ScanImprovementKeptFirst).hashCode;

  @override
  String toString() => 'ScanImprovementKeptFirst()';
}

/// The server's better reader failed on the pages (`failed`).
final class ScanImprovementJobFailed extends ScanImprovementStatus {
  /// Creates the status.
  const new();

  @override
  bool operator ==(Object other) => other is ScanImprovementJobFailed;

  @override
  int get hashCode => (ScanImprovementJobFailed).hashCode;

  @override
  String toString() => 'ScanImprovementJobFailed()';
}

/// The server does not know the job (404): its id is wrong, or the job
/// has expired.
final class ScanImprovementUnknown extends ScanImprovementStatus {
  /// Creates the status.
  const new();

  @override
  bool operator ==(Object other) => other is ScanImprovementUnknown;

  @override
  int get hashCode => (ScanImprovementUnknown).hashCode;

  @override
  String toString() => 'ScanImprovementUnknown()';
}

/// Nothing was learned this time, for [reason]; asking again later may.
final class ScanImprovementCheckFailed extends ScanImprovementStatus {
  /// Creates a failed check for [reason].
  const new({required this.reason});

  /// Why nothing was learned.
  final ScanImprovementCheckFailure reason;

  @override
  bool operator ==(Object other) =>
      other is ScanImprovementCheckFailed && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'ScanImprovementCheckFailed($reason)';
}

/// Asks how the better reading of a scan is going (issue #568).
abstract interface class ScanImprovementClient {
  /// The status of the job named [id] (a `ScanImprovementTicket.id`).
  ///
  /// One request per call, never retried here: the caller decides when to
  /// ask again. Never throws.
  Future<ScanImprovementStatus> check(String id);
}

/// A [ScanImprovementClient] that sends nothing: every check is
/// [ScanImprovementCheckFailure.notConfigured], without I/O. The default
/// for a dependency set that has no backend, and for tests that never
/// scan.
final class NoScanImprovementClient implements ScanImprovementClient {
  /// Creates the client; it holds no state.
  const new();

  @override
  Future<ScanImprovementStatus> check(String id) async =>
      const ScanImprovementCheckFailed(
        reason: ScanImprovementCheckFailure.notConfigured,
      );
}

/// [ScanImprovementClient] backed by KetoClub's backend: one
/// `GET /v1/scan/improvements/{id}` per [check] (issue #568).
///
/// The request carries the anonymous install id as
/// [backendInstallIdHeader], exactly as `POST /v1/scan` does, and never a
/// key or an `Authorization` header. It sends no page and no dish: only
/// the job's opaque id, in the path.
///
/// The answer is `{"state": "queued" | "running" | "done" | "failed",
/// "pagesDone": n, "pagesTotal": n}`; a `done` answer also carries
/// `keptFirst` and, when that is false, `result`, a menu and its analysis
/// in the shape `POST /v1/scan` answers with. A result is checked as the
/// scan classifier checks a read: every verdict must name one of its
/// menu's dishes, else the answer is
/// [ScanImprovementCheckFailure.badResponse]. Its menu may be of any
/// source: the same route answers the job judging a long menu's dishes
/// past the server's limit (D38), and the menu controller checks a result
/// against the menu it shows before using it. A 404 is
/// [ScanImprovementUnknown].
@immutable
final class BackendScanImprovementClient implements ScanImprovementClient {
  /// Creates a client asking [baseUrl] through `client`, identifying the
  /// install with `installIdStore`'s id.
  ///
  /// A null [baseUrl] means this build has no backend: every [check] is
  /// then [ScanImprovementCheckFailure.notConfigured] without any I/O,
  /// not even reading the install id.
  const new({
    required this._client,
    required this.baseUrl,
    required this._installIdStore,
    this.timeout = defaultTimeout,
  });

  /// The route this client asks, followed by `/{id}`.
  static const String path = '/v1/scan/improvements';

  /// How long one check is given. A status answer is small and quick to
  /// make; a done one carries a menu, still far under this.
  static const Duration defaultTimeout = Duration(seconds: 15);

  /// KetoClub's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long the single HTTP request is given before it is abandoned.
  final Duration timeout;

  final http.Client _client;
  final InstallIdStore _installIdStore;

  @override
  Future<ScanImprovementStatus> check(String id) async {
    final baseUrl = this.baseUrl;
    if (baseUrl == null) {
      return const ScanImprovementCheckFailed(
        reason: ScanImprovementCheckFailure.notConfigured,
      );
    }
    final http.Response response;
    try {
      final installId = await _installIdStore.id();
      response = await _client
          .get(
            backendRouteUri(baseUrl, '$path/${Uri.encodeComponent(id)}'),
            headers: <String, String>{backendInstallIdHeader: installId},
          )
          .timeout(timeout);
    } on TimeoutException {
      return const ScanImprovementCheckFailed(
        reason: ScanImprovementCheckFailure.timeout,
      );
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped
      // (issue #278), as the scan classifier reads them.
      return const ScanImprovementCheckFailed(
        reason: ScanImprovementCheckFailure.backendUnreachable,
      );
    }
    return _statusOf(response);
  }

  /// What [response] says about the job.
  static ScanImprovementStatus _statusOf(http.Response response) {
    final statusCode = response.statusCode;
    if (statusCode == 404) return const ScanImprovementUnknown();
    if (statusCode == 429) {
      return const ScanImprovementCheckFailed(
        reason: ScanImprovementCheckFailure.rateLimited,
      );
    }
    if (statusCode < 200 || statusCode >= 300) {
      return const ScanImprovementCheckFailed(
        reason: ScanImprovementCheckFailure.serverError,
      );
    }
    return _statusFrom(decodeBackendBody(response)) ??
        const ScanImprovementCheckFailed(
          reason: ScanImprovementCheckFailure.badResponse,
        );
  }

  /// The status a success body holds, or null when it holds none this
  /// client can read and trust.
  static ScanImprovementStatus? _statusFrom(Object? decoded) {
    if (decoded is! Map<String, Object?>) return null;
    switch (decoded['state']) {
      case 'queued':
      case 'running':
        final done = decoded['pagesDone'];
        final total = decoded['pagesTotal'];
        return ScanImprovementPending(
          running: decoded['state'] == 'running',
          pagesDone: done is int ? done : 0,
          pagesTotal: total is int ? total : 0,
        );
      case 'failed':
        return const ScanImprovementJobFailed();
      case 'done':
        final keptFirst = decoded['keptFirst'];
        if (keptFirst == true) return const ScanImprovementKeptFirst();
        if (keptFirst != false) return null;
        return _improvedFrom(decoded['result']);
      default:
        return null;
    }
  }

  /// The better reading a `done` answer's `result` holds, or null when it
  /// holds no menu and analysis this client can trust.
  static ScanImprovementImproved? _improvedFrom(Object? result) {
    if (result is! Map<String, Object?>) return null;
    final rawMenu = result['menu'];
    final rawAnalysis = result['analysis'];
    if (rawMenu is! Map<String, Object?>) return null;
    if (rawAnalysis is! Map<String, Object?>) return null;
    final menu = Menu.tryFrom(rawMenu);
    final analysis = MenuAnalysed.tryFrom(rawAnalysis);
    if (menu == null || analysis == null) return null;
    final ids = <String>{for (final dish in menu.allDishes) dish.id};
    if (!analysis.dishes.every((dish) => ids.contains(dish.dishId))) {
      return null;
    }
    return ScanImprovementImproved(menu: menu, analysis: analysis);
  }
}
