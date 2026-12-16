import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/app_check_token_provider.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';

/// Suggestions from signed-in diners (issue #662): send one, list one's
/// own, and read what approved ones show about a restaurant.
///
/// Interface only: `di.dart` picks the implementation. Never throws.
abstract interface class SuggestionClient {
  /// Whether this build has a backend to suggest to. False: every call is
  /// [SuggestionFailureReason.notConfigured] with no I/O, and the app
  /// hides its suggestion actions.
  bool get isConfigured;

  /// Sends one suggestion of [kind] about [restaurant] (null for a new
  /// restaurant) saying [content]: one request, signed in.
  Future<SuggestionResult<MySuggestion>> submit({
    required SuggestionKind kind,
    required Map<String, Object?> content,
    VenueRef? restaurant,
  });

  /// The signed-in person's own suggestions, newest first.
  Future<SuggestionResult<List<MySuggestion>>> mine();

  /// What approved suggestions show everyone about [restaurant]: no
  /// account needed.
  Future<SuggestionResult<RestaurantSuggestions>> shownFor(VenueRef restaurant);
}

/// Why a suggestion call did not succeed. Every reason has its own copy.
enum SuggestionFailureReason {
  /// This build has no backend; nothing was sent.
  notConfigured,

  /// Nobody is signed in, or the backend refused the sign-in (401).
  signedOut,

  /// The backend could not be reached, or has no suggestions.
  backendUnreachable,

  /// The backend did not answer in time.
  timeout,

  /// Too many suggestions from this device for now.
  rateLimited,

  /// The restaurant is no longer on the map.
  notFound,

  /// The backend did not take what was written (422):
  /// [SuggestionFailed.problem] names the rule.
  rejected,

  /// The backend could not tell this is KetoClub's own app (App Check).
  appNotVerified,

  /// The backend answered in a way the app could not read.
  badResponse,
}

/// What a suggestion call came to.
@immutable
sealed class SuggestionResult<T> {
  /// Const constructor so subclasses can be const.
  const new();
}

/// The call succeeded with [value].
@immutable
final class SuggestionDone<T> extends SuggestionResult<T> {
  /// The answer carrying [value].
  const new(this.value);

  /// What the backend answered.
  final T value;
}

/// The call failed, for [reason]; [problem] is the backend's own name for
/// a rule the content broke (a 422), or null.
@immutable
final class SuggestionFailed<T> extends SuggestionResult<T> {
  /// The answer naming [reason].
  const new(this.reason, {this.problem});

  /// Why.
  final SuggestionFailureReason reason;

  /// The broken rule, for [SuggestionFailureReason.rejected].
  final String? problem;
}

/// [SuggestionClient] over KetoClub's backend's suggestion routes.
///
/// Sending and listing one's own are signed in: the Firebase ID token as
/// `Authorization: Bearer`, beside the install id, as the account client
/// sends it; sending also carries the App Check token (a write, D52). The
/// public read sends the install id only, never `Authorization`.
final class BackendSuggestionClient implements SuggestionClient {
  /// A client sending through [client] to [baseUrl] (null: no backend),
  /// with tokens from [authService] and [appCheck] and the install id
  /// from [installIdStore], each read per request.
  new({
    required http.Client client,
    required this.baseUrl,
    required AuthService authService,
    required InstallIdStore installIdStore,
    AppCheckTokenProvider appCheck = const NoAppCheckTokenProvider(),
    this.timeout = const Duration(seconds: 20),
  })
    // The fields are private and the parameters are not.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _authService = authService,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _installIdStore = installIdStore,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _appCheck = appCheck;

  /// KetoClub's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long one request waits.
  final Duration timeout;

  final http.Client _client;
  final AuthService _authService;
  final InstallIdStore _installIdStore;
  final AppCheckTokenProvider _appCheck;

  /// The routes' path, named once.
  static const String _route = '/v1/suggestions';

  @override
  bool get isConfigured => baseUrl != null;

  @override
  Future<SuggestionResult<MySuggestion>> submit({
    required SuggestionKind kind,
    required Map<String, Object?> content,
    VenueRef? restaurant,
  }) async {
    final sent = await _send(
      'POST',
      _route,
      signedIn: true,
      body: <String, Object?>{
        'kind': kind.name,
        if (restaurant != null)
          'restaurant': <String, Object?>{
            'source': restaurant.source.name,
            'platform_id': restaurant.platformId,
          },
        'content': content,
      },
    );
    if (sent is SuggestionFailureReason) return SuggestionFailed(sent);
    final response = sent as http.Response;
    if (response.statusCode != 201 && response.statusCode != 200) {
      return _failed(response);
    }
    final made = MySuggestion.tryFrom(_decode(response.bodyBytes));
    return made == null
        ? const SuggestionFailed(SuggestionFailureReason.badResponse)
        : SuggestionDone(made);
  }

  @override
  Future<SuggestionResult<List<MySuggestion>>> mine() async {
    final sent = await _send('GET', '$_route/mine', signedIn: true);
    if (sent is SuggestionFailureReason) return SuggestionFailed(sent);
    final response = sent as http.Response;
    if (response.statusCode != 200) return _failed(response);
    final decoded = _decode(response.bodyBytes);
    final raw = decoded is Map<String, Object?> ? decoded['suggestions'] : null;
    if (raw is! List<Object?>) {
      return const SuggestionFailed(SuggestionFailureReason.badResponse);
    }
    return SuggestionDone(
      List<MySuggestion>.unmodifiable(<MySuggestion>[
        for (final element in raw) ?MySuggestion.tryFrom(element),
      ]),
    );
  }

  @override
  Future<SuggestionResult<RestaurantSuggestions>> shownFor(
    VenueRef restaurant,
  ) async {
    final sent = await _send(
      'GET',
      _route,
      signedIn: false,
      query: <String, String>{
        'source': restaurant.source.name,
        'platform_id': restaurant.platformId,
      },
    );
    if (sent is SuggestionFailureReason) return SuggestionFailed(sent);
    final response = sent as http.Response;
    if (response.statusCode != 200) return _failed(response);
    final shown = RestaurantSuggestions.tryFrom(_decode(response.bodyBytes));
    return shown == null
        ? const SuggestionFailed(SuggestionFailureReason.badResponse)
        : SuggestionDone(shown);
  }

  /// One request: the response, or the [SuggestionFailureReason] it never
  /// came back as. [signedIn] adds the ID token (and, for a write, the
  /// App Check token); without one nothing is sent.
  Future<Object> _send(
    String method,
    String path, {
    required bool signedIn,
    Map<String, String>? query,
    Map<String, Object?>? body,
  }) async {
    final base = baseUrl;
    if (base == null) return SuggestionFailureReason.notConfigured;
    String? bearer;
    if (signedIn) {
      final token = await _authService.idToken();
      switch (token) {
        case NoIdToken(:final reason):
          return switch (reason) {
            AuthFailureReason.network =>
              SuggestionFailureReason.backendUnreachable,
            AuthFailureReason.notConfigured =>
              SuggestionFailureReason.notConfigured,
            AuthFailureReason.signedOut ||
            AuthFailureReason.cancelled ||
            AuthFailureReason.rejected ||
            AuthFailureReason.unsupported ||
            AuthFailureReason.popupBlocked ||
            AuthFailureReason.failed => SuggestionFailureReason.signedOut,
          };
        case IdToken(:final value):
          bearer = value;
      }
    }
    final installId = await _installIdStore.id();
    final appCheckToken = signedIn && body != null
        ? await _appCheck.token()
        : null;
    final request = http.Request(method, _uri(base, path, query))
      ..headers.addAll(<String, String>{
        'Accept': 'application/json',
        installIdHeader: installId,
        if (bearer != null) 'Authorization': 'Bearer $bearer',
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
      return SuggestionFailureReason.timeout;
    } on Exception {
      // http.ClientException and what IOClient lets through unwrapped;
      // `services/` may not import dart:io to name them.
      return SuggestionFailureReason.backendUnreachable;
    }
  }

  static SuggestionFailed<T> _failed<T>(http.Response response) {
    final decoded = _decode(response.bodyBytes);
    final reason = decoded is Map<String, Object?> ? decoded['reason'] : null;
    final named = reason is String ? reason : null;
    return switch ((response.statusCode, named)) {
      (401, 'appCheckRequired') => SuggestionFailed<T>(
        SuggestionFailureReason.appNotVerified,
      ),
      (503, 'appCheckUnavailable') => SuggestionFailed<T>(
        SuggestionFailureReason.appNotVerified,
      ),
      (401, _) => SuggestionFailed<T>(SuggestionFailureReason.signedOut),
      (429, _) => SuggestionFailed<T>(SuggestionFailureReason.rateLimited),
      (404, 'restaurantNotFound') => SuggestionFailed<T>(
        SuggestionFailureReason.notFound,
      ),
      (404, _) => SuggestionFailed<T>(
        SuggestionFailureReason.backendUnreachable,
      ),
      (503, 'notConfigured') => SuggestionFailed<T>(
        SuggestionFailureReason.backendUnreachable,
      ),
      (422, _) => SuggestionFailed<T>(
        SuggestionFailureReason.rejected,
        problem: named,
      ),
      _ => SuggestionFailed<T>(SuggestionFailureReason.badResponse),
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

  /// [base] with [path] and [query] appended.
  static Uri _uri(Uri base, String path, Map<String, String>? query) {
    final root = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(
      path: '$root$path',
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }
}

/// The [SuggestionClient] of a build with no backend: sends nothing.
final class NoSuggestionClient implements SuggestionClient {
  /// The client that is never configured.
  const new();

  @override
  bool get isConfigured => false;

  @override
  Future<SuggestionResult<MySuggestion>> submit({
    required SuggestionKind kind,
    required Map<String, Object?> content,
    VenueRef? restaurant,
  }) async => const SuggestionFailed(SuggestionFailureReason.notConfigured);

  @override
  Future<SuggestionResult<List<MySuggestion>>> mine() async =>
      const SuggestionFailed(SuggestionFailureReason.notConfigured);

  @override
  Future<SuggestionResult<RestaurantSuggestions>> shownFor(
    VenueRef restaurant,
  ) async => const SuggestionFailed(SuggestionFailureReason.notConfigured);
}
