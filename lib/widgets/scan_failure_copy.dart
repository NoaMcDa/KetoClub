import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/failures.dart';

/// The message for a scan that produced no menu (architecture.md §10, D15;
/// issue #82).
///
/// Separate from `analysisFailureMessage` because that copy ends "Showing
/// rule-based results", and a photographed menu has no rules fallback: the
/// rule engine needs text the pages do not have, so nothing is shown at
/// all. These sentences say instead that the pages are kept.
///
/// [MenuAnalysisFailureReason.notConfigured] says reading photographs is
/// not available yet (D32): a build with no backend has no reader at all,
/// and a KetoClub server with no Tesseract answers it to photographs (D33,
/// #506). The Scan tab offers no Retry for it, nor for
/// [MenuAnalysisFailureReason.unsupportedLanguage] (D40): the same pages
/// are in the same language the next time.
///
/// An exhaustive switch with no `default`: adding a reason without adding
/// its scan copy here is a compile error, never a silently collapsed
/// message (architecture.md §10, "collapsing reasons is a bug").
String scanFailureMessage(
  MenuAnalysisFailureReason reason,
  AppLocalizations l10n,
) => switch (reason) {
  MenuAnalysisFailureReason.notConfigured => l10n.scanScreenPhotosNotAvailable,
  MenuAnalysisFailureReason.offline => l10n.scanScreenFailureOffline,
  MenuAnalysisFailureReason.timeout => l10n.scanScreenFailureTimeout,
  MenuAnalysisFailureReason.rateLimited => l10n.scanScreenFailureRateLimited,
  MenuAnalysisFailureReason.badResponse => l10n.scanScreenFailureBadResponse,
  MenuAnalysisFailureReason.unavailable => l10n.scanScreenFailureUnavailable,
  MenuAnalysisFailureReason.noDishesFound =>
    l10n.scanScreenFailureNoDishesFound,
  MenuAnalysisFailureReason.backendUnreachable =>
    l10n.scanScreenFailureBackendUnreachable,
  MenuAnalysisFailureReason.consentWithheld =>
    l10n.scanScreenFailureConsentWithheld,
  MenuAnalysisFailureReason.tooLarge => l10n.scanScreenFailureTooLarge,
  MenuAnalysisFailureReason.unsupportedLanguage =>
    l10n.scanScreenFailureUnsupportedLanguage,
};
