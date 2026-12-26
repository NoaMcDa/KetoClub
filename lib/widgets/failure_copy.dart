import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/services/platform/page_picker.dart';
import 'package:ketoclub/state/name_place_controller.dart';

/// The message for a menu-fetch failure (architecture.md §10).
///
/// [platform] names the source platform (e.g. "Wolt") and is required by
/// [MenuFetchFailureReason.notFound],
/// [MenuFetchFailureReason.platformNotRead] and
/// [MenuFetchFailureReason.platformChanged], and — as the site's host —
/// by every website reason (architecture.md D19); [statusCode] is required
/// by
/// [MenuFetchFailureReason.platformChanged]; [pdfFailure], when known,
/// says why [MenuFetchFailureReason.websitePdfUnread] could not read the
/// PDF (issue #284), each cause in its own words.
/// A caller that omits one where it is expected gets an empty
/// placeholder rather than a thrown error, since a failure screen must
/// never itself fail.
///
/// An exhaustive switch with no `default`: adding a reason without adding
/// its copy here is a compile error, never a silently collapsed message
/// (architecture.md §10, "collapsing reasons is a bug").
String fetchFailureMessage(
  MenuFetchFailureReason reason,
  AppLocalizations l10n, {
  String? platform,
  int? statusCode,
  MenuAnalysisFailureReason? pdfFailure,
}) => switch (reason) {
  MenuFetchFailureReason.offline => l10n.fetchFailedOffline,
  MenuFetchFailureReason.notFound => l10n.fetchFailedNotFound(platform ?? ''),
  MenuFetchFailureReason.platformChanged => l10n.fetchFailedPlatformChanged(
    platform ?? '',
    statusCode?.toString() ?? '',
  ),
  MenuFetchFailureReason.unsupportedSource => l10n.fetchFailedUnsupportedSource,
  MenuFetchFailureReason.backendUnreachable =>
    l10n.fetchFailedBackendUnreachable,
  MenuFetchFailureReason.backendUnavailable =>
    l10n.fetchFailedBackendUnavailable,
  MenuFetchFailureReason.scanNotSaved => l10n.fetchFailedScanNotSaved,
  MenuFetchFailureReason.menuNotFound => l10n.websiteMenuNotFound(
    platform ?? '',
  ),
  MenuFetchFailureReason.disallowedByRobots => l10n.websiteDisallowedByRobots(
    platform ?? '',
  ),
  MenuFetchFailureReason.jsOnlyPage => l10n.websiteJsOnlyPage(platform ?? ''),
  MenuFetchFailureReason.websiteUnreachable => l10n.websiteUnreachable(
    platform ?? '',
  ),
  MenuFetchFailureReason.websiteRefused => l10n.websiteRefused(platform ?? ''),
  MenuFetchFailureReason.websiteTooLarge => l10n.websiteTooLarge(
    platform ?? '',
  ),
  MenuFetchFailureReason.websiteRateLimited => l10n.websiteRateLimited(
    platform ?? '',
  ),
  MenuFetchFailureReason.backendRateLimited =>
    l10n.fetchFailedBackendRateLimited,
  MenuFetchFailureReason.websitePdfUnread =>
    pdfFailure == null
        ? l10n.websitePdfUnread(platform ?? '')
        : l10n.websitePdfUnreadBecause(
            platform ?? '',
            _websitePdfWhy(pdfFailure, l10n),
          ),
  MenuFetchFailureReason.notARestaurant => l10n.fetchFailedNotARestaurant(
    platform ?? '',
  ),
  MenuFetchFailureReason.websitePageNotFound => l10n.websitePageNotFound(
    platform ?? '',
  ),
  MenuFetchFailureReason.platformNotRead => l10n.fetchFailedPlatformNotRead(
    platform ?? '',
  ),
  MenuFetchFailureReason.placeMenuNotFound => l10n.fetchFailedPlaceMenuNotFound,
  MenuFetchFailureReason.placeMenuNoServer => l10n.fetchFailedPlaceMenuNoServer,
  MenuFetchFailureReason.placeMenuUnreadable =>
    l10n.fetchFailedPlaceMenuUnreadable,
  MenuFetchFailureReason.websiteNoServer => l10n.websiteNoServer(
    platform ?? '',
  ),
  MenuFetchFailureReason.websiteNoConsent => l10n.websiteNoConsent(
    platform ?? '',
  ),
};

/// The title of the page a menu-fetch failure leaves (issues #606, #623):
/// what went wrong, in a few words. The menu screen's app bar and the
/// browser tab carry it, over the restaurant's name or the site's host and
/// [fetchFailureMessage]'s sentence.
///
/// An exhaustive switch with no `default`, as [fetchFailureMessage], and
/// one title per reason, as there.
String fetchFailureTitle(
  MenuFetchFailureReason reason,
  AppLocalizations l10n,
) => switch (reason) {
  MenuFetchFailureReason.offline => l10n.fetchFailedOfflineTitle,
  MenuFetchFailureReason.notFound => l10n.fetchFailedNotFoundTitle,
  MenuFetchFailureReason.platformChanged =>
    l10n.fetchFailedPlatformChangedTitle,
  MenuFetchFailureReason.unsupportedSource =>
    l10n.fetchFailedUnsupportedSourceTitle,
  MenuFetchFailureReason.backendUnreachable =>
    l10n.fetchFailedBackendUnreachableTitle,
  MenuFetchFailureReason.backendUnavailable =>
    l10n.fetchFailedBackendUnavailableTitle,
  MenuFetchFailureReason.scanNotSaved => l10n.fetchFailedScanNotSavedTitle,
  MenuFetchFailureReason.menuNotFound => l10n.websiteMenuNotFoundTitle,
  MenuFetchFailureReason.disallowedByRobots =>
    l10n.websiteDisallowedByRobotsTitle,
  MenuFetchFailureReason.jsOnlyPage => l10n.websiteJsOnlyPageTitle,
  MenuFetchFailureReason.websiteUnreachable => l10n.websiteUnreachableTitle,
  MenuFetchFailureReason.websiteRefused => l10n.websiteRefusedTitle,
  MenuFetchFailureReason.websiteTooLarge => l10n.websiteTooLargeTitle,
  MenuFetchFailureReason.websiteRateLimited => l10n.websiteRateLimitedTitle,
  MenuFetchFailureReason.backendRateLimited =>
    l10n.fetchFailedBackendRateLimitedTitle,
  MenuFetchFailureReason.websitePdfUnread => l10n.websitePdfUnreadTitle,
  MenuFetchFailureReason.notARestaurant => l10n.fetchFailedNotARestaurantTitle,
  MenuFetchFailureReason.websitePageNotFound => l10n.websitePageNotFoundTitle,
  MenuFetchFailureReason.platformNotRead =>
    l10n.fetchFailedPlatformNotReadTitle,
  MenuFetchFailureReason.placeMenuNotFound =>
    l10n.fetchFailedPlaceMenuNotFoundTitle,
  MenuFetchFailureReason.placeMenuNoServer =>
    l10n.fetchFailedPlaceMenuNoServerTitle,
  MenuFetchFailureReason.placeMenuUnreadable =>
    l10n.fetchFailedPlaceMenuUnreadableTitle,
  MenuFetchFailureReason.websiteNoServer => l10n.websiteNoServerTitle,
  MenuFetchFailureReason.websiteNoConsent => l10n.websiteNoConsentTitle,
};

/// Why a website's PDF menu could not be read, one sentence per
/// [MenuAnalysisFailureReason] (issue #284).
String _websitePdfWhy(
  MenuAnalysisFailureReason reason,
  AppLocalizations l10n,
) => switch (reason) {
  MenuAnalysisFailureReason.notConfigured => l10n.websitePdfWhyNotConfigured,
  MenuAnalysisFailureReason.offline => l10n.websitePdfWhyOffline,
  MenuAnalysisFailureReason.timeout => l10n.websitePdfWhyTimeout,
  MenuAnalysisFailureReason.rateLimited => l10n.websitePdfWhyRateLimited,
  MenuAnalysisFailureReason.badResponse => l10n.websitePdfWhyBadResponse,
  MenuAnalysisFailureReason.unavailable => l10n.websitePdfWhyUnavailable,
  MenuAnalysisFailureReason.noDishesFound => l10n.websitePdfWhyNoDishesFound,
  MenuAnalysisFailureReason.backendUnreachable =>
    l10n.websitePdfWhyBackendUnreachable,
  MenuAnalysisFailureReason.consentWithheld =>
    l10n.websitePdfWhyConsentWithheld,
  MenuAnalysisFailureReason.tooLarge => l10n.websitePdfWhyTooLarge,
  MenuAnalysisFailureReason.unsupportedLanguage =>
    l10n.websitePdfWhyUnsupportedLanguage,
  MenuAnalysisFailureReason.otherLanguage => l10n.websitePdfWhyOtherLanguage,
};

/// The message for a page picker that collected nothing although the
/// user did not cancel it (issue #284).
///
/// An exhaustive switch with no `default`: adding a reason without adding
/// its copy here is a compile error, never a silently collapsed message
/// (architecture.md §10, "collapsing reasons is a bug").
String pagePickFailureMessage(
  PagePickFailureReason reason,
  AppLocalizations l10n,
) => switch (reason) {
  PagePickFailureReason.cameraDenied => l10n.scanPickCameraDenied,
  PagePickFailureReason.libraryDenied => l10n.scanPickLibraryDenied,
  PagePickFailureReason.failed => l10n.scanPickFailed,
  PagePickFailureReason.notAnImage => l10n.scanPickNotAnImage,
  PagePickFailureReason.notAPdf => l10n.scanPickNotAPdf,
};

/// The message for a menu-analysis failure (architecture.md §10).
///
/// [detail] is read only by [MenuAnalysisFailureReason.badResponse]; a
/// caller that omits it, or passes a blank one, gets the detail-free
/// sentence rather than "Komeet's analysis failed ()" — which is what
/// every rules-fallback banner rendered, since a `RulesEngine` carries no
/// detail to pass (issue #189).
///
/// An exhaustive switch with no `default`: adding a reason without adding
/// its copy here is a compile error, never a silently collapsed message
/// (architecture.md §10, "collapsing reasons is a bug").
String analysisFailureMessage(
  MenuAnalysisFailureReason reason,
  AppLocalizations l10n, {
  String? detail,
}) => switch (reason) {
  MenuAnalysisFailureReason.notConfigured => l10n.analysisNotConfigured,
  MenuAnalysisFailureReason.offline => l10n.analysisOffline,
  MenuAnalysisFailureReason.timeout => l10n.analysisTimeout,
  MenuAnalysisFailureReason.rateLimited => l10n.analysisRateLimited,
  MenuAnalysisFailureReason.badResponse =>
    detail == null || detail.trim().isEmpty
        ? l10n.analysisBadResponseNoDetail
        : l10n.analysisBadResponse(detail),
  MenuAnalysisFailureReason.unavailable => l10n.analysisUnavailable,
  MenuAnalysisFailureReason.noDishesFound => l10n.analysisNoDishesFound,
  MenuAnalysisFailureReason.backendUnreachable =>
    l10n.analysisBackendUnreachable,
  MenuAnalysisFailureReason.consentWithheld => l10n.analysisConsentWithheld,
  MenuAnalysisFailureReason.tooLarge => l10n.analysisTooLarge,
  MenuAnalysisFailureReason.unsupportedLanguage =>
    l10n.analysisUnsupportedLanguage,
  MenuAnalysisFailureReason.otherLanguage => l10n.analysisOtherLanguage,
};

/// The message for a street-search failure in the location picker (issue
/// #449, architecture.md D28).
///
/// Takes no placeholders: a status code on [PlaceSearchFailed] is for a
/// log, not for the user.
///
/// An exhaustive switch with no `default`: adding a reason without adding
/// its copy here is a compile error, never a silently collapsed message
/// (architecture.md §10, "collapsing reasons is a bug").
String placeSearchFailureMessage(
  PlaceSearchFailureReason reason,
  AppLocalizations l10n,
) => switch (reason) {
  PlaceSearchFailureReason.offline => l10n.placeSearchFailedOffline,
  PlaceSearchFailureReason.searchDown => l10n.placeSearchFailedSearchDown,
  PlaceSearchFailureReason.timeout => l10n.placeSearchFailedTimeout,
  PlaceSearchFailureReason.rateLimited => l10n.placeSearchFailedRateLimited,
  PlaceSearchFailureReason.backendUnreachable =>
    l10n.placeSearchFailedBackendUnreachable,
  PlaceSearchFailureReason.providerChanged =>
    l10n.placeSearchFailedProviderChanged,
};

/// The message for a failed restaurant search in the "Which restaurant is
/// this?" step (issue #651): the street search's reasons, in words about
/// places rather than streets.
///
/// An exhaustive switch with no `default` (architecture.md §10).
String restaurantSearchFailureMessage(
  PlaceSearchFailureReason reason,
  AppLocalizations l10n,
) => switch (reason) {
  PlaceSearchFailureReason.offline => l10n.namePlaceSearchFailedOffline,
  PlaceSearchFailureReason.searchDown => l10n.namePlaceSearchFailedSearchDown,
  PlaceSearchFailureReason.timeout => l10n.namePlaceSearchFailedTimeout,
  PlaceSearchFailureReason.rateLimited => l10n.namePlaceSearchFailedRateLimited,
  PlaceSearchFailureReason.backendUnreachable =>
    l10n.namePlaceSearchFailedBackendUnreachable,
  PlaceSearchFailureReason.providerChanged =>
    l10n.namePlaceSearchFailedProviderChanged,
};

/// The message for a named menu whose share did not land (issue #651):
/// each [MenuStoreFailureReason] in its own words, after saying the name
/// itself was saved.
///
/// An exhaustive switch with no `default` (architecture.md §10).
String placeShareFailureMessage(
  MenuStoreFailureReason reason,
  AppLocalizations l10n,
) => switch (reason) {
  MenuStoreFailureReason.notConfigured =>
    l10n.namePlaceShareFailedNotConfigured,
  MenuStoreFailureReason.tooLarge => l10n.namePlaceShareFailedTooLarge,
  MenuStoreFailureReason.timeout => l10n.namePlaceShareFailedTimeout,
  MenuStoreFailureReason.backendUnreachable =>
    l10n.namePlaceShareFailedBackendUnreachable,
  MenuStoreFailureReason.rateLimited => l10n.namePlaceShareFailedRateLimited,
  MenuStoreFailureReason.rejected => l10n.namePlaceShareFailedRejected,
  MenuStoreFailureReason.appNotVerified =>
    l10n.namePlaceShareFailedAppNotVerified,
  MenuStoreFailureReason.badResponse => l10n.namePlaceShareFailedBadResponse,
  MenuStoreFailureReason.signedOut => l10n.namePlaceShareFailedSignedOut,
};

/// What the menu screen says once the "Which restaurant is this?" step
/// closed with [outcome] (issue #651), the place called [name]; null for
/// a failed share, which the step itself shows and never closes on.
///
/// Every [PlaceKeptReason] has its own words (architecture.md §10).
String? placeNamingMessage(
  PlaceNamingOutcome outcome,
  String name,
  AppLocalizations l10n,
) => switch (outcome) {
  PlaceNamedAndShared(created: true) => l10n.namePlaceDoneShared(name),
  PlaceNamedAndShared(created: false) => l10n.namePlaceDoneReplaced(name),
  PlaceSentForReview() => l10n.namePlaceDoneSentForReview(name),
  PlaceShareFailed() => null,
  PlaceNamedOnDevice(:final reason) => switch (reason) {
    PlaceKeptReason.notShared => l10n.namePlaceDoneKeptNotShared(name),
    PlaceKeptReason.consentOff => l10n.namePlaceDoneKeptConsentOff(name),
    PlaceKeptReason.languageNotServed => l10n.namePlaceDoneKeptLanguage(name),
    PlaceKeptReason.outsideMap => l10n.namePlaceDoneKeptOutsideMap(name),
    PlaceKeptReason.noStore => l10n.namePlaceDoneKeptNoStore(name),
    PlaceKeptReason.signedOut => l10n.namePlaceDoneKeptSignedOut(name),
  },
};
