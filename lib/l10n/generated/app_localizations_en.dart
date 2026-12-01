// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get settingsTitle => 'Settings';

  @override
  String get actionRetry => 'Try again';

  @override
  String get actionReport => 'Report this';

  @override
  String get actionOpenSettings => 'Open Settings';

  @override
  String get actionCopy => 'Copy';

  @override
  String get actionCopied => 'Copied';

  @override
  String get actionRefreshMenu => 'Refresh menu';

  @override
  String get actionBackToSearch => 'Back to search';

  @override
  String get offlineBannerMessage => 'No internet connection.';

  @override
  String get actionShareMenu => 'Share menu';

  @override
  String get actionMoreMenuOptions => 'More options';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get venueSearchLabel => 'Find a restaurant';

  @override
  String get venueSearchHint => 'Search by name, or paste a Wolt link';

  @override
  String get venueSearchInvalid =>
      'KetoClub cannot read a menu from that yet. Paste a Wolt restaurant link or its slug.';

  @override
  String get venueSearchOpenLink => 'Open link';

  @override
  String venueSearchContinueWith(String venue) {
    return 'Continue with $venue';
  }

  @override
  String get menuLoading => 'Reading the menu…';

  @override
  String get menuEmpty => 'This menu has no dishes.';

  @override
  String get menuProgressAnalysing => 'Analysing the menu…';

  @override
  String get menuProgressAskingAi => 'Asking the AI…';

  @override
  String get menuProgressApplyingRules => 'Applying the rules…';

  @override
  String get filterGreenOnly => 'Order as-is only';

  @override
  String get filterGreenAndYellow => 'As-is and with changes';

  @override
  String get filterAll => 'Everything';

  @override
  String redGroupTitle(int count) {
    return 'Skip ($count)';
  }

  @override
  String unclassifiedTitle(int count) {
    return 'Not read ($count)';
  }

  @override
  String get unclassifiedExplain =>
      'KetoClub saw these dishes but could not place them. Read them yourself before ordering.';

  @override
  String get unclassifiedBadge => 'Not classified';

  @override
  String get engineChipAi => 'AI';

  @override
  String get engineChipRules => 'Rules';

  @override
  String get rulesNotVerifiedHint => 'Rule-based result, not AI-verified.';

  @override
  String cachedFrom(String date) {
    return 'Showing the menu saved on $date.';
  }

  @override
  String get verdictOrderAsIs => 'Order as-is';

  @override
  String get verdictModifiable => 'With changes';

  @override
  String get verdictNonKeto => 'Skip';

  @override
  String get dishCardFullScreen => 'Full screen';

  @override
  String dishCardFullScreenSemanticLabel(String dish) {
    return 'Show the waiter card for $dish';
  }

  @override
  String get waiterCardTitle => 'Say this to the waiter';

  @override
  String get settingsAiPrivacy => 'AI & privacy';

  @override
  String get settingsConsentTitle => 'What leaves this device';

  @override
  String get settingsConsentBody =>
      'AI analysis is on by default: when you open or paste a menu, dish names, descriptions and option labels are sent to KetoClub\'s server, which analyses them itself or, depending on how it is set up, forwards them to Google\'s Gemini API. Scanned pages are read, and questions you type about a menu are answered, by Google\'s Gemini API. Nothing about you or your history is sent otherwise. Your position is sent to Wolt only when you search nearby, and is not stored. There are no analytics. The menu, its analysis, the venue name and city are also stored on KetoClub\'s server, with nothing that identifies you, so others can find them. The server may also keep dish text and the verdicts it gave, with nothing that identifies you, to measure and improve its classifier. Untick this to keep every menu on this device.';

  @override
  String get consentDisclosureBody =>
      'AI analysis is on by default: when you open or paste a menu, dish names, descriptions and option labels are sent to KetoClub\'s server, which analyses them itself or, depending on how it is set up, forwards them to Google\'s Gemini API. Scanned pages are read, and questions you type about a menu are answered, by Google\'s Gemini API. Nothing about you or your history is sent otherwise. Your position is sent to Wolt only when you search nearby, and is not stored. There are no analytics. The menu, its analysis, the venue name and city are also stored on KetoClub\'s server, with nothing that identifies you, so others can find them. The server may also keep dish text and the verdicts it gave, with nothing that identifies you, to measure and improve its classifier. Tap Turn off to keep every menu on this device.';

  @override
  String get settingsConsentAccept => 'Allow AI analysis';

  @override
  String get consentDisclosureOk => 'OK';

  @override
  String get consentDisclosureTurnOff => 'Turn off';

  @override
  String get settingsConsentBodyDirect =>
      'AI analysis is on by default: when you open or paste a menu, dish names, descriptions and option labels — and any questions you type about a menu — are sent straight from this device to Google\'s Gemini API, using your own API key. Nothing about you or your history is sent otherwise. Your position is sent to Wolt only when you search nearby, and is not stored. There are no analytics. The menu, its analysis, the venue name and city are also stored on KetoClub\'s server, with nothing that identifies you, so others can find them. Untick this to keep every menu on this device.';

  @override
  String get consentDisclosureBodyDirect =>
      'AI analysis is on by default: when you open or paste a menu, dish names, descriptions and option labels — and any questions you type about a menu — are sent straight from this device to Google\'s Gemini API, using your own API key. Nothing about you or your history is sent otherwise. Your position is sent to Wolt only when you search nearby, and is not stored. There are no analytics. The menu, its analysis, the venue name and city are also stored on KetoClub\'s server, with nothing that identifies you, so others can find them. Tap Turn off to keep every menu on this device.';

  @override
  String get settingsConsentBodyDirectViaBackend =>
      'AI analysis is on by default: when you open or paste a menu, dish names, descriptions and option labels are sent to KetoClub\'s server, which analyses them itself or, depending on how it is set up, forwards them to Google\'s Gemini API. Scanned pages are read, and questions you type about a menu are answered, by Google\'s Gemini API. Your own API key is used only if the server cannot be reached. Nothing about you or your history is sent otherwise. Your position is sent to Wolt only when you search nearby, and is not stored. There are no analytics. The menu, its analysis, the venue name and city are also stored on KetoClub\'s server, with nothing that identifies you, so others can find them. The server may also keep dish text and the verdicts it gave, with nothing that identifies you, to measure and improve its classifier. Untick this to keep every menu on this device.';

  @override
  String get consentDisclosureBodyDirectViaBackend =>
      'AI analysis is on by default: when you open or paste a menu, dish names, descriptions and option labels are sent to KetoClub\'s server, which analyses them itself or, depending on how it is set up, forwards them to Google\'s Gemini API. Scanned pages are read, and questions you type about a menu are answered, by Google\'s Gemini API. Your own API key is used only if the server cannot be reached. Nothing about you or your history is sent otherwise. Your position is sent to Wolt only when you search nearby, and is not stored. There are no analytics. The menu, its analysis, the venue name and city are also stored on KetoClub\'s server, with nothing that identifies you, so others can find them. The server may also keep dish text and the verdicts it gave, with nothing that identifies you, to measure and improve its classifier. Tap Turn off to keep every menu on this device.';

  @override
  String get settingsKeySection => 'Gemini API key';

  @override
  String get settingsKeyBody =>
      'On this phone, AI analysis calls Google\'s Gemini API directly with your own key. You can create one for free in Google AI Studio. It is kept in this device\'s secure storage and sent only to Google.';

  @override
  String get settingsKeyBodyViaBackend =>
      'On this phone, AI analysis goes to KetoClub\'s server first. Your own key is used only if the server cannot be reached: then this device calls Google\'s Gemini API directly with it. You can create one for free in Google AI Studio. It is kept in this device\'s secure storage and sent only to Google.';

  @override
  String get settingsKeyHint => 'Paste your Gemini API key';

  @override
  String get settingsKeySave => 'Save key';

  @override
  String get settingsKeyPresent => 'A key is saved on this device.';

  @override
  String get settingsKeyAbsent =>
      'No key saved. KetoClub will use on-device rules.';

  @override
  String get settingsKeyDelete => 'Remove key';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageSystem => 'Match my device';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsLanguageHebrew => 'Hebrew';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsAppearanceSystem => 'Follow device theme';

  @override
  String get settingsAppearanceLight => 'Light';

  @override
  String get settingsAppearanceDark => 'Dark';

  @override
  String get settingsNetCarbLimit => 'Net carb limit';

  @override
  String get settingsNetCarbLimitBody =>
      'Dishes above this are never green. Changing it re-analyses the next menu you open.';

  @override
  String settingsNetCarbLimitValue(int grams) {
    return '$grams g';
  }

  @override
  String get settingsNetCarbLimitDecrease => 'Lower the net carb limit';

  @override
  String get settingsNetCarbLimitIncrease => 'Raise the net carb limit';

  @override
  String get settingsKetoRules => 'Your keto rules';

  @override
  String get settingsKetoRulesBody =>
      'Each rule you turn on applies from the next menu you open.';

  @override
  String get settingsSeedOilFree => 'Strict seed-oil free';

  @override
  String get settingsSeedOilFreeHint =>
      'Flags canola, sunflower and soybean oil in fried dishes.';

  @override
  String get settingsDairyFree => 'Dairy-free keto';

  @override
  String get settingsDairyFreeHint =>
      'Treats cream, butter and cheese as a modification.';

  @override
  String get settingsCarnivoreOnly => 'Carnivore only';

  @override
  String get settingsCarnivoreOnlyHint =>
      'Greens only meat, fish, eggs — vegetables become yellow.';

  @override
  String get settingsFilter => 'Default filter';

  @override
  String get settingsCacheSection => 'Recent menus';

  @override
  String settingsCacheSummary(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count menus in your Recent list',
      one: '1 menu in your Recent list',
    );
    return '$_temp0';
  }

  @override
  String get settingsClearCache => 'Clear saved menus';

  @override
  String get settingsClearCacheConfirmTitle => 'Clear saved menus?';

  @override
  String get settingsClearCacheConfirmBody =>
      'This removes every menu saved on this device and clears your Recent list, including any menu you can currently open offline. Open a venue again to save it.';

  @override
  String get settingsClearCacheConfirmAction => 'Clear';

  @override
  String get settingsCacheCleared => 'Saved menus and Recent list cleared.';

  @override
  String get settingsAboutSection => 'About';

  @override
  String get settingsAboutVersion => 'Version';

  @override
  String settingsAboutVersionValue(String version, String build) {
    return '$version (build $build)';
  }

  @override
  String get settingsAboutLicences => 'Open-source licences';

  @override
  String get settingsAboutPrivacy => 'Privacy';

  @override
  String get settingsAboutReport => 'Report a problem';

  @override
  String get settingsAboutReportHint =>
      'Opens KetoClub\'s issue tracker on GitHub';

  @override
  String get settingsAboutLinkFailed => 'Could not open the link.';

  @override
  String get fetchFailedOffline =>
      'No connection, so the menu could not be read.';

  @override
  String fetchFailedBlockedByBrowser(String platform) {
    return 'A web browser cannot read $platform menus: $platform blocks requests from other websites. Open this link in the KetoClub phone app instead.';
  }

  @override
  String fetchFailedNotFound(String platform) {
    return 'No venue found on $platform. Check the link.';
  }

  @override
  String fetchFailedNotARestaurant(String platform) {
    return '$platform lists this place as a shop, not a restaurant, so there is no menu for KetoClub to read.';
  }

  @override
  String fetchFailedPlatformChanged(String platform, String statusCode) {
    return '$platform changed its menu format (HTTP $statusCode), so KetoClub could not read it. Please report this.';
  }

  @override
  String get fetchFailedUnsupportedSource =>
      'KetoClub cannot read menus from that site yet.';

  @override
  String get fetchFailedBackendUnreachable =>
      'KetoClub\'s server could not be reached, so the menu could not be read.';

  @override
  String get venueSearchFailedOffline =>
      'No connection, so KetoClub could not search for restaurants.';

  @override
  String get venueSearchFailedTimeout =>
      'Wolt took too long to answer the search. Try again in a moment.';

  @override
  String get venueSearchFailedRateLimited =>
      'Too many searches in a row. Wait a minute, then try again.';

  @override
  String get venueSearchFailedPlatformChanged =>
      'Wolt changed how its restaurant search works, so KetoClub could not read the results. Please report this.';

  @override
  String get venueSearchFailedBlockedByBrowser =>
      'A web browser cannot search Wolt directly. Use the KetoClub phone app, or paste a Wolt link instead.';

  @override
  String get venueSearchFailedBackendUnreachable =>
      'KetoClub\'s server could not be reached, so the search could not run.';

  @override
  String get analysisNotConfigured =>
      'AI analysis is not available on this build or server. Showing rule-based results.';

  @override
  String get analysisOffline => 'Offline. Showing rule-based results.';

  @override
  String get analysisTimeout =>
      'The AI model was too slow. Showing rule-based results.';

  @override
  String get analysisRateLimited =>
      'The daily AI limit is used up. Showing rule-based results.';

  @override
  String analysisBadResponse(String detail) {
    return 'AI analysis failed ($detail). Showing rule-based results.';
  }

  @override
  String get analysisBadResponseNoDetail =>
      'The AI model gave an unusable answer. Showing rule-based results.';

  @override
  String get analysisUnavailable =>
      'The AI service is busy right now. Showing rule-based results. Try again in a minute.';

  @override
  String get analysisNoDishesFound =>
      'The AI could not identify any dishes on this menu.';

  @override
  String get analysisBackendUnreachable =>
      'KetoClub\'s server could not be reached. Showing rule-based results.';

  @override
  String get analysisConsentWithheld =>
      'Allow AI analysis in Settings to analyse this menu. Showing rule-based results.';

  @override
  String get analysisApiKeyMissing =>
      'Add your Gemini API key in Settings to analyse this menu. Showing rule-based results.';

  @override
  String get analysisApiKeyRejected =>
      'Gemini rejected your API key. Check it in Settings. Showing rule-based results.';

  @override
  String pillSemanticLabel(String verdict) {
    return 'Verdict: $verdict';
  }

  @override
  String get dishCardAskWaiter => 'Ask your waiter';

  @override
  String get dishCardHideScript => 'Hide the waiter script';

  @override
  String get dishCardScriptFallback =>
      'Ask your waiter about a keto-friendly substitution.';

  @override
  String netCarbsChipLabel(String grams) {
    return '~${grams}g net carbs (estimate)';
  }

  @override
  String netCarbsChipSemanticLabel(String grams) {
    return 'Estimated net carbs, not confirmed: $grams grams';
  }

  @override
  String engineChipAiSemanticLabel(String model) {
    return 'AI engine, model $model';
  }

  @override
  String engineChipRulesSemanticLabel(String reason) {
    return 'Rules engine, not AI-verified: $reason';
  }

  @override
  String engineChipModelSemanticLabel(String name, String version) {
    return '$name classifier, version $version';
  }

  @override
  String get engineChipReasonNotConfigured => 'not configured';

  @override
  String get engineChipReasonOffline => 'offline';

  @override
  String get engineChipReasonTimeout => 'timeout';

  @override
  String get engineChipReasonRateLimited => 'rate limited';

  @override
  String get engineChipReasonBadResponse => 'AI error';

  @override
  String get engineChipReasonNoDishesFound => 'no dishes found';

  @override
  String get engineChipReasonBackendUnreachable => 'server unreachable';

  @override
  String get engineChipReasonConsentWithheld => 'AI not allowed';

  @override
  String get navExplore => 'Explore';

  @override
  String get navScan => 'Scan';

  @override
  String get navSaved => 'Recent';

  @override
  String get navSettings => 'Settings';

  @override
  String get savedPlaceholderTitle => 'Recent menus';

  @override
  String get savedPlaceholderBody =>
      'Every menu you open is listed here with its score and counts until you remove it. Menus opened in the last day also work offline.';

  @override
  String get savedLoading => 'Loading your recent menus…';

  @override
  String savedEntryDishCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dishes',
      one: '1 dish',
    );
    return '$_temp0';
  }

  @override
  String get savedRemove => 'Remove';

  @override
  String savedRemoveSemanticLabel(String venue) {
    return 'Remove $venue';
  }

  @override
  String savedRemovedMessage(String venue) {
    return 'Removed $venue.';
  }

  @override
  String savedExpiresMinutes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Expires in $count minutes',
      one: 'Expires in 1 minute',
    );
    return '$_temp0';
  }

  @override
  String savedExpiresHours(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Expires in $count hours',
      one: 'Expires in 1 hour',
    );
    return '$_temp0';
  }

  @override
  String savedExpiresDays(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Expires in $count days',
      one: 'Expires in 1 day',
    );
    return '$_temp0';
  }

  @override
  String get savedExpired => 'Expired, refreshes when opened';

  @override
  String get savedKept => 'Kept, no expiry';

  @override
  String get savedKeep => 'Keep';

  @override
  String savedKeepSemanticLabel(String venue) {
    return 'Keep $venue past its expiry';
  }

  @override
  String get savedUnkeep => 'Stop keeping';

  @override
  String savedUnkeepSemanticLabel(String venue) {
    return 'Stop keeping $venue';
  }

  @override
  String get savedUndo => 'Undo';

  @override
  String get savedOpenedJustNow => 'Opened just now';

  @override
  String savedOpenedAgo(String age) {
    return 'Opened $age';
  }

  @override
  String savedOpenCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Opened $count times',
      one: 'Opened once',
    );
    return '$_temp0';
  }

  @override
  String get savedNotOnDevice => 'Not on this device, opens online';

  @override
  String get savedScanGone => 'No longer on this device';

  @override
  String get savedRename => 'Rename';

  @override
  String savedRenameSemanticLabel(String venue) {
    return 'Rename $venue';
  }

  @override
  String get discoveryTitle => 'Where to eat';

  @override
  String get discoveryEmptyTitle => 'Find somewhere to eat';

  @override
  String get discoveryEmptyBody =>
      'Use your location or choose a city to see restaurants nearby, search by name, or paste a Wolt link above to open its keto-classified menu.';

  @override
  String get discoveryDrinksGuideCard =>
      'Ordering a drink? Bar and coffee guide';

  @override
  String get discoveryLookingAround => 'Looking around';

  @override
  String discoveryNameSearchAround(String place) {
    return 'Searching around $place. Choose a location to search somewhere else.';
  }

  @override
  String get discoveryAroundYou => 'Your location';

  @override
  String get discoveryLocationInvite => 'Tap to use your location';

  @override
  String get discoveryUseLocation => 'Use my location';

  @override
  String get discoveryChipKetoEightPlus => 'Keto 8+';

  @override
  String get discoveryChipKetoEightPlusHint =>
      'Needs scores first: they appear as the list is scored, or when you open a restaurant.';

  @override
  String get discoveryChipOpenNow => 'Open now';

  @override
  String get discoveryChooseLocation => 'Choose a location';

  @override
  String get discoveryChipAnyDistance => 'Any distance';

  @override
  String discoveryChipWithinKm(int km) {
    return 'Within $km km';
  }

  @override
  String get discoveryChipDistanceTooltip => 'Filter by distance';

  @override
  String get locationPickerTitle => 'Where do you want to eat?';

  @override
  String get locationPickerUseDevice => 'Use my current location';

  @override
  String get locationPickerSearchLabel => 'Search for a city or a street';

  @override
  String get locationPickerNoMatch =>
      'No city matches that. Try another spelling.';

  @override
  String get locationPickerNoCityTryStreets =>
      'No city by that name. Search the streets instead:';

  @override
  String locationPickerStreetSearch(String query) {
    return 'Search streets for “$query”';
  }

  @override
  String get locationPickerStreetCaptionBackend =>
      'Sends what you typed to KetoClub\'s server and to Photon, an OpenStreetMap search service.';

  @override
  String get locationPickerStreetCaptionDirect =>
      'Sends what you typed to Photon, an OpenStreetMap search service.';

  @override
  String get locationPickerStreetSearching => 'Searching streets…';

  @override
  String get locationPickerStreetsHeading => 'Streets';

  @override
  String locationPickerStreetNoMatch(String query) {
    return 'No street found for “$query”. Check the spelling, or add the city.';
  }

  @override
  String get placeSearchFailedOffline =>
      'No connection, so the street search could not run.';

  @override
  String get placeSearchFailedTimeout =>
      'The street search took too long to answer. Try again in a moment.';

  @override
  String get placeSearchFailedRateLimited =>
      'Too many street searches in a row. Wait a minute, then try again.';

  @override
  String get placeSearchFailedBackendUnreachable =>
      'KetoClub\'s server could not be reached, so the street search could not run.';

  @override
  String get placeSearchFailedProviderChanged =>
      'The street search service answered in a way KetoClub could not read. Please report this.';

  @override
  String get discoveryLocating => 'Finding your location…';

  @override
  String get discoverySearching => 'Looking for restaurants…';

  @override
  String get discoveryLocationDeniedTitle => 'Location is off for KetoClub';

  @override
  String get discoveryLocationDeniedBody =>
      'Allow location to see restaurants near you, or search by name instead.';

  @override
  String get discoveryLocationDeniedForeverBody =>
      'Location access is turned off for KetoClub. You can turn it back on in your device\'s settings, or search by name instead.';

  @override
  String get discoveryLocationUnavailableTitle =>
      'Could not find your location';

  @override
  String get discoveryLocationServicesOff =>
      'Your device\'s location is turned off. Turn it on and try again, or search by name instead.';

  @override
  String get discoveryLocationInsecureContext =>
      'This page cannot ask for your location because it is not on a secure (https) connection. Search by name instead.';

  @override
  String get discoveryLocationTimeout =>
      'Finding your location took too long. Try again, or search by name instead.';

  @override
  String get discoveryLocationUnsupported =>
      'This device could not provide a location. Search by name instead.';

  @override
  String get discoveryTypeNameInstead => 'Type a name instead';

  @override
  String get discoveryOpenSettings => 'Open Settings';

  @override
  String get discoveryTurnOnLocation => 'Turn on location';

  @override
  String get discoveryOpenSettingsUnavailable =>
      'This device could not open its settings from here. Allow location for KetoClub in your browser\'s or device\'s settings, then try again.';

  @override
  String get discoveryNoResultsTitle => 'No restaurants found';

  @override
  String get discoveryNoResultsBody =>
      'Try a different name, or clear the search.';

  @override
  String get discoveryClearSearch => 'Clear search';

  @override
  String get discoveryNoChipResults =>
      'No restaurant in this list matches that filter.';

  @override
  String get discoveryEstimateList => 'Quick score the rest (on-device rules)';

  @override
  String get discoveryEstimateHint =>
      'The first restaurants are scored automatically with on-device rules, for food only. Open a restaurant for the full AI analysis.';

  @override
  String discoveryEstimating(int done, int total) {
    return 'Estimating $done of $total…';
  }

  @override
  String get loadingTalkCarbs => 'Counting carbs…';

  @override
  String get loadingTalkSauces => 'Checking the sauces…';

  @override
  String get loadingTalkFries => 'Swapping fries for salad…';

  @override
  String get loadingTalkSugar => 'Looking for hidden sugar…';

  @override
  String get loadingTalkBun => 'Holding the bun…';

  @override
  String get venueCardOpenNow => 'Open now';

  @override
  String get venueCardClosed => 'Closed';

  @override
  String venueCardMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String venueCardWalkMinutes(int minutes) {
    return '$minutes min walk';
  }

  @override
  String venueCardDistanceMetres(String distance) {
    return '$distance m';
  }

  @override
  String venueCardDistanceKm(String distance) {
    return '$distance km';
  }

  @override
  String venueCardGreenCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dishes as-is',
      one: '1 dish as-is',
    );
    return '$_temp0';
  }

  @override
  String venueCardYellowCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count with changes',
      one: '1 with changes',
    );
    return '$_temp0';
  }

  @override
  String get menuKetoScoreLabel => 'Keto score';

  @override
  String menuKetoScoreSemanticLabel(String score) {
    return 'Keto score: $score out of 10';
  }

  @override
  String menuSourceLine(String platform, String age) {
    return '$platform · $age';
  }

  @override
  String menuOpenOnPlatform(String platform) {
    return 'Open on $platform';
  }

  @override
  String menuShowingAll(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Showing $count dishes',
      one: 'Showing 1 dish',
    );
    return '$_temp0';
  }

  @override
  String get menuShowingGreen => 'Showing dishes you can order as-is';

  @override
  String get menuShowingYellow => 'Showing dishes that need a change';

  @override
  String get menuShowingRed => 'Showing what to skip';

  @override
  String get menuShowingGreenAndYellow =>
      'Showing dishes you can order as-is or with a change';

  @override
  String get tileGreenLabel => 'Order as-is';

  @override
  String get tileYellowLabel => 'With changes';

  @override
  String get tileRedLabel => 'Skip';

  @override
  String tileSemanticLabel(String label, int count) {
    return '$label: $count';
  }

  @override
  String get tileSemanticHintFilter => 'Double tap to filter';

  @override
  String get tileSemanticHintClear => 'Double tap to clear the filter';

  @override
  String get ageJustNow => 'Just now';

  @override
  String ageMinutes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes ago',
      one: '1 minute ago',
    );
    return '$_temp0';
  }

  @override
  String ageHours(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String ageDays(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String get legendToggle => 'What do the colours mean?';

  @override
  String get legendHide => 'Hide the legend';

  @override
  String get legendNote => 'The same rules KetoClub sends to the AI model.';

  @override
  String get legendEngines =>
      'Rules: KetoClub\'s own keyword checks on the dish text, with no carb estimate. AI: Gemini reads the whole menu and estimates net carbs.';

  @override
  String get legendKetonOrderAsIs =>
      'Nothing in the dish text points to carbs: order it as printed.';

  @override
  String get legendKetonModifiable =>
      'Keto after a change or a question to the kitchen: follow the instruction on the card.';

  @override
  String get legendKetonNonKeto =>
      'Built on carbs that no change can fix: skip it.';

  @override
  String legendEngineModel(String name) {
    return '$name: KetoClub\'s own classifier. It reads each dish\'s text on KetoClub\'s server and gives no carb estimate.';
  }

  @override
  String get legendFoodOnly =>
      'The score and the counters cover food only. Drinks, sauces and extras are still judged and listed, but are not counted.';

  @override
  String get legendBudget =>
      'Carb budget: when the analysis includes net-carb estimates, a Filters field lets you set a budget for the meal. Otherwise it is not offered.';

  @override
  String get waiterCardCopyButton => 'Copy text';

  @override
  String get waiterCardCopied => 'Copied ✓';

  @override
  String get waiterCardDone => 'Done';

  @override
  String waiterCardAfterText(String grams) {
    return 'With these changes, about ${grams}g net carbs (estimate) — safe to order.';
  }

  @override
  String get dishCardAddNote => 'Add a note';

  @override
  String dishCardEditNoteSemanticLabel(String note) {
    return 'Edit your note: $note';
  }

  @override
  String get noteEditorTitle => 'Personal note';

  @override
  String get noteEditorHint => 'e.g. Waitstaff happily substituted cauliflower';

  @override
  String get noteEditorSave => 'Save';

  @override
  String get noteEditorClear => 'Clear note';

  @override
  String get menuFilters => 'Filters';

  @override
  String menuFiltersActive(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Filters · $count active',
      one: 'Filters · 1 active',
    );
    return '$_temp0';
  }

  @override
  String menuRestaurantNotices(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notes from the restaurant',
      one: '1 note from the restaurant',
    );
    return '$_temp0';
  }

  @override
  String get menuSearchHint => 'Search dishes';

  @override
  String get menuSearchSemanticLabel => 'Search dishes by name or description';

  @override
  String get menuSearchClear => 'Clear search';

  @override
  String get menuNoResults => 'No dishes match your search.';

  @override
  String get menuClearFilter => 'Clear filter';

  @override
  String get menuRenameAction => 'Rename';

  @override
  String get menuRenameTitle => 'Name this menu';

  @override
  String get menuRenameHint => 'Restaurant name';

  @override
  String get menuRenameCityHint => 'City';

  @override
  String get menuRenameSave => 'Save';

  @override
  String categoryChipSemanticLabel(String category) {
    return 'Jump to $category';
  }

  @override
  String get scanTitle => 'Scan a menu';

  @override
  String get scanPasteIntro =>
      'Paste a menu from anywhere, one dish per line. KetoClub reads it the same way it reads a delivery menu.';

  @override
  String get scanPasteLabel => 'Menu text';

  @override
  String get scanPasteHint =>
      'Grilled salmon\nCaesar salad, no croutons\nPasta carbonara';

  @override
  String get scanAnalyse => 'Analyse';

  @override
  String get scanEmptyPaste =>
      'KetoClub found no dishes in that text. Paste the menu with one dish per line.';

  @override
  String get sourceScanned => 'Pasted menu';

  @override
  String sourceWithCity(String platform, String city) {
    return '$platform · $city';
  }

  @override
  String get fetchFailedScanNotSaved =>
      'This pasted menu is no longer saved on this device. Paste it again to analyse it.';

  @override
  String get scannedMenuTitle => 'Scanned menu';

  @override
  String get scannedMenuReadByAi => 'Read by AI from your pages';

  @override
  String get scannedMenuViewPages => 'View pages';

  @override
  String get scannedMenuPagesTitle => 'Your pages';

  @override
  String get scannedMenuPagesNote =>
      'Check the dish names against your pages: the AI may misread a word.';

  @override
  String scannedMenuPageLabel(int number) {
    return 'Page $number';
  }

  @override
  String get scannedMenuPdfPage => 'PDF document';

  @override
  String get scannedMenuPagesClose => 'Close';

  @override
  String scannedPageHeader(int number, int total) {
    return 'Page $number of $total';
  }

  @override
  String get scannedPageUnknown => 'Page unknown';

  @override
  String get scannedPageUnknownExplain =>
      'The AI did not say which page these dishes are on.';

  @override
  String scannedPageDishCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dishes',
      one: '1 dish',
    );
    return '$_temp0';
  }

  @override
  String get scannedPageHeaderOpen => 'View this page';

  @override
  String get scannedPageChipAll => 'All pages';

  @override
  String scannedPageChipSemanticLabel(String page) {
    return 'Show dishes read from $page';
  }

  @override
  String get scannedMenuPagesGone =>
      'The photographs of this scan are no longer on this device, so its pages are listed by number only.';

  @override
  String get scannedPagesReadFromPage => 'Read from this page';

  @override
  String get scanScreenIntro =>
      'Photograph the pages of a menu, choose photos from your library, or choose a PDF. KetoClub reads the dishes off the pages and analyses them.';

  @override
  String get scanScreenModePages => 'Photos & PDF';

  @override
  String get scanScreenModePaste => 'Paste text';

  @override
  String get scanScreenModeQr => 'QR code';

  @override
  String get scanScreenQrIntro =>
      'Scan the QR code on your table to open the restaurant\'s menu.';

  @override
  String get scanScreenActionTakePhoto => 'Take a photo';

  @override
  String get scanScreenActionChoosePhotos => 'Choose photos';

  @override
  String get scanScreenActionChoosePdf => 'Choose a PDF';

  @override
  String get scanScreenPagesHeading => 'Pages';

  @override
  String scanScreenPageCount(int count, int max) {
    return '$count of $max pages';
  }

  @override
  String get scanScreenCapReached =>
      'That is the most pages one scan can hold. Remove a page to add another.';

  @override
  String scanScreenPageLabel(int number) {
    return 'Page $number';
  }

  @override
  String get scanScreenPdfLabel => 'PDF document';

  @override
  String scanScreenPageSizeKb(int kb) {
    return '$kb KB';
  }

  @override
  String scanScreenRemovePage(int number) {
    return 'Remove page $number';
  }

  @override
  String scanScreenReorderPage(int number) {
    return 'Move page $number. Drag to reorder';
  }

  @override
  String scanScreenPreviewPage(int number) {
    return 'Preview page $number';
  }

  @override
  String scanScreenTooManyPages(int max) {
    return 'One scan holds at most $max pages. The pages over the limit were not added.';
  }

  @override
  String scanScreenPageTooLarge(int mb) {
    return 'That page is larger than $mb MB, so it was not added. Try a smaller photo or a smaller PDF.';
  }

  @override
  String get scanScreenAnalysePages => 'Analyse pages';

  @override
  String get scanScreenDisclosureWeb =>
      'The pages are sent to KetoClub\'s server, which forwards them to Google\'s Gemini API to be read. The transcribed menu, its analysis, and the name and city you give it are also stored on KetoClub\'s server, anonymously.';

  @override
  String get scanScreenDisclosureDirect =>
      'The pages are sent straight from this device to Google\'s Gemini API, using your own API key. The transcribed menu, its analysis, and the name and city you give it are also stored on KetoClub\'s server, anonymously.';

  @override
  String get scanScreenDisclosureDirectViaBackend =>
      'The pages are sent from this device to KetoClub\'s server, which forwards them to Google\'s Gemini API to be read. Your own API key is used only if the server cannot be reached. The transcribed menu, its analysis, and the name and city you give it are also stored on KetoClub\'s server, anonymously.';

  @override
  String get scanScreenSettingsLink => 'Settings';

  @override
  String get scanScreenFailureNotConfigured =>
      'Scanning is not available on this build.';

  @override
  String get scanScreenFailureNeedsServer =>
      'Scanning needs KetoClub\'s server, and this build is not connected to one. Pasting the menu text still works.';

  @override
  String get scanScreenFailureServerNotConfigured =>
      'KetoClub\'s server is not set up to read menu pages yet. Pasting the menu text still works.';

  @override
  String get scanScreenFailureOffline =>
      'You look offline. Your pages are kept; reconnect and try again.';

  @override
  String get scanScreenFailureTimeout =>
      'The AI model was too slow. Your pages are kept; try again.';

  @override
  String get scanScreenFailureRateLimited =>
      'The daily AI limit is used up. Your pages are kept; try again later.';

  @override
  String get scanScreenFailureBadResponse =>
      'The AI model gave an unusable answer. Your pages are kept; try again.';

  @override
  String get scanScreenFailureUnavailable =>
      'The AI service is busy right now. Your pages are kept; try again in a minute.';

  @override
  String get scanScreenFailureNoDishesFound =>
      'No dishes could be read from these pages. Check that the photos are sharp and well lit, or paste the text instead.';

  @override
  String get scanScreenFailureBackendUnreachable =>
      'KetoClub\'s server could not be reached. Your pages are kept; try again.';

  @override
  String get scanScreenFailureConsentWithheld =>
      'Scanning sends the pages to Google\'s Gemini API to be read. Allow AI analysis in Settings to scan a menu.';

  @override
  String get scanScreenFailureApiKeyMissing =>
      'Add your Gemini API key in Settings to scan a menu.';

  @override
  String get scanScreenFailurePagesTooLarge =>
      'Your pages are too large to send together, even after shrinking them. Remove a page and try again.';

  @override
  String get scanScreenFailureApiKeyRejected =>
      'Gemini rejected your API key. Check it in Settings, then try again.';

  @override
  String websiteMenuNotFound(String site) {
    return 'KetoClub could not find a menu it can read on $site.';
  }

  @override
  String websiteDisallowedByRobots(String site) {
    return '$site asks apps like KetoClub not to read its pages, so KetoClub does not.';
  }

  @override
  String websiteJsOnlyPage(String site) {
    return '$site only shows its menu with JavaScript, which KetoClub cannot read yet.';
  }

  @override
  String websiteUnreachable(String site) {
    return '$site did not answer. Try again later.';
  }

  @override
  String websiteTooLarge(String site) {
    return 'The menu on $site is too large for KetoClub to read.';
  }

  @override
  String websiteRateLimited(String site) {
    return 'KetoClub read $site a moment ago. Wait a minute, then try again.';
  }

  @override
  String websitePdfUnread(String site) {
    return 'The menu on $site is a PDF, which only AI analysis can read, and it could not be read now. Check AI analysis in Settings, then try again.';
  }

  @override
  String websitePdfUnreadBecause(String site, String why) {
    return 'The menu on $site is a PDF, which only AI analysis can read. $why';
  }

  @override
  String get websitePdfWhyNotConfigured =>
      'AI analysis is not available on this build or server.';

  @override
  String get websitePdfWhyOffline =>
      'You look offline. Reconnect, then try again.';

  @override
  String get websitePdfWhyTimeout => 'The AI model was too slow. Try again.';

  @override
  String get websitePdfWhyRateLimited =>
      'The daily AI limit is used up. Try again later.';

  @override
  String get websitePdfWhyBadResponse =>
      'The AI model gave an unusable answer. Try again.';

  @override
  String get websitePdfWhyUnavailable =>
      'The AI service is busy right now. Try again in a minute.';

  @override
  String get websitePdfWhyNoDishesFound => 'No dishes could be read from it.';

  @override
  String get websitePdfWhyBackendUnreachable =>
      'KetoClub\'s server could not be reached. Try again.';

  @override
  String get websitePdfWhyConsentWithheld =>
      'Allow AI analysis in Settings to read it.';

  @override
  String get websitePdfWhyApiKeyMissing =>
      'Add your Gemini API key in Settings to read it.';

  @override
  String get websitePdfWhyApiKeyRejected =>
      'Gemini rejected your API key. Check it in Settings.';

  @override
  String get fetchFailedBackendRateLimited =>
      'KetoClub\'s server has had many requests from this device in the last minute. Wait a minute, then try again.';

  @override
  String get scanPickCameraDenied =>
      'KetoClub is not allowed to use the camera. Allow camera access in your device settings, then try again.';

  @override
  String get scanPickLibraryDenied =>
      'KetoClub is not allowed to open your photos or files. Allow access in your device settings, then try again.';

  @override
  String get scanPickFailed => 'The file could not be opened. Try again.';

  @override
  String get scanQrAction => 'Scan QR code';

  @override
  String get scanQrTitle => 'Scan QR code';

  @override
  String get scanQrInstruction =>
      'Point the camera at the QR code on the table.';

  @override
  String get scanQrCameraDenied =>
      'KetoClub cannot use the camera. Allow camera access in your device settings, or paste the menu link instead.';

  @override
  String get scanQrCameraUnavailable =>
      'The camera could not start. Close this screen and paste the menu link instead.';

  @override
  String scanQrUnsupportedSource(String name) {
    return '$name menus are not supported yet. Photograph the menu instead.';
  }

  @override
  String get scanQrPhotographInstead =>
      'This QR code does not lead to a menu KetoClub can read. Photograph the menu instead.';

  @override
  String get carbBudgetFieldLabel => 'Budget for tonight (g)';

  @override
  String get carbBudgetFieldHint => 'e.g. 20';

  @override
  String get carbBudgetFieldClear => 'Clear budget';

  @override
  String netCarbsChipLeavesSuffix(int grams) {
    return ' · leaves ${grams}g';
  }

  @override
  String get hiddenCarbsSectionLabel => 'Possible hidden carbs';

  @override
  String get hiddenCarbsCertaintySuspected => 'Suspected';

  @override
  String get hiddenCarbsCertaintyLikely => 'Likely';

  @override
  String get drinksGuideTitle => 'Drinks guide';

  @override
  String get drinksGuideDisclaimer =>
      'Typical net-carb ranges per standard serving. All figures are estimates — actual values vary by brand, size, and recipe.';

  @override
  String get drinksGuideSectionOrderAsIs => 'ORDER AS-IS';

  @override
  String get drinksGuideSectionSwap => 'ASK FOR A SWAP';

  @override
  String get drinksGuideSectionSkip => 'SKIP';

  @override
  String drinksGuideCarbsSemanticLabel(String range) {
    return 'Estimated net carbs, not confirmed: $range';
  }

  @override
  String get actionAskAboutMenu => 'Ask about this menu';

  @override
  String get menuQuestionSheetTitle => 'Ask about this menu';

  @override
  String get menuQuestionSheetHint => 'e.g. Which dishes are dairy-free?';

  @override
  String get menuQuestionSheetAsk => 'Ask';

  @override
  String get menuQuestionSheetLoading => 'Asking…';

  @override
  String get menuQuestionSheetAskAnother => 'Ask another question';

  @override
  String get menuQuestionFailedNotConfigured =>
      'AI is not available on this build, so the question could not be answered.';

  @override
  String get menuQuestionFailedOffline =>
      'You look offline. Reconnect and try asking again.';

  @override
  String get menuQuestionFailedTimeout =>
      'The AI model was too slow. Try asking again.';

  @override
  String get menuQuestionFailedRateLimited =>
      'The daily AI limit is used up. Try again later.';

  @override
  String get menuQuestionFailedBadResponse =>
      'The AI gave an unusable answer. Try asking in a different way.';

  @override
  String get menuQuestionFailedUnavailable =>
      'The AI service is busy right now. Try asking again in a minute.';

  @override
  String get menuQuestionFailedBackendUnreachable =>
      'KetoClub\'s server could not be reached. Try asking again.';

  @override
  String get menuQuestionFailedConsentWithheld =>
      'Allow AI analysis in Settings to ask questions about a menu.';

  @override
  String get menuQuestionFailedApiKeyMissing =>
      'Add your Gemini API key in Settings to ask questions about a menu.';

  @override
  String get menuQuestionFailedApiKeyRejected =>
      'Gemini rejected your API key. Check it in Settings, then try asking again.';
}
