import 'package:flutter/foundation.dart';

/// A way to sign in (architecture.md D50; the owner's decision on #649):
/// Google everywhere; Apple only in a build that turns it on (D70). Email
/// may come later.
enum SignInProvider {
  /// Sign in with Google.
  google,

  /// Sign in with Apple.
  apple,
}

/// Who is signed in, as far as the app needs to know: an opaque id and
/// nothing else. No email, name or photo is read or kept (D50).
@immutable
final class AuthUser {
  /// A signed-in user whose Firebase uid is [uid].
  const new(this.uid);

  /// The Firebase uid. Never shown, never logged, never stored on the
  /// device: Firebase keeps its own session.
  final String uid;

  @override
  bool operator ==(Object other) => other is AuthUser && other.uid == uid;

  @override
  int get hashCode => uid.hashCode;
}

/// Why signing in, signing out or reading the ID token did not succeed.
/// Every reason has its own copy (`account_failure_copy.dart`).
enum AuthFailureReason {
  /// The person closed the sign-in window or cancelled it.
  cancelled,

  /// The device could not reach the sign-in service.
  network,

  /// This build has no sign-in configuration: the owner has not set up
  /// the Firebase project yet (`docs/ACCOUNTS_SETUP.md`).
  notConfigured,

  /// The provider or Firebase refused the sign-in: the account is
  /// disabled, the credential is invalid, or it belongs to an account made
  /// with the other provider.
  rejected,

  /// This provider is not offered on this platform.
  unsupported,

  /// The browser blocked the provider's sign-in window (a pop-up).
  popupBlocked,

  /// Nobody is signed in (asking for a token).
  signedOut,

  /// Anything else went wrong.
  failed,
}

/// The signed-in contributor's profile, as `GET /v1/me` answers it: how
/// their contributions are shown. Never a real name (D50, #649).
@immutable
final class AccountProfile {
  /// A profile with [nickname] (null until picked) shown unless
  /// [anonymous].
  const new({required this.nickname, required this.anonymous, this.menus});

  /// The profile of a new account: no nickname, anonymous.
  static const AccountProfile fresh = AccountProfile(
    nickname: null,
    anonymous: true,
  );

  /// The nickname the user picked, or null.
  final String? nickname;

  /// Whether the user's contributions show as anonymous.
  final bool anonymous;

  /// What the account may still open (architecture.md D105), or null while
  /// the backend counts nothing.
  final MenusLeft? menus;

  /// The profile read from the route's JSON body, or null when [json] is
  /// not that shape.
  static AccountProfile? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final nickname = json['nickname'];
    final anonymous = json['anonymous'];
    if (nickname != null && nickname is! String) return null;
    if (anonymous is! bool) return null;
    return AccountProfile(
      nickname: nickname as String?,
      anonymous: anonymous,
      menus: MenusLeft.tryFrom(json['menus']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AccountProfile &&
      other.nickname == nickname &&
      other.anonymous == anonymous &&
      other.menus == menus;

  @override
  int get hashCode => Object.hash(nickname, anonymous, menus);
}

/// How many new menus an account may still open (architecture.md D105), as
/// the backend counts them.
@immutable
final class MenusLeft {
  /// [left] of [limit], with a pass until [passUntil].
  const new({
    required this.limit,
    required this.left,
    this.passUntil,
    this.againOn,
  });

  /// How many there are in all, or in this part of the pass.
  final int limit;

  /// How many of them are left.
  final int left;

  /// The last day of the pass, or null with no pass.
  final DateTime? passUntil;

  /// The day the pass's next menus come, or null when it has no more.
  final DateTime? againOn;

  /// What [json] says, or null when it is not that shape.
  static MenusLeft? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final limit = json['limit'];
    final left = json['left'];
    if (limit is! int || left is! int) return null;
    return MenusLeft(
      limit: limit,
      left: left,
      passUntil: dayFrom(json['pass_until']),
      againOn: dayFrom(json['again_on']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MenusLeft &&
      other.limit == limit &&
      other.left == left &&
      other.passUntil == passUntil &&
      other.againOn == againOn;

  @override
  int get hashCode => Object.hash(limit, left, passUntil, againOn);
}

/// The day the backend wrote as `YYYY-MM-DD`, or null.
DateTime? dayFrom(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

/// Why an account request to Komeet's backend did not succeed.
enum AccountFailureReason {
  /// This build has no backend URL; nothing was sent.
  notConfigured,

  /// Nobody is signed in, or the backend refused the token (401): sign in
  /// again.
  signedOut,

  /// The backend could not be reached at all.
  backendUnreachable,

  /// The backend did not answer in time.
  timeout,

  /// Too many account requests from this install for now.
  rateLimited,

  /// The backend has no Firebase project set up (503 `notConfigured`).
  serverNotConfigured,

  /// Google's identity service did not answer the backend (503
  /// `identityUnavailable`); try again later.
  identityUnavailable,

  /// The nickname is shorter than [minNicknameLength].
  nicknameTooShort,

  /// The nickname is longer than [maxNicknameLength].
  nicknameTooLong,

  /// The nickname holds a character it may not.
  nicknameCharacters,

  /// The nickname is one Komeet keeps.
  nicknameReserved,

  /// Showing contributions under a name needs a nickname.
  nicknameRequired,

  /// The backend asked for proof that the request comes from Komeet's
  /// own app (401 `appCheckRequired`, architecture.md D52) and this device
  /// could not give it. The person stays signed in.
  appNotVerified,

  /// Nobody made this code for a pass (404 `passCodeUnknown`).
  passCodeUnknown,

  /// The code was used already (409 `passCodeUsed`).
  passCodeUsed,

  /// The code waited too long and opens nothing (410 `passCodeEnded`).
  passCodeEnded,

  /// Syncing the history needs a pass that has not ended (403
  /// `passRequired`, architecture.md D104).
  passRequired,

  /// This device syncs with another account than the one signed in (409
  /// `otherAccount`). Nothing was merged.
  otherAccount,

  /// The account's history is as large as the backend keeps (413
  /// `historyFull`).
  historyFull,

  /// Any other answer.
  badResponse,
}

/// The shortest nickname, in characters; the backend's rule
/// (`backend/app/accounts/nickname.py`).
const int minNicknameLength = 3;

/// The longest nickname, in characters; the backend's rule.
const int maxNicknameLength = 24;
