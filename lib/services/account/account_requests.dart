import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/app_check_token_provider.dart';
import 'package:ketoclub/services/account/auth_service.dart';

/// What the backend answered to a request of the signed-in person's own.
sealed class AccountAnswer {
  const new();
}

/// The backend did it.
final class AccountAnswered extends AccountAnswer {
  /// An answer whose body holds [json].
  const new(this.json);

  /// The body as JSON, or null for one that is empty or no JSON.
  final Object? json;
}

/// It did not happen, for [reason].
final class AccountRefused extends AccountAnswer {
  /// A failure for [reason].
  const new(this.reason);

  /// Why.
  final AccountFailureReason reason;
}

/// Sends the signed-in person's own requests to Komeet's backend
/// (architecture.md D50, D104): the profile's, the
/// pass's and the synced history's.
///
/// Each carries a fresh Firebase ID token from [AuthService.idToken] as
/// `Bearer`, and is sent only while someone is signed in. With `proveApp` it
/// also carries the build's App Check token as [appCheckHeader], when there
/// is one. Never throws.
///
/// Failure mapping:
///
/// - [baseUrl] null: [AccountFailureReason.notConfigured], no I/O.
/// - No token: [AccountFailureReason.signedOut] when nobody is signed in,
///   [AccountFailureReason.notConfigured] with no sign-in configuration,
///   [AccountFailureReason.backendUnreachable] when Firebase could not be
///   reached, [AccountFailureReason.badResponse] otherwise. Nothing is
///   sent.
/// - A thrown `ClientException` or the like:
///   [AccountFailureReason.backendUnreachable]; a timeout:
///   [AccountFailureReason.timeout].
/// - `401 appCheckRequired`: [AccountFailureReason.appNotVerified], and
///   the person stays signed in. Any other `401`:
///   [AccountFailureReason.signedOut]. `429`:
///   [AccountFailureReason.rateLimited]. `404` (the routes switched off)
///   and `503 notConfigured`: [AccountFailureReason.serverNotConfigured].
///   `503 identityUnavailable` or `appCheckUnavailable`:
///   [AccountFailureReason.identityUnavailable].
///   `403 passRequired`, `409 otherAccount` and `413 historyFull`: the
///   history's own reasons (D104).
///   A code that opened no pass: the reason the backend names (D105).
///   `422` naming a nickname problem: that problem. Anything else, or a
///   body of another shape: [AccountFailureReason.badResponse].
final class AccountRequests {
  /// Requests through [client] to [baseUrl] (null: no backend), with tokens
  /// from [authService] and [appCheck], each read per request.
  new({
    required http.Client client,
    required this.baseUrl,
    required AuthService authService,
    required AppCheckTokenProvider appCheck,
    required this.timeout,
  })
    // The fields are private and the parameters are not.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _appCheck = appCheck,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _authService = authService;

  /// Komeet's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long one request waits.
  final Duration timeout;

  final http.Client _client;
  final AuthService _authService;
  final AppCheckTokenProvider _appCheck;

  /// Whether this build has a backend.
  bool get isConfigured => baseUrl != null;

  /// Sends [method] to [route], with [body] as JSON.
  Future<AccountAnswer> send(
    String method,
    String route, {
    Map<String, Object?>? body,
    bool proveApp = false,
  }) async {
    final base = baseUrl;
    if (base == null) {
      return const AccountRefused(AccountFailureReason.notConfigured);
    }
    final String bearer;
    switch (await _authService.idToken()) {
      case NoIdToken(:final reason):
        return AccountRefused(switch (reason) {
          AuthFailureReason.signedOut => AccountFailureReason.signedOut,
          AuthFailureReason.notConfigured => AccountFailureReason.notConfigured,
          AuthFailureReason.network => AccountFailureReason.backendUnreachable,
          AuthFailureReason.cancelled ||
          AuthFailureReason.rejected ||
          AuthFailureReason.unsupported ||
          AuthFailureReason.popupBlocked ||
          AuthFailureReason.failed => AccountFailureReason.badResponse,
        });
      case IdToken(:final value):
        bearer = value;
    }
    final appCheckToken = proveApp ? await _appCheck.token() : null;
    final request = http.Request(method, _uri(base, route))
      ..headers.addAll(<String, String>{
        'Accept': 'application/json',
        'Authorization': 'Bearer $bearer',
        appCheckHeader: ?appCheckToken,
      });
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..bodyBytes = utf8.encode(jsonEncode(body));
    }
    try {
      final streamed = await _client.send(request).timeout(timeout);
      final response = await http.Response.fromStream(streamed)
          .timeout(timeout);
      return response.statusCode == 200 || response.statusCode == 204
          ? AccountAnswered(_decode(response.bodyBytes))
          : AccountRefused(_failure(response));
    } on TimeoutException {
      return const AccountRefused(AccountFailureReason.timeout);
    } on Exception {
      // http.ClientException and what IOClient lets through unwrapped;
      // `services/` may not import dart:io to name them.
      return const AccountRefused(AccountFailureReason.backendUnreachable);
    }
  }

  static AccountFailureReason _failure(http.Response response) {
    final decoded = _decode(response.bodyBytes);
    final reason = decoded is Map<String, Object?> ? decoded['reason'] : null;
    return switch ((response.statusCode, reason)) {
      (401, 'appCheckRequired') => AccountFailureReason.appNotVerified,
      (401, _) => AccountFailureReason.signedOut,
      (429, _) => AccountFailureReason.rateLimited,
      (404, 'passCodeUnknown') => AccountFailureReason.passCodeUnknown,
      (409, 'passCodeUsed') => AccountFailureReason.passCodeUsed,
      (410, 'passCodeEnded') => AccountFailureReason.passCodeEnded,
      (404, _) => AccountFailureReason.serverNotConfigured,
      (503, 'notConfigured') => AccountFailureReason.serverNotConfigured,
      (503, 'identityUnavailable') => AccountFailureReason.identityUnavailable,
      (503, 'appCheckUnavailable') => AccountFailureReason.identityUnavailable,
      (403, 'passRequired') => AccountFailureReason.passRequired,
      (409, 'otherAccount') => AccountFailureReason.otherAccount,
      (413, 'historyFull') => AccountFailureReason.historyFull,
      (422, 'nicknameTooShort') => AccountFailureReason.nicknameTooShort,
      (422, 'nicknameTooLong') => AccountFailureReason.nicknameTooLong,
      (422, 'nicknameCharacters') => AccountFailureReason.nicknameCharacters,
      (422, 'nicknameReserved') => AccountFailureReason.nicknameReserved,
      (422, 'nicknameRequired') => AccountFailureReason.nicknameRequired,
      _ => AccountFailureReason.badResponse,
    };
  }

  /// [body] as UTF-8 JSON, or null.
  static Object? _decode(List<int> body) {
    try {
      return jsonDecode(utf8.decode(body));
    } on FormatException {
      return null;
    }
  }

  /// [base] with the route appended, whether or not it ends with a slash.
  static Uri _uri(Uri base, String route) {
    final path = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(path: '$path$route');
  }
}
