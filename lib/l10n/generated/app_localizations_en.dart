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
  String get actionBackToExplore => 'Back to Explore';

  @override
  String get actionBackToScan => 'Back to Scan';

  @override
  String get actionCopyLink => 'Copy link';

  @override
  String get linkCopied => 'Link copied.';

  @override
  String get linkCopyFailed => 'The link could not be copied here.';

  @override
  String get actionOpenScan => 'Paste or scan a menu';

  @override
  String get offlineBannerMessage => 'No internet connection.';

  @override
  String get actionShareMenu => 'Share menu';

  @override
  String get menuShareCopied =>
      'Sharing is not available here, so the menu summary was copied. Paste it wherever you want to share it.';

  @override
  String get menuShareFailed =>
      'The menu summary could not be shared or copied here.';

  @override
  String get actionMoreMenuOptions => 'More options';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get venueSearchLabelWeb => 'Restaurant\'s website';

  @override
  String get venueSearchHintWeb => 'www.restaurant.co.il';

  @override
  String get venueSearchInvalidWeb =>
      'That is not a website address. Paste one like www.restaurant.co.il, or use the Scan tab.';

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
      'Komeet saw these dishes but could not place them. Read them yourself before ordering.';

  @override
  String get unclassifiedBadge => 'Not classified';

  @override
  String get engineChipRules => 'Rules';

  @override
  String get rulesNotVerifiedHint => 'Based on keywords only.';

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
  String get settingsAiPrivacy => 'Analysis & privacy';

  @override
  String get settingsConsentTitle => 'What leaves this device';

  @override
  String get settingsConsentBody =>
      'Analysis by Komeet\'s server is on by default: when you open or paste a menu, dish names, descriptions and option labels are sent to Komeet\'s server, which analyses them itself. Pages you scan, and the address of a restaurant\'s website, are sent there to be read. A menu is shared with others only when you name its restaurant and leave sharing on: it then goes on the map with its analysis and the restaurant\'s name and address, with nothing that identifies you. Without that, a menu you pasted or scanned stays on this device, and one read from a website is kept on the server but not on the map. The server may also keep dish text and the verdicts it gave, with nothing that identifies you, to measure and improve its classifier. When you share that a dish worked for you, the app also sends a random number made on this device, used only to count each device once. How you use the app is not tracked. Untick this to keep every menu on this device.';

  @override
  String settingsPhotosMayLeave(String provider) {
    return 'Hard-to-read photos may go to $provider';
  }

  @override
  String settingsPhotosNote(String provider) {
    return 'When a photo of a menu is hard to read, Komeet\'s server sends that photo to $provider, whose artificial intelligence model copies the dishes from it and can be wrong. While this is off, your photos are read only on Komeet\'s server.';
  }

  @override
  String photosQuestionTitle(String provider) {
    return 'May hard-to-read photos go to $provider?';
  }

  @override
  String photosQuestionBody(String provider) {
    return 'Komeet\'s server reads your photos itself. When one is hard to read, it can send that photo to $provider, whose artificial intelligence model copies the dishes from it and can be wrong. Photograph only the menu, with no people and no personal details. You can change your answer in Settings.';
  }

  @override
  String get photosQuestionAllow => 'OK';

  @override
  String get photosQuestionServerOnly => 'Read them only on Komeet\'s server';

  @override
  String get dishCardCopied => 'Read from a photo. Check it on the menu.';

  @override
  String get dishCardUnsure =>
      'This dish was hard to read in the photo. Check it on the menu.';

  @override
  String factsProviderNote(String provider) {
    return 'One exception: when you open a menu, Komeet\'s server sends the dishes\' names, descriptions, headings and options to $provider, whose artificial intelligence model reads what each dish contains and can be wrong. Nothing that identifies you, the restaurant or your preferences is sent with them.';
  }

  @override
  String get settingsConsentBodyOnDevice =>
      'This build is not connected to Komeet\'s server, so every menu is analysed on this device by Komeet\'s own rules and no dish text leaves it. There are no analytics. Untick this to turn analysis off.';

  @override
  String get settingsConsentAccept => 'Allow analysis';

  @override
  String get consentTurnedOff =>
      'Analysis by Komeet\'s server is off. Menus now stay on this device.';

  @override
  String get consentTurnedOffOnDevice => 'Analysis is off.';

  @override
  String get privacyTitle => 'Privacy policy';

  @override
  String get legalLoadFailed =>
      'This text could not be loaded. Check your internet connection and try again.';

  @override
  String get legalOperatorMissing => '[full name]';

  @override
  String get legalContactLink => 'the contact form';

  @override
  String get legalPrivacyLink => 'privacy policy';

  @override
  String get contactTitle => 'Contact us';

  @override
  String get contactIntro =>
      'For a question about your personal details, a restaurant that should be corrected or removed, or anything else. You do not need an account.';

  @override
  String get contactUnavailable =>
      'This version of Komeet has no contact form, so no message can be sent from it.';

  @override
  String get contactKindHeading => 'What is it about?';

  @override
  String get contactKindPrivacy => 'My personal details';

  @override
  String get contactKindRestaurant => 'Correcting or removing a restaurant';

  @override
  String get contactKindOther => 'Something else';

  @override
  String get contactHintPrivacy =>
      'Say what you ask for: to see, correct or delete the details kept about you.';

  @override
  String get contactHintRestaurant =>
      'Write the restaurant\'s name and address, your role in it, and what should be corrected or removed.';

  @override
  String get contactHintOther =>
      'If something did not work, say on which page and on which device.';

  @override
  String get contactMessageLabel => 'Message';

  @override
  String get contactReplyLabel => 'Email address for the reply (optional)';

  @override
  String get contactReplyHint => 'Without an address we cannot answer you.';

  @override
  String get contactKept =>
      'What is kept: the message, what it is about, the address for the reply if you gave one, the app\'s language and the time. Your name and your account are not sent with it. The message is kept at Google, which also receives your IP address, as with any website. Komeet\'s owner reads the messages and uses them only to handle them and to answer.';

  @override
  String get contactSend => 'Send';

  @override
  String get contactSending => 'Sending…';

  @override
  String get contactSent =>
      'The message arrived. The answer will come to the address you gave.';

  @override
  String get contactSentNoReply =>
      'The message arrived. You gave no address, so there will be no answer.';

  @override
  String get contactProblemEmpty => 'Write a message first.';

  @override
  String contactProblemTooLong(int max) {
    return 'The message is too long. It can hold up to $max characters.';
  }

  @override
  String get contactProblemReply =>
      'The address does not look like an email address. Correct it, or leave it empty.';

  @override
  String get contactFailureUnreachable =>
      'The contact form could not be reached, so the message was not sent. Check your internet connection and try again. What you wrote is still here.';

  @override
  String get contactFailureTimeout =>
      'No answer came in time, so we do not know whether the message arrived. You can send it again. What you wrote is still here.';

  @override
  String get contactFailureFull =>
      'The contact form took all the messages it can take today, so the message was not sent. Try again tomorrow, and copy what you wrote so that you have it.';

  @override
  String get contactFailureRefused =>
      'The contact form did not accept the message, so it was not sent. Copy what you wrote, update the app or reload the page, and try again.';

  @override
  String get contactFailureBadResponse =>
      'Something went wrong in the contact form, so the message was probably not received. Try again later. What you wrote is still here.';

  @override
  String get termsTitle => 'Terms of use';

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
  String get settingsAppearanceSystem => 'Match my device';

  @override
  String get settingsAppearanceLight => 'Light';

  @override
  String get settingsAppearanceDark => 'Dark';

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
      'This removes every menu saved on this device and clears your Recent list and My places: the restaurants you liked and the dishes you marked. A menu you pasted or scanned cannot be opened again: paste or scan it once more to see it.';

  @override
  String get settingsClearCacheConfirmAction => 'Clear';

  @override
  String get settingsCacheCleared =>
      'Saved menus, Recent list and My places cleared.';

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
  String licencesPackageCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count licences',
      one: '1 licence',
    );
    return '$_temp0';
  }

  @override
  String get settingsAboutReport => 'Report a problem';

  @override
  String get settingsAboutReportHint =>
      'Opens Komeet\'s issue tracker on GitHub';

  @override
  String get settingsAboutLinkFailed => 'Could not open the link.';

  @override
  String get supportTitle => 'Support Komeet';

  @override
  String get supportSettingsHint => 'Buy Noa, who makes Komeet, a coffee';

  @override
  String get supportStoryHeading => 'Why Komeet exists';

  @override
  String get supportStory =>
      '[Noa\'s story goes here. This is a placeholder until she writes it.]';

  @override
  String get supportUnlocksNothing =>
      'A tip is a thank-you and unlocks nothing: Komeet stays the same for everyone, whether you tip or not.';

  @override
  String get supportTipsHeading => 'Leave a tip';

  @override
  String get supportTipSmall => 'Small tip';

  @override
  String get supportTipMedium => 'Medium tip';

  @override
  String get supportTipLarge => 'Large tip';

  @override
  String supportTipLabel(String name, String price) {
    return '$name, $price';
  }

  @override
  String get supportTipBusy => 'Waiting for the store…';

  @override
  String get supportThanksTitle => 'Thank you!';

  @override
  String get supportThanksBody =>
      'Your tip went through. Thank you for supporting Komeet.';

  @override
  String get supportPending =>
      'Your tip is waiting for the store to approve it. Thank you!';

  @override
  String get supportUnavailable =>
      'The store can\'t be reached on this device right now, so no tip was taken.';

  @override
  String get supportFailedProductMissing =>
      'This tip isn\'t on sale in the store yet, so nothing was charged.';

  @override
  String get supportFailedNotStarted =>
      'The store couldn\'t start the purchase, so nothing was charged. Please try again.';

  @override
  String get supportFailedStoreError =>
      'The store reported a problem with the purchase. Please try again.';

  @override
  String get supportWebButton => 'Buy Noa a coffee';

  @override
  String get supportWebHint =>
      'Opens the Buy Me a Coffee page in your browser.';

  @override
  String get fetchFailedOffline =>
      'No connection, so the menu could not be read.';

  @override
  String get fetchFailedPlatformNotReadTitle => 'Not available in Komeet';

  @override
  String fetchFailedPlatformNotRead(String platform) {
    return 'Komeet does not open $platform menus. Paste or photograph the menu in the Scan tab instead, or open the restaurant\'s own website.';
  }

  @override
  String fetchFailedNotFound(String platform) {
    return 'No venue found on $platform. Check the link.';
  }

  @override
  String fetchFailedNotARestaurant(String platform) {
    return '$platform lists this place as a shop, not a restaurant, so there is no menu for Komeet to read.';
  }

  @override
  String fetchFailedPlatformChanged(String platform, String statusCode) {
    return '$platform changed its menu format (HTTP $statusCode), so Komeet could not read it. Please report this.';
  }

  @override
  String get fetchFailedUnsupportedSource =>
      'Komeet cannot read menus from that site yet.';

  @override
  String get fetchFailedBackendUnreachable =>
      'Komeet\'s server could not be reached, so the menu could not be read.';

  @override
  String get fetchFailedBackendUnavailable =>
      'Komeet\'s server is unavailable right now, so the menu could not be read. Try again in a minute.';

  @override
  String get analysisNotConfigured =>
      'These results are based on keywords only. Double-check with your waiter.';

  @override
  String get analysisOffline => 'Offline. Showing rule-based results.';

  @override
  String get analysisTimeout =>
      'Komeet\'s server took too long to answer. Showing rule-based results.';

  @override
  String get analysisRateLimited =>
      'This device has reached Komeet\'s analysis limit for now. Showing rule-based results.';

  @override
  String analysisBadResponse(String detail) {
    return 'Komeet\'s analysis failed ($detail). Showing rule-based results.';
  }

  @override
  String get analysisBadResponseNoDetail =>
      'Komeet\'s server gave an unusable answer. Showing rule-based results.';

  @override
  String get analysisUnavailable =>
      'Komeet\'s server is busy right now. Showing rule-based results. Try again in a minute.';

  @override
  String get analysisNoDishesFound =>
      'Komeet could not identify any dishes on this menu.';

  @override
  String get analysisBackendUnreachable =>
      'Komeet\'s server could not be reached. Showing rule-based results.';

  @override
  String get analysisConsentWithheld =>
      'Allow analysis in Settings to analyse this menu. Showing rule-based results.';

  @override
  String get analysisTooLarge =>
      'This menu is too large for Komeet\'s server. Showing rule-based results.';

  @override
  String get analysisUnsupportedLanguage =>
      'This menu is in English. Komeet reads Hebrew menus only for now, so it shows no verdicts for this one.';

  @override
  String get analysisOtherLanguage =>
      'This menu is not in Hebrew. Komeet reads Hebrew menus only for now, so it shows no verdicts for this one.';

  @override
  String pillSemanticLabel(String verdict) {
    return 'Verdict: $verdict';
  }

  @override
  String get dishCardAskWaiter => 'Ask your waiter';

  @override
  String get dishCardHideScript => 'Hide the waiter script';

  @override
  String dishCardAskWaiterSemanticLabel(String dish) {
    return 'Ask your waiter about $dish';
  }

  @override
  String dishCardHideScriptSemanticLabel(String dish) {
    return 'Hide the waiter script for $dish';
  }

  @override
  String get dishCardScriptFallback =>
      'Ask your waiter about a keto-friendly substitution.';

  @override
  String engineChipModelSemanticLabel(String name, String version) {
    return '$name classifier, version $version';
  }

  @override
  String get navExplore => 'Explore';

  @override
  String get navScan => 'Scan';

  @override
  String get navSaved => 'My places';

  @override
  String get navSettings => 'Settings';

  @override
  String get notFoundTitle => 'Page not found';

  @override
  String get notFoundBody =>
      'There is no page at this address. The link may be old or mistyped.';

  @override
  String get notFoundAction => 'Go to the map';

  @override
  String get savedPlaceholderBody =>
      'Every menu you open is listed here with its score and counts until you remove it. Each one says how long its copy stays on this device.';

  @override
  String get savedEmptyFindOnMap => 'Find a restaurant on the map';

  @override
  String get myPlacesTitle => 'My places';

  @override
  String get myPlacesIntro =>
      'Restaurants you liked and what worked for you there. Kept on this device.';

  @override
  String get myPlacesChipLiked => 'Liked';

  @override
  String get myPlacesChipDishes => 'Dishes that worked';

  @override
  String get myPlacesChipRecent => 'Recent';

  @override
  String myPlacesLikedHeading(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Liked, $count places',
      one: 'Liked, 1 place',
    );
    return '$_temp0';
  }

  @override
  String get myPlacesLikedEmpty =>
      'No liked places yet. Tap the heart on a menu to keep the restaurant here.';

  @override
  String myPlacesVisits(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count visits',
      one: '1 visit',
    );
    return '$_temp0';
  }

  @override
  String myPlacesUsualLine(String dish) {
    return 'Usual: $dish';
  }

  @override
  String myPlacesWorkedLine(String dish) {
    return 'Worked: $dish';
  }

  @override
  String myPlacesWorkedHeading(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dishes worked',
      one: '1 dish worked',
    );
    return '$_temp0';
  }

  @override
  String get myPlacesDishesEmpty =>
      'No dishes yet. After you eat, tap the thumbs on a dish in its menu to say how it went.';

  @override
  String get myPlacesDidNotWorkHeading => 'Did not work';

  @override
  String myPlacesSaidToWaiter(String line) {
    return 'You said: $line';
  }

  @override
  String myPlacesNoteLine(String note) {
    return 'Note: $note';
  }

  @override
  String get myPlacesUnknownPlace => 'A menu you opened';

  @override
  String get myPlacesLikeAction => 'Like this restaurant';

  @override
  String get myPlacesUnlikeAction => 'Stop liking this restaurant';

  @override
  String myPlacesLastTimeHeading(String date) {
    return 'Last time, $date';
  }

  @override
  String myPlacesLastTimeWorked(String dish) {
    return '$dish. It worked.';
  }

  @override
  String get myPlacesLastTimeOtherPreferences =>
      'Your dietary preferences were different then. Check the dish on the menu before you order it.';

  @override
  String get myPlacesShowUsualCard => 'Show my usual order as a waiter card';

  @override
  String get myPlacesShowWorkedCard => 'Show it as a waiter card';

  @override
  String get myPlacesFeedbackAction => 'How did it go?';

  @override
  String myPlacesFeedbackSemanticLabel(String dish) {
    return 'Say how $dish went';
  }

  @override
  String get myPlacesDishWorked => 'Worked for you';

  @override
  String get myPlacesDishDidNotWork => 'Did not work for you';

  @override
  String get myPlacesDishUsual => 'Your usual order here';

  @override
  String myPlacesOutcomeSemanticLabel(String status, String dish) {
    return '$status: $dish. Change what you said';
  }

  @override
  String myPlacesFeedbackTitle(String dish) {
    return 'How was $dish?';
  }

  @override
  String get myPlacesFeedbackPrivacy => 'Your answer stays on this device.';

  @override
  String get myPlacesFeedbackWorked => 'It worked';

  @override
  String get myPlacesFeedbackDidNotWork => 'It did not';

  @override
  String get myPlacesFeedbackWaiterLabel => 'What you said to the waiter';

  @override
  String get myPlacesFeedbackNoteLabel => 'A note for yourself (optional)';

  @override
  String get myPlacesFeedbackNoteHint => 'For example: the sauce had sugar.';

  @override
  String get myPlacesFeedbackUsual => 'Save as my usual order here';

  @override
  String get myPlacesFeedbackUsualHint =>
      'Shown as a ready waiter card next time';

  @override
  String get myPlacesFeedbackSave => 'Save';

  @override
  String get myPlacesFeedbackClear => 'Forget my answer';

  @override
  String myPlacesSettingsSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count places in My places',
      one: '1 place in My places',
    );
    return '$_temp0';
  }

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
  String savedEntryDishCountAndExtras(num count, num extras) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dishes',
      one: '1 dish',
    );
    String _temp1 = intl.Intl.pluralLogic(
      extras,
      locale: localeName,
      other: 'plus $extras drinks and extras',
      one: 'plus 1 drink or extra',
    );
    return '$_temp0, $_temp1';
  }

  @override
  String get savedEntryNoVerdictsEnglish => 'No verdicts: English menu';

  @override
  String get savedRemove => 'Remove';

  @override
  String savedRemoveSemanticLabel(String venue) {
    return 'Remove $venue';
  }

  @override
  String savedRemovedMessage(String venue) {
    return 'Removed: ⁨$venue⁩';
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
  String get savedScanKept => 'Kept: the only copy';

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
  String get discoveryWebBody =>
      'Komeet does not open Wolt or 10bis menus. Here it reads a menu in two ways.';

  @override
  String get discoveryWebWebsiteTitle => 'From the restaurant\'s website';

  @override
  String get discoveryWebWebsiteBody =>
      'Enter its address and Komeet looks for the menu there.';

  @override
  String get discoveryWebScanTitle => 'From the menu itself';

  @override
  String get discoveryWebScanBody =>
      'Paste its text, or upload photos of its pages or a PDF, in the Scan tab.';

  @override
  String get discoveryDrinksGuideCard =>
      'Ordering a drink? Bar and coffee guide';

  @override
  String get discoveryAroundYou => 'Your location';

  @override
  String get discoveryChooseLocation => 'Choose a location';

  @override
  String discoveryChipWithinKm(int km) {
    return 'Within $km km';
  }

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
      'Sends what you typed to Komeet\'s server and to Photon, an OpenStreetMap search service.';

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
      'The street search could not be reached. Check your connection, then try again.';

  @override
  String get placeSearchFailedSearchDown =>
      'The street search is not working right now. Try again later.';

  @override
  String get placeSearchFailedProviderChanged =>
      'The street search service answered in a way Komeet could not read. Please report this.';

  @override
  String get namePlaceTitle => 'Which restaurant is this?';

  @override
  String get namePlaceCardBody =>
      'Pick its exact place to put this menu on Komeet\'s map, for everyone to find.';

  @override
  String get namePlaceCardBodyKept =>
      'Name it to find it later in My places. Menus in this language do not go on Komeet\'s map yet, so this one stays on this device.';

  @override
  String get namePlaceCardAction => 'Name the restaurant';

  @override
  String namePlaceCardShared(String place) {
    return 'On the map as $place.';
  }

  @override
  String namePlaceCardKept(String place) {
    return 'Named $place. This menu stays on this device.';
  }

  @override
  String get namePlaceCardChange => 'Change';

  @override
  String namePlaceIntro(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Pick the exact place so the menu lands on the right spot on the map. Your menu has $count dishes.',
      one: 'Pick the exact place so the menu lands on the right spot on the map. Your menu has 1 dish.',
    );
    return '$_temp0';
  }

  @override
  String namePlaceIntroKept(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Pick the restaurant to find this menu later in My places. Your menu has $count dishes.',
      one: 'Pick the restaurant to find this menu later in My places. Your menu has 1 dish.',
    );
    return '$_temp0';
  }

  @override
  String get namePlaceNameLabel => 'Restaurant name';

  @override
  String namePlaceSearchAction(String query) {
    return 'Search places for “$query”';
  }

  @override
  String get namePlaceSearchCaption =>
      'Sends what you typed to Photon, an OpenStreetMap search service.';

  @override
  String get namePlaceSearching => 'Searching places…';

  @override
  String get namePlaceResultsHeading => 'Places that match';

  @override
  String namePlaceNoMatch(String query) {
    return 'No place found for “$query”. Try its name in English or in Hebrew, or add the city after the name. You can also add the place by hand.';
  }

  @override
  String get namePlaceNotListedTip =>
      'Not the right place? Try its name in English or in Hebrew, or add the city after the name.';

  @override
  String get namePlaceAttribution => 'Places from OpenStreetMap';

  @override
  String get namePlaceSearchFailedOffline =>
      'No connection, so the place search could not run.';

  @override
  String get namePlaceSearchFailedTimeout =>
      'The place search took too long to answer. Try again in a moment.';

  @override
  String get namePlaceSearchFailedRateLimited =>
      'Too many place searches in a row. Wait a minute, then try again.';

  @override
  String get namePlaceSearchFailedBackendUnreachable =>
      'The place search could not be reached. Check your connection, then try again.';

  @override
  String get namePlaceSearchFailedSearchDown =>
      'The place search is not working right now. Try again later.';

  @override
  String get namePlaceSearchFailedProviderChanged =>
      'The place search service answered in a way Komeet could not read. Please report this.';

  @override
  String get namePlaceAddByHand =>
      'It is not in the list. Add the place by hand';

  @override
  String get namePlaceByHandHeading => 'Add the place by hand';

  @override
  String get namePlaceByHandStreetLabel => 'Street and number';

  @override
  String get namePlaceBackToList => 'Back to the list of places';

  @override
  String get namePlaceCheckingMap => 'Checking the map…';

  @override
  String namePlaceOnMapNote(String date) {
    return 'This restaurant is already on the map with a menu from $date. Yours will replace it after Komeet\'s owner approves it.';
  }

  @override
  String get namePlaceShareLabel =>
      'Share this menu with everyone. Without this it stays only in your Recent list.';

  @override
  String get namePlaceShareUnavailable =>
      'Menus in this language are not shared yet, so this one stays on this device.';

  @override
  String get namePlaceSubmitShare => 'Put it on the map';

  @override
  String get namePlaceSubmitKeep => 'Save the name';

  @override
  String get namePlaceMissingPlace =>
      'Search for the restaurant, then pick it from the list.';

  @override
  String get namePlaceMissingName => 'Type the restaurant\'s name.';

  @override
  String get namePlaceMissingStreet =>
      'Search for the street, then pick it from the list.';

  @override
  String get namePlaceShareFailedNotConfigured =>
      'The name is saved. This app has no Komeet server set up, so the menu was not shared.';

  @override
  String get namePlaceShareFailedTooLarge =>
      'The name is saved. The menu is too large to share.';

  @override
  String get namePlaceShareFailedTimeout =>
      'The name is saved. Komeet\'s server took too long to answer. Try again in a moment.';

  @override
  String get namePlaceShareFailedBackendUnreachable =>
      'The name is saved. Komeet\'s server could not be reached. Check your connection, then try again.';

  @override
  String get namePlaceShareFailedRateLimited =>
      'The name is saved. Too many menus shared in a row. Wait a minute, then try again.';

  @override
  String get namePlaceShareFailedRejected =>
      'The name is saved. Komeet\'s server did not accept this menu.';

  @override
  String get namePlaceShareFailedAppNotVerified =>
      'The name is saved. Komeet\'s server could not confirm this is the official Komeet app, so the menu was not shared. Update the app, then try again.';

  @override
  String get namePlaceShareFailedBadResponse =>
      'The name is saved. Komeet\'s server answered in a way the app could not read. Please report this.';

  @override
  String namePlaceDoneShared(String name) {
    return '$name is on the map.';
  }

  @override
  String namePlaceDoneReplaced(String name) {
    return '$name is on the map, with your menu in place of the last one.';
  }

  @override
  String namePlaceDoneKeptNotShared(String name) {
    return 'Named $name. The menu stays on this device.';
  }

  @override
  String namePlaceDoneKeptConsentOff(String name) {
    return 'Named $name. Analysis by Komeet\'s server is off in Settings, so the menu stays on this device.';
  }

  @override
  String namePlaceDoneKeptLanguage(String name) {
    return 'Named $name. Menus in this language are not shared yet, so the menu stays on this device.';
  }

  @override
  String namePlaceDoneKeptOutsideMap(String name) {
    return 'Named $name. Only places in Israel go on the map, so the menu stays on this device.';
  }

  @override
  String namePlaceDoneKeptNoStore(String name) {
    return 'Named $name. This app has no map to share with, so the menu stays on this device.';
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
  String menuShowingAllAndExtras(num count, num extras) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Showing $count dishes',
      one: 'Showing 1 dish',
    );
    String _temp1 = intl.Intl.pluralLogic(
      extras,
      locale: localeName,
      other: 'plus $extras drinks and extras',
      one: 'plus 1 drink or extra',
    );
    return '$_temp0, $_temp1';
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
  String get legendNote => 'How Komeet\'s rules define each verdict.';

  @override
  String get legendEngines =>
      'Rules: Komeet\'s own keyword checks on the dish text, with no carb estimate.';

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
    return '$name: Komeet\'s own classifier. It reads each dish\'s text on Komeet\'s server and gives no carb estimate.';
  }

  @override
  String get legendFoodOnly =>
      'The score and the counters cover food only. Drinks, sauces and extras are still judged and listed, but are not counted.';

  @override
  String get waiterCardCopyButton => 'Copy text';

  @override
  String get waiterCardCopied => 'Copied';

  @override
  String get waiterCardCopyFailed => 'The text could not be copied here.';

  @override
  String get waiterCardDone => 'Done';

  @override
  String get dishCardAddNote => 'Add a note';

  @override
  String dishCardAddNoteSemanticLabel(String dish) {
    return 'Add a note to $dish';
  }

  @override
  String dishCardEditNoteSemanticLabel(String note) {
    return 'Edit your note: $note';
  }

  @override
  String dishCardEditNoteOfDishSemanticLabel(String dish, String note) {
    return 'Edit your note on $dish: $note';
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
  String get menuNoResultsInGroup => 'No dishes in this group.';

  @override
  String get menuNoResultsAllUnread =>
      'Komeet could not place any dish on this menu. They are all listed below.';

  @override
  String get menuUncountedHeading => 'Drinks and extras, not in the count';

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
      'Paste a menu from anywhere, one dish per line. Komeet reads the dishes and checks each one.';

  @override
  String get scanPasteLabel => 'Menu text';

  @override
  String get scanPasteHint =>
      'Grilled salmon\nCaesar salad, no croutons\nPasta carbonara';

  @override
  String get scanPasteDisclosure =>
      'When analysis by Komeet\'s server is on, the text is sent to Komeet\'s server to be analysed. The menu is shared with others only if you name its restaurant and leave sharing on.';

  @override
  String get scanAnalyse => 'Analyse';

  @override
  String get scanEmptyPaste =>
      'Komeet found no dishes in that text. Paste the menu with one dish per line.';

  @override
  String get scanPasteLinkNotice => 'This is a link, not the text of a menu.';

  @override
  String get scanPasteOpenSite => 'Open this site\'s menu';

  @override
  String get sourceScanned => 'Scanned menu';

  @override
  String get sourcePasted => 'Pasted menu';

  @override
  String get sourceScanOrPaste => 'Scanned or pasted menu';

  @override
  String get sourceWebsite => 'Restaurant website';

  @override
  String sourceWithCity(String platform, String city) {
    return '$platform · ⁨$city⁩';
  }

  @override
  String get fetchFailedScanNotSaved =>
      'This menu is no longer saved on this device. Paste or scan it again to see it.';

  @override
  String get fetchFailedScanNotSavedTitle => 'Menu no longer saved';

  @override
  String get fetchFailedPlaceMenuNotFound =>
      'This restaurant\'s menu is no longer on Komeet\'s map.';

  @override
  String get fetchFailedPlaceMenuNotFoundTitle => 'No longer on the map';

  @override
  String get fetchFailedPlaceMenuNoServer =>
      'This menu comes from Komeet\'s map, which this version of the app cannot open.';

  @override
  String get fetchFailedPlaceMenuNoServerTitle => 'Map not available';

  @override
  String get fetchFailedPlaceMenuUnreadable =>
      'Komeet\'s server sent this restaurant\'s menu in a form this version of the app cannot read.';

  @override
  String get fetchFailedPlaceMenuUnreadableTitle => 'Menu could not be read';

  @override
  String get fetchFailedOfflineTitle => 'No connection';

  @override
  String get fetchFailedNotFoundTitle => 'Restaurant not found';

  @override
  String get fetchFailedNotARestaurantTitle => 'Not a restaurant';

  @override
  String get fetchFailedPlatformChangedTitle => 'Menu format changed';

  @override
  String get fetchFailedUnsupportedSourceTitle => 'Site not supported yet';

  @override
  String get fetchFailedBackendUnreachableTitle => 'Could not reach the server';

  @override
  String get fetchFailedBackendUnavailableTitle => 'Server unavailable';

  @override
  String get fetchFailedBackendRateLimitedTitle => 'Too many requests';

  @override
  String get websiteMenuNotFoundTitle => 'No menu found';

  @override
  String get websitePageNotFoundTitle => 'Page not found';

  @override
  String get websiteDisallowedByRobotsTitle => 'Site asks not to be read';

  @override
  String get websiteJsOnlyPageTitle => 'Menu needs JavaScript';

  @override
  String get websiteUnreachableTitle => 'Could not reach the site';

  @override
  String get websiteRefusedTitle => 'Site turned Komeet away';

  @override
  String get websiteTooLargeTitle => 'Menu too large';

  @override
  String get websiteRateLimitedTitle => 'Read a moment ago';

  @override
  String get websitePdfUnreadTitle => 'PDF menu not read';

  @override
  String get scannedMenuReadFromPages => 'Read from your pages';

  @override
  String get scannedMenuViewPages => 'View pages';

  @override
  String get scannedMenuPagesTitle => 'Your pages';

  @override
  String get scannedMenuPagesNote =>
      'Check the dish names against your pages: a word may have been misread.';

  @override
  String scannedMenuPageLabel(int number) {
    return 'Page $number';
  }

  @override
  String get scannedMenuPdfPage => 'PDF document';

  @override
  String get scannedMenuPagesClose => 'Close';

  @override
  String get scannedMenuPreviousPage => 'Previous page';

  @override
  String get scannedMenuNextPage => 'Next page';

  @override
  String scannedPageHeader(int number, int total) {
    return 'Page $number of $total';
  }

  @override
  String get scannedPageUnknown => 'Page unknown';

  @override
  String get scannedPageUnknownExplain =>
      'Komeet\'s reader could not tell which page these dishes are on.';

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
  String get scannedMenuPhotoTooSmall =>
      'This photo was too small to read well, so some dishes may be missing or misread. Take it again, closer to the menu.';

  @override
  String scannedMenuPagesTooSmall(int count, String pages) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Pages $pages were too small to read well, so some of their dishes may be missing or misread. Take them again, closer to the menu.',
      one:
          'Page $pages was too small to read well, so some of its dishes may be missing or misread. Take it again, closer to the menu.',
    );
    return '$_temp0';
  }

  @override
  String scannedMenuPagesUnread(int count, String pages) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Pages $pages could not be read, so their dishes are missing from this menu. Take them again.',
      one:
          'Page $pages could not be read, so its dishes are missing from this menu. Take it again.',
    );
    return '$_temp0';
  }

  @override
  String menuDishCapNotice(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Komeet reads at most $countString dishes from one menu, so any dishes after the last one shown were not read.';
  }

  @override
  String get scannedMenuPhotoDoubtful =>
      'Part of this photo was hard to read, so a dish may be missing here. Check the menu itself, or take the photo again.';

  @override
  String scannedMenuPagesDoubtful(int count, String pages) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Parts of pages $pages were hard to read, so dishes may be missing here. Check the menu itself, or take the pages again.',
      one:
          'Part of page $pages was hard to read, so a dish may be missing here. Check the menu itself, or take the page again.',
    );
    return '$_temp0';
  }

  @override
  String get scannedMenuRetakeAction => 'Take again';

  @override
  String get menuImprovingLine =>
      'Komeet is still checking the rest of the dishes…';

  @override
  String menuImprovingCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Komeet is still checking $count dishes, so they are not in the counters or the score yet…',
      one: 'Komeet is still checking 1 dish, so it is not in the counters or the score yet…',
    );
    return '$_temp0';
  }

  @override
  String get menuImprovedNotice =>
      'Komeet finished checking every dish and updated the menu.';

  @override
  String get menuImproveStoppedNotice =>
      'Komeet could not finish checking the rest of the dishes, so their verdicts come from the rules only.';

  @override
  String get provisionalBadge => 'Still checking';

  @override
  String get provisionalBadgeSemanticLabel =>
      'Not final yet: Komeet is still checking this dish';

  @override
  String get scanScreenIntro =>
      'Photograph the pages of a menu, choose photos from your library, or choose a PDF. Komeet reads the dishes off the pages and analyses them.';

  @override
  String get scanScreenIntroNoCamera =>
      'Choose photos of a menu\'s pages, or choose a PDF. Komeet reads the dishes off the pages and analyses them.';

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
  String get scanScreenModeWebsite => 'Website';

  @override
  String get scanWebsiteIntro =>
      'Paste the address of a restaurant\'s own website. Komeet finds the menu on it, as a page or a PDF, and reads it.';

  @override
  String get scanWebsiteLabel => 'Website address';

  @override
  String get scanWebsiteHint => 'www.restaurant.co.il';

  @override
  String get scanWebsiteOpen => 'Open the menu';

  @override
  String get scanWebsiteInvalid =>
      'That is not a website address. Paste one like www.restaurant.co.il.';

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
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages (up to $max)',
      one: '1 page (up to $max)',
    );
    return '$_temp0';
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
    return 'Drag to move page $number';
  }

  @override
  String scanScreenMovePageUp(int number) {
    return 'Move page $number up';
  }

  @override
  String scanScreenMovePageDown(int number) {
    return 'Move page $number down';
  }

  @override
  String scanScreenPageMoved(int from, int to, int total) {
    return 'Page $from is now page $to of $total';
  }

  @override
  String get scanScreenActionChooseAgain => 'Choose photos again';

  @override
  String get scanScreenActionPasteInstead => 'Paste text instead';

  @override
  String get scanScreenPageMarkTooSmall =>
      'Too small to read. Take it again, closer to the menu.';

  @override
  String get scanScreenPageMarkTooSmallShort => 'Too small to read';

  @override
  String get scanScreenPageMarkUnread =>
      'Nothing could be read from this page. Take it again.';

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
  String get scanScreenSettingsLink => 'Settings';

  @override
  String get scanScreenFailureOffline =>
      'You look offline. Your pages are kept; reconnect and try again.';

  @override
  String get scanScreenFailureTimeout =>
      'Komeet\'s server took too long to read your pages. Your pages are kept; try again.';

  @override
  String get scanScreenFailureRateLimited =>
      'This device has reached Komeet\'s scanning limit for now. Your pages are kept; try again later.';

  @override
  String get scanScreenFailureBadResponse =>
      'Komeet\'s server gave an unusable answer. Your pages are kept; try again.';

  @override
  String get scanScreenFailureUnavailable =>
      'Komeet\'s server is busy right now. Your pages are kept; try again in a minute.';

  @override
  String get scanScreenFailureNoDishesFound =>
      'No dishes could be read from these pages. Check that the photos are sharp and well lit, or paste the text instead.';

  @override
  String scanScreenFailureNoDishesInPdf(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'No dishes could be read from these PDFs. The files may be damaged. Photograph the menu, or paste its text instead.',
      one: 'No dishes could be read from this PDF. The file may be damaged. Photograph the menu, or paste its text instead.',
    );
    return '$_temp0';
  }

  @override
  String get scanScreenFailureBackendUnreachable =>
      'Komeet\'s server could not be reached. Your pages are kept; try again.';

  @override
  String get scanScreenFailureConsentWithheld =>
      'Scanning sends the pages to Komeet\'s server to be read. Allow analysis in Settings to scan a menu.';

  @override
  String get scanScreenDisclosure =>
      'The pages are sent to Komeet\'s server, which reads and analyses them. The menu is shared with others only if you name its restaurant and leave sharing on.';

  @override
  String get scanScreenPhotosNotAvailable =>
      'Reading photographs and PDFs is not available yet. Paste the menu\'s text instead, or open the restaurant\'s own website.';

  @override
  String scanScreenFailurePagesTooLarge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Your pages are too large to send together, even after shrinking them. Remove a page and try again.',
      one: 'This page is too large to send, even after shrinking it. Choose a smaller photo or PDF.',
    );
    return '$_temp0';
  }

  @override
  String scanScreenFailureTooLarge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Komeet\'s server says these pages are too large to send. Remove a page and try again.',
      one: 'Komeet\'s server says this page is too large to send. Choose a smaller photo or PDF.',
    );
    return '$_temp0';
  }

  @override
  String get scanScreenFailureUnsupportedLanguage =>
      'This menu is in English. Komeet reads Hebrew menus only for now.';

  @override
  String get scanScreenFailureOtherLanguage =>
      'This menu is not in Hebrew. Komeet reads Hebrew menus only for now.';

  @override
  String scanScreenFailureTooSmall(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'No dishes could be read: the marked pages are too small to read. Take them again, closer to the menu.',
      one:
          'This photo is too small to read. Take it again, closer to the menu.',
    );
    return '$_temp0';
  }

  @override
  String scanScreenFailureNoText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'No writing could be read on these pages. Photograph the menu itself, straight and in good light, or paste its text instead.',
      one: 'No writing could be read on this page. Photograph the menu itself, straight and in good light, or paste its text instead.',
    );
    return '$_temp0';
  }

  @override
  String scanScreenFailureNotAMenu(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'These pages do not look like a menu. Photograph the menu itself, or paste its text instead.',
      one: 'This page does not look like a menu. Photograph the menu itself, or paste its text instead.',
    );
    return '$_temp0';
  }

  @override
  String get scanScreenShrinkingPdf => 'Making the PDF smaller to send…';

  @override
  String get scanScreenPdfNotShrunk =>
      'This PDF could not be made small enough to send, so it was not added. Try photographing its pages instead.';

  @override
  String scanScreenPdfPagesLeftOut(int sent, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      sent,
      locale: localeName,
      other:
          'This PDF has $total pages. Only its first $sent pages will be read.',
      one: 'This PDF has $total pages. Only its first page will be read.',
    );
    return '$_temp0';
  }

  @override
  String scanScreenPdfPicturesNotRead(int count, int max) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count more pages of this PDF are pictures with no text. Only $max such pages are read at a time, so they will not be read.',
      one:
          'One more page of this PDF is a picture with no text. Only $max such pages are read at a time, so it will not be read.',
    );
    return '$_temp0';
  }

  @override
  String websiteMenuNotFound(String site) {
    return 'Komeet could not find a menu it can read on $site.';
  }

  @override
  String websitePageNotFound(String site) {
    return 'Page not found on $site. Check the address.';
  }

  @override
  String websiteDisallowedByRobots(String site) {
    return '$site asks apps like Komeet not to read its pages, so Komeet does not.';
  }

  @override
  String websiteJsOnlyPage(String site) {
    return '$site only shows its menu with JavaScript, which Komeet cannot read yet.';
  }

  @override
  String websiteUnreachable(String site) {
    return 'Komeet could not reach $site. Check the address and try again later, or paste or photograph the menu in the Scan tab.';
  }

  @override
  String websiteRefused(String site) {
    return '$site turned Komeet\'s request away, so its menu cannot be read from the site. Paste or photograph the menu in the Scan tab instead.';
  }

  @override
  String websiteTooLarge(String site) {
    return 'The menu on $site is too large for Komeet to read.';
  }

  @override
  String websiteRateLimited(String site) {
    return 'Komeet read $site a moment ago. Wait a minute, then try again.';
  }

  @override
  String get websiteNoServerTitle => 'Websites not available';

  @override
  String websiteNoServer(String site) {
    return 'This version of Komeet is not connected to Komeet\'s server, which reads restaurant websites, so $site was not read. Paste the menu\'s text in the Scan tab instead.';
  }

  @override
  String get websiteNoConsentTitle => 'Analysis is off';

  @override
  String websiteNoConsent(String site) {
    return 'Analysis is off, so nothing was sent and $site was not read. Paste the menu\'s text in the Scan tab, or allow analysis in Settings.';
  }

  @override
  String websitePdfUnread(String site) {
    return 'The menu on $site is a PDF, which only Komeet\'s server can read, and it could not be read now. Try again later.';
  }

  @override
  String websitePdfUnreadBecause(String site, String why) {
    return 'The menu on $site is a PDF, which only Komeet\'s server can read. $why';
  }

  @override
  String get websitePdfWhyNotConfigured =>
      'Reading PDFs is not available on this build or server.';

  @override
  String get websitePdfWhyOffline =>
      'You look offline. Reconnect, then try again.';

  @override
  String get websitePdfWhyTimeout =>
      'Komeet\'s server took too long to read it. Try again.';

  @override
  String get websitePdfWhyRateLimited =>
      'This device has reached Komeet\'s limit for now. Try again later.';

  @override
  String get websitePdfWhyBadResponse =>
      'Komeet\'s server gave an unusable answer. Try again.';

  @override
  String get websitePdfWhyUnavailable =>
      'Komeet\'s server is busy right now. Try again in a minute.';

  @override
  String get websitePdfWhyNoDishesFound => 'No dishes could be read from it.';

  @override
  String get websitePdfWhyBackendUnreachable =>
      'Komeet\'s server could not be reached. Try again.';

  @override
  String get websitePdfWhyConsentWithheld =>
      'Allow analysis in Settings to read it.';

  @override
  String get websitePdfWhyTooLarge => 'It is too large for Komeet\'s server.';

  @override
  String get websitePdfWhyUnsupportedLanguage =>
      'It is in English, and Komeet reads Hebrew menus only for now.';

  @override
  String get websitePdfWhyOtherLanguage =>
      'It is not in Hebrew, and Komeet reads Hebrew menus only for now.';

  @override
  String get fetchFailedBackendRateLimited =>
      'Komeet\'s server has had many requests from this device in the last minute. Wait a minute, then try again.';

  @override
  String get scanPickCameraDenied =>
      'Komeet is not allowed to use the camera. Allow camera access in your device settings, then try again.';

  @override
  String get scanPickLibraryDenied =>
      'Komeet is not allowed to open your photos or files. Allow access in your device settings, then try again.';

  @override
  String get scanPickFailed => 'The file could not be opened. Try again.';

  @override
  String get scanPickNotAnImage =>
      'That file is not a photo, so it was not added. Choose a JPEG, PNG or WebP picture.';

  @override
  String get scanPickNotAPdf => 'That file is not a PDF, so it was not added.';

  @override
  String scanPickSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files are not photos, so they were not added.',
      one: 'One file is not a photo, so it was not added.',
    );
    return '$_temp0';
  }

  @override
  String get scanQrAction => 'Scan QR code';

  @override
  String get scanQrTitle => 'Scan QR code';

  @override
  String get scanQrInstruction =>
      'Point the camera at the QR code on the table.';

  @override
  String get scanQrCameraDenied =>
      'Komeet cannot use the camera. Allow camera access in your device settings, or paste the menu link instead.';

  @override
  String get scanQrCameraUnavailable =>
      'The camera could not start. Close this screen and paste the menu link instead.';

  @override
  String scanQrUnsupportedSource(String name) {
    return '$name menus are not supported yet. Photograph the menu instead.';
  }

  @override
  String get scanQrPhotographInstead =>
      'This QR code does not lead to a menu Komeet can read. Photograph the menu instead.';

  @override
  String get hiddenCarbsSectionLabel => 'Possible hidden carbs';

  @override
  String get hiddenCarbsCertaintySuspected => 'Suspected';

  @override
  String get hiddenCarbsCertaintyLikely => 'Likely';

  @override
  String get drinksGuideTitle => 'Drinks guide';

  @override
  String get drinksGuideTitleCarbs => 'Carbs in drinks';

  @override
  String get drinksGuideCarbsOnly =>
      'This guide looks at carbs only, not at your other preferences.';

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
  String drinksGuideCopySemanticLabel(String drink) {
    return 'Copy text for $drink';
  }

  @override
  String get mapNavLabel => 'Map';

  @override
  String get mapSearchHint => 'Search a restaurant by name';

  @override
  String get mapSearchClear => 'Clear the search';

  @override
  String get mapSearchSearching => 'Searching the whole map…';

  @override
  String mapSearchElsewhere(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count restaurants elsewhere on the map',
      one: '1 restaurant elsewhere on the map',
    );
    return '$_temp0';
  }

  @override
  String mapSearchNear(String place) {
    return 'Near $place';
  }

  @override
  String get mapSearchMore => 'More restaurants match. Type more of the name.';

  @override
  String get mapSearchNone => 'No restaurant on the map has this name.';

  @override
  String mapSearchFailed(String reason) {
    return 'The whole map could not be searched. $reason';
  }

  @override
  String get mapFiltersButton => 'Filters';

  @override
  String mapFiltersButtonCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Filters, $count on',
      one: 'Filters, 1 on',
    );
    return '$_temp0';
  }

  @override
  String get mapShowList => 'List';

  @override
  String get mapShowMap => 'Map';

  @override
  String get mapCentreOnMe => 'Centre on my location';

  @override
  String get mapLocationDenied =>
      'Komeet cannot use your location. Choose a location instead.';

  @override
  String get mapLocationUnavailable =>
      'Your location could not be found. Choose a location instead.';

  @override
  String mapAround(String place) {
    return 'Around $place';
  }

  @override
  String mapPinSemantic(String name, String score) {
    return '$name, keto score $score';
  }

  @override
  String mapPinNoScoreSemantic(String name) {
    return '$name, no keto score yet';
  }

  @override
  String get mapPinSelectedHint => 'Selected';

  @override
  String get mapUnnamedRestaurant => 'Unnamed restaurant';

  @override
  String get mapNoScore => 'No keto score yet';

  @override
  String get mapOpenMenu => 'Open the menu';

  @override
  String get mapAboutPlace => 'About this place';

  @override
  String get mapCloseCard => 'Close';

  @override
  String get mapSourceScan => 'Photographed or pasted';

  @override
  String get mapSourceWebsite => 'From the restaurant\'s website';

  @override
  String get mapLoading => 'Finding restaurants…';

  @override
  String get mapNoBackendTitle => 'No restaurants on the map yet';

  @override
  String get mapNoBackendBody =>
      'Restaurants appear here when diners add their menus. Meanwhile, scan or paste a menu to check its dishes.';

  @override
  String get mapScanAction => 'Scan a menu';

  @override
  String get mapEmptyArea =>
      'No restaurants here yet. Scan a menu to add the first.';

  @override
  String get mapNoMatches =>
      'No restaurant here matches your search and filters.';

  @override
  String mapUncheckedHidden(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count places here have not been checked for your preferences yet.',
      one: '1 place here has not been checked for your preferences yet.',
    );
    return '$_temp0';
  }

  @override
  String mapNoMatchesUnchecked(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'None of the places checked here match. $count more have not been checked for your preferences yet.',
      one: 'None of the places checked here match. 1 more has not been checked for your preferences yet.',
    );
    return '$_temp0';
  }

  @override
  String get mapUncheckedShow => 'Show them';

  @override
  String get mapResetFilters => 'Reset filters';

  @override
  String mapTruncated(num count) {
    return '$count restaurants shown here. Zoom in to see the rest.';
  }

  @override
  String mapClusterSemantic(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count restaurants here. Zoom in to see them.',
      one: '1 restaurant here. Zoom in to see it.',
    );
    return '$_temp0';
  }

  @override
  String get mapClustersTruncated =>
      'This view is too wide to count every restaurant: only those near the middle are counted. Zoom in to see the rest.';

  @override
  String mapClustersZoomIn(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count restaurants in view.',
      one: '1 restaurant in view.',
    );
    return '$_temp0 Zoom in on the map to list them and filter them.';
  }

  @override
  String get mapClustersGo => 'Go to the restaurants';

  @override
  String get mapFailureNotConfigured =>
      'This version of the app has no restaurant map.';

  @override
  String get mapFailureTimeout =>
      'The map\'s restaurants took too long to arrive.';

  @override
  String get mapFailureUnreachable =>
      'Komeet\'s server could not be reached, so restaurants may be missing from the map.';

  @override
  String get mapFailureRateLimited =>
      'The map was moved many times in a row. Wait a moment, then try again.';

  @override
  String get mapMayBeOutdated => 'The list shown may be out of date.';

  @override
  String get mapFailureNotFound => 'This restaurant is no longer on the map.';

  @override
  String get mapFailureBadResponse =>
      'Something went wrong on Komeet\'s server. Try again in a moment.';

  @override
  String get mapReadFailureTimeout =>
      'Komeet\'s server took too long to answer.';

  @override
  String get mapReadFailureUnreachable =>
      'Komeet\'s server could not be reached.';

  @override
  String get mapReadFailureRateLimited =>
      'Too many requests in a row. Wait a moment, then try again.';

  @override
  String get mapExploreLink => 'More ways to open a menu';

  @override
  String get mapFiltersTitle => 'Filter the map';

  @override
  String get mapFiltersClose => 'Close';

  @override
  String get mapFiltersScoreHeading => 'Keto score';

  @override
  String get mapFiltersAny => 'Any';

  @override
  String mapFiltersScoreAtLeast(int score) {
    return '$score+';
  }

  @override
  String mapFiltersScoreSemantic(int score) {
    return 'Keto score $score or more';
  }

  @override
  String get mapFiltersDistanceHeading => 'Distance';

  @override
  String mapFiltersDistanceKm(int km) {
    return '$km km';
  }

  @override
  String get mapFiltersDistanceNeedsPlace =>
      'Choose a location or centre the map on yours to filter by distance.';

  @override
  String get mapFiltersShowOnlyHeading => 'Show only';

  @override
  String get mapFiltersOrderAsIs => 'Has dishes to order as-is';

  @override
  String get mapFiltersOrderAsIsCaption => 'At least one dish needs no changes';

  @override
  String get mapFiltersSourceHeading => 'Added from';

  @override
  String get mapFiltersSourceAny => 'Anywhere';

  @override
  String get mapFiltersReset => 'Reset';

  @override
  String mapFiltersApply(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show $count restaurants',
      one: 'Show 1 restaurant',
      zero: 'No restaurants match',
    );
    return '$_temp0';
  }

  @override
  String get mapFiltersApplyUncounted => 'Apply filters';

  @override
  String mapChipScore(int score) {
    return 'Score $score+';
  }

  @override
  String mapChipRemove(String name) {
    return 'Remove the filter $name';
  }

  @override
  String get mapRestaurantTitle => 'Restaurant';

  @override
  String get mapRestaurantLoading => 'Loading the restaurant…';

  @override
  String get mapRestaurantScoreCaption => 'Keto score, from the menu';

  @override
  String get mapRestaurantNoAnalysis =>
      'This menu has no verdicts yet. Open it to check its dishes.';

  @override
  String mapRestaurantOpenFullMenu(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Open the full menu ($count dishes)',
      one: 'Open the full menu (1 dish)',
    );
    return '$_temp0';
  }

  @override
  String mapRestaurantUpdated(String date) {
    return 'Menu added or updated on $date';
  }

  @override
  String get mapRestaurantCountsHeading => 'Dishes on this menu';

  @override
  String mapOpenMenuFailed(String reason) {
    return 'The menu could not be opened. $reason';
  }

  @override
  String get reportRestaurantAction => 'Report this restaurant';

  @override
  String get reportSheetTitle => 'What is wrong with it?';

  @override
  String get reportSheetIntro =>
      'Komeet\'s owner reviews every report. What you reported and the reason are kept, not who reported it. If you are signed in and report a diner\'s line, your sign-in is sent too, only to check whether the account is marked as trusted.';

  @override
  String get reportReasonIncorrect => 'Wrong place, name or menu';

  @override
  String get reportReasonClosed => 'Closed for good';

  @override
  String get reportReasonOffensive => 'Offensive or inappropriate';

  @override
  String get reportReasonSpam => 'Spam or advertising';

  @override
  String get reportReasonOther => 'Something else';

  @override
  String get reportSend => 'Send report';

  @override
  String get reportSent => 'Thank you. The report is waiting for review.';

  @override
  String get reportFailureNotConfigured =>
      'This version of Komeet has no server, so it cannot send reports.';

  @override
  String get reportFailureBackendUnreachable =>
      'Komeet\'s server could not be reached, so the report was not sent. Try again later.';

  @override
  String get reportFailureTimeout =>
      'Komeet\'s server did not answer in time, so the report was not sent. Try again.';

  @override
  String get reportFailureRateLimited =>
      'Too many reports from this device for now. Wait a while and try again.';

  @override
  String get reportFailureNotFound =>
      'This is no longer on the map, so there is nothing to report.';

  @override
  String get reportFailureAppNotVerified =>
      'Komeet\'s server could not confirm this is the official Komeet app, so the report was not sent. Update the app, then try again.';

  @override
  String get reportFailureBadResponse =>
      'Something went wrong on Komeet\'s server, so the report was not sent. Try again.';

  @override
  String get moderationTitle => 'Review queue';

  @override
  String get moderationIntro =>
      'Reports and contributions wait here for the owner\'s decision. Enter the operator token to open the queue. It stays in this page\'s memory and is forgotten when you leave.';

  @override
  String get moderationTokenLabel => 'Operator token';

  @override
  String get moderationUnlock => 'Open the queue';

  @override
  String get moderationLock => 'Lock the queue';

  @override
  String get moderationRefresh => 'Refresh';

  @override
  String get moderationShowLog => 'Log';

  @override
  String get moderationShowQueue => 'Queue';

  @override
  String moderationWaiting(int count) {
    return 'Waiting: $count';
  }

  @override
  String moderationOverdueCount(int count) {
    return 'Overdue: $count';
  }

  @override
  String moderationReviewWithin(int hours) {
    return 'Decide within $hours hours';
  }

  @override
  String get moderationEmpty => 'Nothing is waiting for review.';

  @override
  String get moderationMore =>
      'More items are waiting. Decide on these to see the rest.';

  @override
  String get moderationKindRestaurantReport => 'Restaurant report';

  @override
  String moderationKindOther(String kind) {
    return 'Contribution: $kind';
  }

  @override
  String moderationReports(int count) {
    return 'Reported $count times';
  }

  @override
  String moderationAuthor(String nickname) {
    return 'From $nickname';
  }

  @override
  String get moderationAuthorAnonymous => 'From an anonymous contributor';

  @override
  String get moderationNoAccount => 'Sent without an account';

  @override
  String moderationWaitingSince(String date) {
    return 'Waiting since $date';
  }

  @override
  String moderationDue(String date) {
    return 'Due $date';
  }

  @override
  String get moderationOverdue => 'Overdue';

  @override
  String get moderationActionTakeDown => 'Take off the map';

  @override
  String get moderationActionDismiss => 'Dismiss';

  @override
  String get moderationActionApprove => 'Approve';

  @override
  String get moderationActionReject => 'Reject';

  @override
  String get moderationActionRemove => 'Remove';

  @override
  String get moderationActionEdit => 'Edit';

  @override
  String get moderationActionKeep => 'Keep shown';

  @override
  String get moderationStillShown =>
      'Still shown: reported by someone you have not marked trusted, so it stays until you decide';

  @override
  String get moderationTakeDownWarning =>
      'Every menu of this restaurant is deleted from the map. Anyone can add it again later.';

  @override
  String get moderationNoteLabel => 'Note for the log (optional)';

  @override
  String get moderationConfirm => 'Confirm';

  @override
  String get moderationDone => 'Done.';

  @override
  String get moderationLogEmpty => 'Nothing is logged yet.';

  @override
  String moderationLogFailed(String reason) {
    return 'The log could not be read. $reason';
  }

  @override
  String get moderationFailureNotConfigured =>
      'This version of Komeet has no server, so there is no queue.';

  @override
  String get moderationFailureBackendUnreachable =>
      'Komeet\'s server could not be reached, or it has no review queue.';

  @override
  String get moderationFailureTimeout =>
      'Komeet\'s server did not answer in time. Try again.';

  @override
  String get moderationFailureTokenRejected => 'The server refused this token.';

  @override
  String get moderationFailureTooManyAttempts =>
      'Too many wrong tokens. The server stopped listening for a while.';

  @override
  String get moderationFailureServerNotConfigured =>
      'The server has no operator token set, so its queue is closed.';

  @override
  String get moderationFailureNotFound => 'This item is no longer there.';

  @override
  String get moderationFailureAlreadyDecided =>
      'This item was already decided. Refresh to see the queue as it is now.';

  @override
  String get moderationFailureNotEditable =>
      'This item cannot be changed that way.';

  @override
  String get moderationFailureBadResponse =>
      'Komeet\'s server answered in a way the app could not read.';

  @override
  String get moderationCorrectionWarning =>
      'Approving changes this restaurant\'s name, address or city on the map for everyone.';

  @override
  String get moderationNewRestaurantWarning =>
      'Approving only records the suggestion: adding the restaurant and its menu is still up to you.';

  @override
  String moderationForDish(String dish) {
    return 'For: $dish';
  }

  @override
  String get suggestChangeAction => 'Suggest a change';

  @override
  String get suggestSheetTitle => 'Suggest a change';

  @override
  String get suggestSheetIntro =>
      'Komeet\'s owner reviews every suggestion before anyone sees it. It shows under your nickname, or as anonymous.';

  @override
  String get suggestKindWaiterLine => 'A better line for the waiter';

  @override
  String get suggestKindOutdatedMenu => 'The menu is out of date';

  @override
  String get suggestKindPlaceCorrection => 'The name or place is wrong';

  @override
  String get suggestKindNewRestaurant => 'A restaurant to add';

  @override
  String get suggestDishLabel => 'Dish';

  @override
  String get suggestWaiterLineLabel => 'What to say to the waiter';

  @override
  String get suggestNoteLabel => 'What changed? (optional)';

  @override
  String get suggestNameLabel => 'Name';

  @override
  String get suggestAddressLabel => 'Address';

  @override
  String get suggestCityLabel => 'City';

  @override
  String get suggestLinkLabel => 'Link to its menu or website (optional)';

  @override
  String get suggestSend => 'Send suggestion';

  @override
  String get suggestSent => 'Thank you. Your suggestion is waiting for review.';

  @override
  String get suggestNoDishes =>
      'This menu has no dishes to suggest a line for.';

  @override
  String get suggestProblemDishRequired => 'Choose a dish.';

  @override
  String get suggestProblemTextTooShort => 'Write at least 5 characters.';

  @override
  String get suggestProblemTextTooLong => 'Keep it to 300 characters or fewer.';

  @override
  String get suggestProblemFieldTooLong => 'One of the fields is too long.';

  @override
  String get suggestProblemNothingToChange =>
      'Write the right name, address or city.';

  @override
  String get suggestProblemNameRequired => 'A name is needed.';

  @override
  String get suggestProblemLinkInvalid => 'A link must start with https://.';

  @override
  String get suggestProblemDishNotFound =>
      'That dish is no longer on the menu.';

  @override
  String get suggestProblemOther =>
      'Komeet\'s server did not accept this suggestion as written.';

  @override
  String get suggestFailureNotConfigured =>
      'This version of Komeet has no server, so it cannot send suggestions.';

  @override
  String get suggestFailureSignInUnavailable =>
      'Suggestions need an account, and this version of Komeet has no sign-in.';

  @override
  String get suggestFailureSignedOut =>
      'You were signed out. Sign in again to send a suggestion.';

  @override
  String get suggestFailureBackendUnreachable =>
      'Komeet\'s server could not be reached, so nothing was sent. Try again later.';

  @override
  String get suggestFailureTimeout =>
      'Komeet\'s server did not answer in time. Try again.';

  @override
  String get suggestFailureRateLimited =>
      'Too many suggestions from this device for now. Wait a while and try again.';

  @override
  String get suggestFailureNotFound =>
      'This restaurant is no longer on the map.';

  @override
  String get suggestFailureAppNotVerified =>
      'Komeet\'s server could not confirm this is the official Komeet app, so the suggestion was not sent. Update the app, then try again.';

  @override
  String get suggestFailureBadResponse =>
      'Something went wrong on Komeet\'s server, so the suggestion may not have been sent. Check My suggestions.';

  @override
  String get suggestedLinesHeading => 'Waiter lines from diners';

  @override
  String suggestedLineBy(String dish, String author) {
    return 'For $dish, from $author';
  }

  @override
  String suggestedLineAnonymous(String dish) {
    return 'For $dish, from an anonymous diner';
  }

  @override
  String suggestedOutdated(String date) {
    return 'Diners say this menu has been out of date since $date.';
  }

  @override
  String get reportLineAction => 'Report this line';

  @override
  String get mySuggestionsTitle => 'My suggestions';

  @override
  String get mySuggestionsSettingsHint =>
      'What you suggested, and where each stands';

  @override
  String get mySuggestionsSignIn => 'Sign in to see your suggestions.';

  @override
  String get mySuggestionsEmpty => 'You have not suggested anything yet.';

  @override
  String get mySuggestionStatusPending => 'Waiting for review';

  @override
  String get mySuggestionStatusApproved => 'Approved';

  @override
  String get mySuggestionStatusRejected => 'Not accepted';

  @override
  String get mySuggestionStatusRemoved => 'Removed';

  @override
  String mySuggestionSent(String date) {
    return 'Sent $date';
  }

  @override
  String get suggestRestaurantAction => 'Suggest a restaurant';

  @override
  String get accountSectionTitle => 'Account';

  @override
  String get accountSectionNote =>
      'An account lets you add tips, ratings and changes to the shared map. The map, the menus on it and My places never need one.';

  @override
  String get accountSignInRow => 'Sign in';

  @override
  String get accountSignInRowSubtitle =>
      'With Google, to contribute to the map';

  @override
  String get accountSignInRowSubtitleWithApple =>
      'With Google or Apple, to contribute to the map';

  @override
  String get accountUnavailable => 'Signing in is not available yet.';

  @override
  String get accountChecking => 'Checking your account…';

  @override
  String get accountSignInTitle => 'Sign in to contribute';

  @override
  String get accountSignInBody =>
      'You need an account to share a menu on the map or to suggest a change. The map, the menus on it and My places never need one.';

  @override
  String get accountSignInPrivacy =>
      'Your contributions show a nickname you choose, or no name at all. Never your real name or email.';

  @override
  String get accountSignInLegal =>
      'Google\'s sign-in service keeps your email address. Komeet\'s server does not. An account is for people aged 14 and over; under 18 you need a parent\'s or guardian\'s approval.';

  @override
  String get accountContinueGoogle => 'Continue with Google';

  @override
  String get accountContinueApple => 'Continue with Apple';

  @override
  String get accountSigningIn => 'Signing in…';

  @override
  String get accountNotNow => 'Not now';

  @override
  String accountShownAs(String nickname) {
    return 'Your contributions show as $nickname';
  }

  @override
  String get accountShownAnonymous => 'Your contributions show no name';

  @override
  String get accountStayAnonymous => 'Stay anonymous';

  @override
  String get accountStayAnonymousSubtitle =>
      'Show no name beside your tips and ratings';

  @override
  String get accountNicknameLabel => 'Nickname';

  @override
  String get accountNicknameHelper =>
      '3 to 24 letters, digits, spaces, _ - or .';

  @override
  String get accountSave => 'Save';

  @override
  String get accountSaved => 'Saved.';

  @override
  String get accountSignOut => 'Sign out';

  @override
  String get accountDelete => 'Delete account';

  @override
  String get accountDeleteConfirmTitle => 'Delete your account?';

  @override
  String get accountDeleteConfirmBody =>
      'This deletes your account and your nickname from Komeet\'s server and signs you out. What you contributed, such as suggestions, waiter lines, reports and dishes you shared, stays, with nothing that names you. Your details can stay in Komeet\'s backups for up to 4 weeks. Google says that full deletion on its side can take up to 180 days. What is saved on this device stays. It cannot be undone.';

  @override
  String get accountDeleteConfirmAction => 'Delete';

  @override
  String get accountDeleted => 'Your account is deleted.';

  @override
  String get authFailureCancelled => 'Sign-in was cancelled.';

  @override
  String get authFailureNetwork =>
      'No connection to the sign-in service. Check your internet and try again.';

  @override
  String get authFailureNotConfigured =>
      'Signing in is not set up in this version of Komeet yet.';

  @override
  String get authFailureRejected =>
      'The sign-in was refused. Try again with another account.';

  @override
  String get authFailureRejectedOtherProvider =>
      'The sign-in was refused. If you signed in before with the other provider, use that one.';

  @override
  String get authFailureUnsupported =>
      'This way of signing in is not offered on this device.';

  @override
  String get authFailureSignedOut => 'Nobody is signed in on this device.';

  @override
  String get authFailurePopupBlocked =>
      'Your browser blocked the sign-in window. Allow pop-ups for this site and try again.';

  @override
  String get authFailureFailed => 'Sign-in did not work. Try again.';

  @override
  String get accountFailureNotConfigured =>
      'This version of Komeet has no server, so accounts are not available.';

  @override
  String get accountFailureSignedOut => 'You were signed out. Sign in again.';

  @override
  String get accountFailureBackendUnreachable =>
      'Komeet\'s server could not be reached. Try again later.';

  @override
  String get accountFailureTimeout =>
      'Komeet\'s server did not answer in time. Try again.';

  @override
  String get accountFailureRateLimited =>
      'Too many tries for now. Wait a minute and try again.';

  @override
  String get accountFailureServerNotConfigured =>
      'Komeet\'s server does not offer accounts yet.';

  @override
  String get accountFailureIdentityUnavailable =>
      'The sign-in service is not answering Komeet\'s server right now. Try again later.';

  @override
  String get accountFailureNicknameTooShort =>
      'A nickname needs at least 3 characters.';

  @override
  String get accountFailureNicknameTooLong =>
      'A nickname can have at most 24 characters.';

  @override
  String get accountFailureNicknameCharacters =>
      'Use letters, digits, spaces, _ - or ., starting with a letter or a digit.';

  @override
  String get accountFailureNicknameReserved =>
      'Komeet keeps that nickname. Choose another.';

  @override
  String get accountFailureNicknameRequired =>
      'Choose a nickname, or stay anonymous.';

  @override
  String get accountFailureAppNotVerified =>
      'Komeet\'s server could not confirm this is the official Komeet app. Update the app, then try again.';

  @override
  String get accountFailureBadResponse =>
      'Something went wrong on Komeet\'s server. Try again.';

  @override
  String get accountFailurePassRequired =>
      'Syncing needs a pass that has not ended. What the account already keeps can still be read here.';

  @override
  String get accountFailureOtherAccount =>
      'This device synced with another account, so sync was switched off and nothing was mixed. Switch it on again to sync with this account.';

  @override
  String get accountFailureHistoryFull =>
      'The account keeps as much as it can. Remove some dishes or notes, then try again.';

  @override
  String get historySyncTitle => 'Sync between my devices';

  @override
  String get historySyncWhat =>
      'Keeps a copy on Komeet\'s server of the restaurants you liked, the dishes you marked, your usual orders and your notes, so that you see them on every device you sign in on. Other users do not see the copy. The menus you opened, your preferences and your position are not sent.';

  @override
  String get historySyncMedical =>
      'A note is kept just as you wrote it, so it is better not to write medical details in one.';

  @override
  String get historySyncWorking => 'Syncing…';

  @override
  String get historySyncDone => 'Up to date.';

  @override
  String get historySyncPaused =>
      'Sync between your devices is on, and waits until you sign in again.';

  @override
  String get historySyncOffTitle => 'Turn sync off?';

  @override
  String get historySyncOffBody =>
      'What is on this device stays. The copy in your account stays too, unless you delete it. Deleting it also stops sync on your other devices, and each of them keeps what it has.';

  @override
  String get historySyncOffAction => 'Turn off';

  @override
  String get historySyncOffDeleteAction => 'Turn off and delete the copy';

  @override
  String get historySyncCopyDeleted => 'The copy in your account is deleted.';

  @override
  String get historySyncDeleteCopy => 'Delete the copy in my account';

  @override
  String get historySyncDeleteCopyTitle => 'Delete the copy in your account?';

  @override
  String get historySyncDeleteCopyBody =>
      'The copy is deleted from Komeet\'s server and sync stops on your other devices. Each device keeps what it has.';

  @override
  String get historySyncClearNote =>
      'Sync is on, so it is switched off first: the copy in your account stays, and so does what is on your other devices.';

  @override
  String get historySyncAccountDeleteNote =>
      'The copy that sync keeps in your account is deleted too.';

  @override
  String get myPlacesIntroSynced =>
      'Restaurants you liked and what worked for you there. Kept on this device, with a copy in your account.';

  @override
  String get myPlacesFeedbackPrivacySynced =>
      'Your answer is kept on this device, with a copy in your account.';

  @override
  String get dishConfirmPrivacySharedSynced =>
      'Only that it worked is shared with others, as a count. The rest is kept on this device, with a copy in your account.';

  @override
  String get premiumTitle => 'Komeet Premium';

  @override
  String get premiumSectionTitle => 'Premium';

  @override
  String get premiumMark => 'Premium';

  @override
  String get premiumSettingsHint =>
      'Synced history, offline menus and advanced filters';

  @override
  String get premiumSettingsActive => 'Premium is on';

  @override
  String get paywallReasonSync =>
      'Syncing your history across devices is part of Premium.';

  @override
  String get paywallReasonOffline =>
      'Keeping a menu to open offline is part of Premium.';

  @override
  String get paywallReasonFilters => 'This filter is part of Premium.';

  @override
  String get paywallIntro =>
      'Everything you need to find what to eat stays free. Premium adds a few conveniences and helps keep Komeet running.';

  @override
  String get paywallFeaturesHeading => 'What Premium adds';

  @override
  String get paywallFeatureSync =>
      'Your history backed up, and on all your devices';

  @override
  String get paywallFeatureOffline => 'Keep menus to open with no connection';

  @override
  String get paywallFeatureFilters => 'More filters on the map';

  @override
  String get paywallFeatureSoon => 'Coming soon';

  @override
  String get paywallFreeForever =>
      'Always free: the map, every menu and every scan, what to say to the waiter, and everything the community adds.';

  @override
  String get paywallPlansHeading => 'Choose a plan';

  @override
  String get paywallPlanYearly => 'Yearly';

  @override
  String get paywallPlanMonthly => 'Monthly';

  @override
  String paywallPricePerYear(String price) {
    return '$price a year';
  }

  @override
  String paywallPricePerMonth(String price) {
    return '$price a month';
  }

  @override
  String paywallPlanLabel(String plan, String price) {
    return '$plan, $price';
  }

  @override
  String get paywallSubscribe => 'Subscribe';

  @override
  String get paywallRestore => 'Restore purchases';

  @override
  String get paywallContinueFree => 'Continue with the free plan';

  @override
  String get paywallBilling =>
      'Billed through the App Store or Google Play. Premium is a continuing subscription with no fixed term: it renews until you cancel, and you can cancel any time in your store account. In the first 14 days you get a full refund; after that, a refund for the unused part. We remind you 30 to 60 days before a yearly renewal.';

  @override
  String get paywallPreview =>
      'Preview: no store is connected, so nothing is charged. Subscribing turns Premium on until the app restarts.';

  @override
  String get paywallActive => 'Premium is on. Thank you!';

  @override
  String get paywallRestoredNone =>
      'No Premium subscription was found for this store account.';

  @override
  String get paywallCancelled =>
      'The purchase was cancelled, so nothing was charged.';

  @override
  String get paywallPending =>
      'Your purchase is waiting for the store to approve it. Premium turns on once it does.';

  @override
  String get paywallFailedNotSold =>
      'Premium isn\'t sold in this version of Komeet.';

  @override
  String get paywallFailedStoreUnavailable =>
      'The store can\'t be reached on this device right now, so nothing was charged.';

  @override
  String get paywallFailedProductNotFound =>
      'This plan isn\'t on sale in the store yet, so nothing was charged.';

  @override
  String get paywallFailedStoreError =>
      'The store reported a problem with the purchase. Try again.';

  @override
  String paywallTrialThenPerYear(int days, String price) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days free',
      one: '1 day free',
    );
    return '$_temp0, then $price a year';
  }

  @override
  String get paywallTrialTerms =>
      'The free trial is on the yearly plan. We remind you two days before it ends; cancel before then and nothing is charged.';

  @override
  String get paywallMilestoneSecondDevice =>
      'You\'re signed in on another device too. Premium keeps your history the same on all of them.';

  @override
  String get paywallMilestoneThirdMenuDay =>
      'You\'ve opened menus on three different days. Premium keeps the menus you choose, to open with no connection.';

  @override
  String get paywallMilestoneFifthPlace =>
      'Five places in My places. Premium backs them up, so a new phone starts with them.';

  @override
  String get paywallMilestoneOffline =>
      'That menu couldn\'t load without a connection. With Premium, the menus you keep open offline.';

  @override
  String premiumReminderTrialTitle(String date) {
    return 'Your free trial ends on $date';
  }

  @override
  String premiumReminderTrialBody(String price) {
    return 'Then $price a year is charged through your store. Cancel before then and nothing is charged.';
  }

  @override
  String premiumReminderRenewalTitle(String date) {
    return 'Premium renews on $date';
  }

  @override
  String premiumReminderRenewalBody(String price) {
    return '$price for another year is charged through your store. You can cancel any time before then.';
  }

  @override
  String get premiumReminderDismiss => 'Got it';

  @override
  String get premiumManageSubscription => 'Manage subscription';

  @override
  String get premiumManageFailed =>
      'The store\'s subscriptions page couldn\'t open. Open it from your store app\'s account settings.';

  @override
  String premiumSettingsTrialEnds(String date) {
    return 'Free trial until $date';
  }

  @override
  String premiumSettingsRenews(String date) {
    return 'Renews on $date';
  }

  @override
  String get dishConfirmShare => 'Share with other diners';

  @override
  String get dishConfirmShareHint =>
      'Adds you to the count of diners this dish worked for. The restaurant, the dish and a random number made on this device are sent, so that each device counts once. Your name is not sent, and a sent dish cannot be taken back. On until you turn it off; this device remembers your choice.';

  @override
  String get dishConfirmPrivacyShared =>
      'Only that it worked is shared, as a count. The rest stays on this device.';

  @override
  String dishConfirmedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count diners say it worked',
      one: '1 diner says it worked',
    );
    return '$_temp0';
  }

  @override
  String menuConfirmedDiners(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count diners shared what worked here',
      one: '1 diner shared what worked here',
    );
    return '$_temp0';
  }

  @override
  String get dishConfirmCounted => 'Thanks. You are counted for this dish.';

  @override
  String get dishConfirmRepeat =>
      'You already shared this dish. It counts once.';

  @override
  String get dishConfirmFailureNotConfigured =>
      'This version of Komeet has no server, so sharing is not available.';

  @override
  String get dishConfirmFailureTimeout =>
      'Komeet\'s server did not answer in time, so it was not shared. Try again.';

  @override
  String get dishConfirmFailureBackendUnreachable =>
      'Komeet\'s server could not be reached, so it was not shared.';

  @override
  String get dishConfirmFailureRateLimited =>
      'Too many shares for now. Try again later.';

  @override
  String get dishConfirmFailureRestaurantNotFound =>
      'This restaurant is no longer on Komeet\'s map, so it was not shared.';

  @override
  String get dishConfirmFailureDishNotFound =>
      'The shared menu no longer lists this dish, so it was not shared.';

  @override
  String get dishConfirmFailureFull =>
      'This restaurant cannot count more dishes for now.';

  @override
  String get dishConfirmFailureRejected =>
      'Komeet\'s server refused this dish, so it was not shared.';

  @override
  String get dishConfirmFailureAppNotVerified =>
      'Komeet\'s server could not confirm this is the official Komeet app, so it was not shared. Update the app.';

  @override
  String get dishConfirmFailureNotOffered =>
      'Komeet\'s server does not count shared dishes yet.';

  @override
  String get dishConfirmFailureBadResponse =>
      'Something went wrong on Komeet\'s server, so it was not shared.';

  @override
  String get namePlaceShareFailedSignedOut =>
      'The name is saved. Sign in to share menus on the map; until then the menu stays on this device.';

  @override
  String namePlaceDoneSentForReview(String name) {
    return 'Thanks! $name already has a menu on the map, so yours goes to Komeet for review. The current menu stays until it is approved.';
  }

  @override
  String namePlaceDoneKeptSignedOut(String name) {
    return 'Named $name. Sign in to put menus on the map; the menu stays on this device.';
  }

  @override
  String get moderationKindMenuReplacement => 'New menu for a place on the map';

  @override
  String moderationDishCount(int count) {
    return '$count dishes';
  }

  @override
  String get moderationTrusted => 'Trusted contributor';

  @override
  String get moderationTrust => 'Trust this contributor';

  @override
  String get moderationUntrust => 'Stop trusting';

  @override
  String get moderationTrustedTitle => 'Trusted contributors';

  @override
  String get moderationTrustedIntro =>
      'Their suggestions and new menus skip the queue. Only you add or remove someone here.';

  @override
  String get moderationTrustedEmpty => 'Nobody is trusted yet.';

  @override
  String get moderationTrustedAnonymous => 'An anonymous contributor';

  @override
  String get dietPreferencesTitle => 'How do you eat?';

  @override
  String get dietPreferencesSubtitle =>
      'Pick what fits you. You can change it any time.';

  @override
  String get dietProfileKeto => 'Keto';

  @override
  String get dietProfileKetoHint => 'Very low carb';

  @override
  String get dietProfileLowCarb => 'Low carb';

  @override
  String get dietProfileLowCarbHint => 'Fewer carbs, without going keto';

  @override
  String get dietProfileNoAddedSugar => 'No added sugar';

  @override
  String get dietProfileNoAddedSugarHint => 'Nothing sweetened';

  @override
  String get dietProfileHighProtein => 'High protein';

  @override
  String get dietProfileHighProteinHint => 'Dishes built around protein';

  @override
  String get dietProfileDairyFree => 'Dairy-free';

  @override
  String get dietProfileDairyFreeHint => 'No milk, cheese, butter or cream';

  @override
  String get dietProfileLactoseFree => 'Lactose-free';

  @override
  String get dietProfileLactoseFreeHint => 'Butter and hard cheese are fine';

  @override
  String get dietProfileGlutenFree => 'Gluten-free';

  @override
  String get dietProfileGlutenFreeHint => 'No wheat, barley or rye';

  @override
  String get dietProfileVegetarian => 'Vegetarian';

  @override
  String get dietProfileVegetarianHint => 'No meat or fish';

  @override
  String get dietProfilePescatarian => 'Pescatarian';

  @override
  String get dietProfilePescatarianHint => 'Fish, but no meat';

  @override
  String get dietProfileNoShellfish => 'No shellfish';

  @override
  String get dietProfileNoShellfishHint => 'No shrimp, squid or mussels';

  @override
  String get dietProfileVegan => 'Vegan';

  @override
  String get dietProfileVeganHint => 'Nothing from animals';

  @override
  String get dietProfilePaleo => 'Paleo';

  @override
  String get dietProfilePaleoHint => 'No grains, legumes, dairy or sugar';

  @override
  String get dietProfileWholeFood => 'Whole food';

  @override
  String get dietProfileWholeFoodHint =>
      'Nothing refined, deep-fried or processed';

  @override
  String dietPreferencesPicked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count picked. A dish has to fit all of them.',
      two: '2 picked. A dish has to fit both.',
      one: '1 picked.',
      zero: 'Pick at least one.',
    );
    return '$_temp0';
  }

  @override
  String get dietPreferencesNotMedical =>
      'Preferences, not medical advice. Not for allergies or coeliac disease.';

  @override
  String get dietPreferencesShow => 'Show me where to eat';

  @override
  String get dietPreferencesSave => 'Save';

  @override
  String get dietPreferencesSkip => 'Skip for now';

  @override
  String dietSafetyNotice(
    String names,
    int count,
    String pronoun,
    String lactose,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'are preferences',
      one: 'is a preference',
    );
    String _temp1 = intl.Intl.selectLogic(lactose, {
      'yes': 'a lactose intolerance, ',
      'other': '',
    });
    return 'This app reads menus, not kitchens. $names here $_temp0. Do not rely on this app if you have ${_temp1}coeliac disease, an allergy or any medical diet. It cannot see cross-contamination, a shared fryer, or an ingredient the menu does not list. Always ask the restaurant.';
  }

  @override
  String get dietSafetyNameGlutenFree => 'gluten-free';

  @override
  String get dietSafetyNameDairyFree => 'dairy-free';

  @override
  String get dietSafetyNameLactoseFree => 'lactose-free';

  @override
  String get dietSafetyNameNoShellfish => '“no shellfish”';

  @override
  String dietSafetyNamesNext(String names, String next) {
    return '$names, $next';
  }

  @override
  String dietSafetyNamesLast(String names, String last) {
    return '$names and $last';
  }

  @override
  String get settingsDietTitle => 'My preferences';

  @override
  String get settingsDietNote => 'Every menu and the map are judged by these.';

  @override
  String get settingsDietChange => 'Change';

  @override
  String get dietVerdictSuitable => 'Suitable';

  @override
  String get dietVerdictWithChange => 'With a change';

  @override
  String get dietVerdictAskFirst => 'Ask first';

  @override
  String get dietVerdictNotSuitable => 'Not suitable';

  @override
  String dietFitPercent(int percent) {
    return '$percent%';
  }

  @override
  String get dietFitLabel => 'Fit you';

  @override
  String dietFitSemanticLabel(int percent) {
    return '$percent% of the dishes fit your preferences';
  }

  @override
  String dietChosenSemanticLabel(String names) {
    return 'Your preferences: $names';
  }

  @override
  String get dietEditAction => 'Edit';

  @override
  String get dietEditSemanticLabel => 'Edit your preferences';

  @override
  String get dietSayToWaiter => 'Say to the waiter';

  @override
  String get dietAskWaiter => 'Ask the waiter';

  @override
  String get dietShowWaiterCard => 'Show as a waiter card';

  @override
  String get dietHighProtein => 'High protein';

  @override
  String dietReasonEvidence(String group, String evidence) {
    return '$group: $evidence';
  }

  @override
  String dietReasonPossible(String group) {
    return '$group: not written, worth asking';
  }

  @override
  String get dietReasonCarbs => 'Carbs';

  @override
  String dietReasonKeto(String reason) {
    return 'Keto: $reason';
  }

  @override
  String get dietReasonProteinLow => 'Little protein';

  @override
  String get dietReasonProteinMedium => 'Some protein, but not a lot';

  @override
  String get dietReasonUnknown => 'The menu says too little';

  @override
  String get dietGroupDairy => 'Dairy';

  @override
  String get dietGroupGluten => 'Gluten';

  @override
  String get dietGroupGrains => 'Grains';

  @override
  String get dietGroupRefinedGrain => 'White flour or rice';

  @override
  String get dietGroupLegumes => 'Legumes';

  @override
  String get dietGroupMeat => 'Meat';

  @override
  String get dietGroupFishSeafood => 'Fish or seafood';

  @override
  String get dietGroupShellfish => 'Shellfish';

  @override
  String get dietGroupEgg => 'Egg';

  @override
  String get dietGroupHoney => 'Honey';

  @override
  String get dietGroupAddedSugar => 'Sugar';

  @override
  String get dietGroupDeepFried => 'Deep-fried';

  @override
  String get dietGroupProcessedMeat => 'Processed meat';

  @override
  String get dietGroupGelatin => 'Gelatin';

  @override
  String get dietBreadIsTheDish =>
      'The bread is part of the dish. Look for a similar salad or plate on the menu.';

  @override
  String get dietNoteLowCarbLegumes =>
      'Legumes: on low carb, some people eat them and some avoid them.';

  @override
  String get dietNoteDairyCookingFat =>
      'A little butter or ghee, which is dairy. Worth asking if it can be made with oil.';

  @override
  String get dietNotePaleoButter =>
      'Butter: it depends on your version of paleo.';

  @override
  String get dietNotePaleoHoney =>
      'Honey: it depends on your version of paleo.';

  @override
  String get dietNotePaleoSyrup =>
      'Date syrup or maple: it depends on your version of paleo.';

  @override
  String get dietNotePaleoProcessedMeat =>
      'Sausage or cured meat: it depends on your version of paleo.';

  @override
  String get dietNotePaleoPotato =>
      'Potato: it depends on your version of paleo.';

  @override
  String dietNoteLowLactose(String food) {
    return '$food: a little lactose';
  }

  @override
  String get dietNoteLowLactoseCheese => 'Cheese';

  @override
  String get dietFactsNotConfigured =>
      'For now the app can judge menus for keto only, so this one is shown without verdicts.';

  @override
  String get dietFactsBudgetSpent =>
      'New menus cannot be checked for your preferences until next month. This one is shown without verdicts.';

  @override
  String get dietFactsConsentWithheld =>
      'Allow analysis in Settings to check this menu for your preferences.';

  @override
  String get dietFactsOffline =>
      'You are offline, so this menu could not be checked for your preferences.';

  @override
  String get dietFactsTimeout =>
      'Checking this menu took too long. It is shown without verdicts.';

  @override
  String get dietFactsRateLimited =>
      'This device has checked as many new menus as it can for now. Try again later.';

  @override
  String get dietFactsNothingRead =>
      'The dishes on this menu could not be read. It is shown without verdicts. Open it again tomorrow for another try.';

  @override
  String get dietFactsBadResponse =>
      'The dishes on this menu could not be read. It is shown without verdicts.';

  @override
  String get dietFactsBackendUnreachable =>
      'The server could not be reached, so this menu is shown without verdicts.';

  @override
  String get dietFactsUnavailable =>
      'The server is busy right now, so this menu is shown without verdicts. Try again in a minute.';

  @override
  String get dietFactsTooLarge =>
      'This menu is too large to be checked. It is shown without verdicts.';

  @override
  String get dietFactsNoDishes => 'No dishes were found on this menu.';

  @override
  String get dietFactsEnglish =>
      'This menu is in English. Only Hebrew menus can be checked for now, so it shows no verdicts.';

  @override
  String get dietFactsOtherLanguage =>
      'This menu is not in Hebrew. Only Hebrew menus can be checked for now, so it shows no verdicts.';

  @override
  String get dietShowingSuitable => 'Showing dishes that suit you';

  @override
  String get dietShowingWithChange =>
      'Showing dishes that need a change or a question';

  @override
  String get dietShowingNotSuitable => 'Showing dishes that do not suit you';

  @override
  String get dietShowingSuitableOrChange =>
      'Showing dishes that suit you, as they are or with a change';

  @override
  String get dietLegendSuitable =>
      'Nothing on the menu goes against your preferences.';

  @override
  String get dietLegendWithChange =>
      'It suits you after a change or a question: the card says which.';

  @override
  String get dietLegendNotSuitable =>
      'What goes against your preferences is part of the dish.';

  @override
  String get dietLegendNote =>
      'A dish has to suit every preference you chose. The verdicts are worked out from the menu\'s text alone.';

  @override
  String get mapFitsMe => 'Fits me';

  @override
  String get mapFitPinsNote => 'Pins: % of dishes that fit you';

  @override
  String mapFitCounts(int suitable, int withChange) {
    String _temp0 = intl.Intl.pluralLogic(
      suitable,
      locale: localeName,
      other: '$suitable dishes fit you',
      one: '1 dish fits you',
      zero: 'No dish fits you as it is',
    );
    return '$_temp0 · $withChange with a change';
  }

  @override
  String mapFitCountedFor(String names) {
    return 'Counted for $names.';
  }

  @override
  String get mapFitUnknown => 'Not checked yet';

  @override
  String get mapFitUnknownBody =>
      'This menu has not been checked for your preferences yet. Open it to check its dishes.';

  @override
  String get mapFitCaption => 'Dishes that fit your preferences as they are';

  @override
  String mapPinFitSemantic(String name, int percent) {
    return '$name, $percent% of the dishes fit you';
  }

  @override
  String mapPinNoFitSemantic(String name) {
    return '$name, not checked for your preferences yet';
  }

  @override
  String get mapFiltersMatchTitle => 'Matches my preferences';

  @override
  String get mapFiltersMatchCaption => 'Only places with dishes that fit you';

  @override
  String get mapFiltersFitHeading => 'Dishes that fit you';

  @override
  String mapFiltersFitAtLeast(int percent) {
    return '$percent%+';
  }

  @override
  String mapFiltersFitSemantic(int percent) {
    return '$percent% or more of the dishes fit you';
  }

  @override
  String get mapFiltersFitCaption =>
      'The number on each pin is the % of dishes that fit you.';

  @override
  String mapChipFit(int percent) {
    return '$percent%+ fit you';
  }

  @override
  String get savedNotCheckedForYou =>
      'Not checked for your preferences on this device.';

  @override
  String get dishReportAction => 'Report a wrong mark';

  @override
  String dishReportActionSemanticLabel(String dish) {
    return 'Report that $dish is marked wrong';
  }

  @override
  String dishReportDoneSemanticLabel(String dish) {
    return 'You reported $dish';
  }

  @override
  String get dishReportDone => 'You reported this dish';

  @override
  String get dishReportTitle => 'What is wrong here?';

  @override
  String dishReportShown(String verdict) {
    return 'Marked in the app: $verdict';
  }

  @override
  String get dishReportShownModifiable => 'With a change or a question';

  @override
  String get dishReportUnsuitable => 'Something in it does not suit';

  @override
  String get dishReportSuitable => 'It does suit';

  @override
  String get dishReportWaiterLine => 'The line for the waiter is wrong';

  @override
  String get dishReportMisread => 'The name or description was misread';

  @override
  String get dishReportContains => 'What is in it? (optional)';

  @override
  String get dishContentSugar => 'Sugar';

  @override
  String get dishContentFlour => 'Flour or bread';

  @override
  String get dishContentDairy => 'Dairy';

  @override
  String get dishContentEgg => 'Egg';

  @override
  String get dishContentMeat => 'Meat or poultry';

  @override
  String get dishContentFish => 'Fish';

  @override
  String get dishContentShellfish => 'Shellfish';

  @override
  String get dishReportPrivacy =>
      'Only the dish, its mark and what you chose are kept, with the restaurant\'s name if the menu is on the map. Not who reported, and not your preferences.';

  @override
  String get moderationKindDishReport => 'Wrong mark on a dish';

  @override
  String moderationDishShown(String counts) {
    return 'Shown: $counts';
  }

  @override
  String moderationDishContains(String counts) {
    return 'Reporters say it holds: $counts';
  }

  @override
  String get moderationActionUphold => 'Confirm the mistake';

  @override
  String get moderationUpholdNote =>
      'This records the mistake so that it can be fixed. Nothing changes in the app by itself.';

  @override
  String get accountFailurePassCodeUnknown =>
      'This code is not right. Check it and try again.';

  @override
  String get accountFailurePassCodeUsed =>
      'This code was used already. Each code works once.';

  @override
  String get accountFailurePassCodeEnded =>
      'This code is too old and no longer works.';

  @override
  String get accountDeletePassLost =>
      'Your pass is deleted too, with the new menus left in it. It cannot be given back.';

  @override
  String get dietFactsSignInRequired =>
      'This menu is new here, and checking a new menu takes a free account. The map and the menus on it stay open to everyone.';

  @override
  String get dietFactsTasteSpent =>
      'You have used your free new menus. A code for a pass opens more. The map and the menus on it stay free.';

  @override
  String get dietFactsPassSpent =>
      'You have opened all the new menus of your pass. Another code opens more. The map and the menus on it stay free.';

  @override
  String dietFactsPassSpentUntil(String date) {
    return 'You have opened all the new menus your pass gives for now. There will be more on $date. The map and the menus on it stay free.';
  }

  @override
  String menusLeftFree(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count free new menus left',
      one: '1 free new menu left',
      zero: 'No free new menus left',
    );
    return '$_temp0';
  }

  @override
  String menusLeftPass(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new menus left in your pass',
      one: '1 new menu left in your pass',
      zero: 'No new menus left in your pass for now',
    );
    return '$_temp0';
  }

  @override
  String get menusLeftFreeNote =>
      'The map and the menus on it are free and are not counted.';

  @override
  String menusLeftPassUntil(String date) {
    return 'Your pass is open until $date.';
  }

  @override
  String menusLeftPassAgain(String date, String again) {
    return 'Your pass is open until $date. More new menus come on $again.';
  }

  @override
  String get passCodeAction => 'Enter a code';

  @override
  String get passCodeTitle => 'Enter the code of your pass';

  @override
  String get passCodeLabel => 'Code';

  @override
  String get passCodeHelper => '12 letters and digits. Each code works once.';

  @override
  String get passCodeOpen => 'Open the pass';

  @override
  String get moderationPassTitle => 'Codes for passes';

  @override
  String get moderationPassIntro =>
      'Make a code and send it to the person who paid.';

  @override
  String get moderationPassDays30 => 'Code for 30 days';

  @override
  String get moderationPassYear => 'Code for a year';

  @override
  String get moderationPassOnce =>
      'Copy it now: it is not kept anywhere and cannot be shown again. It works once, within a year.';

  @override
  String get moderationFailurePassesOff =>
      'Passes are switched off on this server, so a code would open nothing.';
}
