import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/services/community/dish_confirmation_client.dart';

/// The line a shared dish's answer reads as (issue #656): counted, a
/// repeat that counted nothing, or why it was not shared. One string per
/// [DishConfirmationFailureReason], none shared, in both languages.
String dishConfirmResultCopy(AppLocalizations l10n, DishConfirmResult result) =>
    switch (result) {
      DishConfirmed(counted: true) => l10n.dishConfirmCounted,
      DishConfirmed(counted: false) => l10n.dishConfirmRepeat,
      DishConfirmFailed(:final reason) => dishConfirmFailureCopy(l10n, reason),
    };

/// The line a confirmation that was not shared reads as, for [reason].
String dishConfirmFailureCopy(
  AppLocalizations l10n,
  DishConfirmationFailureReason reason,
) => switch (reason) {
  DishConfirmationFailureReason.notConfigured =>
    l10n.dishConfirmFailureNotConfigured,
  DishConfirmationFailureReason.timeout => l10n.dishConfirmFailureTimeout,
  DishConfirmationFailureReason.backendUnreachable =>
    l10n.dishConfirmFailureBackendUnreachable,
  DishConfirmationFailureReason.rateLimited =>
    l10n.dishConfirmFailureRateLimited,
  DishConfirmationFailureReason.restaurantNotFound =>
    l10n.dishConfirmFailureRestaurantNotFound,
  DishConfirmationFailureReason.dishNotFound =>
    l10n.dishConfirmFailureDishNotFound,
  DishConfirmationFailureReason.full => l10n.dishConfirmFailureFull,
  DishConfirmationFailureReason.rejected => l10n.dishConfirmFailureRejected,
  DishConfirmationFailureReason.appNotVerified =>
    l10n.dishConfirmFailureAppNotVerified,
  DishConfirmationFailureReason.notOffered => l10n.dishConfirmFailureNotOffered,
  DishConfirmationFailureReason.badResponse =>
    l10n.dishConfirmFailureBadResponse,
};
