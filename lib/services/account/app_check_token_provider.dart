/// The header a write to KetoClub's backend carries its Firebase App Check
/// token in (architecture.md D52): Firebase's own name for it.
const String appCheckHeader = 'X-Firebase-AppCheck';

/// A short-lived Firebase App Check token for a write to KetoClub's backend
/// (architecture.md D52): proof that the request comes from KetoClub's own
/// app on a device that passed Play Integrity, App Attest (or DeviceCheck)
/// or reCAPTCHA. It is not the user's identity, and a write without one
/// still goes out: the backend decides (`APP_CHECK_MODE`).
///
/// Asked for only when a write is about to be sent (the menu upload and
/// the profile save), never at launch and never for a read. Interface
/// only: `di.dart` picks the implementation.
abstract interface class AppCheckTokenProvider {
  /// The current token, or null when this build has none or it could not
  /// be had in time. Never throws.
  Future<String?> token();
}

/// The [AppCheckTokenProvider] of a build with no App Check: no token,
/// no I/O, nothing started.
final class NoAppCheckTokenProvider implements AppCheckTokenProvider {
  /// The provider that never has a token.
  const new();

  @override
  Future<String?> token() async => null;
}
