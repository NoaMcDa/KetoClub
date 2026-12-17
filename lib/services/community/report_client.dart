import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/app_check_token_provider.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';

/// Sends a diner's report of something on the map to KetoClub's review
/// queue (issue #660): a restaurant that is wrong, closed, offensive or
/// spam, or a contribution that is.
///
/// No account is needed: a report carries the install id, which the
/// backend spends on its rate limit and drops, never who sent it. A
/// signed-in diner's report of a contribution also carries their Firebase
/// ID token, only so the backend can tell whether the owner trusts the
/// reporter: a trusted reporter's report hides the contribution at once,
/// anyone else's leaves it shown until the owner decides (architecture.md
/// D63). The backend keeps no record of who reported. Interface
/// only: `di.dart` picks the implementation. Never throws.
abstract interface class ReportClient {
  /// Whether this build can send a report at all. False: every call is
  /// [ReportFailureReason.notConfigured] with no I/O, and the app hides
  /// its report actions.
  bool get isConfigured;

  /// Reports the restaurant [restaurant] for [reason]: one request.
  Future<ReportResult> reportRestaurant(
    VenueRef restaurant,
    ReportReason reason,
  );

  /// Reports the contribution [contributionId] for [reason]: one request.
  Future<ReportResult> reportContribution(
    String contributionId,
    ReportReason reason,
  );
}

/// Why a report was not received. Every reason has its own copy.
enum ReportFailureReason {
  /// This build has no backend; nothing was sent.
  notConfigured,

  /// The backend could not be reached.
  backendUnreachable,

  /// The backend did not answer in time.
  timeout,

  /// Too many reports from this device for now.
  rateLimited,

  /// What was reported is no longer there (or no longer shown).
  notFound,

  /// The backend could not tell this is KetoClub's own app (App Check,
  /// architecture.md D52).
  appNotVerified,

  /// The backend answered in a way the app could not read.
  badResponse,
}

/// What sending a report came to.
@immutable
sealed class ReportResult {
  /// Const constructor so subclasses can be const.
  const new();
}

/// The backend received the report; it waits in the queue.
@immutable
final class ReportSent extends ReportResult {
  /// The answer.
  const new();
}

/// The report was not received, for [reason].
@immutable
final class ReportFailed extends ReportResult {
  /// The answer naming [reason].
  const new(this.reason);

  /// Why.
  final ReportFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is ReportFailed && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;
}

/// [ReportClient] over KetoClub's backend's report route.
///
/// Sends the install id and, when the build has one, an App Check token
/// (the route is a write, D52). A contribution's report also sends
/// `Authorization: Bearer <Firebase ID token>` while someone is signed in
/// (D63), asked of [AuthService.idToken] as the report is about to go;
/// with no one signed in, or no token to be had, it is sent without. A
/// restaurant's report never carries one.
///
/// Failure mapping: no [baseUrl]: [ReportFailureReason.notConfigured]; a
/// thrown exception: [ReportFailureReason.backendUnreachable]; a timeout:
/// [ReportFailureReason.timeout]; `429`: [ReportFailureReason.rateLimited];
/// `404` naming `restaurantNotFound` or `contributionNotFound`:
/// [ReportFailureReason.notFound], any other `404` (a backend without the
/// route): [ReportFailureReason.backendUnreachable]; `401 appCheckRequired`
/// or `503 appCheckUnavailable`: [ReportFailureReason.appNotVerified];
/// anything else: [ReportFailureReason.badResponse].
final class BackendReportClient implements ReportClient {
  /// A client sending through [client] to [baseUrl] (null: no backend),
  /// with the install id from [installIdStore] and a token from
  /// [appCheck], both read per request.
  new({
    required http.Client client,
    required this.baseUrl,
    required InstallIdStore installIdStore,
    AppCheckTokenProvider appCheck = const NoAppCheckTokenProvider(),
    AuthService authService = const UnavailableAuthService(),
    this.timeout = const Duration(seconds: 15),
  })
    // The fields are private and the parameters are not.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _installIdStore = installIdStore,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _appCheck = appCheck,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _authService = authService;

  /// KetoClub's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long one request waits.
  final Duration timeout;

  final http.Client _client;
  final InstallIdStore _installIdStore;
  final AppCheckTokenProvider _appCheck;
  final AuthService _authService;

  /// The route's path, named once.
  static const String _route = '/v1/reports';

  @override
  bool get isConfigured => baseUrl != null;

  @override
  Future<ReportResult> reportRestaurant(
    VenueRef restaurant,
    ReportReason reason,
  ) => _send(<String, Object?>{
    'restaurant': <String, Object?>{
      'source': restaurant.source.name,
      'platform_id': restaurant.platformId,
    },
    'reason': reason.name,
  });

  @override
  Future<ReportResult> reportContribution(
    String contributionId,
    ReportReason reason,
  ) => _send(<String, Object?>{
    'contribution_id': contributionId,
    'reason': reason.name,
  }, withAccount: true);

  Future<ReportResult> _send(
    Map<String, Object?> body, {
    bool withAccount = false,
  }) async {
    final base = baseUrl;
    if (base == null) {
      return const ReportFailed(ReportFailureReason.notConfigured);
    }
    // D63: only to say who the owner trusts; no token is no account.
    final bearer = withAccount
        ? switch (await _authService.idToken()) {
            IdToken(:final value) => value,
            NoIdToken() => null,
          }
        : null;
    final installId = await _installIdStore.id();
    final appCheckToken = await _appCheck.token();
    final http.Response response;
    try {
      response = await _client
          .post(
            _uri(base),
            headers: <String, String>{
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              installIdHeader: installId,
              appCheckHeader: ?appCheckToken,
              if (bearer != null) 'Authorization': 'Bearer $bearer',
            },
            body: utf8.encode(jsonEncode(body)),
          )
          .timeout(timeout);
    } on TimeoutException {
      return const ReportFailed(ReportFailureReason.timeout);
    } on Exception {
      // http.ClientException and what IOClient lets through unwrapped;
      // `services/` may not import dart:io to name them.
      return const ReportFailed(ReportFailureReason.backendUnreachable);
    }
    if (response.statusCode == 202 || response.statusCode == 200) {
      return const ReportSent();
    }
    return ReportFailed(_failure(response));
  }

  static ReportFailureReason _failure(http.Response response) {
    final reason = _errorReason(response);
    return switch ((response.statusCode, reason)) {
      (429, _) => ReportFailureReason.rateLimited,
      (404, 'restaurantNotFound') => ReportFailureReason.notFound,
      (404, 'contributionNotFound') => ReportFailureReason.notFound,
      (404, _) => ReportFailureReason.backendUnreachable,
      (401, 'appCheckRequired') => ReportFailureReason.appNotVerified,
      (503, 'appCheckUnavailable') => ReportFailureReason.appNotVerified,
      _ => ReportFailureReason.badResponse,
    };
  }

  /// The `reason` of the backend's `{reason, status_code}` body, or null.
  static String? _errorReason(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, Object?>) return null;
      final reason = decoded['reason'];
      return reason is String ? reason : null;
    } on FormatException {
      return null;
    }
  }

  /// [base] with the route appended, whether or not it ends with a slash.
  static Uri _uri(Uri base) {
    final path = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(path: '$path$_route');
  }
}

/// The [ReportClient] of a build with no backend: sends nothing.
final class NoReportClient implements ReportClient {
  /// The client that is never configured.
  const new();

  @override
  bool get isConfigured => false;

  @override
  Future<ReportResult> reportRestaurant(
    VenueRef restaurant,
    ReportReason reason,
  ) async => const ReportFailed(ReportFailureReason.notConfigured);

  @override
  Future<ReportResult> reportContribution(
    String contributionId,
    ReportReason reason,
  ) async => const ReportFailed(ReportFailureReason.notConfigured);
}
