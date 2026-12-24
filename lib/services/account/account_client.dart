import 'package:http/http.dart' as http;
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/services/account/account_requests.dart';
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

/// [AccountClient] over Komeet's backend: the profile routes, sent through
/// [AccountRequests], which says what goes with each and what a failure
/// reads as. A [save] and an [openPass], the writes here that the backend
/// guards with App Check (D52), carry the build's App Check token; a [read]
/// and a [delete] never do.
final class BackendAccountClient implements AccountClient {
  /// A client sending through [client] to [baseUrl] (null: no backend),
  /// with tokens from [authService] and, on a [save], an App Check
  /// token from [appCheck] (none by default), each read per request.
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
  static const String _route = '/v1/me';

  @override
  bool get isConfigured => _requests.isConfigured;

  @override
  Future<ProfileResult> read() async =>
      _profile(await _requests.send('GET', _route));

  @override
  Future<ProfileResult> save({
    required String? nickname,
    required bool anonymous,
  }) async => _profile(
    await _requests.send(
      'PUT',
      _route,
      body: <String, Object?>{'nickname': nickname, 'anonymous': anonymous},
      proveApp: true,
    ),
  );

  @override
  Future<ProfileResult> openPass(String code) async => _profile(
    await _requests.send(
      'POST',
      '$_route/pass',
      body: <String, Object?>{'code': code},
      proveApp: true,
    ),
  );

  @override
  Future<DeletionResult> delete() async =>
      switch (await _requests.send('DELETE', _route)) {
        AccountAnswered() => const AccountDeleted(),
        AccountRefused(:final reason) => DeletionFailed(reason),
      };

  static ProfileResult _profile(AccountAnswer answer) {
    switch (answer) {
      case AccountRefused(:final reason):
        return ProfileFailed(reason);
      case AccountAnswered(:final json):
        final profile = AccountProfile.tryFrom(json);
        return profile == null
            ? const ProfileFailed(AccountFailureReason.badResponse)
            : ProfileLoaded(profile);
    }
  }
}
