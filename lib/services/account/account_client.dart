import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/app_check_token_provider.dart';
import 'package:ketoclub/services/account/auth_service.dart';

/// The signed-in contributor's own profile on Komeet's backend
/// (architecture.md D50): `GET`, `PUT` and `DELETE /v1/me`, and
/// `POST /v1/me/pass` (D105).
///
/// Every method answers a sealed result and never throws.
abstract interface class AccountClient {
  /// Whether this build has a backend to keep a profile on.
  bool get isConfigured;

  /// The profile, made anonymous on the backend the first time.
  Future<ProfileResult> read();

  /// Saves [nickname] (null for none) and whether contributions show as
  /// [anonymous].
  Future<ProfileResult> save({
    required String? nickname,
    required bool anonymous,
  });

  /// Opens a pass with [code], and answers the profile with it.
  Future<ProfileResult> openPass(String code);

  /// Deletes the account: the profile and the Firebase user, on the
  /// backend.
  Future<DeletionResult> delete();
}

/// What [AccountClient.read] and [AccountClient.save] answered.
sealed class ProfileResult {
  const new();
}

/// The profile as the backend holds it now.
final class ProfileLoaded extends ProfileResult {
  /// The backend's answer, [profile].
  const new(this.profile);

  /// The profile.
  final AccountProfile profile;
}

/// The request did not succeed, for [reason].
final class ProfileFailed extends ProfileResult {
  /// A failure for [reason].
  const new(this.reason);

  /// Why.
  final AccountFailureReason reason;
}

/// What [AccountClient.delete] answered.
sealed class DeletionResult {
  const new();
}

/// The account is deleted.
final class AccountDeleted extends DeletionResult {
  /// The deletion succeeded.
  const new();
}

/// The account is not (wholly) deleted, for [reason]; asking again is
/// safe.
final class DeletionFailed extends DeletionResult {
  /// A failed deletion, for [reason].
  const new(this.reason);

  /// Why.
  final AccountFailureReason reason;
}

/// An [AccountClient] for a build with no backend: every call answers
/// [AccountFailureReason.notConfigured] and sends nothing.
final class NoAccountClient implements AccountClient {
  /// The client that sends nothing.
  const new();

  @override
  bool get isConfigured => false;

  @override
  Future<ProfileResult> read() async =>
      const ProfileFailed(AccountFailureReason.notConfigured);

  @override
  Future<ProfileResult> save({
    required String? nickname,
    required bool anonymous,
  }) async => const ProfileFailed(AccountFailureReason.notConfigured);

  @override
  Future<ProfileResult> openPass(String code) async =>
      const ProfileFailed(AccountFailureReason.notConfigured);

  @override
  Future<DeletionResult> delete() async =>
      const DeletionFailed(AccountFailureReason.notConfigured);
}

/// [AccountClient] over Komeet's backend.
///
/// **The only client that sends an `Authorization` header** (D50): a
/// fresh Firebase ID token from [AuthService.idToken] as `Bearer`, to
/// `/v1/me` and the pass under it, and only while someone is signed in. A
/// [save] and an [openPass], the writes the backend guards with App Check
/// (D52), also carry the build's App Check token as [appCheckHeader], when
/// there is one; a [read] and a [delete] never do.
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
///   `422` naming a nickname problem: that problem. A code that opened
///   nothing: the reason the backend names. Anything else, or a
///   body of another shape: [AccountFailureReason.badResponse].
final class BackendAccountClient implements AccountClient {
  /// A client sending through [client] to [baseUrl] (null: no backend),
  /// with tokens from [authService] and, on a [save], an App Check
  /// token from [appCheck] (none by default), each read per request.
  new({
    required http.Client client,
    required this.baseUrl,
    required AuthService authService,
    AppCheckTokenProvider appCheck = const NoAppCheckTokenProvider(),
    this.timeout = const Duration(seconds: 20),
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

  /// The route's path, named once.
  static const String _route = '/v1/me';

  @override
  bool get isConfigured => baseUrl != null;

  @override
  Future<ProfileResult> read() async {
    final sent = await _send('GET');
    return switch (sent) {
      final AccountFailureReason reason => ProfileFailed(reason),
      final http.Response response => _profile(response),
      _ => const ProfileFailed(AccountFailureReason.badResponse),
    };
  }

  @override
  Future<ProfileResult> save({
    required String? nickname,
    required bool anonymous,
  }) async {
    final sent = await _send(
      'PUT',
      body: <String, Object?>{'nickname': nickname, 'anonymous': anonymous},
      proveApp: true,
    );
    return switch (sent) {
      final AccountFailureReason reason => ProfileFailed(reason),
      final http.Response response => _profile(response),
      _ => const ProfileFailed(AccountFailureReason.badResponse),
    };
  }

  @override
  Future<ProfileResult> openPass(String code) async {
    final sent = await _send(
      'POST',
      path: '/pass',
      body: <String, Object?>{'code': code},
      proveApp: true,
    );
    return switch (sent) {
      final AccountFailureReason reason => ProfileFailed(reason),
      final http.Response response => _profile(response),
      _ => const ProfileFailed(AccountFailureReason.badResponse),
    };
  }

  @override
  Future<DeletionResult> delete() async {
    final sent = await _send('DELETE');
    return switch (sent) {
      final AccountFailureReason reason => DeletionFailed(reason),
      final http.Response response
          when response.statusCode == 204 || response.statusCode == 200 =>
        const AccountDeleted(),
      final http.Response response => DeletionFailed(_failure(response)),
      _ => const DeletionFailed(AccountFailureReason.badResponse),
    };
  }

  /// One request: the response, or the [AccountFailureReason] it never
  /// came back as. [proveApp] adds the App Check token, when there is one.
  Future<Object> _send(
    String method, {
    String path = '',
    Map<String, Object?>? body,
    bool proveApp = false,
  }) async {
    final base = baseUrl;
    if (base == null) return AccountFailureReason.notConfigured;
    final token = await _authService.idToken();
    final String bearer;
    switch (token) {
      case NoIdToken(:final reason):
        return switch (reason) {
          AuthFailureReason.signedOut => AccountFailureReason.signedOut,
          AuthFailureReason.notConfigured => AccountFailureReason.notConfigured,
          AuthFailureReason.network => AccountFailureReason.backendUnreachable,
          AuthFailureReason.cancelled ||
          AuthFailureReason.rejected ||
          AuthFailureReason.unsupported ||
          AuthFailureReason.popupBlocked ||
          AuthFailureReason.failed => AccountFailureReason.badResponse,
        };
      case IdToken(:final value):
        bearer = value;
    }
    final appCheckToken = proveApp ? await _appCheck.token() : null;
    final request = http.Request(method, _uri(base, path))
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
      return await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      return AccountFailureReason.timeout;
    } on Exception {
      // http.ClientException and what IOClient lets through unwrapped;
      // `services/` may not import dart:io to name them.
      return AccountFailureReason.backendUnreachable;
    }
  }

  static ProfileResult _profile(http.Response response) {
    if (response.statusCode != 200) {
      return ProfileFailed(_failure(response));
    }
    final profile = AccountProfile.tryFrom(_decode(response.bodyBytes));
    return profile == null
        ? const ProfileFailed(AccountFailureReason.badResponse)
        : ProfileLoaded(profile);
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

  /// [base] with the route and [path] under it appended, whether or not it
  /// ends with a slash.
  static Uri _uri(Uri base, String path) {
    final root = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(path: '$root$_route$path');
  }
}
