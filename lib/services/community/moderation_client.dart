import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/moderation.dart';

/// The operator's side of the review queue (issue #660): read what waits,
/// approve, reject, remove or edit it, and read the log.
///
/// Every call carries the operator's token, which the caller holds in
/// memory only and passes in; nothing here keeps it. Interface only:
/// `di.dart` picks the implementation. Never throws.
abstract interface class ModerationClient {
  /// Whether this build has a backend to moderate. False: every call is
  /// [ModerationFailureReason.notConfigured] with no I/O.
  bool get isConfigured;

  /// What waits, the longest waiting first, at most [limit] items.
  Future<ModerationResult<ModerationQueue>> queue(
    String token, {
    int limit = 50,
  });

  /// Applies [action] to the contribution [contributionId], with an
  /// optional [note] for the log and, for an edit, the new [content].
  Future<ModerationResult<ModerationItem>> review(
    String token,
    String contributionId,
    ReviewAction action, {
    String? note,
    Map<String, Object?>? content,
  });

  /// The log, newest first; only [contributionId]'s entries when given.
  Future<ModerationResult<List<ModerationLogEntry>>> log(
    String token, {
    String? contributionId,
    int limit = 100,
  });

  /// Marks (or, with [trusted] false, un-marks) the account that sent the
  /// contribution [contributionId] trusted (D62).
  Future<ModerationResult<TrustedAccount>> setAuthorTrust(
    String token,
    String contributionId, {
    required bool trusted,
  });

  /// The accounts the owner marked trusted (D62).
  Future<ModerationResult<List<TrustedAccount>>> trustedAccounts(String token);

  /// Un-marks the trusted account [handle] (D62).
  Future<ModerationResult<TrustedAccount>> untrust(String token, String handle);

  /// Makes a code that opens a pass of [kind] (D105). The backend tells it
  /// this once and keeps no copy.
  Future<ModerationResult<String>> makePassCode(String token, PassKind kind);
}

/// The passes a code can open (architecture.md D105).
enum PassKind {
  /// Thirty days.
  days30,

  /// A year.
  year,
}

/// Why a moderation call did not succeed. Every reason has its own copy.
enum ModerationFailureReason {
  /// This build has no backend; nothing was sent.
  notConfigured,

  /// The backend could not be reached, or has no queue (moderation off).
  backendUnreachable,

  /// The backend did not answer in time.
  timeout,

  /// The backend refused the token (401).
  tokenRejected,

  /// Too many wrong tokens: the backend stopped listening for a while
  /// (429).
  tooManyAttempts,

  /// The backend has no operator token set (503 `notConfigured`).
  serverNotConfigured,

  /// The contribution is no longer there.
  notFound,

  /// The action does not apply to the item as it stands now (409): someone
  /// else decided first, or the page is out of date.
  alreadyDecided,

  /// The item's kind cannot be edited, or the edit is not acceptable
  /// (422).
  notEditable,

  /// The backend counts no menus, so a code would open nothing (503 on
  /// making one).
  passesOff,

  /// The backend answered in a way the app could not read.
  badResponse,
}

/// What a moderation call came to.
@immutable
sealed class ModerationResult<T> {
  /// Const constructor so subclasses can be const.
  const new();
}

/// The call succeeded with [value].
@immutable
final class ModerationDone<T> extends ModerationResult<T> {
  /// The answer carrying [value].
  const new(this.value);

  /// What the backend answered.
  final T value;
}

/// The call failed, for [reason].
@immutable
final class ModerationFailed<T> extends ModerationResult<T> {
  /// The answer naming [reason].
  const new(this.reason);

  /// Why.
  final ModerationFailureReason reason;
}

/// [ModerationClient] over Komeet's backend's operator routes.
///
/// **The second client that sends an `Authorization` header**, after the
/// account client: the operator's `ADMIN_TOKEN` as `Bearer`, to the
/// operator's routes alone. It sends no install id: the operator's routes
/// do not read one.
final class BackendModerationClient implements ModerationClient {
  /// A client sending through [client] to [baseUrl] (null: no backend).
  new({
    required http.Client client,
    required this.baseUrl,
    this.timeout = const Duration(seconds: 20),
  })
    // The field is private and the parameter is not.
    // ignore: prefer_initializing_formals
    : _client = client;

  /// Komeet's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long one request waits.
  final Duration timeout;

  final http.Client _client;

  /// The routes' common prefix, named once.
  static const String _prefix = '/v1/admin';

  @override
  bool get isConfigured => baseUrl != null;

  @override
  Future<ModerationResult<ModerationQueue>> queue(
    String token, {
    int limit = 50,
  }) async {
    final sent = await _send(
      'GET',
      token,
      '/queue',
      query: <String, String>{'limit': '${limit.clamp(1, 200)}'},
    );
    if (sent is ModerationFailureReason) return ModerationFailed(sent);
    final response = sent as http.Response;
    if (response.statusCode != 200) {
      return ModerationFailed(_failure(response));
    }
    final queue = ModerationQueue.tryFrom(_decode(response.bodyBytes));
    return queue == null
        ? const ModerationFailed(ModerationFailureReason.badResponse)
        : ModerationDone(queue);
  }

  @override
  Future<ModerationResult<ModerationItem>> review(
    String token,
    String contributionId,
    ReviewAction action, {
    String? note,
    Map<String, Object?>? content,
  }) async {
    final trimmed = note?.trim();
    final sent = await _send(
      'POST',
      token,
      '/contributions/${Uri.encodeComponent(contributionId)}/review',
      body: <String, Object?>{
        'action': action.name,
        if (trimmed != null && trimmed.isNotEmpty) 'note': trimmed,
        'content': ?content,
      },
    );
    if (sent is ModerationFailureReason) return ModerationFailed(sent);
    final response = sent as http.Response;
    if (response.statusCode != 200) {
      return ModerationFailed(_failure(response));
    }
    final item = ModerationItem.tryFrom(_decode(response.bodyBytes));
    return item == null
        ? const ModerationFailed(ModerationFailureReason.badResponse)
        : ModerationDone(item);
  }

  @override
  Future<ModerationResult<List<ModerationLogEntry>>> log(
    String token, {
    String? contributionId,
    int limit = 100,
  }) async {
    final sent = await _send(
      'GET',
      token,
      '/log',
      query: <String, String>{
        'limit': '${limit.clamp(1, 500)}',
        'contribution_id': ?contributionId,
      },
    );
    if (sent is ModerationFailureReason) return ModerationFailed(sent);
    final response = sent as http.Response;
    if (response.statusCode != 200) {
      return ModerationFailed(_failure(response));
    }
    final decoded = _decode(response.bodyBytes);
    final raw = decoded is Map<String, Object?> ? decoded['entries'] : null;
    if (raw is! List<Object?>) {
      return const ModerationFailed(ModerationFailureReason.badResponse);
    }
    return ModerationDone(
      List<ModerationLogEntry>.unmodifiable(<ModerationLogEntry>[
        for (final element in raw) ?ModerationLogEntry.tryFrom(element),
      ]),
    );
  }

  @override
  Future<ModerationResult<TrustedAccount>> setAuthorTrust(
    String token,
    String contributionId, {
    required bool trusted,
  }) async => _account(
    await _send(
      'POST',
      token,
      '/contributions/${Uri.encodeComponent(contributionId)}/author-trust',
      body: <String, Object?>{'trusted': trusted},
    ),
  );

  @override
  Future<ModerationResult<List<TrustedAccount>>> trustedAccounts(
    String token,
  ) async {
    final sent = await _send('GET', token, '/trusted');
    if (sent is ModerationFailureReason) return ModerationFailed(sent);
    final response = sent as http.Response;
    if (response.statusCode != 200) {
      return ModerationFailed(_failure(response));
    }
    final decoded = _decode(response.bodyBytes);
    final raw = decoded is Map<String, Object?> ? decoded['accounts'] : null;
    if (raw is! List<Object?>) {
      return const ModerationFailed(ModerationFailureReason.badResponse);
    }
    return ModerationDone(
      List<TrustedAccount>.unmodifiable(<TrustedAccount>[
        for (final element in raw) ?TrustedAccount.tryFrom(element),
      ]),
    );
  }

  @override
  Future<ModerationResult<TrustedAccount>> untrust(
    String token,
    String handle,
  ) async => _account(
    await _send('DELETE', token, '/trusted/${Uri.encodeComponent(handle)}'),
  );

  @override
  Future<ModerationResult<String>> makePassCode(
    String token,
    PassKind kind,
  ) async {
    final sent = await _send(
      'POST',
      token,
      '/pass-codes',
      body: <String, Object?>{'kind': kind.name},
    );
    if (sent is ModerationFailureReason) return ModerationFailed(sent);
    final response = sent as http.Response;
    if (response.statusCode == 503) {
      return const ModerationFailed(ModerationFailureReason.passesOff);
    }
    if (response.statusCode != 200) {
      return ModerationFailed(_failure(response));
    }
    final decoded = _decode(response.bodyBytes);
    final code = decoded is Map<String, Object?> ? decoded['code'] : null;
    return code is String && code.isNotEmpty
        ? ModerationDone(code)
        : const ModerationFailed(ModerationFailureReason.badResponse);
  }

  /// One trust route's answer as a [TrustedAccount].
  static ModerationResult<TrustedAccount> _account(Object sent) {
    if (sent is ModerationFailureReason) return ModerationFailed(sent);
    final response = sent as http.Response;
    if (response.statusCode != 200) {
      return ModerationFailed(_failure(response));
    }
    final account = TrustedAccount.tryFrom(_decode(response.bodyBytes));
    return account == null
        ? const ModerationFailed(ModerationFailureReason.badResponse)
        : ModerationDone(account);
  }

  /// One request: the response, or the [ModerationFailureReason] it never
  /// came back as.
  Future<Object> _send(
    String method,
    String token,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
  }) async {
    final base = baseUrl;
    if (base == null) return ModerationFailureReason.notConfigured;
    if (token.trim().isEmpty) return ModerationFailureReason.tokenRejected;
    final request = http.Request(method, _uri(base, path, query))
      ..headers.addAll(<String, String>{
        'Accept': 'application/json',
        'Authorization': 'Bearer ${token.trim()}',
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
      return ModerationFailureReason.timeout;
    } on Exception {
      // http.ClientException and what IOClient lets through unwrapped;
      // `services/` may not import dart:io to name them.
      return ModerationFailureReason.backendUnreachable;
    }
  }

  static ModerationFailureReason _failure(http.Response response) {
    final decoded = _decode(response.bodyBytes);
    final reason = decoded is Map<String, Object?> ? decoded['reason'] : null;
    return switch ((response.statusCode, reason)) {
      (401, _) => ModerationFailureReason.tokenRejected,
      (429, _) => ModerationFailureReason.tooManyAttempts,
      (503, 'notConfigured') => ModerationFailureReason.serverNotConfigured,
      (404, 'contributionNotFound') => ModerationFailureReason.notFound,
      (404, 'accountNotFound') => ModerationFailureReason.notFound,
      (404, _) => ModerationFailureReason.backendUnreachable,
      (409, _) => ModerationFailureReason.alreadyDecided,
      (422, _) => ModerationFailureReason.notEditable,
      _ => ModerationFailureReason.badResponse,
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

  /// [base] with the routes' prefix, [path] and [query] appended.
  static Uri _uri(Uri base, String path, Map<String, String>? query) {
    final root = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(
      path: '$root$_prefix$path',
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }
}

/// The [ModerationClient] of a build with no backend: sends nothing.
final class NoModerationClient implements ModerationClient {
  /// The client that is never configured.
  const new();

  @override
  bool get isConfigured => false;

  @override
  Future<ModerationResult<ModerationQueue>> queue(
    String token, {
    int limit = 50,
  }) async => const ModerationFailed(ModerationFailureReason.notConfigured);

  @override
  Future<ModerationResult<ModerationItem>> review(
    String token,
    String contributionId,
    ReviewAction action, {
    String? note,
    Map<String, Object?>? content,
  }) async => const ModerationFailed(ModerationFailureReason.notConfigured);

  @override
  Future<ModerationResult<List<ModerationLogEntry>>> log(
    String token, {
    String? contributionId,
    int limit = 100,
  }) async => const ModerationFailed(ModerationFailureReason.notConfigured);

  @override
  Future<ModerationResult<TrustedAccount>> setAuthorTrust(
    String token,
    String contributionId, {
    required bool trusted,
  }) async => const ModerationFailed(ModerationFailureReason.notConfigured);

  @override
  Future<ModerationResult<List<TrustedAccount>>> trustedAccounts(
    String token,
  ) async => const ModerationFailed(ModerationFailureReason.notConfigured);

  @override
  Future<ModerationResult<TrustedAccount>> untrust(
    String token,
    String handle,
  ) async => const ModerationFailed(ModerationFailureReason.notConfigured);

  @override
  Future<ModerationResult<String>> makePassCode(
    String token,
    PassKind kind,
  ) async => const ModerationFailed(ModerationFailureReason.notConfigured);
}
