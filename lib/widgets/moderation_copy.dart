import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/services/community/moderation_client.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/widgets/suggestion_copy.dart';

/// The label of a report's [reason] (issue #660), on the report sheet and
/// in the operator's queue.
String reportReasonLabel(AppLocalizations l10n, ReportReason reason) =>
    switch (reason) {
      ReportReason.incorrect => l10n.reportReasonIncorrect,
      ReportReason.closed => l10n.reportReasonClosed,
      ReportReason.offensive => l10n.reportReasonOffensive,
      ReportReason.spam => l10n.reportReasonSpam,
      ReportReason.other => l10n.reportReasonOther,
    };

/// The label of a reason the backend named [wire]: its [ReportReason]'s,
/// or [wire] itself for a reason this build does not know.
String reportReasonWireLabel(AppLocalizations l10n, String wire) {
  for (final reason in ReportReason.values) {
    if (reason.name == wire) return reportReasonLabel(l10n, reason);
  }
  return wire;
}

/// The line a report's failure reads as: one string per
/// [ReportFailureReason], none shared, in both languages.
String reportFailureCopy(AppLocalizations l10n, ReportFailureReason reason) =>
    switch (reason) {
      ReportFailureReason.notConfigured => l10n.reportFailureNotConfigured,
      ReportFailureReason.backendUnreachable =>
        l10n.reportFailureBackendUnreachable,
      ReportFailureReason.timeout => l10n.reportFailureTimeout,
      ReportFailureReason.rateLimited => l10n.reportFailureRateLimited,
      ReportFailureReason.notFound => l10n.reportFailureNotFound,
      ReportFailureReason.appNotVerified => l10n.reportFailureAppNotVerified,
      ReportFailureReason.badResponse => l10n.reportFailureBadResponse,
    };

/// The line a moderation call's failure reads as: one string per
/// [ModerationFailureReason], none shared, in both languages.
String moderationFailureCopy(
  AppLocalizations l10n,
  ModerationFailureReason reason,
) => switch (reason) {
  ModerationFailureReason.notConfigured => l10n.moderationFailureNotConfigured,
  ModerationFailureReason.backendUnreachable =>
    l10n.moderationFailureBackendUnreachable,
  ModerationFailureReason.timeout => l10n.moderationFailureTimeout,
  ModerationFailureReason.tokenRejected => l10n.moderationFailureTokenRejected,
  ModerationFailureReason.tooManyAttempts =>
    l10n.moderationFailureTooManyAttempts,
  ModerationFailureReason.serverNotConfigured =>
    l10n.moderationFailureServerNotConfigured,
  ModerationFailureReason.notFound => l10n.moderationFailureNotFound,
  ModerationFailureReason.alreadyDecided =>
    l10n.moderationFailureAlreadyDecided,
  ModerationFailureReason.notEditable => l10n.moderationFailureNotEditable,
  ModerationFailureReason.passesOff => l10n.moderationFailurePassesOff,
  ModerationFailureReason.badResponse => l10n.moderationFailureBadResponse,
};

/// The label of an item's [kind] in the operator's queue.
String moderationKindLabel(AppLocalizations l10n, String kind) {
  if (kind == restaurantReportKind) return l10n.moderationKindRestaurantReport;
  if (kind == menuReplacementKind) return l10n.moderationKindMenuReplacement;
  final suggestion = SuggestionKind.tryParse(kind);
  return suggestion == null
      ? l10n.moderationKindOther(kind)
      : suggestionKindLabel(l10n, suggestion);
}
