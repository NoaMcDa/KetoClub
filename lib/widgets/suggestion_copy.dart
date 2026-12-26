import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';

/// What a [SuggestionKind] is called (issue #662).
String suggestionKindLabel(AppLocalizations l10n, SuggestionKind kind) =>
    switch (kind) {
      SuggestionKind.waiterLine => l10n.suggestKindWaiterLine,
      SuggestionKind.outdatedMenu => l10n.suggestKindOutdatedMenu,
      SuggestionKind.placeCorrection => l10n.suggestKindPlaceCorrection,
      SuggestionKind.newRestaurant => l10n.suggestKindNewRestaurant,
    };

/// Where one of the person's own suggestions stands, in their words.
String suggestionStatusLabel(
  AppLocalizations l10n,
  ContributionStatus status,
) => switch (status) {
  ContributionStatus.pending => l10n.mySuggestionStatusPending,
  ContributionStatus.approved => l10n.mySuggestionStatusApproved,
  ContributionStatus.rejected => l10n.mySuggestionStatusRejected,
  ContributionStatus.removed => l10n.mySuggestionStatusRemoved,
};

/// Why a suggestion was not sent: one distinct sentence per
/// [SuggestionFailureReason], and for a refused one ([problem]) the rule
/// the content broke.
String suggestionFailureCopy(
  AppLocalizations l10n,
  SuggestionFailureReason reason, {
  String? problem,
}) => switch (reason) {
  SuggestionFailureReason.notConfigured => l10n.suggestFailureNotConfigured,
  SuggestionFailureReason.signInUnavailable =>
    l10n.suggestFailureSignInUnavailable,
  SuggestionFailureReason.signedOut => l10n.suggestFailureSignedOut,
  SuggestionFailureReason.backendUnreachable =>
    l10n.suggestFailureBackendUnreachable,
  SuggestionFailureReason.timeout => l10n.suggestFailureTimeout,
  SuggestionFailureReason.rateLimited => l10n.suggestFailureRateLimited,
  SuggestionFailureReason.notFound => l10n.suggestFailureNotFound,
  SuggestionFailureReason.rejected => suggestionProblemCopy(l10n, problem),
  SuggestionFailureReason.appNotVerified => l10n.suggestFailureAppNotVerified,
  SuggestionFailureReason.badResponse => l10n.suggestFailureBadResponse,
};

/// Why the person's own suggestions could not be read: as
/// [suggestionFailureCopy], in words about reading, since nothing was being
/// sent (issue #934).
String mySuggestionsFailureCopy(
  AppLocalizations l10n,
  SuggestionFailureReason reason,
) => switch (reason) {
  SuggestionFailureReason.signedOut => l10n.mySuggestionsSignIn,
  SuggestionFailureReason.backendUnreachable =>
    l10n.accountFailureBackendUnreachable,
  SuggestionFailureReason.timeout => l10n.accountFailureTimeout,
  SuggestionFailureReason.rateLimited => l10n.accountFailureRateLimited,
  SuggestionFailureReason.appNotVerified => l10n.accountFailureAppNotVerified,
  SuggestionFailureReason.badResponse ||
  // Never the answer to a read.
  SuggestionFailureReason.notFound ||
  SuggestionFailureReason.rejected => l10n.accountFailureBadResponse,
  SuggestionFailureReason.notConfigured ||
  SuggestionFailureReason.signInUnavailable => suggestionFailureCopy(
    l10n,
    reason,
  ),
};

/// The rule a refused suggestion broke, named by the backend's
/// [problem]; a rule this build does not know reads as a general refusal.
String suggestionProblemCopy(AppLocalizations l10n, String? problem) =>
    switch (problem) {
      'textTooShort' => l10n.suggestProblemTextTooShort,
      'dishRequired' => l10n.suggestProblemDishRequired,
      'textTooLong' => l10n.suggestProblemTextTooLong,
      'fieldTooLong' => l10n.suggestProblemFieldTooLong,
      'nothingToChange' => l10n.suggestProblemNothingToChange,
      'nameRequired' => l10n.suggestProblemNameRequired,
      'linkInvalid' => l10n.suggestProblemLinkInvalid,
      'dishNotFound' => l10n.suggestProblemDishNotFound,
      _ => l10n.suggestProblemOther,
    };
