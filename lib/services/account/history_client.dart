import 'package:http/http.dart' as http;
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/services/account/account_requests.dart';
import 'package:ketoclub/services/account/app_check_token_provider.dart';
import 'package:ketoclub/services/account/auth_service.dart';

/// The signed-in person's own history on Komeet's backend (architecture.md
/// D104, issue #658): `GET`, `POST` and `DELETE /v1/me/history`.
///
/// Only `HistorySyncController` calls it, and only while the person has the
/// sync switched on. Every method answers a sealed result and never throws.
abstract interface class HistoryClient {
  /// Whether this build has a backend to sync through.
  bool get isConfigured;

  /// Everything the account keeps.
  Future<HistoryResult> read();

  /// Merges [changes] in and answers everything the account keeps. [account]
  /// is the mark of the account this device syncs with, or null when it knows
  /// none yet: another one is refused. [start] makes a copy again after the
  /// person deleted theirs.
  Future<HistoryResult> send(
    List<HistoryItem> changes, {
    String? account,
    bool start = false,
  });

  /// Deletes the account's copy. Answers null when it is gone, else why not.
  Future<AccountFailureReason?> deleteCopy();
}

/// What [HistoryClient.read] and [HistoryClient.send] answered.
sealed class HistoryResult {
  const new();
}

/// What the account keeps now.
final class HistoryLoaded extends HistoryResult {
  /// The backend's answer, [copy].
  const new(this.copy);

  /// Everything kept.
  final HistoryCopy copy;
}

/// The request did not succeed, for [reason].
final class HistoryFailed extends HistoryResult {
  /// A failure for [reason].
  const new(this.reason);

  /// Why.
  final AccountFailureReason reason;
}

/// [HistoryClient] over Komeet's backend, through [AccountRequests].
final class BackendHistoryClient implements HistoryClient {
  /// A client sending through [client] to [baseUrl] (null: no backend), with
  /// tokens from [authService] and, on a [send], an App Check token from
  /// [appCheck].
  new({
    required http.Client client,
    required Uri? baseUrl,
    required AuthService authService,
    AppCheckTokenProvider appCheck = const NoAppCheckTokenProvider(),
    Duration timeout = const Duration(seconds: 20),
  }) : _requests = AccountRequests(
         client: client,
         baseUrl: baseUrl,
         authService: authService,
         appCheck: appCheck,
         timeout: timeout,
       );

  final AccountRequests _requests;

  /// The route's path, named once.
  static const String _route = '/v1/me/history';

  @override
  bool get isConfigured => _requests.isConfigured;

  @override
  Future<HistoryResult> read() async =>
      _copy(await _requests.send('GET', _route));

  @override
  Future<HistoryResult> send(
    List<HistoryItem> changes, {
    String? account,
    bool start = false,
  }) async => _copy(
    await _requests.send(
      'POST',
      _route,
      body: <String, Object?>{
        'account': account,
        'start': start,
        'changes': <Object?>[for (final item in changes) item.toJson()],
      },
      proveApp: true,
    ),
  );

  @override
  Future<AccountFailureReason?> deleteCopy() async =>
      switch (await _requests.send('DELETE', _route)) {
        AccountAnswered() => null,
        AccountRefused(:final reason) => reason,
      };

  static HistoryResult _copy(AccountAnswer answer) {
    switch (answer) {
      case AccountRefused(:final reason):
        return HistoryFailed(reason);
      case AccountAnswered(:final json):
        final copy = HistoryCopy.tryFrom(json);
        return copy == null
            ? const HistoryFailed(AccountFailureReason.badResponse)
            : HistoryLoaded(copy);
    }
  }
}
