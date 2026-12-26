import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';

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
/// and a Komeet server with no Tesseract answers it to photographs (D33,
/// #506). The Scan tab offers no Retry for it, nor for
/// [MenuAnalysisFailureReason.unsupportedLanguage] (D40) or
/// [MenuAnalysisFailureReason.otherLanguage] (issue #632): the same pages
/// are in the same language the next time.
///
/// A [MenuAnalysisFailureReason.noDishesFound] the server explained
/// ([problem], issue #588) has its own sentence: a page too small to read, no
/// writing on any page, or a text that is no menu (D111). [pageCount] is how
/// many pages the scan holds, so one page is "this page" and several "these
/// pages" (issue #587); without it the copy speaks of several. With [allPdf],
/// every page is a PDF, and the sentence for no dish says nothing about photos
/// (issue #934).
///
/// An exhaustive switch with no `default`: adding a reason without adding
/// its scan copy here is a compile error, never a silently collapsed
/// message (architecture.md §10, "collapsing reasons is a bug").
String scanFailureMessage(
  MenuAnalysisFailureReason reason,
  AppLocalizations l10n, {
  ScanReadProblem? problem,
  int pageCount = 2,
  bool allPdf = false,
}) => switch (reason) {
  MenuAnalysisFailureReason.notConfigured => l10n.scanScreenPhotosNotAvailable,
  MenuAnalysisFailureReason.offline => l10n.scanScreenFailureOffline,
  MenuAnalysisFailureReason.timeout => l10n.scanScreenFailureTimeout,
  MenuAnalysisFailureReason.rateLimited => l10n.scanScreenFailureRateLimited,
  MenuAnalysisFailureReason.badResponse => l10n.scanScreenFailureBadResponse,
  MenuAnalysisFailureReason.unavailable => l10n.scanScreenFailureUnavailable,
  MenuAnalysisFailureReason.noDishesFound => switch (problem) {
    null when allPdf => l10n.scanScreenFailureNoDishesInPdf(pageCount),
    null => l10n.scanScreenFailureNoDishesFound,
    ScanReadProblem.tooSmall => l10n.scanScreenFailureTooSmall(pageCount),
    ScanReadProblem.noText => l10n.scanScreenFailureNoText(pageCount),
    ScanReadProblem.notAMenu => l10n.scanScreenFailureNotAMenu(pageCount),
  },
  MenuAnalysisFailureReason.backendUnreachable =>
    l10n.scanScreenFailureBackendUnreachable,
  MenuAnalysisFailureReason.consentWithheld =>
    l10n.scanScreenFailureConsentWithheld,
  MenuAnalysisFailureReason.tooLarge => l10n.scanScreenFailureTooLarge(
    pageCount,
  ),
  MenuAnalysisFailureReason.unsupportedLanguage =>
    l10n.scanScreenFailureUnsupportedLanguage,
  MenuAnalysisFailureReason.otherLanguage =>
    l10n.scanScreenFailureOtherLanguage,
};
