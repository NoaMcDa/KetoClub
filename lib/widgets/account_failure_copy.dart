import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/account.dart';

/// The line a sign-in failure reads as (architecture.md D50): one string
/// per [AuthFailureReason], none shared, in both languages. A refused
/// sign-in points to the other provider only with [severalProviders], when
/// the build offers more than one (D70).
String authFailureCopy(
  AppLocalizations l10n,
  AuthFailureReason reason, {
  required bool severalProviders,
}) => switch (reason) {
  AuthFailureReason.cancelled => l10n.authFailureCancelled,
  AuthFailureReason.network => l10n.authFailureNetwork,
  AuthFailureReason.notConfigured => l10n.authFailureNotConfigured,
  AuthFailureReason.rejected when severalProviders =>
    l10n.authFailureRejectedOtherProvider,
  AuthFailureReason.rejected => l10n.authFailureRejected,
  AuthFailureReason.unsupported => l10n.authFailureUnsupported,
  AuthFailureReason.popupBlocked => l10n.authFailurePopupBlocked,
  AuthFailureReason.signedOut => l10n.authFailureSignedOut,
  AuthFailureReason.failed => l10n.authFailureFailed,
};

/// The line an account request's failure reads as: one string per
/// [AccountFailureReason], none shared, in both languages.
String accountFailureCopy(
  AppLocalizations l10n,
  AccountFailureReason reason,
) => switch (reason) {
  AccountFailureReason.notConfigured => l10n.accountFailureNotConfigured,
  AccountFailureReason.signedOut => l10n.accountFailureSignedOut,
  AccountFailureReason.backendUnreachable =>
    l10n.accountFailureBackendUnreachable,
  AccountFailureReason.timeout => l10n.accountFailureTimeout,
  AccountFailureReason.rateLimited => l10n.accountFailureRateLimited,
  AccountFailureReason.serverNotConfigured =>
    l10n.accountFailureServerNotConfigured,
  AccountFailureReason.identityUnavailable =>
    l10n.accountFailureIdentityUnavailable,
  AccountFailureReason.nicknameTooShort => l10n.accountFailureNicknameTooShort,
  AccountFailureReason.nicknameTooLong => l10n.accountFailureNicknameTooLong,
  AccountFailureReason.nicknameCharacters =>
    l10n.accountFailureNicknameCharacters,
  AccountFailureReason.nicknameReserved => l10n.accountFailureNicknameReserved,
  AccountFailureReason.nicknameRequired => l10n.accountFailureNicknameRequired,
  AccountFailureReason.appNotVerified => l10n.accountFailureAppNotVerified,
  AccountFailureReason.passCodeUnknown => l10n.accountFailurePassCodeUnknown,
  AccountFailureReason.passCodeUsed => l10n.accountFailurePassCodeUsed,
  AccountFailureReason.passCodeEnded => l10n.accountFailurePassCodeEnded,
  AccountFailureReason.passRequired => l10n.accountFailurePassRequired,
  AccountFailureReason.otherAccount => l10n.accountFailureOtherAccount,
  AccountFailureReason.historyFull => l10n.accountFailureHistoryFull,
  AccountFailureReason.badResponse => l10n.accountFailureBadResponse,
};
