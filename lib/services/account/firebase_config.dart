import 'package:flutter/foundation.dart';

/// The Firebase project this build signs in to (architecture.md D50),
/// read from `--dart-define`s by `di.dart`: no `google-services.json`,
/// `GoogleService-Info.plist` or `firebase_options.dart` is committed, and
/// a build with none of these values offers no sign-in at all
/// (`docs/ACCOUNTS_SETUP.md`).
///
/// One build is one platform, so each value is that platform's: the web
/// app's id and key for `flutter build web`, the Android app's for an APK,
/// the iOS app's for an IPA.
@immutable
final class FirebaseConfig {
  /// A configuration naming every value [FirebaseConfig.tryFrom] reads.
  const new({
    required this.apiKey,
    required this.appId,
    required this.messagingSenderId,
    required this.projectId,
    this.authDomain,
    this.iosBundleId,
    this.googleClientId,
    this.googleServerClientId,
    this.appCheck = false,
    this.appCheckWebSiteKey,
  });

  /// The app's Firebase API key (`KETOCLUB_FIREBASE_API_KEY`). It names
  /// the project; it is not a secret, and still never committed.
  final String apiKey;

  /// The Firebase app id for this platform (`KETOCLUB_FIREBASE_APP_ID`).
  final String appId;

  /// The project number (`KETOCLUB_FIREBASE_SENDER_ID`).
  final String messagingSenderId;

  /// The project id (`KETOCLUB_FIREBASE_PROJECT_ID`), the one the
  /// backend's `FIREBASE_PROJECT_ID` names.
  final String projectId;

  /// The web build's sign-in domain (`KETOCLUB_FIREBASE_AUTH_DOMAIN`).
  final String? authDomain;

  /// The iOS bundle id (`KETOCLUB_FIREBASE_IOS_BUNDLE_ID`).
  final String? iosBundleId;

  /// Google sign-in's iOS client id (`KETOCLUB_GOOGLE_CLIENT_ID`).
  final String? googleClientId;

  /// Google sign-in's web client id, which Android needs to ask for an ID
  /// token (`KETOCLUB_GOOGLE_SERVER_CLIENT_ID`).
  final String? googleServerClientId;

  /// Whether a phone build sends a Firebase App Check token on its writes
  /// (`KETOCLUB_FIREBASE_APP_CHECK=true`, architecture.md D52): Play
  /// Integrity on Android, App Attest (DeviceCheck before iOS 14) on iOS.
  /// A web build needs [appCheckWebSiteKey] instead.
  final bool appCheck;

  /// The reCAPTCHA v3 site key a web build's App Check uses
  /// (`KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY`). Null: the web build sends
  /// no App Check token. Public by design (it is in every page), and still
  /// never committed.
  final String? appCheckWebSiteKey;

  /// Whether this build asks Firebase for App Check tokens at all: the
  /// web build with [appCheckWebSiteKey], a phone build with [appCheck].
  bool appCheckOn({required bool runsInBrowser}) =>
      runsInBrowser ? appCheckWebSiteKey != null : appCheck;

  /// The configuration in [defines] (define name to value, empty when
  /// unset), or null unless the four required values are all set.
  static FirebaseConfig? tryFrom(Map<String, String> defines) {
    String? read(String name) {
      final value = (defines[name] ?? '').trim();
      return value.isEmpty ? null : value;
    }

    final apiKey = read('KETOCLUB_FIREBASE_API_KEY');
    final appId = read('KETOCLUB_FIREBASE_APP_ID');
    final senderId = read('KETOCLUB_FIREBASE_SENDER_ID');
    final projectId = read('KETOCLUB_FIREBASE_PROJECT_ID');
    if (apiKey == null ||
        appId == null ||
        senderId == null ||
        projectId == null) {
      return null;
    }
    return FirebaseConfig(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: senderId,
      projectId: projectId,
      authDomain: read('KETOCLUB_FIREBASE_AUTH_DOMAIN'),
      iosBundleId: read('KETOCLUB_FIREBASE_IOS_BUNDLE_ID'),
      googleClientId: read('KETOCLUB_GOOGLE_CLIENT_ID'),
      googleServerClientId: read('KETOCLUB_GOOGLE_SERVER_CLIENT_ID'),
      appCheck: read('KETOCLUB_FIREBASE_APP_CHECK')?.toLowerCase() == 'true',
      appCheckWebSiteKey: read('KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY'),
    );
  }

  @override
  String toString() => 'FirebaseConfig(project: $projectId)';
}
