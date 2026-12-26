import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_he.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('he'),
  ];

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get actionRetry;

  /// No description provided for @actionReport.
  ///
  /// In en, this message translates to:
  /// **'Report this'**
  String get actionReport;

  /// No description provided for @actionOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get actionOpenSettings;

  /// No description provided for @actionCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get actionCopy;

  /// No description provided for @actionCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get actionCopied;

  /// No description provided for @actionRefreshMenu.
  ///
  /// In en, this message translates to:
  /// **'Refresh menu'**
  String get actionRefreshMenu;

  /// Returns to the Explore tab from a menu that could not be opened (issue #606). Names the tab, which has no search in a web browser.
  ///
  /// In en, this message translates to:
  /// **'Back to Explore'**
  String get actionBackToExplore;

  /// Returns to the Scan tab from a menu that could not be opened, when it was opened from there (issue #623). Stands in for actionBackToExplore and actionOpenScan.
  ///
  /// In en, this message translates to:
  /// **'Back to Scan'**
  String get actionBackToScan;

  /// Copies the link the user pasted, on the page saying a browser cannot open a Wolt or 10bis menu, so it can be opened elsewhere (issue #606).
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get actionCopyLink;

  /// No description provided for @linkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied.'**
  String get linkCopied;

  /// No description provided for @linkCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'The link could not be copied here.'**
  String get linkCopyFailed;

  /// Opens the Scan tab, where a menu is pasted, photographed or chosen as a PDF: the way out of a menu a browser or a website could not open (issues #574, #575, #598), and the empty Recent list's second action (issue #733).
  ///
  /// In en, this message translates to:
  /// **'Paste or scan a menu'**
  String get actionOpenScan;

  /// No description provided for @offlineBannerMessage.
  ///
  /// In en, this message translates to:
  /// **'No internet connection.'**
  String get offlineBannerMessage;

  /// No description provided for @actionShareMenu.
  ///
  /// In en, this message translates to:
  /// **'Share menu'**
  String get actionShareMenu;

  /// No description provided for @menuShareCopied.
  ///
  /// In en, this message translates to:
  /// **'Sharing is not available here, so the menu summary was copied. Paste it wherever you want to share it.'**
  String get menuShareCopied;

  /// No description provided for @menuShareFailed.
  ///
  /// In en, this message translates to:
  /// **'The menu summary could not be shared or copied here.'**
  String get menuShareFailed;

  /// No description provided for @actionMoreMenuOptions.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get actionMoreMenuOptions;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// The Explore field's label, on every device: it opens a restaurant's own website and searches nothing (issue #574; on a phone too since D61). The Web in the key is its history.
  ///
  /// In en, this message translates to:
  /// **'Restaurant\'s website'**
  String get venueSearchLabelWeb;

  /// No description provided for @venueSearchHintWeb.
  ///
  /// In en, this message translates to:
  /// **'www.restaurant.co.il'**
  String get venueSearchHintWeb;

  /// No description provided for @venueSearchInvalidWeb.
  ///
  /// In en, this message translates to:
  /// **'That is not a website address. Paste one like www.restaurant.co.il, or use the Scan tab.'**
  String get venueSearchInvalidWeb;

  /// No description provided for @venueSearchOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Open link'**
  String get venueSearchOpenLink;

  /// No description provided for @venueSearchContinueWith.
  ///
  /// In en, this message translates to:
  /// **'Continue with {venue}'**
  String venueSearchContinueWith(String venue);

  /// No description provided for @menuLoading.
  ///
  /// In en, this message translates to:
  /// **'Reading the menu…'**
  String get menuLoading;

  /// No description provided for @menuEmpty.
  ///
  /// In en, this message translates to:
  /// **'This menu has no dishes.'**
  String get menuEmpty;

  /// No description provided for @menuProgressAnalysing.
  ///
  /// In en, this message translates to:
  /// **'Analysing the menu…'**
  String get menuProgressAnalysing;

  /// No description provided for @menuProgressApplyingRules.
  ///
  /// In en, this message translates to:
  /// **'Applying the rules…'**
  String get menuProgressApplyingRules;

  /// No description provided for @filterGreenOnly.
  ///
  /// In en, this message translates to:
  /// **'Order as-is only'**
  String get filterGreenOnly;

  /// No description provided for @filterGreenAndYellow.
  ///
  /// In en, this message translates to:
  /// **'As-is and with changes'**
  String get filterGreenAndYellow;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'Everything'**
  String get filterAll;

  /// No description provided for @redGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'Skip ({count})'**
  String redGroupTitle(int count);

  /// No description provided for @unclassifiedTitle.
  ///
  /// In en, this message translates to:
  /// **'Not read ({count})'**
  String unclassifiedTitle(int count);

  /// No description provided for @unclassifiedExplain.
  ///
  /// In en, this message translates to:
  /// **'Komeet saw these dishes but could not place them. Read them yourself before ordering.'**
  String get unclassifiedExplain;

  /// No description provided for @unclassifiedBadge.
  ///
  /// In en, this message translates to:
  /// **'Not classified'**
  String get unclassifiedBadge;

  /// No description provided for @engineChipRules.
  ///
  /// In en, this message translates to:
  /// **'Rules'**
  String get engineChipRules;

  /// No description provided for @rulesNotVerifiedHint.
  ///
  /// In en, this message translates to:
  /// **'Based on keywords only.'**
  String get rulesNotVerifiedHint;

  /// No description provided for @cachedFrom.
  ///
  /// In en, this message translates to:
  /// **'Showing the menu saved on {date}.'**
  String cachedFrom(String date);

  /// No description provided for @verdictOrderAsIs.
  ///
  /// In en, this message translates to:
  /// **'Order as-is'**
  String get verdictOrderAsIs;

  /// No description provided for @verdictModifiable.
  ///
  /// In en, this message translates to:
  /// **'With changes'**
  String get verdictModifiable;

  /// No description provided for @verdictNonKeto.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get verdictNonKeto;

  /// No description provided for @dishCardFullScreen.
  ///
  /// In en, this message translates to:
  /// **'Full screen'**
  String get dishCardFullScreen;

  /// No description provided for @dishCardFullScreenSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Show the waiter card for {dish}'**
  String dishCardFullScreenSemanticLabel(String dish);

  /// No description provided for @waiterCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Say this to the waiter'**
  String get waiterCardTitle;

  /// No description provided for @settingsAiPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Analysis & privacy'**
  String get settingsAiPrivacy;

  /// No description provided for @settingsConsentTitle.
  ///
  /// In en, this message translates to:
  /// **'What leaves this device'**
  String get settingsConsentTitle;

  /// No description provided for @settingsConsentBody.
  ///
  /// In en, this message translates to:
  /// **'Analysis by Komeet\'s server is on by default: when you open or paste a menu, dish names, descriptions and option labels are sent to Komeet\'s server, which analyses them itself. Pages you scan, and the address of a restaurant\'s website, are sent there to be read. A menu is shared with others only when you name its restaurant and leave sharing on: it then goes on the map with its analysis and the restaurant\'s name and address, with nothing that identifies you. Without that, a menu you pasted or scanned stays on this device, and one read from a website is kept on the server but not on the map. The server may also keep dish text and the verdicts it gave, with nothing that identifies you, to measure and improve its classifier. When you share that a dish worked for you, the app also sends a random number made on this device, used only to count each device once. How you use the app is not tracked. Untick this to keep every menu on this device.'**
  String get settingsConsentBody;

  /// The switch in Settings that lets hard-to-read photographs go to a company, in a build whose server has them copied by a paid model (D107, issue #850). provider is the company's name. DRAFT until the owner approves it.
  ///
  /// In en, this message translates to:
  /// **'Hard-to-read photos may go to {provider}'**
  String settingsPhotosMayLeave(String provider);

  /// Under that switch. DRAFT until the owner approves it.
  ///
  /// In en, this message translates to:
  /// **'When a photo of a menu is hard to read, Komeet\'s server sends that photo to {provider}, whose artificial intelligence model copies the dishes from it and can be wrong. While this is off, your photos are read only on Komeet\'s server.'**
  String settingsPhotosNote(String provider);

  /// Asked once, before the first photograph is sent, in such a build (D107). provider is the company's name. DRAFT until the owner approves it.
  ///
  /// In en, this message translates to:
  /// **'May hard-to-read photos go to {provider}?'**
  String photosQuestionTitle(String provider);

  /// The question's text (D107). DRAFT until the owner approves it.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server reads your photos itself. When one is hard to read, it can send that photo to {provider}, whose artificial intelligence model copies the dishes from it and can be wrong. Photograph only the menu, with no people and no personal details. You can change your answer in Settings.'**
  String photosQuestionBody(String provider);

  /// The question's yes (D107). DRAFT until the owner approves it.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get photosQuestionAllow;

  /// The question's no: photographs are never passed on (D107). DRAFT until the owner approves it.
  ///
  /// In en, this message translates to:
  /// **'Read them only on Komeet\'s server'**
  String get photosQuestionServerOnly;

  /// On the card of every other dish that a company's model copied off a photograph: it can be wrong without saying so (D107). DRAFT until the owner approves it.
  ///
  /// In en, this message translates to:
  /// **'Read from a photo. Check it on the menu.'**
  String get dishCardCopied;

  /// On the card of a dish that may have been misread off a photograph, or may not be on the menu at all (D107). DRAFT until the owner approves it.
  ///
  /// In en, this message translates to:
  /// **'This dish was hard to read in the photo. Check it on the menu.'**
  String get dishCardUnsure;

  /// Added to the consent text in Settings, in a build whose preferences are read by a paid model (D64, issue #812). provider is the company's name, such as OpenAI. DRAFT until the owner approves it.
  ///
  /// In en, this message translates to:
  /// **'One exception: when you open a menu, Komeet\'s server sends the dishes\' names, descriptions, headings and options to {provider}, whose artificial intelligence model reads what each dish contains and can be wrong. Nothing that identifies you, the restaurant or your preferences is sent with them.'**
  String factsProviderNote(String provider);

  /// No description provided for @settingsConsentBodyOnDevice.
  ///
  /// In en, this message translates to:
  /// **'This build is not connected to Komeet\'s server, so every menu is analysed on this device by Komeet\'s own rules and no dish text leaves it. There are no analytics. Untick this to turn analysis off.'**
  String get settingsConsentBodyOnDevice;

  /// No description provided for @settingsConsentAccept.
  ///
  /// In en, this message translates to:
  /// **'Allow analysis'**
  String get settingsConsentAccept;

  /// Snack bar after the user unticks Allow analysis in Settings, on a build with Komeet's server (issue #604).
  ///
  /// In en, this message translates to:
  /// **'Analysis by Komeet\'s server is off. Menus now stay on this device.'**
  String get consentTurnedOff;

  /// Snack bar after the user unticks Allow analysis in Settings, on a build with no server (issue #604).
  ///
  /// In en, this message translates to:
  /// **'Analysis is off.'**
  String get consentTurnedOffOnDevice;

  /// The privacy policy page's title, its row in Settings, About, and its link (architecture.md D102). The text itself is in assets/legal/.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get privacyTitle;

  /// No description provided for @legalLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'This text could not be loaded. Check your internet connection and try again.'**
  String get legalLoadFailed;

  /// In the legal texts, in place of the operator's name in a build that was not given one (KETOCLUB_OPERATOR_NAME). Never seen in a published build.
  ///
  /// In en, this message translates to:
  /// **'[full name]'**
  String get legalOperatorMissing;

  /// The link to the contact form inside a sentence of the legal texts: 'Contact: …', 'Ask through …'.
  ///
  /// In en, this message translates to:
  /// **'the contact form'**
  String get legalContactLink;

  /// The link to the privacy policy inside a sentence of the terms: 'What happens to personal information is in the …'.
  ///
  /// In en, this message translates to:
  /// **'privacy policy'**
  String get legalPrivacyLink;

  /// The contact form's title, its row in Settings, About, and its link (architecture.md D102).
  ///
  /// In en, this message translates to:
  /// **'Contact us'**
  String get contactTitle;

  /// No description provided for @contactIntro.
  ///
  /// In en, this message translates to:
  /// **'For a question about your personal details, a restaurant that should be corrected or removed, or anything else. You do not need an account.'**
  String get contactIntro;

  /// No description provided for @contactUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This version of Komeet has no contact form, so no message can be sent from it.'**
  String get contactUnavailable;

  /// No description provided for @contactKindHeading.
  ///
  /// In en, this message translates to:
  /// **'What is it about?'**
  String get contactKindHeading;

  /// No description provided for @contactKindPrivacy.
  ///
  /// In en, this message translates to:
  /// **'My personal details'**
  String get contactKindPrivacy;

  /// No description provided for @contactKindRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Correcting or removing a restaurant'**
  String get contactKindRestaurant;

  /// No description provided for @contactKindOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get contactKindOther;

  /// No description provided for @contactHintPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Say what you ask for: to see, correct or delete the details kept about you.'**
  String get contactHintPrivacy;

  /// No description provided for @contactHintRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Write the restaurant\'s name and address, your role in it, and what should be corrected or removed.'**
  String get contactHintRestaurant;

  /// No description provided for @contactHintOther.
  ///
  /// In en, this message translates to:
  /// **'If something did not work, say on which page and on which device.'**
  String get contactHintOther;

  /// No description provided for @contactMessageLabel.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get contactMessageLabel;

  /// No description provided for @contactReplyLabel.
  ///
  /// In en, this message translates to:
  /// **'Email address for the reply (optional)'**
  String get contactReplyLabel;

  /// No description provided for @contactReplyHint.
  ///
  /// In en, this message translates to:
  /// **'Without an address we cannot answer you.'**
  String get contactReplyHint;

  /// On the contact form, above Send: everything a message leaves behind. Keep it in step with deploy/firebase-hosting/contact.rules and the privacy policy (D102).
  ///
  /// In en, this message translates to:
  /// **'What is kept: the message, what it is about, the address for the reply if you gave one, the app\'s language and the time. Your name and your account are not sent with it. The message is kept at Google, which also receives your IP address, as with any website. Komeet\'s owner reads the messages and uses them only to handle them and to answer.'**
  String get contactKept;

  /// No description provided for @contactSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get contactSend;

  /// No description provided for @contactSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get contactSending;

  /// No description provided for @contactSent.
  ///
  /// In en, this message translates to:
  /// **'The message arrived. The answer will come to the address you gave.'**
  String get contactSent;

  /// No description provided for @contactSentNoReply.
  ///
  /// In en, this message translates to:
  /// **'The message arrived. You gave no address, so there will be no answer.'**
  String get contactSentNoReply;

  /// No description provided for @contactProblemEmpty.
  ///
  /// In en, this message translates to:
  /// **'Write a message first.'**
  String get contactProblemEmpty;

  /// No description provided for @contactProblemTooLong.
  ///
  /// In en, this message translates to:
  /// **'The message is too long. It can hold up to {max} characters.'**
  String contactProblemTooLong(int max);

  /// No description provided for @contactProblemReply.
  ///
  /// In en, this message translates to:
  /// **'The address does not look like an email address. Correct it, or leave it empty.'**
  String get contactProblemReply;

  /// No description provided for @contactFailureUnreachable.
  ///
  /// In en, this message translates to:
  /// **'The contact form could not be reached, so the message was not sent. Check your internet connection and try again. What you wrote is still here.'**
  String get contactFailureUnreachable;

  /// No description provided for @contactFailureTimeout.
  ///
  /// In en, this message translates to:
  /// **'No answer came in time, so we do not know whether the message arrived. You can send it again. What you wrote is still here.'**
  String get contactFailureTimeout;

  /// No description provided for @contactFailureFull.
  ///
  /// In en, this message translates to:
  /// **'The contact form took all the messages it can take today, so the message was not sent. Try again tomorrow, and copy what you wrote so that you have it.'**
  String get contactFailureFull;

  /// No description provided for @contactFailureRefused.
  ///
  /// In en, this message translates to:
  /// **'The contact form did not accept the message, so it was not sent. Copy what you wrote, update the app or reload the page, and try again.'**
  String get contactFailureRefused;

  /// No description provided for @contactFailureBadResponse.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong in the contact form, so the message was probably not received. Try again later. What you wrote is still here.'**
  String get contactFailureBadResponse;

  /// The Terms of use page's title and its row in Settings, About (architecture.md D42, issue #604). The text itself is in assets/legal/ (D102).
  ///
  /// In en, this message translates to:
  /// **'Terms of use'**
  String get termsTitle;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In en, this message translates to:
  /// **'Match my device'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsLanguageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get settingsLanguageEnglish;

  /// No description provided for @settingsLanguageHebrew.
  ///
  /// In en, this message translates to:
  /// **'Hebrew'**
  String get settingsLanguageHebrew;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsAppearanceSystem.
  ///
  /// In en, this message translates to:
  /// **'Match my device'**
  String get settingsAppearanceSystem;

  /// No description provided for @settingsAppearanceLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsAppearanceLight;

  /// No description provided for @settingsAppearanceDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsAppearanceDark;

  /// No description provided for @settingsFilter.
  ///
  /// In en, this message translates to:
  /// **'Default filter'**
  String get settingsFilter;

  /// No description provided for @settingsCacheSection.
  ///
  /// In en, this message translates to:
  /// **'Recent menus'**
  String get settingsCacheSection;

  /// No description provided for @settingsCacheSummary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 menu in your Recent list} other{{count} menus in your Recent list}}'**
  String settingsCacheSummary(num count);

  /// No description provided for @settingsClearCache.
  ///
  /// In en, this message translates to:
  /// **'Clear saved menus'**
  String get settingsClearCache;

  /// No description provided for @settingsClearCacheConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear saved menus?'**
  String get settingsClearCacheConfirmTitle;

  /// No description provided for @settingsClearCacheConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This removes every menu saved on this device and clears your Recent list and My places: the restaurants you liked and the dishes you marked. A menu you pasted or scanned cannot be opened again: paste or scan it once more to see it.'**
  String get settingsClearCacheConfirmBody;

  /// No description provided for @settingsClearCacheConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get settingsClearCacheConfirmAction;

  /// No description provided for @settingsCacheCleared.
  ///
  /// In en, this message translates to:
  /// **'Saved menus, Recent list and My places cleared.'**
  String get settingsCacheCleared;

  /// No description provided for @settingsAboutSection.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAboutSection;

  /// No description provided for @settingsAboutVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get settingsAboutVersion;

  /// No description provided for @settingsAboutVersionValue.
  ///
  /// In en, this message translates to:
  /// **'{version} (build {build})'**
  String settingsAboutVersionValue(String version, String build);

  /// No description provided for @settingsAboutLicences.
  ///
  /// In en, this message translates to:
  /// **'Open-source licences'**
  String get settingsAboutLicences;

  /// Under a package's name on the open-source licences page: how many licences it has (#611).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 licence} other{{count} licences}}'**
  String licencesPackageCount(num count);

  /// No description provided for @settingsAboutReport.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get settingsAboutReport;

  /// No description provided for @settingsAboutReportHint.
  ///
  /// In en, this message translates to:
  /// **'Opens Komeet\'s issue tracker on GitHub'**
  String get settingsAboutReportHint;

  /// No description provided for @settingsAboutLinkFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the link.'**
  String get settingsAboutLinkFailed;

  /// The Support Komeet page's title and the Settings row that opens it (issue #676).
  ///
  /// In en, this message translates to:
  /// **'Support Komeet'**
  String get supportTitle;

  /// No description provided for @supportSettingsHint.
  ///
  /// In en, this message translates to:
  /// **'Buy Noa, who makes Komeet, a coffee'**
  String get supportSettingsHint;

  /// No description provided for @supportStoryHeading.
  ///
  /// In en, this message translates to:
  /// **'Why Komeet exists'**
  String get supportStoryHeading;

  /// The owner's own story. A placeholder, in brackets, until the owner writes the text (issue #676).
  ///
  /// In en, this message translates to:
  /// **'[Noa\'s story goes here. This is a placeholder until she writes it.]'**
  String get supportStory;

  /// No description provided for @supportUnlocksNothing.
  ///
  /// In en, this message translates to:
  /// **'A tip is a thank-you and unlocks nothing: Komeet stays the same for everyone, whether you tip or not.'**
  String get supportUnlocksNothing;

  /// No description provided for @supportTipsHeading.
  ///
  /// In en, this message translates to:
  /// **'Leave a tip'**
  String get supportTipsHeading;

  /// No description provided for @supportTipSmall.
  ///
  /// In en, this message translates to:
  /// **'Small tip'**
  String get supportTipSmall;

  /// No description provided for @supportTipMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium tip'**
  String get supportTipMedium;

  /// No description provided for @supportTipLarge.
  ///
  /// In en, this message translates to:
  /// **'Large tip'**
  String get supportTipLarge;

  /// What a screen reader says for a tip button.
  ///
  /// In en, this message translates to:
  /// **'{name}, {price}'**
  String supportTipLabel(String name, String price);

  /// No description provided for @supportTipBusy.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the store…'**
  String get supportTipBusy;

  /// No description provided for @supportThanksTitle.
  ///
  /// In en, this message translates to:
  /// **'Thank you!'**
  String get supportThanksTitle;

  /// No description provided for @supportThanksBody.
  ///
  /// In en, this message translates to:
  /// **'Your tip went through. Thank you for supporting Komeet.'**
  String get supportThanksBody;

  /// No description provided for @supportPending.
  ///
  /// In en, this message translates to:
  /// **'Your tip is waiting for the store to approve it. Thank you!'**
  String get supportPending;

  /// No description provided for @supportUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The store can\'t be reached on this device right now, so no tip was taken.'**
  String get supportUnavailable;

  /// No description provided for @supportFailedProductMissing.
  ///
  /// In en, this message translates to:
  /// **'This tip isn\'t on sale in the store yet, so nothing was charged.'**
  String get supportFailedProductMissing;

  /// No description provided for @supportFailedNotStarted.
  ///
  /// In en, this message translates to:
  /// **'The store couldn\'t start the purchase, so nothing was charged. Please try again.'**
  String get supportFailedNotStarted;

  /// No description provided for @supportFailedStoreError.
  ///
  /// In en, this message translates to:
  /// **'The store reported a problem with the purchase. Please try again.'**
  String get supportFailedStoreError;

  /// No description provided for @supportWebButton.
  ///
  /// In en, this message translates to:
  /// **'Buy Noa a coffee'**
  String get supportWebButton;

  /// No description provided for @supportWebHint.
  ///
  /// In en, this message translates to:
  /// **'Opens the Buy Me a Coffee page in your browser.'**
  String get supportWebHint;

  /// No description provided for @fetchFailedOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection, so the menu could not be read.'**
  String get fetchFailedOffline;

  /// No description provided for @fetchFailedPlatformNotReadTitle.
  ///
  /// In en, this message translates to:
  /// **'Not available in Komeet'**
  String get fetchFailedPlatformNotReadTitle;

  /// A Wolt or 10bis link, pasted or scanned as a QR code: Komeet reads neither platform, on a phone or in a browser (architecture.md D61). Names no device: the page is the same on every one. {platform} is Wolt or 10bis.
  ///
  /// In en, this message translates to:
  /// **'Komeet does not open {platform} menus. Paste or photograph the menu in the Scan tab instead, or open the restaurant\'s own website.'**
  String fetchFailedPlatformNotRead(String platform);

  /// No description provided for @fetchFailedNotFound.
  ///
  /// In en, this message translates to:
  /// **'No venue found on {platform}. Check the link.'**
  String fetchFailedNotFound(String platform);

  /// A Wolt venue that is a supermarket, pet shop or other store (issue #476).
  ///
  /// In en, this message translates to:
  /// **'{platform} lists this place as a shop, not a restaurant, so there is no menu for Komeet to read.'**
  String fetchFailedNotARestaurant(String platform);

  /// No description provided for @fetchFailedPlatformChanged.
  ///
  /// In en, this message translates to:
  /// **'{platform} changed its menu format (HTTP {statusCode}), so Komeet could not read it. Please report this.'**
  String fetchFailedPlatformChanged(String platform, String statusCode);

  /// No description provided for @fetchFailedUnsupportedSource.
  ///
  /// In en, this message translates to:
  /// **'Komeet cannot read menus from that site yet.'**
  String get fetchFailedUnsupportedSource;

  /// No description provided for @fetchFailedBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached, so the menu could not be read.'**
  String get fetchFailedBackendUnreachable;

  /// Komeet's server answered, but with a server error such as 503 (issue #608): kept apart from fetchFailedBackendUnreachable, where no answer came at all.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server is unavailable right now, so the menu could not be read. Try again in a minute.'**
  String get fetchFailedBackendUnavailable;

  /// No description provided for @analysisNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'These results are based on keywords only. Double-check with your waiter.'**
  String get analysisNotConfigured;

  /// No description provided for @analysisOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline. Showing rule-based results.'**
  String get analysisOffline;

  /// No description provided for @analysisTimeout.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server took too long to answer. Showing rule-based results.'**
  String get analysisTimeout;

  /// No description provided for @analysisRateLimited.
  ///
  /// In en, this message translates to:
  /// **'This device has reached Komeet\'s analysis limit for now. Showing rule-based results.'**
  String get analysisRateLimited;

  /// No description provided for @analysisBadResponse.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s analysis failed ({detail}). Showing rule-based results.'**
  String analysisBadResponse(String detail);

  /// No description provided for @analysisBadResponseNoDetail.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server gave an unusable answer. Showing rule-based results.'**
  String get analysisBadResponseNoDetail;

  /// No description provided for @analysisUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server is busy right now. Showing rule-based results. Try again in a minute.'**
  String get analysisUnavailable;

  /// No description provided for @analysisNoDishesFound.
  ///
  /// In en, this message translates to:
  /// **'Komeet could not identify any dishes on this menu.'**
  String get analysisNoDishesFound;

  /// No description provided for @analysisBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached. Showing rule-based results.'**
  String get analysisBackendUnreachable;

  /// No description provided for @analysisConsentWithheld.
  ///
  /// In en, this message translates to:
  /// **'Allow analysis in Settings to analyse this menu. Showing rule-based results.'**
  String get analysisConsentWithheld;

  /// No description provided for @analysisTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This menu is too large for Komeet\'s server. Showing rule-based results.'**
  String get analysisTooLarge;

  /// No description provided for @analysisUnsupportedLanguage.
  ///
  /// In en, this message translates to:
  /// **'This menu is in English. Komeet reads Hebrew menus only for now, so it shows no verdicts for this one.'**
  String get analysisUnsupportedLanguage;

  /// No description provided for @analysisOtherLanguage.
  ///
  /// In en, this message translates to:
  /// **'This menu is not in Hebrew. Komeet reads Hebrew menus only for now, so it shows no verdicts for this one.'**
  String get analysisOtherLanguage;

  /// No description provided for @pillSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Verdict: {verdict}'**
  String pillSemanticLabel(String verdict);

  /// No description provided for @dishCardAskWaiter.
  ///
  /// In en, this message translates to:
  /// **'Ask your waiter'**
  String get dishCardAskWaiter;

  /// No description provided for @dishCardHideScript.
  ///
  /// In en, this message translates to:
  /// **'Hide the waiter script'**
  String get dishCardHideScript;

  /// Screen-reader label of a dish card's closed waiter-script row: the dish's name tells one card's row from the next (issue #625).
  ///
  /// In en, this message translates to:
  /// **'Ask your waiter about {dish}'**
  String dishCardAskWaiterSemanticLabel(String dish);

  /// Screen-reader label of a dish card's open waiter-script row (issue #625).
  ///
  /// In en, this message translates to:
  /// **'Hide the waiter script for {dish}'**
  String dishCardHideScriptSemanticLabel(String dish);

  /// No description provided for @dishCardScriptFallback.
  ///
  /// In en, this message translates to:
  /// **'Ask your waiter about a keto-friendly substitution.'**
  String get dishCardScriptFallback;

  /// Screen-reader label of the engine chip for a result from Komeet's own classifier (issue #528). The name and version come from the result's stamp, e.g. Keton and 0.4.
  ///
  /// In en, this message translates to:
  /// **'{name} classifier, version {version}'**
  String engineChipModelSemanticLabel(String name, String version);

  /// No description provided for @navExplore.
  ///
  /// In en, this message translates to:
  /// **'Explore'**
  String get navExplore;

  /// No description provided for @navScan.
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get navScan;

  /// No description provided for @navSaved.
  ///
  /// In en, this message translates to:
  /// **'My places'**
  String get navSaved;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @notFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Page not found'**
  String get notFoundTitle;

  /// No description provided for @notFoundBody.
  ///
  /// In en, this message translates to:
  /// **'There is no page at this address. The link may be old or mistyped.'**
  String get notFoundBody;

  /// The not-found page's way home: the first tab, the map (issue #792).
  ///
  /// In en, this message translates to:
  /// **'Go to the map'**
  String get notFoundAction;

  /// The empty Recent list, the same on a phone and in a browser (issue #733). Names no platform: menus are opened from the map, pasted, scanned or read from a website.
  ///
  /// In en, this message translates to:
  /// **'Every menu you open is listed here with its score and counts until you remove it. Each one says how long its copy stays on this device.'**
  String get savedPlaceholderBody;

  /// The empty Recent list's first action, on every device (issue #733): opens the Map tab, where restaurants are found. Paste or scan a menu (actionOpenScan) comes second.
  ///
  /// In en, this message translates to:
  /// **'Find a restaurant on the map'**
  String get savedEmptyFindOnMap;

  /// The My places tab's title (issue #655): the tab that was Recent.
  ///
  /// In en, this message translates to:
  /// **'My places'**
  String get myPlacesTitle;

  /// No description provided for @myPlacesIntro.
  ///
  /// In en, this message translates to:
  /// **'Restaurants you liked and what worked for you there. Kept on this device.'**
  String get myPlacesIntro;

  /// No description provided for @myPlacesChipLiked.
  ///
  /// In en, this message translates to:
  /// **'Liked'**
  String get myPlacesChipLiked;

  /// No description provided for @myPlacesChipDishes.
  ///
  /// In en, this message translates to:
  /// **'Dishes that worked'**
  String get myPlacesChipDishes;

  /// No description provided for @myPlacesChipRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get myPlacesChipRecent;

  /// No description provided for @myPlacesLikedHeading.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Liked, 1 place} other{Liked, {count} places}}'**
  String myPlacesLikedHeading(int count);

  /// No description provided for @myPlacesLikedEmpty.
  ///
  /// In en, this message translates to:
  /// **'No liked places yet. Tap the heart on a menu to keep the restaurant here.'**
  String get myPlacesLikedEmpty;

  /// No description provided for @myPlacesVisits.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 visit} other{{count} visits}}'**
  String myPlacesVisits(int count);

  /// No description provided for @myPlacesUsualLine.
  ///
  /// In en, this message translates to:
  /// **'Usual: {dish}'**
  String myPlacesUsualLine(String dish);

  /// No description provided for @myPlacesWorkedLine.
  ///
  /// In en, this message translates to:
  /// **'Worked: {dish}'**
  String myPlacesWorkedLine(String dish);

  /// No description provided for @myPlacesWorkedHeading.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 dish worked} other{{count} dishes worked}}'**
  String myPlacesWorkedHeading(int count);

  /// No description provided for @myPlacesDishesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No dishes yet. After you eat, tap the thumbs on a dish in its menu to say how it went.'**
  String get myPlacesDishesEmpty;

  /// No description provided for @myPlacesDidNotWorkHeading.
  ///
  /// In en, this message translates to:
  /// **'Did not work'**
  String get myPlacesDidNotWorkHeading;

  /// No description provided for @myPlacesSaidToWaiter.
  ///
  /// In en, this message translates to:
  /// **'You said: {line}'**
  String myPlacesSaidToWaiter(String line);

  /// No description provided for @myPlacesNoteLine.
  ///
  /// In en, this message translates to:
  /// **'Note: {note}'**
  String myPlacesNoteLine(String note);

  /// No description provided for @myPlacesUnknownPlace.
  ///
  /// In en, this message translates to:
  /// **'A menu you opened'**
  String get myPlacesUnknownPlace;

  /// No description provided for @myPlacesLikeAction.
  ///
  /// In en, this message translates to:
  /// **'Like this restaurant'**
  String get myPlacesLikeAction;

  /// No description provided for @myPlacesUnlikeAction.
  ///
  /// In en, this message translates to:
  /// **'Stop liking this restaurant'**
  String get myPlacesUnlikeAction;

  /// No description provided for @myPlacesLastTimeHeading.
  ///
  /// In en, this message translates to:
  /// **'Last time, {date}'**
  String myPlacesLastTimeHeading(String date);

  /// No description provided for @myPlacesLastTimeWorked.
  ///
  /// In en, this message translates to:
  /// **'{dish}. It worked.'**
  String myPlacesLastTimeWorked(String dish);

  /// In the 'Last time' box, in place of the waiter card, when the dish worked under other preferences and does not suit, or was not checked for, today's.
  ///
  /// In en, this message translates to:
  /// **'Your dietary preferences were different then. Check the dish on the menu before you order it.'**
  String get myPlacesLastTimeOtherPreferences;

  /// No description provided for @myPlacesShowUsualCard.
  ///
  /// In en, this message translates to:
  /// **'Show my usual order as a waiter card'**
  String get myPlacesShowUsualCard;

  /// No description provided for @myPlacesShowWorkedCard.
  ///
  /// In en, this message translates to:
  /// **'Show it as a waiter card'**
  String get myPlacesShowWorkedCard;

  /// No description provided for @myPlacesFeedbackAction.
  ///
  /// In en, this message translates to:
  /// **'How did it go?'**
  String get myPlacesFeedbackAction;

  /// No description provided for @myPlacesFeedbackSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Say how {dish} went'**
  String myPlacesFeedbackSemanticLabel(String dish);

  /// No description provided for @myPlacesDishWorked.
  ///
  /// In en, this message translates to:
  /// **'Worked for you'**
  String get myPlacesDishWorked;

  /// No description provided for @myPlacesDishDidNotWork.
  ///
  /// In en, this message translates to:
  /// **'Did not work for you'**
  String get myPlacesDishDidNotWork;

  /// No description provided for @myPlacesDishUsual.
  ///
  /// In en, this message translates to:
  /// **'Your usual order here'**
  String get myPlacesDishUsual;

  /// No description provided for @myPlacesOutcomeSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'{status}: {dish}. Change what you said'**
  String myPlacesOutcomeSemanticLabel(String status, String dish);

  /// No description provided for @myPlacesFeedbackTitle.
  ///
  /// In en, this message translates to:
  /// **'How was {dish}?'**
  String myPlacesFeedbackTitle(String dish);

  /// No description provided for @myPlacesFeedbackPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Your answer stays on this device.'**
  String get myPlacesFeedbackPrivacy;

  /// No description provided for @myPlacesFeedbackWorked.
  ///
  /// In en, this message translates to:
  /// **'It worked'**
  String get myPlacesFeedbackWorked;

  /// No description provided for @myPlacesFeedbackDidNotWork.
  ///
  /// In en, this message translates to:
  /// **'It did not'**
  String get myPlacesFeedbackDidNotWork;

  /// No description provided for @myPlacesFeedbackWaiterLabel.
  ///
  /// In en, this message translates to:
  /// **'What you said to the waiter'**
  String get myPlacesFeedbackWaiterLabel;

  /// No description provided for @myPlacesFeedbackNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'A note for yourself (optional)'**
  String get myPlacesFeedbackNoteLabel;

  /// No description provided for @myPlacesFeedbackNoteHint.
  ///
  /// In en, this message translates to:
  /// **'For example: the sauce had sugar.'**
  String get myPlacesFeedbackNoteHint;

  /// No description provided for @myPlacesFeedbackUsual.
  ///
  /// In en, this message translates to:
  /// **'Save as my usual order here'**
  String get myPlacesFeedbackUsual;

  /// No description provided for @myPlacesFeedbackUsualHint.
  ///
  /// In en, this message translates to:
  /// **'Shown as a ready waiter card next time'**
  String get myPlacesFeedbackUsualHint;

  /// No description provided for @myPlacesFeedbackSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get myPlacesFeedbackSave;

  /// No description provided for @myPlacesFeedbackClear.
  ///
  /// In en, this message translates to:
  /// **'Forget my answer'**
  String get myPlacesFeedbackClear;

  /// No description provided for @myPlacesSettingsSummary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 place in My places} other{{count} places in My places}}'**
  String myPlacesSettingsSummary(int count);

  /// No description provided for @savedLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading your recent menus…'**
  String get savedLoading;

  /// No description provided for @savedEntryDishCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 dish} other{{count} dishes}}'**
  String savedEntryDishCount(num count);

  /// Issue #641: a Recent row's dish count when its menu lists drinks or extras, in the words of the menu's 'Showing' line. {count} is the food dishes the counts beside it cover; {extras} the drinks and extras.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 dish} other{{count} dishes}}, {extras, plural, one{plus 1 drink or extra} other{plus {extras} drinks and extras}}'**
  String savedEntryDishCountAndExtras(num count, num extras);

  /// A Recent row's note for an English menu, which gets no verdicts for now (D40, #610).
  ///
  /// In en, this message translates to:
  /// **'No verdicts: English menu'**
  String get savedEntryNoVerdictsEnglish;

  /// No description provided for @savedRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get savedRemove;

  /// No description provided for @savedRemoveSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Remove {venue}'**
  String savedRemoveSemanticLabel(String venue);

  /// The bar after a Recent row is removed. The name sits between U+2068 and U+2069 (a first-strong isolate) and nothing follows it: a name cut with an ellipsis, or one in the other language, keeps its own direction, and no full stop lands beside its first word (issue #639).
  ///
  /// In en, this message translates to:
  /// **'Removed: ⁨{venue}⁩'**
  String savedRemovedMessage(String venue);

  /// No description provided for @savedExpiresMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Expires in 1 minute} other{Expires in {count} minutes}}'**
  String savedExpiresMinutes(num count);

  /// No description provided for @savedExpiresHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Expires in 1 hour} other{Expires in {count} hours}}'**
  String savedExpiresHours(num count);

  /// No description provided for @savedExpiresDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Expires in 1 day} other{Expires in {count} days}}'**
  String savedExpiresDays(num count);

  /// No description provided for @savedExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired, refreshes when opened'**
  String get savedExpired;

  /// No description provided for @savedKept.
  ///
  /// In en, this message translates to:
  /// **'Kept, no expiry'**
  String get savedKept;

  /// On a pasted or scanned menu's row in Recent, in place of an expiry countdown: it is kept with no expiry because no platform holds another copy of it. Short enough for one line on a phone (#628).
  ///
  /// In en, this message translates to:
  /// **'Kept: the only copy'**
  String get savedScanKept;

  /// No description provided for @savedKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get savedKeep;

  /// No description provided for @savedKeepSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Keep {venue} past its expiry'**
  String savedKeepSemanticLabel(String venue);

  /// No description provided for @savedUnkeep.
  ///
  /// In en, this message translates to:
  /// **'Stop keeping'**
  String get savedUnkeep;

  /// No description provided for @savedUnkeepSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Stop keeping {venue}'**
  String savedUnkeepSemanticLabel(String venue);

  /// No description provided for @savedUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get savedUndo;

  /// No description provided for @savedOpenedJustNow.
  ///
  /// In en, this message translates to:
  /// **'Opened just now'**
  String get savedOpenedJustNow;

  /// No description provided for @savedOpenedAgo.
  ///
  /// In en, this message translates to:
  /// **'Opened {age}'**
  String savedOpenedAgo(String age);

  /// No description provided for @savedOpenCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Opened once} other{Opened {count} times}}'**
  String savedOpenCount(int count);

  /// No description provided for @savedNotOnDevice.
  ///
  /// In en, this message translates to:
  /// **'Not on this device, opens online'**
  String get savedNotOnDevice;

  /// No description provided for @savedScanGone.
  ///
  /// In en, this message translates to:
  /// **'No longer on this device'**
  String get savedScanGone;

  /// No description provided for @savedRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get savedRename;

  /// No description provided for @savedRenameSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Rename {venue}'**
  String savedRenameSemanticLabel(String venue);

  /// No description provided for @discoveryTitle.
  ///
  /// In en, this message translates to:
  /// **'Where to eat'**
  String get discoveryTitle;

  /// Explore's opening line, on every device: it lists no restaurants and no device opens Wolt or 10bis menus (architecture.md D39, D61, issues #574, #607), above the two ways in. Names no browser.
  ///
  /// In en, this message translates to:
  /// **'Komeet does not open Wolt or 10bis menus. Here it reads a menu in two ways.'**
  String get discoveryWebBody;

  /// Explore, on every device since D61: the heading of the card holding the website field (issue #607).
  ///
  /// In en, this message translates to:
  /// **'From the restaurant\'s website'**
  String get discoveryWebWebsiteTitle;

  /// No description provided for @discoveryWebWebsiteBody.
  ///
  /// In en, this message translates to:
  /// **'Enter its address and Komeet looks for the menu there.'**
  String get discoveryWebWebsiteBody;

  /// Explore, on every device since D61: the heading of the card leading to the Scan tab (issue #607).
  ///
  /// In en, this message translates to:
  /// **'From the menu itself'**
  String get discoveryWebScanTitle;

  /// No description provided for @discoveryWebScanBody.
  ///
  /// In en, this message translates to:
  /// **'Paste its text, or upload photos of its pages or a PDF, in the Scan tab.'**
  String get discoveryWebScanBody;

  /// No description provided for @discoveryDrinksGuideCard.
  ///
  /// In en, this message translates to:
  /// **'Ordering a drink? Bar and coffee guide'**
  String get discoveryDrinksGuideCard;

  /// No description provided for @discoveryAroundYou.
  ///
  /// In en, this message translates to:
  /// **'Your location'**
  String get discoveryAroundYou;

  /// No description provided for @discoveryChooseLocation.
  ///
  /// In en, this message translates to:
  /// **'Choose a location'**
  String get discoveryChooseLocation;

  /// No description provided for @discoveryChipWithinKm.
  ///
  /// In en, this message translates to:
  /// **'Within {km} km'**
  String discoveryChipWithinKm(int km);

  /// No description provided for @locationPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Where do you want to eat?'**
  String get locationPickerTitle;

  /// No description provided for @locationPickerUseDevice.
  ///
  /// In en, this message translates to:
  /// **'Use my current location'**
  String get locationPickerUseDevice;

  /// No description provided for @locationPickerSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search for a city or a street'**
  String get locationPickerSearchLabel;

  /// No description provided for @locationPickerNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No city matches that. Try another spelling.'**
  String get locationPickerNoMatch;

  /// In the location picker, when no bundled city matches and the street search action is offered right below (issue #489).
  ///
  /// In en, this message translates to:
  /// **'No city by that name. Search the streets instead:'**
  String get locationPickerNoCityTryStreets;

  /// No description provided for @locationPickerStreetSearch.
  ///
  /// In en, this message translates to:
  /// **'Search streets for “{query}”'**
  String locationPickerStreetSearch(String query);

  /// No description provided for @locationPickerStreetCaptionBackend.
  ///
  /// In en, this message translates to:
  /// **'Sends what you typed to Komeet\'s server and to Photon, an OpenStreetMap search service.'**
  String get locationPickerStreetCaptionBackend;

  /// No description provided for @locationPickerStreetCaptionDirect.
  ///
  /// In en, this message translates to:
  /// **'Sends what you typed to Photon, an OpenStreetMap search service.'**
  String get locationPickerStreetCaptionDirect;

  /// No description provided for @locationPickerStreetSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching streets…'**
  String get locationPickerStreetSearching;

  /// No description provided for @locationPickerStreetsHeading.
  ///
  /// In en, this message translates to:
  /// **'Streets'**
  String get locationPickerStreetsHeading;

  /// No description provided for @locationPickerStreetNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No street found for “{query}”. Check the spelling, or add the city.'**
  String locationPickerStreetNoMatch(String query);

  /// No description provided for @placeSearchFailedOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection, so the street search could not run.'**
  String get placeSearchFailedOffline;

  /// No description provided for @placeSearchFailedTimeout.
  ///
  /// In en, this message translates to:
  /// **'The street search took too long to answer. Try again in a moment.'**
  String get placeSearchFailedTimeout;

  /// No description provided for @placeSearchFailedRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many street searches in a row. Wait a minute, then try again.'**
  String get placeSearchFailedRateLimited;

  /// Neither Komeet's server nor Photon, which a failed server falls back to, answered the street search (issue #599).
  ///
  /// In en, this message translates to:
  /// **'The street search could not be reached. Check your connection, then try again.'**
  String get placeSearchFailedBackendUnreachable;

  /// Komeet's server answered, and the search service behind it did not: the person's own connection is fine (issue #934).
  ///
  /// In en, this message translates to:
  /// **'The street search is not working right now. Try again later.'**
  String get placeSearchFailedSearchDown;

  /// No description provided for @placeSearchFailedProviderChanged.
  ///
  /// In en, this message translates to:
  /// **'The street search service answered in a way Komeet could not read. Please report this.'**
  String get placeSearchFailedProviderChanged;

  /// Heading of the step that names a scanned, pasted or website menu's restaurant, and of the menu screen's card that opens it (issue #651).
  ///
  /// In en, this message translates to:
  /// **'Which restaurant is this?'**
  String get namePlaceTitle;

  /// No description provided for @namePlaceCardBody.
  ///
  /// In en, this message translates to:
  /// **'Pick its exact place to put this menu on Komeet\'s map, for everyone to find.'**
  String get namePlaceCardBody;

  /// In place of namePlaceCardBody for a menu in a language the map does not take (issue #785, D40).
  ///
  /// In en, this message translates to:
  /// **'Name it to find it later in My places. Menus in this language do not go on Komeet\'s map yet, so this one stays on this device.'**
  String get namePlaceCardBodyKept;

  /// No description provided for @namePlaceCardAction.
  ///
  /// In en, this message translates to:
  /// **'Name the restaurant'**
  String get namePlaceCardAction;

  /// The menu screen's card once the menu is on the map: the place's name and address (issue #651).
  ///
  /// In en, this message translates to:
  /// **'On the map as {place}.'**
  String namePlaceCardShared(String place);

  /// No description provided for @namePlaceCardKept.
  ///
  /// In en, this message translates to:
  /// **'Named {place}. This menu stays on this device.'**
  String namePlaceCardKept(String place);

  /// No description provided for @namePlaceCardChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get namePlaceCardChange;

  /// No description provided for @namePlaceIntro.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Pick the exact place so the menu lands on the right spot on the map. Your menu has 1 dish.} other{Pick the exact place so the menu lands on the right spot on the map. Your menu has {count} dishes.}}'**
  String namePlaceIntro(num count);

  /// In place of namePlaceIntro for a menu in a language the map does not take (issue #785, D40).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Pick the restaurant to find this menu later in My places. Your menu has 1 dish.} other{Pick the restaurant to find this menu later in My places. Your menu has {count} dishes.}}'**
  String namePlaceIntroKept(num count);

  /// No description provided for @namePlaceNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Restaurant name'**
  String get namePlaceNameLabel;

  /// The explicit action that sends the typed name to the place search; nothing is sent while typing (issue #651, D28).
  ///
  /// In en, this message translates to:
  /// **'Search places for “{query}”'**
  String namePlaceSearchAction(String query);

  /// No description provided for @namePlaceSearchCaption.
  ///
  /// In en, this message translates to:
  /// **'Sends what you typed to Photon, an OpenStreetMap search service.'**
  String get namePlaceSearchCaption;

  /// No description provided for @namePlaceSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching places…'**
  String get namePlaceSearching;

  /// No description provided for @namePlaceResultsHeading.
  ///
  /// In en, this message translates to:
  /// **'Places that match'**
  String get namePlaceResultsHeading;

  /// No description provided for @namePlaceNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No place found for “{query}”. Try its name in English or in Hebrew, or add the city after the name. You can also add the place by hand.'**
  String namePlaceNoMatch(String query);

  /// Below the places a search found: the search often answers with a similar name in another city (docs/PLACE_SEARCH_RESEARCH.md).
  ///
  /// In en, this message translates to:
  /// **'Not the right place? Try its name in English or in Hebrew, or add the city after the name.'**
  String get namePlaceNotListedTip;

  /// No description provided for @namePlaceAttribution.
  ///
  /// In en, this message translates to:
  /// **'Places from OpenStreetMap'**
  String get namePlaceAttribution;

  /// No description provided for @namePlaceSearchFailedOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection, so the place search could not run.'**
  String get namePlaceSearchFailedOffline;

  /// No description provided for @namePlaceSearchFailedTimeout.
  ///
  /// In en, this message translates to:
  /// **'The place search took too long to answer. Try again in a moment.'**
  String get namePlaceSearchFailedTimeout;

  /// No description provided for @namePlaceSearchFailedRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many place searches in a row. Wait a minute, then try again.'**
  String get namePlaceSearchFailedRateLimited;

  /// No description provided for @namePlaceSearchFailedBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'The place search could not be reached. Check your connection, then try again.'**
  String get namePlaceSearchFailedBackendUnreachable;

  /// No description provided for @namePlaceSearchFailedSearchDown.
  ///
  /// In en, this message translates to:
  /// **'The place search is not working right now. Try again later.'**
  String get namePlaceSearchFailedSearchDown;

  /// No description provided for @namePlaceSearchFailedProviderChanged.
  ///
  /// In en, this message translates to:
  /// **'The place search service answered in a way Komeet could not read. Please report this.'**
  String get namePlaceSearchFailedProviderChanged;

  /// No description provided for @namePlaceAddByHand.
  ///
  /// In en, this message translates to:
  /// **'It is not in the list. Add the place by hand'**
  String get namePlaceAddByHand;

  /// No description provided for @namePlaceByHandHeading.
  ///
  /// In en, this message translates to:
  /// **'Add the place by hand'**
  String get namePlaceByHandHeading;

  /// No description provided for @namePlaceByHandStreetLabel.
  ///
  /// In en, this message translates to:
  /// **'Street and number'**
  String get namePlaceByHandStreetLabel;

  /// No description provided for @namePlaceBackToList.
  ///
  /// In en, this message translates to:
  /// **'Back to the list of places'**
  String get namePlaceBackToList;

  /// No description provided for @namePlaceCheckingMap.
  ///
  /// In en, this message translates to:
  /// **'Checking the map…'**
  String get namePlaceCheckingMap;

  /// No description provided for @namePlaceOnMapNote.
  ///
  /// In en, this message translates to:
  /// **'This restaurant is already on the map with a menu from {date}. Yours will replace it after Komeet\'s owner approves it.'**
  String namePlaceOnMapNote(String date);

  /// No description provided for @namePlaceShareLabel.
  ///
  /// In en, this message translates to:
  /// **'Share this menu with everyone. Without this it stays only in your Recent list.'**
  String get namePlaceShareLabel;

  /// No description provided for @namePlaceShareUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Menus in this language are not shared yet, so this one stays on this device.'**
  String get namePlaceShareUnavailable;

  /// No description provided for @namePlaceSubmitShare.
  ///
  /// In en, this message translates to:
  /// **'Put it on the map'**
  String get namePlaceSubmitShare;

  /// No description provided for @namePlaceSubmitKeep.
  ///
  /// In en, this message translates to:
  /// **'Save the name'**
  String get namePlaceSubmitKeep;

  /// Over the naming step's button while it is off (issue #793): what is still missing in the list of places.
  ///
  /// In en, this message translates to:
  /// **'Search for the restaurant, then pick it from the list.'**
  String get namePlaceMissingPlace;

  /// As namePlaceMissingPlace, for a place added by hand that has no name yet (issue #793).
  ///
  /// In en, this message translates to:
  /// **'Type the restaurant\'s name.'**
  String get namePlaceMissingName;

  /// As namePlaceMissingPlace, for a place added by hand whose street is typed or empty but not picked yet (issue #793).
  ///
  /// In en, this message translates to:
  /// **'Search for the street, then pick it from the list.'**
  String get namePlaceMissingStreet;

  /// No description provided for @namePlaceShareFailedNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'The name is saved. This app has no Komeet server set up, so the menu was not shared.'**
  String get namePlaceShareFailedNotConfigured;

  /// No description provided for @namePlaceShareFailedTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The name is saved. The menu is too large to share.'**
  String get namePlaceShareFailedTooLarge;

  /// No description provided for @namePlaceShareFailedTimeout.
  ///
  /// In en, this message translates to:
  /// **'The name is saved. Komeet\'s server took too long to answer. Try again in a moment.'**
  String get namePlaceShareFailedTimeout;

  /// No description provided for @namePlaceShareFailedBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'The name is saved. Komeet\'s server could not be reached. Check your connection, then try again.'**
  String get namePlaceShareFailedBackendUnreachable;

  /// No description provided for @namePlaceShareFailedRateLimited.
  ///
  /// In en, this message translates to:
  /// **'The name is saved. Too many menus shared in a row. Wait a minute, then try again.'**
  String get namePlaceShareFailedRateLimited;

  /// No description provided for @namePlaceShareFailedRejected.
  ///
  /// In en, this message translates to:
  /// **'The name is saved. Komeet\'s server did not accept this menu.'**
  String get namePlaceShareFailedRejected;

  /// No description provided for @namePlaceShareFailedAppNotVerified.
  ///
  /// In en, this message translates to:
  /// **'The name is saved. Komeet\'s server could not confirm this is the official Komeet app, so the menu was not shared. Update the app, then try again.'**
  String get namePlaceShareFailedAppNotVerified;

  /// No description provided for @namePlaceShareFailedBadResponse.
  ///
  /// In en, this message translates to:
  /// **'The name is saved. Komeet\'s server answered in a way the app could not read. Please report this.'**
  String get namePlaceShareFailedBadResponse;

  /// No description provided for @namePlaceDoneShared.
  ///
  /// In en, this message translates to:
  /// **'{name} is on the map.'**
  String namePlaceDoneShared(String name);

  /// No description provided for @namePlaceDoneReplaced.
  ///
  /// In en, this message translates to:
  /// **'{name} is on the map, with your menu in place of the last one.'**
  String namePlaceDoneReplaced(String name);

  /// No description provided for @namePlaceDoneKeptNotShared.
  ///
  /// In en, this message translates to:
  /// **'Named {name}. The menu stays on this device.'**
  String namePlaceDoneKeptNotShared(String name);

  /// No description provided for @namePlaceDoneKeptConsentOff.
  ///
  /// In en, this message translates to:
  /// **'Named {name}. Analysis by Komeet\'s server is off in Settings, so the menu stays on this device.'**
  String namePlaceDoneKeptConsentOff(String name);

  /// No description provided for @namePlaceDoneKeptLanguage.
  ///
  /// In en, this message translates to:
  /// **'Named {name}. Menus in this language are not shared yet, so the menu stays on this device.'**
  String namePlaceDoneKeptLanguage(String name);

  /// No description provided for @namePlaceDoneKeptOutsideMap.
  ///
  /// In en, this message translates to:
  /// **'Named {name}. Only places in Israel go on the map, so the menu stays on this device.'**
  String namePlaceDoneKeptOutsideMap(String name);

  /// No description provided for @namePlaceDoneKeptNoStore.
  ///
  /// In en, this message translates to:
  /// **'Named {name}. This app has no map to share with, so the menu stays on this device.'**
  String namePlaceDoneKeptNoStore(String name);

  /// No description provided for @loadingTalkCarbs.
  ///
  /// In en, this message translates to:
  /// **'Counting carbs…'**
  String get loadingTalkCarbs;

  /// No description provided for @loadingTalkSauces.
  ///
  /// In en, this message translates to:
  /// **'Checking the sauces…'**
  String get loadingTalkSauces;

  /// No description provided for @loadingTalkFries.
  ///
  /// In en, this message translates to:
  /// **'Swapping fries for salad…'**
  String get loadingTalkFries;

  /// No description provided for @loadingTalkSugar.
  ///
  /// In en, this message translates to:
  /// **'Looking for hidden sugar…'**
  String get loadingTalkSugar;

  /// No description provided for @loadingTalkBun.
  ///
  /// In en, this message translates to:
  /// **'Holding the bun…'**
  String get loadingTalkBun;

  /// No description provided for @venueCardOpenNow.
  ///
  /// In en, this message translates to:
  /// **'Open now'**
  String get venueCardOpenNow;

  /// No description provided for @venueCardClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get venueCardClosed;

  /// No description provided for @venueCardMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String venueCardMinutes(int minutes);

  /// No description provided for @venueCardWalkMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min walk'**
  String venueCardWalkMinutes(int minutes);

  /// No description provided for @venueCardDistanceMetres.
  ///
  /// In en, this message translates to:
  /// **'{distance} m'**
  String venueCardDistanceMetres(String distance);

  /// No description provided for @venueCardDistanceKm.
  ///
  /// In en, this message translates to:
  /// **'{distance} km'**
  String venueCardDistanceKm(String distance);

  /// No description provided for @venueCardGreenCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 dish as-is} other{{count} dishes as-is}}'**
  String venueCardGreenCount(num count);

  /// No description provided for @venueCardYellowCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 with changes} other{{count} with changes}}'**
  String venueCardYellowCount(num count);

  /// No description provided for @menuKetoScoreLabel.
  ///
  /// In en, this message translates to:
  /// **'Keto score'**
  String get menuKetoScoreLabel;

  /// No description provided for @menuKetoScoreSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Keto score: {score} out of 10'**
  String menuKetoScoreSemanticLabel(String score);

  /// No description provided for @menuSourceLine.
  ///
  /// In en, this message translates to:
  /// **'{platform} · {age}'**
  String menuSourceLine(String platform, String age);

  /// No description provided for @menuOpenOnPlatform.
  ///
  /// In en, this message translates to:
  /// **'Open on {platform}'**
  String menuOpenOnPlatform(String platform);

  /// No description provided for @menuShowingAll.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Showing 1 dish} other{Showing {count} dishes}}'**
  String menuShowingAll(num count);

  /// Issue #605 (QA F7): the 'Showing' line when the list holds drinks or extras. {count} is the dishes the counters count (food); {extras} the drinks and extras, which they do not.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Showing 1 dish} other{Showing {count} dishes}}, {extras, plural, one{plus 1 drink or extra} other{plus {extras} drinks and extras}}'**
  String menuShowingAllAndExtras(num count, num extras);

  /// No description provided for @menuShowingGreen.
  ///
  /// In en, this message translates to:
  /// **'Showing dishes you can order as-is'**
  String get menuShowingGreen;

  /// No description provided for @menuShowingYellow.
  ///
  /// In en, this message translates to:
  /// **'Showing dishes that need a change'**
  String get menuShowingYellow;

  /// No description provided for @menuShowingRed.
  ///
  /// In en, this message translates to:
  /// **'Showing what to skip'**
  String get menuShowingRed;

  /// No description provided for @menuShowingGreenAndYellow.
  ///
  /// In en, this message translates to:
  /// **'Showing dishes you can order as-is or with a change'**
  String get menuShowingGreenAndYellow;

  /// No description provided for @tileGreenLabel.
  ///
  /// In en, this message translates to:
  /// **'Order as-is'**
  String get tileGreenLabel;

  /// No description provided for @tileYellowLabel.
  ///
  /// In en, this message translates to:
  /// **'With changes'**
  String get tileYellowLabel;

  /// No description provided for @tileRedLabel.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get tileRedLabel;

  /// No description provided for @tileSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'{label}: {count}'**
  String tileSemanticLabel(String label, int count);

  /// No description provided for @tileSemanticHintFilter.
  ///
  /// In en, this message translates to:
  /// **'Double tap to filter'**
  String get tileSemanticHintFilter;

  /// No description provided for @tileSemanticHintClear.
  ///
  /// In en, this message translates to:
  /// **'Double tap to clear the filter'**
  String get tileSemanticHintClear;

  /// No description provided for @ageJustNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get ageJustNow;

  /// No description provided for @ageMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 minute ago} other{{count} minutes ago}}'**
  String ageMinutes(num count);

  /// No description provided for @ageHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 hour ago} other{{count} hours ago}}'**
  String ageHours(num count);

  /// No description provided for @ageDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 day ago} other{{count} days ago}}'**
  String ageDays(num count);

  /// No description provided for @legendToggle.
  ///
  /// In en, this message translates to:
  /// **'What do the colours mean?'**
  String get legendToggle;

  /// No description provided for @legendHide.
  ///
  /// In en, this message translates to:
  /// **'Hide the legend'**
  String get legendHide;

  /// No description provided for @legendNote.
  ///
  /// In en, this message translates to:
  /// **'How Komeet\'s rules define each verdict.'**
  String get legendNote;

  /// No description provided for @legendEngines.
  ///
  /// In en, this message translates to:
  /// **'Rules: Komeet\'s own keyword checks on the dish text, with no carb estimate.'**
  String get legendEngines;

  /// Legend definition of the order-as-is verdict for a menu Komeet's own classifier (Keton) analysed (issue #528). Draft wording, to confirm with the owner.
  ///
  /// In en, this message translates to:
  /// **'Nothing in the dish text points to carbs: order it as printed.'**
  String get legendKetonOrderAsIs;

  /// No description provided for @legendKetonModifiable.
  ///
  /// In en, this message translates to:
  /// **'Keto after a change or a question to the kitchen: follow the instruction on the card.'**
  String get legendKetonModifiable;

  /// No description provided for @legendKetonNonKeto.
  ///
  /// In en, this message translates to:
  /// **'Built on carbs that no change can fix: skip it.'**
  String get legendKetonNonKeto;

  /// Legend line naming Komeet's own classifier for a Keton result, in place of legendEngines (issue #528). {name} is the classifier's name from the result's stamp, e.g. Keton.
  ///
  /// In en, this message translates to:
  /// **'{name}: Komeet\'s own classifier. It reads each dish\'s text on Komeet\'s server and gives no carb estimate.'**
  String legendEngineModel(String name);

  /// No description provided for @legendFoodOnly.
  ///
  /// In en, this message translates to:
  /// **'The score and the counters cover food only. Drinks, sauces and extras are still judged and listed, but are not counted.'**
  String get legendFoodOnly;

  /// No description provided for @waiterCardCopyButton.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get waiterCardCopyButton;

  /// No description provided for @waiterCardCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get waiterCardCopied;

  /// Shown under the Copy text button of a waiter script, on a dish card and in the Waiter Card, when the browser or the device refused the clipboard (issue #625).
  ///
  /// In en, this message translates to:
  /// **'The text could not be copied here.'**
  String get waiterCardCopyFailed;

  /// No description provided for @waiterCardDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get waiterCardDone;

  /// No description provided for @dishCardAddNote.
  ///
  /// In en, this message translates to:
  /// **'Add a note'**
  String get dishCardAddNote;

  /// Screen-reader label of a dish card's add-a-note button (issue #625); the tooltip stays the short dishCardAddNote.
  ///
  /// In en, this message translates to:
  /// **'Add a note to {dish}'**
  String dishCardAddNoteSemanticLabel(String dish);

  /// No description provided for @dishCardEditNoteSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Edit your note: {note}'**
  String dishCardEditNoteSemanticLabel(String note);

  /// Screen-reader label of a dish card's note row, naming the dish (issue #625).
  ///
  /// In en, this message translates to:
  /// **'Edit your note on {dish}: {note}'**
  String dishCardEditNoteOfDishSemanticLabel(String dish, String note);

  /// No description provided for @noteEditorTitle.
  ///
  /// In en, this message translates to:
  /// **'Personal note'**
  String get noteEditorTitle;

  /// No description provided for @noteEditorHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Waitstaff happily substituted cauliflower'**
  String get noteEditorHint;

  /// No description provided for @noteEditorSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get noteEditorSave;

  /// No description provided for @noteEditorClear.
  ///
  /// In en, this message translates to:
  /// **'Clear note'**
  String get noteEditorClear;

  /// No description provided for @menuFilters.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get menuFilters;

  /// No description provided for @menuFiltersActive.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Filters · 1 active} other{Filters · {count} active}}'**
  String menuFiltersActive(num count);

  /// No description provided for @menuRestaurantNotices.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 note from the restaurant} other{{count} notes from the restaurant}}'**
  String menuRestaurantNotices(num count);

  /// No description provided for @menuSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search dishes'**
  String get menuSearchHint;

  /// No description provided for @menuSearchSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Search dishes by name or description'**
  String get menuSearchSemanticLabel;

  /// No description provided for @menuSearchClear.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get menuSearchClear;

  /// No description provided for @menuNoResults.
  ///
  /// In en, this message translates to:
  /// **'No dishes match your search.'**
  String get menuNoResults;

  /// No description provided for @menuNoResultsInGroup.
  ///
  /// In en, this message translates to:
  /// **'No dishes in this group.'**
  String get menuNoResultsInGroup;

  /// No description provided for @menuNoResultsAllUnread.
  ///
  /// In en, this message translates to:
  /// **'Komeet could not place any dish on this menu. They are all listed below.'**
  String get menuNoResultsAllUnread;

  /// No description provided for @menuUncountedHeading.
  ///
  /// In en, this message translates to:
  /// **'Drinks and extras, not in the count'**
  String get menuUncountedHeading;

  /// No description provided for @menuClearFilter.
  ///
  /// In en, this message translates to:
  /// **'Clear filter'**
  String get menuClearFilter;

  /// No description provided for @menuRenameAction.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get menuRenameAction;

  /// No description provided for @menuRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Name this menu'**
  String get menuRenameTitle;

  /// No description provided for @menuRenameHint.
  ///
  /// In en, this message translates to:
  /// **'Restaurant name'**
  String get menuRenameHint;

  /// No description provided for @menuRenameCityHint.
  ///
  /// In en, this message translates to:
  /// **'City'**
  String get menuRenameCityHint;

  /// No description provided for @menuRenameSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get menuRenameSave;

  /// No description provided for @categoryChipSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Jump to {category}'**
  String categoryChipSemanticLabel(String category);

  /// No description provided for @scanTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan a menu'**
  String get scanTitle;

  /// No description provided for @scanPasteIntro.
  ///
  /// In en, this message translates to:
  /// **'Paste a menu from anywhere, one dish per line. Komeet reads the dishes and checks each one.'**
  String get scanPasteIntro;

  /// No description provided for @scanPasteLabel.
  ///
  /// In en, this message translates to:
  /// **'Menu text'**
  String get scanPasteLabel;

  /// No description provided for @scanPasteHint.
  ///
  /// In en, this message translates to:
  /// **'Grilled salmon\nCaesar salad, no croutons\nPasta carbonara'**
  String get scanPasteHint;

  /// No description provided for @scanPasteDisclosure.
  ///
  /// In en, this message translates to:
  /// **'When analysis by Komeet\'s server is on, the text is sent to Komeet\'s server to be analysed. The menu is shared with others only if you name its restaurant and leave sharing on.'**
  String get scanPasteDisclosure;

  /// No description provided for @scanAnalyse.
  ///
  /// In en, this message translates to:
  /// **'Analyse'**
  String get scanAnalyse;

  /// No description provided for @scanEmptyPaste.
  ///
  /// In en, this message translates to:
  /// **'Komeet found no dishes in that text. Paste the menu with one dish per line.'**
  String get scanEmptyPaste;

  /// Under the Scan tab's paste field when the paste is one web address (#580).
  ///
  /// In en, this message translates to:
  /// **'This is a link, not the text of a menu.'**
  String get scanPasteLinkNotice;

  /// The Scan tab's paste button when the paste is a restaurant website's address (#580).
  ///
  /// In en, this message translates to:
  /// **'Open this site\'s menu'**
  String get scanPasteOpenSite;

  /// What a menu read from photographed pages or a PDF is called: the label under its name, and its name when no dish is known (#609).
  ///
  /// In en, this message translates to:
  /// **'Scanned menu'**
  String get sourceScanned;

  /// What a menu pasted as text is called: the label under its name, and its name when no dish is known (#609).
  ///
  /// In en, this message translates to:
  /// **'Pasted menu'**
  String get sourcePasted;

  /// A scanned or pasted menu when nothing on the device says which it was, such as one no longer saved here (#609).
  ///
  /// In en, this message translates to:
  /// **'Scanned or pasted menu'**
  String get sourceScanOrPaste;

  /// The label under a website menu's name when that name is already the site's address (#609).
  ///
  /// In en, this message translates to:
  /// **'Restaurant website'**
  String get sourceWebsite;

  /// A menu's source with the venue's city beside it. The city sits between U+2068 and U+2069 (a first-strong isolate), so a Hebrew city in an English line, or a Latin one in a Hebrew line, does not reorder the age that follows it (issue #638).
  ///
  /// In en, this message translates to:
  /// **'{platform} · ⁨{city}⁩'**
  String sourceWithCity(String platform, String city);

  /// No description provided for @fetchFailedScanNotSaved.
  ///
  /// In en, this message translates to:
  /// **'This menu is no longer saved on this device. Paste or scan it again to see it.'**
  String get fetchFailedScanNotSaved;

  /// The app bar and browser-tab title of the page for a pasted or scanned menu this device no longer keeps (issue #606).
  ///
  /// In en, this message translates to:
  /// **'Menu no longer saved'**
  String get fetchFailedScanNotSavedTitle;

  /// A menu the map opened by its restaurant's place (place/<id>, issues #736, #738): Komeet's server holds no menu for that restaurant any more (404 restaurantNotFound). Shown on its own page, or under a copy the device still keeps.
  ///
  /// In en, this message translates to:
  /// **'This restaurant\'s menu is no longer on Komeet\'s map.'**
  String get fetchFailedPlaceMenuNotFound;

  /// No description provided for @fetchFailedPlaceMenuNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'No longer on the map'**
  String get fetchFailedPlaceMenuNotFoundTitle;

  /// A menu the map opened by its restaurant's place, in a build with no Komeet server to read the map from (issues #736, #738): nothing was sent.
  ///
  /// In en, this message translates to:
  /// **'This menu comes from Komeet\'s map, which this version of the app cannot open.'**
  String get fetchFailedPlaceMenuNoServer;

  /// No description provided for @fetchFailedPlaceMenuNoServerTitle.
  ///
  /// In en, this message translates to:
  /// **'Map not available'**
  String get fetchFailedPlaceMenuNoServerTitle;

  /// A menu the map opened by its restaurant's place: the server answered, but not with a menu this build reads (issues #736, #738).
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server sent this restaurant\'s menu in a form this version of the app cannot read.'**
  String get fetchFailedPlaceMenuUnreadable;

  /// No description provided for @fetchFailedPlaceMenuUnreadableTitle.
  ///
  /// In en, this message translates to:
  /// **'Menu could not be read'**
  String get fetchFailedPlaceMenuUnreadableTitle;

  /// No description provided for @fetchFailedOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'No connection'**
  String get fetchFailedOfflineTitle;

  /// No description provided for @fetchFailedNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Restaurant not found'**
  String get fetchFailedNotFoundTitle;

  /// No description provided for @fetchFailedNotARestaurantTitle.
  ///
  /// In en, this message translates to:
  /// **'Not a restaurant'**
  String get fetchFailedNotARestaurantTitle;

  /// No description provided for @fetchFailedPlatformChangedTitle.
  ///
  /// In en, this message translates to:
  /// **'Menu format changed'**
  String get fetchFailedPlatformChangedTitle;

  /// No description provided for @fetchFailedUnsupportedSourceTitle.
  ///
  /// In en, this message translates to:
  /// **'Site not supported yet'**
  String get fetchFailedUnsupportedSourceTitle;

  /// No description provided for @fetchFailedBackendUnreachableTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the server'**
  String get fetchFailedBackendUnreachableTitle;

  /// No description provided for @fetchFailedBackendUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Server unavailable'**
  String get fetchFailedBackendUnavailableTitle;

  /// No description provided for @fetchFailedBackendRateLimitedTitle.
  ///
  /// In en, this message translates to:
  /// **'Too many requests'**
  String get fetchFailedBackendRateLimitedTitle;

  /// No description provided for @websiteMenuNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'No menu found'**
  String get websiteMenuNotFoundTitle;

  /// No description provided for @websitePageNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Page not found'**
  String get websitePageNotFoundTitle;

  /// No description provided for @websiteDisallowedByRobotsTitle.
  ///
  /// In en, this message translates to:
  /// **'Site asks not to be read'**
  String get websiteDisallowedByRobotsTitle;

  /// No description provided for @websiteJsOnlyPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Menu needs JavaScript'**
  String get websiteJsOnlyPageTitle;

  /// No description provided for @websiteUnreachableTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the site'**
  String get websiteUnreachableTitle;

  /// No description provided for @websiteRefusedTitle.
  ///
  /// In en, this message translates to:
  /// **'Site turned Komeet away'**
  String get websiteRefusedTitle;

  /// No description provided for @websiteTooLargeTitle.
  ///
  /// In en, this message translates to:
  /// **'Menu too large'**
  String get websiteTooLargeTitle;

  /// No description provided for @websiteRateLimitedTitle.
  ///
  /// In en, this message translates to:
  /// **'Read a moment ago'**
  String get websiteRateLimitedTitle;

  /// The titles above, from fetchFailedOfflineTitle to this one (fetchFailedScanNotSavedTitle and fetchFailedPlatformNotReadTitle sit beside their messages): the app bar and browser-tab title of the page for a menu that could not be opened, one per reason (issue #623). Short: at 390px the app bar holds about 26 English characters and, in its wider Hebrew face, about 19.
  ///
  /// In en, this message translates to:
  /// **'PDF menu not read'**
  String get websitePdfUnreadTitle;

  /// Under a scanned menu's header: the dishes were read from the user's own photographs or PDF, on Komeet's server (D33, issue #506). Draft wording, to confirm with the owner (#558).
  ///
  /// In en, this message translates to:
  /// **'Read from your pages'**
  String get scannedMenuReadFromPages;

  /// No description provided for @scannedMenuViewPages.
  ///
  /// In en, this message translates to:
  /// **'View pages'**
  String get scannedMenuViewPages;

  /// No description provided for @scannedMenuPagesTitle.
  ///
  /// In en, this message translates to:
  /// **'Your pages'**
  String get scannedMenuPagesTitle;

  /// The note in the sheet that shows a scan's pages: reading a photograph can get a word wrong (D33, issue #506). Draft wording, to confirm with the owner (#558).
  ///
  /// In en, this message translates to:
  /// **'Check the dish names against your pages: a word may have been misread.'**
  String get scannedMenuPagesNote;

  /// No description provided for @scannedMenuPageLabel.
  ///
  /// In en, this message translates to:
  /// **'Page {number}'**
  String scannedMenuPageLabel(int number);

  /// No description provided for @scannedMenuPdfPage.
  ///
  /// In en, this message translates to:
  /// **'PDF document'**
  String get scannedMenuPdfPage;

  /// No description provided for @scannedMenuPagesClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get scannedMenuPagesClose;

  /// The name of the button, in the full-screen view of one scanned page, that shows the page before it (#627).
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get scannedMenuPreviousPage;

  /// The name of the button, in the full-screen view of one scanned page, that shows the page after it (#627).
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get scannedMenuNextPage;

  /// No description provided for @scannedPageHeader.
  ///
  /// In en, this message translates to:
  /// **'Page {number} of {total}'**
  String scannedPageHeader(int number, int total);

  /// No description provided for @scannedPageUnknown.
  ///
  /// In en, this message translates to:
  /// **'Page unknown'**
  String get scannedPageUnknown;

  /// No description provided for @scannedPageUnknownExplain.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s reader could not tell which page these dishes are on.'**
  String get scannedPageUnknownExplain;

  /// No description provided for @scannedPageDishCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 dish} other{{count} dishes}}'**
  String scannedPageDishCount(int count);

  /// No description provided for @scannedPageHeaderOpen.
  ///
  /// In en, this message translates to:
  /// **'View this page'**
  String get scannedPageHeaderOpen;

  /// No description provided for @scannedPageChipAll.
  ///
  /// In en, this message translates to:
  /// **'All pages'**
  String get scannedPageChipAll;

  /// No description provided for @scannedPageChipSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Show dishes read from {page}'**
  String scannedPageChipSemanticLabel(String page);

  /// No description provided for @scannedMenuPagesGone.
  ///
  /// In en, this message translates to:
  /// **'The photographs of this scan are no longer on this device, so its pages are listed by number only.'**
  String get scannedMenuPagesGone;

  /// No description provided for @scannedPagesReadFromPage.
  ///
  /// In en, this message translates to:
  /// **'Read from this page'**
  String get scannedPagesReadFromPage;

  /// No description provided for @scannedMenuPhotoTooSmall.
  ///
  /// In en, this message translates to:
  /// **'This photo was too small to read well, so some dishes may be missing or misread. Take it again, closer to the menu.'**
  String get scannedMenuPhotoTooSmall;

  /// A scan of several pages, some read from photos too small to read well (#565). pages is their numbers, already joined.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Page {pages} was too small to read well, so some of its dishes may be missing or misread. Take it again, closer to the menu.} other{Pages {pages} were too small to read well, so some of their dishes may be missing or misread. Take them again, closer to the menu.}}'**
  String scannedMenuPagesTooSmall(int count, String pages);

  /// Some pages of a scan gave no text at all (#565, #588). pages is their numbers, already joined.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Page {pages} could not be read, so its dishes are missing from this menu. Take it again.} other{Pages {pages} could not be read, so their dishes are missing from this menu. Take them again.}}'**
  String scannedMenuPagesUnread(int count, String pages);

  /// A pasted, scanned or website menu that reached the dish limit (#581); count is the limit.
  ///
  /// In en, this message translates to:
  /// **'Komeet reads at most {count} dishes from one menu, so any dishes after the last one shown were not read.'**
  String menuDishCapNotice(int count);

  /// No description provided for @scannedMenuPhotoDoubtful.
  ///
  /// In en, this message translates to:
  /// **'Part of this photo was hard to read, so a dish may be missing here. Check the menu itself, or take the photo again.'**
  String get scannedMenuPhotoDoubtful;

  /// Some pages of a scan were read, but show a sign that a dish is missing, such as a price with no name (D106). pages is their numbers, already joined.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Part of page {pages} was hard to read, so a dish may be missing here. Check the menu itself, or take the page again.} other{Parts of pages {pages} were hard to read, so dishes may be missing here. Check the menu itself, or take the pages again.}}'**
  String scannedMenuPagesDoubtful(int count, String pages);

  /// No description provided for @scannedMenuRetakeAction.
  ///
  /// In en, this message translates to:
  /// **'Take again'**
  String get scannedMenuRetakeAction;

  /// No description provided for @menuImprovingLine.
  ///
  /// In en, this message translates to:
  /// **'Komeet is still checking the rest of the dishes…'**
  String get menuImprovingLine;

  /// Issue #605: the quiet line while Keton judges the dishes past the server's limit (D38). {count} food dishes are still being checked and left out of the counters and the keto score until then.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Komeet is still checking 1 dish, so it is not in the counters or the score yet…} other{Komeet is still checking {count} dishes, so they are not in the counters or the score yet…}}'**
  String menuImprovingCount(num count);

  /// No description provided for @menuImprovedNotice.
  ///
  /// In en, this message translates to:
  /// **'Komeet finished checking every dish and updated the menu.'**
  String get menuImprovedNotice;

  /// No description provided for @menuImproveStoppedNotice.
  ///
  /// In en, this message translates to:
  /// **'Komeet could not finish checking the rest of the dishes, so their verdicts come from the rules only.'**
  String get menuImproveStoppedNotice;

  /// No description provided for @provisionalBadge.
  ///
  /// In en, this message translates to:
  /// **'Still checking'**
  String get provisionalBadge;

  /// No description provided for @provisionalBadgeSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Not final yet: Komeet is still checking this dish'**
  String get provisionalBadgeSemanticLabel;

  /// No description provided for @scanScreenIntro.
  ///
  /// In en, this message translates to:
  /// **'Photograph the pages of a menu, choose photos from your library, or choose a PDF. Komeet reads the dishes off the pages and analyses them.'**
  String get scanScreenIntro;

  /// The photo mode's introduction where the Take a photo button is not offered (the web build): it names only the pickers that are there.
  ///
  /// In en, this message translates to:
  /// **'Choose photos of a menu\'s pages, or choose a PDF. Komeet reads the dishes off the pages and analyses them.'**
  String get scanScreenIntroNoCamera;

  /// No description provided for @scanScreenModePages.
  ///
  /// In en, this message translates to:
  /// **'Photos & PDF'**
  String get scanScreenModePages;

  /// No description provided for @scanScreenModePaste.
  ///
  /// In en, this message translates to:
  /// **'Paste text'**
  String get scanScreenModePaste;

  /// No description provided for @scanScreenModeQr.
  ///
  /// In en, this message translates to:
  /// **'QR code'**
  String get scanScreenModeQr;

  /// No description provided for @scanScreenQrIntro.
  ///
  /// In en, this message translates to:
  /// **'Scan the QR code on your table to open the restaurant\'s menu.'**
  String get scanScreenQrIntro;

  /// The Scan tab's mode that opens a restaurant's own website (issue #598).
  ///
  /// In en, this message translates to:
  /// **'Website'**
  String get scanScreenModeWebsite;

  /// No description provided for @scanWebsiteIntro.
  ///
  /// In en, this message translates to:
  /// **'Paste the address of a restaurant\'s own website. Komeet finds the menu on it, as a page or a PDF, and reads it.'**
  String get scanWebsiteIntro;

  /// No description provided for @scanWebsiteLabel.
  ///
  /// In en, this message translates to:
  /// **'Website address'**
  String get scanWebsiteLabel;

  /// No description provided for @scanWebsiteHint.
  ///
  /// In en, this message translates to:
  /// **'www.restaurant.co.il'**
  String get scanWebsiteHint;

  /// No description provided for @scanWebsiteOpen.
  ///
  /// In en, this message translates to:
  /// **'Open the menu'**
  String get scanWebsiteOpen;

  /// No description provided for @scanWebsiteInvalid.
  ///
  /// In en, this message translates to:
  /// **'That is not a website address. Paste one like www.restaurant.co.il.'**
  String get scanWebsiteInvalid;

  /// No description provided for @scanScreenActionTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get scanScreenActionTakePhoto;

  /// No description provided for @scanScreenActionChoosePhotos.
  ///
  /// In en, this message translates to:
  /// **'Choose photos'**
  String get scanScreenActionChoosePhotos;

  /// No description provided for @scanScreenActionChoosePdf.
  ///
  /// In en, this message translates to:
  /// **'Choose a PDF'**
  String get scanScreenActionChoosePdf;

  /// No description provided for @scanScreenPagesHeading.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get scanScreenPagesHeading;

  /// How many pages the Scan tab holds, and the most it can hold (#587).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page (up to {max})} other{{count} pages (up to {max})}}'**
  String scanScreenPageCount(int count, int max);

  /// No description provided for @scanScreenCapReached.
  ///
  /// In en, this message translates to:
  /// **'That is the most pages one scan can hold. Remove a page to add another.'**
  String get scanScreenCapReached;

  /// No description provided for @scanScreenPageLabel.
  ///
  /// In en, this message translates to:
  /// **'Page {number}'**
  String scanScreenPageLabel(int number);

  /// No description provided for @scanScreenPdfLabel.
  ///
  /// In en, this message translates to:
  /// **'PDF document'**
  String get scanScreenPdfLabel;

  /// No description provided for @scanScreenPageSizeKb.
  ///
  /// In en, this message translates to:
  /// **'{kb} KB'**
  String scanScreenPageSizeKb(int kb);

  /// No description provided for @scanScreenRemovePage.
  ///
  /// In en, this message translates to:
  /// **'Remove page {number}'**
  String scanScreenRemovePage(int number);

  /// No description provided for @scanScreenReorderPage.
  ///
  /// In en, this message translates to:
  /// **'Drag to move page {number}'**
  String scanScreenReorderPage(int number);

  /// The name of the button that moves one page a place up, for keyboards and screen readers (#615).
  ///
  /// In en, this message translates to:
  /// **'Move page {number} up'**
  String scanScreenMovePageUp(int number);

  /// The name of the button that moves one page a place down, for keyboards and screen readers (#615).
  ///
  /// In en, this message translates to:
  /// **'Move page {number} down'**
  String scanScreenMovePageDown(int number);

  /// Read out by a screen reader after a page was moved with its Move up or Move down button: where the page was and where it is now (#627). Never shown on screen.
  ///
  /// In en, this message translates to:
  /// **'Page {from} is now page {to} of {total}'**
  String scanScreenPageMoved(int from, int to, int total);

  /// On the notice when no dish was read from the pages (too small, blank) or the menu is in English (#627): opens the photo picker, and the photos picked replace the pages (#614).
  ///
  /// In en, this message translates to:
  /// **'Choose photos again'**
  String get scanScreenActionChooseAgain;

  /// On the notice when no dish was read from the pages, or the menu is in English (#627): switches the Scan tab to pasting the menu's text (#614).
  ///
  /// In en, this message translates to:
  /// **'Paste text instead'**
  String get scanScreenActionPasteInstead;

  /// No description provided for @scanScreenPageMarkTooSmall.
  ///
  /// In en, this message translates to:
  /// **'Too small to read. Take it again, closer to the menu.'**
  String get scanScreenPageMarkTooSmall;

  /// Under one page's row, among several, while the notice below the list already says the marked pages are too small and to take them again: it only marks which page (#627).
  ///
  /// In en, this message translates to:
  /// **'Too small to read'**
  String get scanScreenPageMarkTooSmallShort;

  /// No description provided for @scanScreenPageMarkUnread.
  ///
  /// In en, this message translates to:
  /// **'Nothing could be read from this page. Take it again.'**
  String get scanScreenPageMarkUnread;

  /// No description provided for @scanScreenPreviewPage.
  ///
  /// In en, this message translates to:
  /// **'Preview page {number}'**
  String scanScreenPreviewPage(int number);

  /// No description provided for @scanScreenTooManyPages.
  ///
  /// In en, this message translates to:
  /// **'One scan holds at most {max} pages. The pages over the limit were not added.'**
  String scanScreenTooManyPages(int max);

  /// No description provided for @scanScreenPageTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That page is larger than {mb} MB, so it was not added. Try a smaller photo or a smaller PDF.'**
  String scanScreenPageTooLarge(int mb);

  /// No description provided for @scanScreenAnalysePages.
  ///
  /// In en, this message translates to:
  /// **'Analyse pages'**
  String get scanScreenAnalysePages;

  /// No description provided for @scanScreenSettingsLink.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get scanScreenSettingsLink;

  /// No description provided for @scanScreenFailureOffline.
  ///
  /// In en, this message translates to:
  /// **'You look offline. Your pages are kept; reconnect and try again.'**
  String get scanScreenFailureOffline;

  /// No description provided for @scanScreenFailureTimeout.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server took too long to read your pages. Your pages are kept; try again.'**
  String get scanScreenFailureTimeout;

  /// No description provided for @scanScreenFailureRateLimited.
  ///
  /// In en, this message translates to:
  /// **'This device has reached Komeet\'s scanning limit for now. Your pages are kept; try again later.'**
  String get scanScreenFailureRateLimited;

  /// No description provided for @scanScreenFailureBadResponse.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server gave an unusable answer. Your pages are kept; try again.'**
  String get scanScreenFailureBadResponse;

  /// No description provided for @scanScreenFailureUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server is busy right now. Your pages are kept; try again in a minute.'**
  String get scanScreenFailureUnavailable;

  /// No description provided for @scanScreenFailureNoDishesFound.
  ///
  /// In en, this message translates to:
  /// **'No dishes could be read from these pages. Check that the photos are sharp and well lit, or paste the text instead.'**
  String get scanScreenFailureNoDishesFound;

  /// Beside scanScreenFailureNoDishesFound, when every page is a PDF, so words about sharp photos would mislead (issue #934).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{No dishes could be read from this PDF. The file may be damaged. Photograph the menu, or paste its text instead.} other{No dishes could be read from these PDFs. The files may be damaged. Photograph the menu, or paste its text instead.}}'**
  String scanScreenFailureNoDishesInPdf(int count);

  /// No description provided for @scanScreenFailureBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached. Your pages are kept; try again.'**
  String get scanScreenFailureBackendUnreachable;

  /// No description provided for @scanScreenFailureConsentWithheld.
  ///
  /// In en, this message translates to:
  /// **'Scanning sends the pages to Komeet\'s server to be read. Allow analysis in Settings to scan a menu.'**
  String get scanScreenFailureConsentWithheld;

  /// No description provided for @scanScreenDisclosure.
  ///
  /// In en, this message translates to:
  /// **'The pages are sent to Komeet\'s server, which reads and analyses them. The menu is shared with others only if you name its restaurant and leave sharing on.'**
  String get scanScreenDisclosure;

  /// No description provided for @scanScreenPhotosNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'Reading photographs and PDFs is not available yet. Paste the menu\'s text instead, or open the restaurant\'s own website.'**
  String get scanScreenPhotosNotAvailable;

  /// The pages do not fit one request even shrunk (#298); count is how many pages the scan holds (#587).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This page is too large to send, even after shrinking it. Choose a smaller photo or PDF.} other{Your pages are too large to send together, even after shrinking them. Remove a page and try again.}}'**
  String scanScreenFailurePagesTooLarge(int count);

  /// The server refused the scan as too large (413); count is how many pages the scan holds (#587).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Komeet\'s server says this page is too large to send. Choose a smaller photo or PDF.} other{Komeet\'s server says these pages are too large to send. Remove a page and try again.}}'**
  String scanScreenFailureTooLarge(int count);

  /// No description provided for @scanScreenFailureUnsupportedLanguage.
  ///
  /// In en, this message translates to:
  /// **'This menu is in English. Komeet reads Hebrew menus only for now.'**
  String get scanScreenFailureUnsupportedLanguage;

  /// No description provided for @scanScreenFailureOtherLanguage.
  ///
  /// In en, this message translates to:
  /// **'This menu is not in Hebrew. Komeet reads Hebrew menus only for now.'**
  String get scanScreenFailureOtherLanguage;

  /// No dish was read and a page was too small to read (#588); count is how many pages the scan holds.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This photo is too small to read. Take it again, closer to the menu.} other{No dishes could be read: the marked pages are too small to read. Take them again, closer to the menu.}}'**
  String scanScreenFailureTooSmall(int count);

  /// No dish was read and no writing could be read on any page: a blank page, a photo of the food, a blurred page (#588); count is how many pages the scan holds.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{No writing could be read on this page. Photograph the menu itself, straight and in good light, or paste its text instead.} other{No writing could be read on these pages. Photograph the menu itself, straight and in good light, or paste its text instead.}}'**
  String scanScreenFailureNoText(int count);

  /// The pages were read well and hold a text that is no menu, such as a notice (D111); count is how many pages the scan holds.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This page does not look like a menu. Photograph the menu itself, or paste its text instead.} other{These pages do not look like a menu. Photograph the menu itself, or paste its text instead.}}'**
  String scanScreenFailureNotAMenu(int count);

  /// No description provided for @scanScreenShrinkingPdf.
  ///
  /// In en, this message translates to:
  /// **'Making the PDF smaller to send…'**
  String get scanScreenShrinkingPdf;

  /// No description provided for @scanScreenPdfNotShrunk.
  ///
  /// In en, this message translates to:
  /// **'This PDF could not be made small enough to send, so it was not added. Try photographing its pages instead.'**
  String get scanScreenPdfNotShrunk;

  /// No description provided for @scanScreenPdfPagesLeftOut.
  ///
  /// In en, this message translates to:
  /// **'{sent, plural, =1{This PDF has {total} pages. Only its first page will be read.} other{This PDF has {total} pages. Only its first {sent} pages will be read.}}'**
  String scanScreenPdfPagesLeftOut(int sent, int total);

  /// No description provided for @scanScreenPdfPicturesNotRead.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One more page of this PDF is a picture with no text. Only {max} such pages are read at a time, so it will not be read.} other{{count} more pages of this PDF are pictures with no text. Only {max} such pages are read at a time, so they will not be read.}}'**
  String scanScreenPdfPicturesNotRead(int count, int max);

  /// No description provided for @websiteMenuNotFound.
  ///
  /// In en, this message translates to:
  /// **'Komeet could not find a menu it can read on {site}.'**
  String websiteMenuNotFound(String site);

  /// No description provided for @websitePageNotFound.
  ///
  /// In en, this message translates to:
  /// **'Page not found on {site}. Check the address.'**
  String websitePageNotFound(String site);

  /// No description provided for @websiteDisallowedByRobots.
  ///
  /// In en, this message translates to:
  /// **'{site} asks apps like Komeet not to read its pages, so Komeet does not.'**
  String websiteDisallowedByRobots(String site);

  /// No description provided for @websiteJsOnlyPage.
  ///
  /// In en, this message translates to:
  /// **'{site} only shows its menu with JavaScript, which Komeet cannot read yet.'**
  String websiteJsOnlyPage(String site);

  /// No description provided for @websiteUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet could not reach {site}. Check the address and try again later, or paste or photograph the menu in the Scan tab.'**
  String websiteUnreachable(String site);

  /// A restaurant website answered and refused to be read: a 401, 403, 429 or 451, or a bot protection's challenge (issue #617). No Try again is offered: asking again gets the same answer.
  ///
  /// In en, this message translates to:
  /// **'{site} turned Komeet\'s request away, so its menu cannot be read from the site. Paste or photograph the menu in the Scan tab instead.'**
  String websiteRefused(String site);

  /// No description provided for @websiteTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The menu on {site} is too large for Komeet to read.'**
  String websiteTooLarge(String site);

  /// No description provided for @websiteRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Komeet read {site} a moment ago. Wait a minute, then try again.'**
  String websiteRateLimited(String site);

  /// No description provided for @websiteNoServerTitle.
  ///
  /// In en, this message translates to:
  /// **'Websites not available'**
  String get websiteNoServerTitle;

  /// A restaurant's website opened in a build with no Komeet server (architecture.md D73). Only the server reads a website; nothing was sent. Names pasting only, since a photograph needs the server too.
  ///
  /// In en, this message translates to:
  /// **'This version of Komeet is not connected to Komeet\'s server, which reads restaurant websites, so {site} was not read. Paste the menu\'s text in the Scan tab instead.'**
  String websiteNoServer(String site);

  /// No description provided for @websiteNoConsentTitle.
  ///
  /// In en, this message translates to:
  /// **'Analysis is off'**
  String get websiteNoConsentTitle;

  /// A restaurant's website opened while analysis is off in Settings (architecture.md D73): Komeet's server reads and analyses it in one request, so nothing is sent without the consent.
  ///
  /// In en, this message translates to:
  /// **'Analysis is off, so nothing was sent and {site} was not read. Paste the menu\'s text in the Scan tab, or allow analysis in Settings.'**
  String websiteNoConsent(String site);

  /// No description provided for @websitePdfUnread.
  ///
  /// In en, this message translates to:
  /// **'The menu on {site} is a PDF, which only Komeet\'s server can read, and it could not be read now. Try again later.'**
  String websitePdfUnread(String site);

  /// No description provided for @websitePdfUnreadBecause.
  ///
  /// In en, this message translates to:
  /// **'The menu on {site} is a PDF, which only Komeet\'s server can read. {why}'**
  String websitePdfUnreadBecause(String site, String why);

  /// No description provided for @websitePdfWhyNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Reading PDFs is not available on this build or server.'**
  String get websitePdfWhyNotConfigured;

  /// No description provided for @websitePdfWhyOffline.
  ///
  /// In en, this message translates to:
  /// **'You look offline. Reconnect, then try again.'**
  String get websitePdfWhyOffline;

  /// No description provided for @websitePdfWhyTimeout.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server took too long to read it. Try again.'**
  String get websitePdfWhyTimeout;

  /// No description provided for @websitePdfWhyRateLimited.
  ///
  /// In en, this message translates to:
  /// **'This device has reached Komeet\'s limit for now. Try again later.'**
  String get websitePdfWhyRateLimited;

  /// No description provided for @websitePdfWhyBadResponse.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server gave an unusable answer. Try again.'**
  String get websitePdfWhyBadResponse;

  /// No description provided for @websitePdfWhyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server is busy right now. Try again in a minute.'**
  String get websitePdfWhyUnavailable;

  /// No description provided for @websitePdfWhyNoDishesFound.
  ///
  /// In en, this message translates to:
  /// **'No dishes could be read from it.'**
  String get websitePdfWhyNoDishesFound;

  /// No description provided for @websitePdfWhyBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached. Try again.'**
  String get websitePdfWhyBackendUnreachable;

  /// No description provided for @websitePdfWhyConsentWithheld.
  ///
  /// In en, this message translates to:
  /// **'Allow analysis in Settings to read it.'**
  String get websitePdfWhyConsentWithheld;

  /// No description provided for @websitePdfWhyTooLarge.
  ///
  /// In en, this message translates to:
  /// **'It is too large for Komeet\'s server.'**
  String get websitePdfWhyTooLarge;

  /// No description provided for @websitePdfWhyUnsupportedLanguage.
  ///
  /// In en, this message translates to:
  /// **'It is in English, and Komeet reads Hebrew menus only for now.'**
  String get websitePdfWhyUnsupportedLanguage;

  /// No description provided for @websitePdfWhyOtherLanguage.
  ///
  /// In en, this message translates to:
  /// **'It is not in Hebrew, and Komeet reads Hebrew menus only for now.'**
  String get websitePdfWhyOtherLanguage;

  /// No description provided for @fetchFailedBackendRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server has had many requests from this device in the last minute. Wait a minute, then try again.'**
  String get fetchFailedBackendRateLimited;

  /// No description provided for @scanPickCameraDenied.
  ///
  /// In en, this message translates to:
  /// **'Komeet is not allowed to use the camera. Allow camera access in your device settings, then try again.'**
  String get scanPickCameraDenied;

  /// No description provided for @scanPickLibraryDenied.
  ///
  /// In en, this message translates to:
  /// **'Komeet is not allowed to open your photos or files. Allow access in your device settings, then try again.'**
  String get scanPickLibraryDenied;

  /// No description provided for @scanPickFailed.
  ///
  /// In en, this message translates to:
  /// **'The file could not be opened. Try again.'**
  String get scanPickFailed;

  /// No description provided for @scanPickNotAnImage.
  ///
  /// In en, this message translates to:
  /// **'That file is not a photo, so it was not added. Choose a JPEG, PNG or WebP picture.'**
  String get scanPickNotAnImage;

  /// No description provided for @scanPickNotAPdf.
  ///
  /// In en, this message translates to:
  /// **'That file is not a PDF, so it was not added.'**
  String get scanPickNotAPdf;

  /// Some files picked were not photos and were left out; the others were added (#588).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One file is not a photo, so it was not added.} other{{count} files are not photos, so they were not added.}}'**
  String scanPickSkipped(int count);

  /// No description provided for @scanQrAction.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get scanQrAction;

  /// No description provided for @scanQrTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get scanQrTitle;

  /// No description provided for @scanQrInstruction.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the QR code on the table.'**
  String get scanQrInstruction;

  /// No description provided for @scanQrCameraDenied.
  ///
  /// In en, this message translates to:
  /// **'Komeet cannot use the camera. Allow camera access in your device settings, or paste the menu link instead.'**
  String get scanQrCameraDenied;

  /// No description provided for @scanQrCameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The camera could not start. Close this screen and paste the menu link instead.'**
  String get scanQrCameraUnavailable;

  /// No description provided for @scanQrUnsupportedSource.
  ///
  /// In en, this message translates to:
  /// **'{name} menus are not supported yet. Photograph the menu instead.'**
  String scanQrUnsupportedSource(String name);

  /// No description provided for @scanQrPhotographInstead.
  ///
  /// In en, this message translates to:
  /// **'This QR code does not lead to a menu Komeet can read. Photograph the menu instead.'**
  String get scanQrPhotographInstead;

  /// No description provided for @hiddenCarbsSectionLabel.
  ///
  /// In en, this message translates to:
  /// **'Possible hidden carbs'**
  String get hiddenCarbsSectionLabel;

  /// No description provided for @hiddenCarbsCertaintySuspected.
  ///
  /// In en, this message translates to:
  /// **'Suspected'**
  String get hiddenCarbsCertaintySuspected;

  /// No description provided for @hiddenCarbsCertaintyLikely.
  ///
  /// In en, this message translates to:
  /// **'Likely'**
  String get hiddenCarbsCertaintyLikely;

  /// No description provided for @drinksGuideTitle.
  ///
  /// In en, this message translates to:
  /// **'Drinks guide'**
  String get drinksGuideTitle;

  /// The drinks guide's title for a person whose preferences ask for more than few carbs (issue #791).
  ///
  /// In en, this message translates to:
  /// **'Carbs in drinks'**
  String get drinksGuideTitleCarbs;

  /// Under drinksGuideTitleCarbs, over the guide's sections: a drink it calls fine may still go against another preference, such as cream for a vegan (issue #791).
  ///
  /// In en, this message translates to:
  /// **'This guide looks at carbs only, not at your other preferences.'**
  String get drinksGuideCarbsOnly;

  /// No description provided for @drinksGuideDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'Typical net-carb ranges per standard serving. All figures are estimates — actual values vary by brand, size, and recipe.'**
  String get drinksGuideDisclaimer;

  /// No description provided for @drinksGuideSectionOrderAsIs.
  ///
  /// In en, this message translates to:
  /// **'ORDER AS-IS'**
  String get drinksGuideSectionOrderAsIs;

  /// No description provided for @drinksGuideSectionSwap.
  ///
  /// In en, this message translates to:
  /// **'ASK FOR A SWAP'**
  String get drinksGuideSectionSwap;

  /// No description provided for @drinksGuideSectionSkip.
  ///
  /// In en, this message translates to:
  /// **'SKIP'**
  String get drinksGuideSectionSkip;

  /// No description provided for @drinksGuideCarbsSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Estimated net carbs, not confirmed: {range}'**
  String drinksGuideCarbsSemanticLabel(String range);

  /// What a screen reader says for a drink's Copy button in the drinks guide, naming the drink (issue #642).
  ///
  /// In en, this message translates to:
  /// **'Copy text for {drink}'**
  String drinksGuideCopySemanticLabel(String drink);

  /// The first tab's label: the restaurant map (issue #653).
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get mapNavLabel;

  /// No description provided for @mapSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search a restaurant by name'**
  String get mapSearchHint;

  /// No description provided for @mapSearchClear.
  ///
  /// In en, this message translates to:
  /// **'Clear the search'**
  String get mapSearchClear;

  /// Under the map's search field while a name is looked for among every restaurant on the map (D101). A draft.
  ///
  /// In en, this message translates to:
  /// **'Searching the whole map…'**
  String get mapSearchSearching;

  /// Over the rows of restaurants with the name typed that are not in the area shown (D101). A draft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 restaurant elsewhere on the map} other{{count} restaurants elsewhere on the map}}'**
  String mapSearchElsewhere(num count);

  /// Where a restaurant the search found is: the nearest city (D101). A draft.
  ///
  /// In en, this message translates to:
  /// **'Near {place}'**
  String mapSearchNear(String place);

  /// Under the rows of mapSearchElsewhere when only the best matches are listed (D101). A draft.
  ///
  /// In en, this message translates to:
  /// **'More restaurants match. Type more of the name.'**
  String get mapSearchMore;

  /// Under the map's search field when the whole map was searched and nothing matches (D101). A draft.
  ///
  /// In en, this message translates to:
  /// **'No restaurant on the map has this name.'**
  String get mapSearchNone;

  /// Under the map's search field, before Retry; the reason is one of the mapReadFailure sentences (D101). A draft.
  ///
  /// In en, this message translates to:
  /// **'The whole map could not be searched. {reason}'**
  String mapSearchFailed(String reason);

  /// No description provided for @mapFiltersButton.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get mapFiltersButton;

  /// No description provided for @mapFiltersButtonCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Filters, 1 on} other{Filters, {count} on}}'**
  String mapFiltersButtonCount(num count);

  /// No description provided for @mapShowList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get mapShowList;

  /// No description provided for @mapShowMap.
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get mapShowMap;

  /// No description provided for @mapCentreOnMe.
  ///
  /// In en, this message translates to:
  /// **'Centre on my location'**
  String get mapCentreOnMe;

  /// No description provided for @mapLocationDenied.
  ///
  /// In en, this message translates to:
  /// **'Komeet cannot use your location. Choose a location instead.'**
  String get mapLocationDenied;

  /// No description provided for @mapLocationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Your location could not be found. Choose a location instead.'**
  String get mapLocationUnavailable;

  /// No description provided for @mapAround.
  ///
  /// In en, this message translates to:
  /// **'Around {place}'**
  String mapAround(String place);

  /// No description provided for @mapPinSemantic.
  ///
  /// In en, this message translates to:
  /// **'{name}, keto score {score}'**
  String mapPinSemantic(String name, String score);

  /// No description provided for @mapPinNoScoreSemantic.
  ///
  /// In en, this message translates to:
  /// **'{name}, no keto score yet'**
  String mapPinNoScoreSemantic(String name);

  /// No description provided for @mapPinSelectedHint.
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get mapPinSelectedHint;

  /// No description provided for @mapUnnamedRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Unnamed restaurant'**
  String get mapUnnamedRestaurant;

  /// No description provided for @mapNoScore.
  ///
  /// In en, this message translates to:
  /// **'No keto score yet'**
  String get mapNoScore;

  /// No description provided for @mapOpenMenu.
  ///
  /// In en, this message translates to:
  /// **'Open the menu'**
  String get mapOpenMenu;

  /// No description provided for @mapAboutPlace.
  ///
  /// In en, this message translates to:
  /// **'About this place'**
  String get mapAboutPlace;

  /// No description provided for @mapCloseCard.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get mapCloseCard;

  /// No description provided for @mapSourceScan.
  ///
  /// In en, this message translates to:
  /// **'Photographed or pasted'**
  String get mapSourceScan;

  /// No description provided for @mapSourceWebsite.
  ///
  /// In en, this message translates to:
  /// **'From the restaurant\'s website'**
  String get mapSourceWebsite;

  /// No description provided for @mapLoading.
  ///
  /// In en, this message translates to:
  /// **'Finding restaurants…'**
  String get mapLoading;

  /// No description provided for @mapNoBackendTitle.
  ///
  /// In en, this message translates to:
  /// **'No restaurants on the map yet'**
  String get mapNoBackendTitle;

  /// No description provided for @mapNoBackendBody.
  ///
  /// In en, this message translates to:
  /// **'Restaurants appear here when diners add their menus. Meanwhile, scan or paste a menu to check its dishes.'**
  String get mapNoBackendBody;

  /// No description provided for @mapScanAction.
  ///
  /// In en, this message translates to:
  /// **'Scan a menu'**
  String get mapScanAction;

  /// No description provided for @mapEmptyArea.
  ///
  /// In en, this message translates to:
  /// **'No restaurants here yet. Scan a menu to add the first.'**
  String get mapEmptyArea;

  /// No description provided for @mapNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No restaurant here matches your search and filters.'**
  String get mapNoMatches;

  /// Over the map, or in its List, while a filter about the chosen dietary preferences (D64) hides restaurants only because nobody has judged their dishes by them (issue #780). Before mapUncheckedShow. A draft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 place here has not been checked for your preferences yet.} other{{count} places here have not been checked for your preferences yet.}}'**
  String mapUncheckedHidden(num count);

  /// As mapUncheckedHidden, when no restaurant that was judged is left either (issue #780). A draft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{None of the places checked here match. 1 more has not been checked for your preferences yet.} other{None of the places checked here match. {count} more have not been checked for your preferences yet.}}'**
  String mapNoMatchesUnchecked(num count);

  /// After mapUncheckedHidden or mapNoMatchesUnchecked: shows those restaurants too, each with a dash for its number (issue #780). A draft.
  ///
  /// In en, this message translates to:
  /// **'Show them'**
  String get mapUncheckedShow;

  /// No description provided for @mapResetFilters.
  ///
  /// In en, this message translates to:
  /// **'Reset filters'**
  String get mapResetFilters;

  /// No description provided for @mapTruncated.
  ///
  /// In en, this message translates to:
  /// **'{count} restaurants shown here. Zoom in to see the rest.'**
  String mapTruncated(num count);

  /// A count bubble on the zoomed-out map (D48): its screen reader label.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 restaurant here. Zoom in to see it.} other{{count} restaurants here. Zoom in to see them.}}'**
  String mapClusterSemantic(num count);

  /// No description provided for @mapClustersTruncated.
  ///
  /// In en, this message translates to:
  /// **'This view is too wide to count every restaurant: only those near the middle are counted. Zoom in to see the rest.'**
  String get mapClustersTruncated;

  /// The List while the map shows count bubbles (D48).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 restaurant in view.} other{{count} restaurants in view.}} Zoom in on the map to list them and filter them.'**
  String mapClustersZoomIn(num count);

  /// After mapClustersZoomIn or mapClustersTruncated: moves the map to where most of the restaurants are, close enough to list them (issue #782). A draft.
  ///
  /// In en, this message translates to:
  /// **'Go to the restaurants'**
  String get mapClustersGo;

  /// No description provided for @mapFailureNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'This version of the app has no restaurant map.'**
  String get mapFailureNotConfigured;

  /// No description provided for @mapFailureTimeout.
  ///
  /// In en, this message translates to:
  /// **'The map\'s restaurants took too long to arrive.'**
  String get mapFailureTimeout;

  /// No description provided for @mapFailureUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached, so restaurants may be missing from the map.'**
  String get mapFailureUnreachable;

  /// No description provided for @mapFailureRateLimited.
  ///
  /// In en, this message translates to:
  /// **'The map was moved many times in a row. Wait a moment, then try again.'**
  String get mapFailureRateLimited;

  /// Follows a sentence saying why the server did not answer, when the map shows the restaurants saved with the app (issue #823).
  ///
  /// In en, this message translates to:
  /// **'The list shown may be out of date.'**
  String get mapMayBeOutdated;

  /// No description provided for @mapFailureNotFound.
  ///
  /// In en, this message translates to:
  /// **'This restaurant is no longer on the map.'**
  String get mapFailureNotFound;

  /// No description provided for @mapFailureBadResponse.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on Komeet\'s server. Try again in a moment.'**
  String get mapFailureBadResponse;

  /// Why one restaurant or its menu could not be read: on the restaurant page, and as mapOpenMenuFailed's reason (issue #788). A draft.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server took too long to answer.'**
  String get mapReadFailureTimeout;

  /// Beside mapReadFailureTimeout: says nothing about the map, which may be full of restaurants. A draft.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached.'**
  String get mapReadFailureUnreachable;

  /// Beside mapReadFailureTimeout. A draft.
  ///
  /// In en, this message translates to:
  /// **'Too many requests in a row. Wait a moment, then try again.'**
  String get mapReadFailureRateLimited;

  /// The map's link to Explore, whose page reads a restaurant's website or leads to the Scan tab (architecture.md D61). It named Wolt and 10bis until no device listed their venues.
  ///
  /// In en, this message translates to:
  /// **'More ways to open a menu'**
  String get mapExploreLink;

  /// No description provided for @mapFiltersTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter the map'**
  String get mapFiltersTitle;

  /// No description provided for @mapFiltersClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get mapFiltersClose;

  /// No description provided for @mapFiltersScoreHeading.
  ///
  /// In en, this message translates to:
  /// **'Keto score'**
  String get mapFiltersScoreHeading;

  /// No description provided for @mapFiltersAny.
  ///
  /// In en, this message translates to:
  /// **'Any'**
  String get mapFiltersAny;

  /// No description provided for @mapFiltersScoreAtLeast.
  ///
  /// In en, this message translates to:
  /// **'{score}+'**
  String mapFiltersScoreAtLeast(int score);

  /// No description provided for @mapFiltersScoreSemantic.
  ///
  /// In en, this message translates to:
  /// **'Keto score {score} or more'**
  String mapFiltersScoreSemantic(int score);

  /// No description provided for @mapFiltersDistanceHeading.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get mapFiltersDistanceHeading;

  /// No description provided for @mapFiltersDistanceKm.
  ///
  /// In en, this message translates to:
  /// **'{km} km'**
  String mapFiltersDistanceKm(int km);

  /// No description provided for @mapFiltersDistanceNeedsPlace.
  ///
  /// In en, this message translates to:
  /// **'Choose a location or centre the map on yours to filter by distance.'**
  String get mapFiltersDistanceNeedsPlace;

  /// No description provided for @mapFiltersShowOnlyHeading.
  ///
  /// In en, this message translates to:
  /// **'Show only'**
  String get mapFiltersShowOnlyHeading;

  /// No description provided for @mapFiltersOrderAsIs.
  ///
  /// In en, this message translates to:
  /// **'Has dishes to order as-is'**
  String get mapFiltersOrderAsIs;

  /// No description provided for @mapFiltersOrderAsIsCaption.
  ///
  /// In en, this message translates to:
  /// **'At least one dish needs no changes'**
  String get mapFiltersOrderAsIsCaption;

  /// No description provided for @mapFiltersSourceHeading.
  ///
  /// In en, this message translates to:
  /// **'Added from'**
  String get mapFiltersSourceHeading;

  /// No description provided for @mapFiltersSourceAny.
  ///
  /// In en, this message translates to:
  /// **'Anywhere'**
  String get mapFiltersSourceAny;

  /// No description provided for @mapFiltersReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get mapFiltersReset;

  /// No description provided for @mapFiltersApply.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No restaurants match} one{Show 1 restaurant} other{Show {count} restaurants}}'**
  String mapFiltersApply(num count);

  /// The filter sheet's main button in place of mapFiltersApply when how many restaurants match is not known: the map is zoomed out to count bubbles, or nobody has checked the places it would show (issue #783). A draft.
  ///
  /// In en, this message translates to:
  /// **'Apply filters'**
  String get mapFiltersApplyUncounted;

  /// No description provided for @mapChipScore.
  ///
  /// In en, this message translates to:
  /// **'Score {score}+'**
  String mapChipScore(int score);

  /// No description provided for @mapChipRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove the filter {name}'**
  String mapChipRemove(String name);

  /// No description provided for @mapRestaurantTitle.
  ///
  /// In en, this message translates to:
  /// **'Restaurant'**
  String get mapRestaurantTitle;

  /// No description provided for @mapRestaurantLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading the restaurant…'**
  String get mapRestaurantLoading;

  /// No description provided for @mapRestaurantScoreCaption.
  ///
  /// In en, this message translates to:
  /// **'Keto score, from the menu'**
  String get mapRestaurantScoreCaption;

  /// No description provided for @mapRestaurantNoAnalysis.
  ///
  /// In en, this message translates to:
  /// **'This menu has no verdicts yet. Open it to check its dishes.'**
  String get mapRestaurantNoAnalysis;

  /// No description provided for @mapRestaurantOpenFullMenu.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Open the full menu (1 dish)} other{Open the full menu ({count} dishes)}}'**
  String mapRestaurantOpenFullMenu(num count);

  /// No description provided for @mapRestaurantUpdated.
  ///
  /// In en, this message translates to:
  /// **'Menu added or updated on {date}'**
  String mapRestaurantUpdated(String date);

  /// No description provided for @mapRestaurantCountsHeading.
  ///
  /// In en, this message translates to:
  /// **'Dishes on this menu'**
  String get mapRestaurantCountsHeading;

  /// No description provided for @mapOpenMenuFailed.
  ///
  /// In en, this message translates to:
  /// **'The menu could not be opened. {reason}'**
  String mapOpenMenuFailed(String reason);

  /// On a restaurant's page: opens the sheet that reports the restaurant to Komeet's review queue (issue #660).
  ///
  /// In en, this message translates to:
  /// **'Report this restaurant'**
  String get reportRestaurantAction;

  /// No description provided for @reportSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'What is wrong with it?'**
  String get reportSheetTitle;

  /// No description provided for @reportSheetIntro.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s owner reviews every report. What you reported and the reason are kept, not who reported it. If you are signed in and report a diner\'s line, your sign-in is sent too, only to check whether the account is marked as trusted.'**
  String get reportSheetIntro;

  /// No description provided for @reportReasonIncorrect.
  ///
  /// In en, this message translates to:
  /// **'Wrong place, name or menu'**
  String get reportReasonIncorrect;

  /// No description provided for @reportReasonClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed for good'**
  String get reportReasonClosed;

  /// No description provided for @reportReasonOffensive.
  ///
  /// In en, this message translates to:
  /// **'Offensive or inappropriate'**
  String get reportReasonOffensive;

  /// No description provided for @reportReasonSpam.
  ///
  /// In en, this message translates to:
  /// **'Spam or advertising'**
  String get reportReasonSpam;

  /// No description provided for @reportReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get reportReasonOther;

  /// No description provided for @reportSend.
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get reportSend;

  /// No description provided for @reportSent.
  ///
  /// In en, this message translates to:
  /// **'Thank you. The report is waiting for review.'**
  String get reportSent;

  /// No description provided for @reportFailureNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'This version of Komeet has no server, so it cannot send reports.'**
  String get reportFailureNotConfigured;

  /// No description provided for @reportFailureBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached, so the report was not sent. Try again later.'**
  String get reportFailureBackendUnreachable;

  /// No description provided for @reportFailureTimeout.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server did not answer in time, so the report was not sent. Try again.'**
  String get reportFailureTimeout;

  /// No description provided for @reportFailureRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many reports from this device for now. Wait a while and try again.'**
  String get reportFailureRateLimited;

  /// No description provided for @reportFailureNotFound.
  ///
  /// In en, this message translates to:
  /// **'This is no longer on the map, so there is nothing to report.'**
  String get reportFailureNotFound;

  /// No description provided for @reportFailureAppNotVerified.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not confirm this is the official Komeet app, so the report was not sent. Update the app, then try again.'**
  String get reportFailureAppNotVerified;

  /// No description provided for @reportFailureBadResponse.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on Komeet\'s server, so the report was not sent. Try again.'**
  String get reportFailureBadResponse;

  /// The owner's review queue page (issue #660), reached at /admin with the operator token.
  ///
  /// In en, this message translates to:
  /// **'Review queue'**
  String get moderationTitle;

  /// No description provided for @moderationIntro.
  ///
  /// In en, this message translates to:
  /// **'Reports and contributions wait here for the owner\'s decision. Enter the operator token to open the queue. It stays in this page\'s memory and is forgotten when you leave.'**
  String get moderationIntro;

  /// No description provided for @moderationTokenLabel.
  ///
  /// In en, this message translates to:
  /// **'Operator token'**
  String get moderationTokenLabel;

  /// No description provided for @moderationUnlock.
  ///
  /// In en, this message translates to:
  /// **'Open the queue'**
  String get moderationUnlock;

  /// No description provided for @moderationLock.
  ///
  /// In en, this message translates to:
  /// **'Lock the queue'**
  String get moderationLock;

  /// No description provided for @moderationRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get moderationRefresh;

  /// No description provided for @moderationShowLog.
  ///
  /// In en, this message translates to:
  /// **'Log'**
  String get moderationShowLog;

  /// No description provided for @moderationShowQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get moderationShowQueue;

  /// No description provided for @moderationWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting: {count}'**
  String moderationWaiting(int count);

  /// No description provided for @moderationOverdueCount.
  ///
  /// In en, this message translates to:
  /// **'Overdue: {count}'**
  String moderationOverdueCount(int count);

  /// No description provided for @moderationReviewWithin.
  ///
  /// In en, this message translates to:
  /// **'Decide within {hours} hours'**
  String moderationReviewWithin(int hours);

  /// No description provided for @moderationEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing is waiting for review.'**
  String get moderationEmpty;

  /// No description provided for @moderationMore.
  ///
  /// In en, this message translates to:
  /// **'More items are waiting. Decide on these to see the rest.'**
  String get moderationMore;

  /// No description provided for @moderationKindRestaurantReport.
  ///
  /// In en, this message translates to:
  /// **'Restaurant report'**
  String get moderationKindRestaurantReport;

  /// No description provided for @moderationKindOther.
  ///
  /// In en, this message translates to:
  /// **'Contribution: {kind}'**
  String moderationKindOther(String kind);

  /// No description provided for @moderationReports.
  ///
  /// In en, this message translates to:
  /// **'Reported {count} times'**
  String moderationReports(int count);

  /// No description provided for @moderationAuthor.
  ///
  /// In en, this message translates to:
  /// **'From {nickname}'**
  String moderationAuthor(String nickname);

  /// No description provided for @moderationAuthorAnonymous.
  ///
  /// In en, this message translates to:
  /// **'From an anonymous contributor'**
  String get moderationAuthorAnonymous;

  /// No description provided for @moderationNoAccount.
  ///
  /// In en, this message translates to:
  /// **'Sent without an account'**
  String get moderationNoAccount;

  /// No description provided for @moderationWaitingSince.
  ///
  /// In en, this message translates to:
  /// **'Waiting since {date}'**
  String moderationWaitingSince(String date);

  /// No description provided for @moderationDue.
  ///
  /// In en, this message translates to:
  /// **'Due {date}'**
  String moderationDue(String date);

  /// No description provided for @moderationOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get moderationOverdue;

  /// No description provided for @moderationActionTakeDown.
  ///
  /// In en, this message translates to:
  /// **'Take off the map'**
  String get moderationActionTakeDown;

  /// No description provided for @moderationActionDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get moderationActionDismiss;

  /// No description provided for @moderationActionApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get moderationActionApprove;

  /// No description provided for @moderationActionReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get moderationActionReject;

  /// No description provided for @moderationActionRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get moderationActionRemove;

  /// No description provided for @moderationActionEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get moderationActionEdit;

  /// No description provided for @moderationActionKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep shown'**
  String get moderationActionKeep;

  /// No description provided for @moderationStillShown.
  ///
  /// In en, this message translates to:
  /// **'Still shown: reported by someone you have not marked trusted, so it stays until you decide'**
  String get moderationStillShown;

  /// No description provided for @moderationTakeDownWarning.
  ///
  /// In en, this message translates to:
  /// **'Every menu of this restaurant is deleted from the map. Anyone can add it again later.'**
  String get moderationTakeDownWarning;

  /// No description provided for @moderationNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Note for the log (optional)'**
  String get moderationNoteLabel;

  /// No description provided for @moderationConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get moderationConfirm;

  /// No description provided for @moderationDone.
  ///
  /// In en, this message translates to:
  /// **'Done.'**
  String get moderationDone;

  /// No description provided for @moderationLogEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing is logged yet.'**
  String get moderationLogEmpty;

  /// No description provided for @moderationLogFailed.
  ///
  /// In en, this message translates to:
  /// **'The log could not be read. {reason}'**
  String moderationLogFailed(String reason);

  /// No description provided for @moderationFailureNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'This version of Komeet has no server, so there is no queue.'**
  String get moderationFailureNotConfigured;

  /// No description provided for @moderationFailureBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached, or it has no review queue.'**
  String get moderationFailureBackendUnreachable;

  /// No description provided for @moderationFailureTimeout.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server did not answer in time. Try again.'**
  String get moderationFailureTimeout;

  /// No description provided for @moderationFailureTokenRejected.
  ///
  /// In en, this message translates to:
  /// **'The server refused this token.'**
  String get moderationFailureTokenRejected;

  /// No description provided for @moderationFailureTooManyAttempts.
  ///
  /// In en, this message translates to:
  /// **'Too many wrong tokens. The server stopped listening for a while.'**
  String get moderationFailureTooManyAttempts;

  /// No description provided for @moderationFailureServerNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'The server has no operator token set, so its queue is closed.'**
  String get moderationFailureServerNotConfigured;

  /// No description provided for @moderationFailureNotFound.
  ///
  /// In en, this message translates to:
  /// **'This item is no longer there.'**
  String get moderationFailureNotFound;

  /// No description provided for @moderationFailureAlreadyDecided.
  ///
  /// In en, this message translates to:
  /// **'This item was already decided. Refresh to see the queue as it is now.'**
  String get moderationFailureAlreadyDecided;

  /// No description provided for @moderationFailureNotEditable.
  ///
  /// In en, this message translates to:
  /// **'This item cannot be changed that way.'**
  String get moderationFailureNotEditable;

  /// No description provided for @moderationFailureBadResponse.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server answered in a way the app could not read.'**
  String get moderationFailureBadResponse;

  /// No description provided for @moderationCorrectionWarning.
  ///
  /// In en, this message translates to:
  /// **'Approving changes this restaurant\'s name, address or city on the map for everyone.'**
  String get moderationCorrectionWarning;

  /// No description provided for @moderationNewRestaurantWarning.
  ///
  /// In en, this message translates to:
  /// **'Approving only records the suggestion: adding the restaurant and its menu is still up to you.'**
  String get moderationNewRestaurantWarning;

  /// On the owner's review queue: the dish a suggested waiter line is for (issue #662).
  ///
  /// In en, this message translates to:
  /// **'For: {dish}'**
  String moderationForDish(String dish);

  /// On a restaurant's page: opens the sheet that suggests a better waiter line, an out-of-date menu or a correction (issue #662).
  ///
  /// In en, this message translates to:
  /// **'Suggest a change'**
  String get suggestChangeAction;

  /// No description provided for @suggestSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Suggest a change'**
  String get suggestSheetTitle;

  /// No description provided for @suggestSheetIntro.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s owner reviews every suggestion before anyone sees it. It shows under your nickname, or as anonymous.'**
  String get suggestSheetIntro;

  /// No description provided for @suggestKindWaiterLine.
  ///
  /// In en, this message translates to:
  /// **'A better line for the waiter'**
  String get suggestKindWaiterLine;

  /// No description provided for @suggestKindOutdatedMenu.
  ///
  /// In en, this message translates to:
  /// **'The menu is out of date'**
  String get suggestKindOutdatedMenu;

  /// No description provided for @suggestKindPlaceCorrection.
  ///
  /// In en, this message translates to:
  /// **'The name or place is wrong'**
  String get suggestKindPlaceCorrection;

  /// No description provided for @suggestKindNewRestaurant.
  ///
  /// In en, this message translates to:
  /// **'A restaurant to add'**
  String get suggestKindNewRestaurant;

  /// No description provided for @suggestDishLabel.
  ///
  /// In en, this message translates to:
  /// **'Dish'**
  String get suggestDishLabel;

  /// No description provided for @suggestWaiterLineLabel.
  ///
  /// In en, this message translates to:
  /// **'What to say to the waiter'**
  String get suggestWaiterLineLabel;

  /// No description provided for @suggestNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'What changed? (optional)'**
  String get suggestNoteLabel;

  /// No description provided for @suggestNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get suggestNameLabel;

  /// No description provided for @suggestAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get suggestAddressLabel;

  /// No description provided for @suggestCityLabel.
  ///
  /// In en, this message translates to:
  /// **'City'**
  String get suggestCityLabel;

  /// No description provided for @suggestLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Link to its menu or website (optional)'**
  String get suggestLinkLabel;

  /// No description provided for @suggestSend.
  ///
  /// In en, this message translates to:
  /// **'Send suggestion'**
  String get suggestSend;

  /// No description provided for @suggestSent.
  ///
  /// In en, this message translates to:
  /// **'Thank you. Your suggestion is waiting for review.'**
  String get suggestSent;

  /// No description provided for @suggestNoDishes.
  ///
  /// In en, this message translates to:
  /// **'This menu has no dishes to suggest a line for.'**
  String get suggestNoDishes;

  /// No description provided for @suggestProblemDishRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a dish.'**
  String get suggestProblemDishRequired;

  /// No description provided for @suggestProblemTextTooShort.
  ///
  /// In en, this message translates to:
  /// **'Write at least 5 characters.'**
  String get suggestProblemTextTooShort;

  /// No description provided for @suggestProblemTextTooLong.
  ///
  /// In en, this message translates to:
  /// **'Keep it to 300 characters or fewer.'**
  String get suggestProblemTextTooLong;

  /// No description provided for @suggestProblemFieldTooLong.
  ///
  /// In en, this message translates to:
  /// **'One of the fields is too long.'**
  String get suggestProblemFieldTooLong;

  /// No description provided for @suggestProblemNothingToChange.
  ///
  /// In en, this message translates to:
  /// **'Write the right name, address or city.'**
  String get suggestProblemNothingToChange;

  /// No description provided for @suggestProblemNameRequired.
  ///
  /// In en, this message translates to:
  /// **'A name is needed.'**
  String get suggestProblemNameRequired;

  /// No description provided for @suggestProblemLinkInvalid.
  ///
  /// In en, this message translates to:
  /// **'A link must start with https://.'**
  String get suggestProblemLinkInvalid;

  /// No description provided for @suggestProblemDishNotFound.
  ///
  /// In en, this message translates to:
  /// **'That dish is no longer on the menu.'**
  String get suggestProblemDishNotFound;

  /// No description provided for @suggestProblemOther.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server did not accept this suggestion as written.'**
  String get suggestProblemOther;

  /// No description provided for @suggestFailureNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'This version of Komeet has no server, so it cannot send suggestions.'**
  String get suggestFailureNotConfigured;

  /// No description provided for @suggestFailureSignInUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Suggestions need an account, and this version of Komeet has no sign-in.'**
  String get suggestFailureSignInUnavailable;

  /// No description provided for @suggestFailureSignedOut.
  ///
  /// In en, this message translates to:
  /// **'You were signed out. Sign in again to send a suggestion.'**
  String get suggestFailureSignedOut;

  /// No description provided for @suggestFailureBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached, so nothing was sent. Try again later.'**
  String get suggestFailureBackendUnreachable;

  /// No description provided for @suggestFailureTimeout.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server did not answer in time. Try again.'**
  String get suggestFailureTimeout;

  /// No description provided for @suggestFailureRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many suggestions from this device for now. Wait a while and try again.'**
  String get suggestFailureRateLimited;

  /// No description provided for @suggestFailureNotFound.
  ///
  /// In en, this message translates to:
  /// **'This restaurant is no longer on the map.'**
  String get suggestFailureNotFound;

  /// No description provided for @suggestFailureAppNotVerified.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not confirm this is the official Komeet app, so the suggestion was not sent. Update the app, then try again.'**
  String get suggestFailureAppNotVerified;

  /// No description provided for @suggestFailureBadResponse.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on Komeet\'s server, so the suggestion may not have been sent. Check My suggestions.'**
  String get suggestFailureBadResponse;

  /// No description provided for @suggestedLinesHeading.
  ///
  /// In en, this message translates to:
  /// **'Waiter lines from diners'**
  String get suggestedLinesHeading;

  /// Under an approved waiter line on a restaurant's page: the dish and the contributor's nickname (issue #662).
  ///
  /// In en, this message translates to:
  /// **'For {dish}, from {author}'**
  String suggestedLineBy(String dish, String author);

  /// No description provided for @suggestedLineAnonymous.
  ///
  /// In en, this message translates to:
  /// **'For {dish}, from an anonymous diner'**
  String suggestedLineAnonymous(String dish);

  /// No description provided for @suggestedOutdated.
  ///
  /// In en, this message translates to:
  /// **'Diners say this menu has been out of date since {date}.'**
  String suggestedOutdated(String date);

  /// No description provided for @reportLineAction.
  ///
  /// In en, this message translates to:
  /// **'Report this line'**
  String get reportLineAction;

  /// No description provided for @mySuggestionsTitle.
  ///
  /// In en, this message translates to:
  /// **'My suggestions'**
  String get mySuggestionsTitle;

  /// No description provided for @mySuggestionsSettingsHint.
  ///
  /// In en, this message translates to:
  /// **'What you suggested, and where each stands'**
  String get mySuggestionsSettingsHint;

  /// The My suggestions page opened with nobody signed in, over a Sign in button (issue #934).
  ///
  /// In en, this message translates to:
  /// **'Sign in to see your suggestions.'**
  String get mySuggestionsSignIn;

  /// No description provided for @mySuggestionsEmpty.
  ///
  /// In en, this message translates to:
  /// **'You have not suggested anything yet.'**
  String get mySuggestionsEmpty;

  /// No description provided for @mySuggestionStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting for review'**
  String get mySuggestionStatusPending;

  /// No description provided for @mySuggestionStatusApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get mySuggestionStatusApproved;

  /// No description provided for @mySuggestionStatusRejected.
  ///
  /// In en, this message translates to:
  /// **'Not accepted'**
  String get mySuggestionStatusRejected;

  /// No description provided for @mySuggestionStatusRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get mySuggestionStatusRemoved;

  /// No description provided for @mySuggestionSent.
  ///
  /// In en, this message translates to:
  /// **'Sent {date}'**
  String mySuggestionSent(String date);

  /// On the map's list: suggests a restaurant to add to the map (issue #662).
  ///
  /// In en, this message translates to:
  /// **'Suggest a restaurant'**
  String get suggestRestaurantAction;

  /// No description provided for @accountSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountSectionTitle;

  /// No description provided for @accountSectionNote.
  ///
  /// In en, this message translates to:
  /// **'An account lets you add tips, ratings and changes to the shared map. The map, the menus on it and My places never need one.'**
  String get accountSectionNote;

  /// No description provided for @accountSignInRow.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get accountSignInRow;

  /// No description provided for @accountSignInRowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'With Google, to contribute to the map'**
  String get accountSignInRowSubtitle;

  /// Shown only in a build that offers Apple sign-in too (architecture.md D70).
  ///
  /// In en, this message translates to:
  /// **'With Google or Apple, to contribute to the map'**
  String get accountSignInRowSubtitleWithApple;

  /// No description provided for @accountUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Signing in is not available yet.'**
  String get accountUnavailable;

  /// No description provided for @accountChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking your account…'**
  String get accountChecking;

  /// No description provided for @accountSignInTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to contribute'**
  String get accountSignInTitle;

  /// No description provided for @accountSignInBody.
  ///
  /// In en, this message translates to:
  /// **'You need an account to share a menu on the map or to suggest a change. The map, the menus on it and My places never need one.'**
  String get accountSignInBody;

  /// No description provided for @accountSignInPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Your contributions show a nickname you choose, or no name at all. Never your real name or email.'**
  String get accountSignInPrivacy;

  /// On the sign-in sheet, above the links to the privacy policy and the terms (architecture.md D102). It says in short what those texts say; change them together.
  ///
  /// In en, this message translates to:
  /// **'Google\'s sign-in service keeps your email address. Komeet\'s server does not. An account is for people aged 14 and over; under 18 you need a parent\'s or guardian\'s approval.'**
  String get accountSignInLegal;

  /// No description provided for @accountContinueGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get accountContinueGoogle;

  /// No description provided for @accountContinueApple.
  ///
  /// In en, this message translates to:
  /// **'Continue with Apple'**
  String get accountContinueApple;

  /// No description provided for @accountSigningIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get accountSigningIn;

  /// No description provided for @accountNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get accountNotNow;

  /// No description provided for @accountShownAs.
  ///
  /// In en, this message translates to:
  /// **'Your contributions show as {nickname}'**
  String accountShownAs(String nickname);

  /// No description provided for @accountShownAnonymous.
  ///
  /// In en, this message translates to:
  /// **'Your contributions show no name'**
  String get accountShownAnonymous;

  /// No description provided for @accountStayAnonymous.
  ///
  /// In en, this message translates to:
  /// **'Stay anonymous'**
  String get accountStayAnonymous;

  /// No description provided for @accountStayAnonymousSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Show no name beside your tips and ratings'**
  String get accountStayAnonymousSubtitle;

  /// No description provided for @accountNicknameLabel.
  ///
  /// In en, this message translates to:
  /// **'Nickname'**
  String get accountNicknameLabel;

  /// No description provided for @accountNicknameHelper.
  ///
  /// In en, this message translates to:
  /// **'3 to 24 letters, digits, spaces, _ - or .'**
  String get accountNicknameHelper;

  /// No description provided for @accountSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get accountSave;

  /// No description provided for @accountSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved.'**
  String get accountSaved;

  /// No description provided for @accountSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get accountSignOut;

  /// No description provided for @accountDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get accountDelete;

  /// No description provided for @accountDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get accountDeleteConfirmTitle;

  /// No description provided for @accountDeleteConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This deletes your account and your nickname from Komeet\'s server and signs you out. What you contributed, such as suggestions, waiter lines, reports and dishes you shared, stays, with nothing that names you. Your details can stay in Komeet\'s backups for up to 4 weeks. Google says that full deletion on its side can take up to 180 days. What is saved on this device stays. It cannot be undone.'**
  String get accountDeleteConfirmBody;

  /// No description provided for @accountDeleteConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get accountDeleteConfirmAction;

  /// No description provided for @accountDeleted.
  ///
  /// In en, this message translates to:
  /// **'Your account is deleted.'**
  String get accountDeleted;

  /// No description provided for @authFailureCancelled.
  ///
  /// In en, this message translates to:
  /// **'Sign-in was cancelled.'**
  String get authFailureCancelled;

  /// No description provided for @authFailureNetwork.
  ///
  /// In en, this message translates to:
  /// **'No connection to the sign-in service. Check your internet and try again.'**
  String get authFailureNetwork;

  /// No description provided for @authFailureNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Signing in is not set up in this version of Komeet yet.'**
  String get authFailureNotConfigured;

  /// No description provided for @authFailureRejected.
  ///
  /// In en, this message translates to:
  /// **'The sign-in was refused. Try again with another account.'**
  String get authFailureRejected;

  /// Shown only in a build that offers more than one way to sign in (architecture.md D70).
  ///
  /// In en, this message translates to:
  /// **'The sign-in was refused. If you signed in before with the other provider, use that one.'**
  String get authFailureRejectedOtherProvider;

  /// No description provided for @authFailureUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This way of signing in is not offered on this device.'**
  String get authFailureUnsupported;

  /// No description provided for @authFailureSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Nobody is signed in on this device.'**
  String get authFailureSignedOut;

  /// No description provided for @authFailurePopupBlocked.
  ///
  /// In en, this message translates to:
  /// **'Your browser blocked the sign-in window. Allow pop-ups for this site and try again.'**
  String get authFailurePopupBlocked;

  /// No description provided for @authFailureFailed.
  ///
  /// In en, this message translates to:
  /// **'Sign-in did not work. Try again.'**
  String get authFailureFailed;

  /// No description provided for @accountFailureNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'This version of Komeet has no server, so accounts are not available.'**
  String get accountFailureNotConfigured;

  /// No description provided for @accountFailureSignedOut.
  ///
  /// In en, this message translates to:
  /// **'You were signed out. Sign in again.'**
  String get accountFailureSignedOut;

  /// No description provided for @accountFailureBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached. Try again later.'**
  String get accountFailureBackendUnreachable;

  /// No description provided for @accountFailureTimeout.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server did not answer in time. Try again.'**
  String get accountFailureTimeout;

  /// No description provided for @accountFailureRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many tries for now. Wait a minute and try again.'**
  String get accountFailureRateLimited;

  /// No description provided for @accountFailureServerNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server does not offer accounts yet.'**
  String get accountFailureServerNotConfigured;

  /// No description provided for @accountFailureIdentityUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The sign-in service is not answering Komeet\'s server right now. Try again later.'**
  String get accountFailureIdentityUnavailable;

  /// No description provided for @accountFailureNicknameTooShort.
  ///
  /// In en, this message translates to:
  /// **'A nickname needs at least 3 characters.'**
  String get accountFailureNicknameTooShort;

  /// No description provided for @accountFailureNicknameTooLong.
  ///
  /// In en, this message translates to:
  /// **'A nickname can have at most 24 characters.'**
  String get accountFailureNicknameTooLong;

  /// No description provided for @accountFailureNicknameCharacters.
  ///
  /// In en, this message translates to:
  /// **'Use letters, digits, spaces, _ - or ., starting with a letter or a digit.'**
  String get accountFailureNicknameCharacters;

  /// No description provided for @accountFailureNicknameReserved.
  ///
  /// In en, this message translates to:
  /// **'Komeet keeps that nickname. Choose another.'**
  String get accountFailureNicknameReserved;

  /// No description provided for @accountFailureNicknameRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a nickname, or stay anonymous.'**
  String get accountFailureNicknameRequired;

  /// No description provided for @accountFailureAppNotVerified.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not confirm this is the official Komeet app. Update the app, then try again.'**
  String get accountFailureAppNotVerified;

  /// No description provided for @accountFailureBadResponse.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on Komeet\'s server. Try again.'**
  String get accountFailureBadResponse;

  /// The history sync (architecture.md D104): the pass ended, so nothing new is taken.
  ///
  /// In en, this message translates to:
  /// **'Syncing needs a pass that has not ended. What the account already keeps can still be read here.'**
  String get accountFailurePassRequired;

  /// The history sync (architecture.md D104): someone else signed in on this device.
  ///
  /// In en, this message translates to:
  /// **'This device synced with another account, so sync was switched off and nothing was mixed. Switch it on again to sync with this account.'**
  String get accountFailureOtherAccount;

  /// The history sync (architecture.md D104): the backend's limit for one account.
  ///
  /// In en, this message translates to:
  /// **'The account keeps as much as it can. Remove some dishes or notes, then try again.'**
  String get accountFailureHistoryFull;

  /// The switch in Settings' account group (architecture.md D104).
  ///
  /// In en, this message translates to:
  /// **'Sync between my devices'**
  String get historySyncTitle;

  /// Under the sync switch, before and after it is on: what is sent and what is not.
  ///
  /// In en, this message translates to:
  /// **'Keeps a copy on Komeet\'s server of the restaurants you liked, the dishes you marked, your usual orders and your notes, so that you see them on every device you sign in on. Other users do not see the copy. The menus you opened, your preferences and your position are not sent.'**
  String get historySyncWhat;

  /// Under the sync switch.
  ///
  /// In en, this message translates to:
  /// **'A note is kept just as you wrote it, so it is better not to write medical details in one.'**
  String get historySyncMedical;

  /// The sync switch's status line while it works.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get historySyncWorking;

  /// The sync switch's status line after a sync that worked.
  ///
  /// In en, this message translates to:
  /// **'Up to date.'**
  String get historySyncDone;

  /// Shown in Settings while signed out on a device with the sync on.
  ///
  /// In en, this message translates to:
  /// **'Sync between your devices is on, and waits until you sign in again.'**
  String get historySyncPaused;

  /// The dialog behind switching the sync off.
  ///
  /// In en, this message translates to:
  /// **'Turn sync off?'**
  String get historySyncOffTitle;

  /// The dialog behind switching the sync off.
  ///
  /// In en, this message translates to:
  /// **'What is on this device stays. The copy in your account stays too, unless you delete it. Deleting it also stops sync on your other devices, and each of them keeps what it has.'**
  String get historySyncOffBody;

  /// Switches the sync off and keeps the account's copy.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get historySyncOffAction;

  /// Switches the sync off and deletes the account's copy.
  ///
  /// In en, this message translates to:
  /// **'Turn off and delete the copy'**
  String get historySyncOffDeleteAction;

  /// Shown after the copy was deleted.
  ///
  /// In en, this message translates to:
  /// **'The copy in your account is deleted.'**
  String get historySyncCopyDeleted;

  /// A row under the sync switch while the sync is off on this device: another device may still have made a copy.
  ///
  /// In en, this message translates to:
  /// **'Delete the copy in my account'**
  String get historySyncDeleteCopy;

  /// The dialog behind the row that deletes the copy.
  ///
  /// In en, this message translates to:
  /// **'Delete the copy in your account?'**
  String get historySyncDeleteCopyTitle;

  /// The dialog behind the row that deletes the copy.
  ///
  /// In en, this message translates to:
  /// **'The copy is deleted from Komeet\'s server and sync stops on your other devices. Each device keeps what it has.'**
  String get historySyncDeleteCopyBody;

  /// Added to the dialog that clears the saved menus, while the sync is on.
  ///
  /// In en, this message translates to:
  /// **'Sync is on, so it is switched off first: the copy in your account stays, and so does what is on your other devices.'**
  String get historySyncClearNote;

  /// Added to the dialog that deletes the account, in a build that offers the sync.
  ///
  /// In en, this message translates to:
  /// **'The copy that sync keeps in your account is deleted too.'**
  String get historySyncAccountDeleteNote;

  /// In place of myPlacesIntro while the sync is on.
  ///
  /// In en, this message translates to:
  /// **'Restaurants you liked and what worked for you there. Kept on this device, with a copy in your account.'**
  String get myPlacesIntroSynced;

  /// In place of myPlacesFeedbackPrivacy while the sync is on.
  ///
  /// In en, this message translates to:
  /// **'Your answer is kept on this device, with a copy in your account.'**
  String get myPlacesFeedbackPrivacySynced;

  /// In place of dishConfirmPrivacyShared while the sync is on.
  ///
  /// In en, this message translates to:
  /// **'Only that it worked is shared with others, as a count. The rest is kept on this device, with a copy in your account.'**
  String get dishConfirmPrivacySharedSynced;

  /// DRAFT copy, not yet signed off by the owner (issue #664). The paywall's title and the Settings row that opens it.
  ///
  /// In en, this message translates to:
  /// **'Komeet Premium'**
  String get premiumTitle;

  /// DRAFT copy (issue #664). The Settings group holding the Komeet Premium row.
  ///
  /// In en, this message translates to:
  /// **'Premium'**
  String get premiumSectionTitle;

  /// DRAFT copy (issue #664). The small lock mark beside a control the free plan locks.
  ///
  /// In en, this message translates to:
  /// **'Premium'**
  String get premiumMark;

  /// DRAFT copy (issue #664). Under the Settings row, while Premium is not active.
  ///
  /// In en, this message translates to:
  /// **'Synced history, offline menus and advanced filters'**
  String get premiumSettingsHint;

  /// DRAFT copy (issue #664). Under the Settings row, while Premium is active.
  ///
  /// In en, this message translates to:
  /// **'Premium is on'**
  String get premiumSettingsActive;

  /// DRAFT copy (issue #664). Why the paywall opened: the sync gate.
  ///
  /// In en, this message translates to:
  /// **'Syncing your history across devices is part of Premium.'**
  String get paywallReasonSync;

  /// DRAFT copy (issue #664). Why the paywall opened: Recent's Keep.
  ///
  /// In en, this message translates to:
  /// **'Keeping a menu to open offline is part of Premium.'**
  String get paywallReasonOffline;

  /// DRAFT copy (issue #664). Why the paywall opened: an advanced map filter.
  ///
  /// In en, this message translates to:
  /// **'This filter is part of Premium.'**
  String get paywallReasonFilters;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'Everything you need to find what to eat stays free. Premium adds a few conveniences and helps keep Komeet running.'**
  String get paywallIntro;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'What Premium adds'**
  String get paywallFeaturesHeading;

  /// DRAFT copy (issue #664). Synced history (#658, architecture.md D104).
  ///
  /// In en, this message translates to:
  /// **'Your history backed up, and on all your devices'**
  String get paywallFeatureSync;

  /// DRAFT copy (issue #664). Offline use: Recent's Keep.
  ///
  /// In en, this message translates to:
  /// **'Keep menus to open with no connection'**
  String get paywallFeatureOffline;

  /// DRAFT copy (issue #664). Advanced filters.
  ///
  /// In en, this message translates to:
  /// **'More filters on the map'**
  String get paywallFeatureFilters;

  /// DRAFT copy (issue #664). Under a Premium feature that is not built yet.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get paywallFeatureSoon;

  /// DRAFT copy (issue #664). The owner's public promise: the community and scans stay free (#649).
  ///
  /// In en, this message translates to:
  /// **'Always free: the map, every menu and every scan, what to say to the waiter, and everything the community adds.'**
  String get paywallFreeForever;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'Choose a plan'**
  String get paywallPlansHeading;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'Yearly'**
  String get paywallPlanYearly;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get paywallPlanMonthly;

  /// DRAFT copy (issue #664). The store's price, or the owner's planned price until the store answers.
  ///
  /// In en, this message translates to:
  /// **'{price} a year'**
  String paywallPricePerYear(String price);

  /// DRAFT copy (issue #664). The store's price, or the owner's planned price until the store answers.
  ///
  /// In en, this message translates to:
  /// **'{price} a month'**
  String paywallPricePerMonth(String price);

  /// What a screen reader says for a plan.
  ///
  /// In en, this message translates to:
  /// **'{plan}, {price}'**
  String paywallPlanLabel(String plan, String price);

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'Subscribe'**
  String get paywallSubscribe;

  /// DRAFT copy (issue #664). The stores require a way to restore.
  ///
  /// In en, this message translates to:
  /// **'Restore purchases'**
  String get paywallRestore;

  /// DRAFT copy (issue #664). Closes the paywall; the action that opened it does not go ahead.
  ///
  /// In en, this message translates to:
  /// **'Continue with the free plan'**
  String get paywallContinueFree;

  /// DRAFT copy (issue #664). The renewal terms the stores require next to a subscription.
  ///
  /// In en, this message translates to:
  /// **'Billed through the App Store or Google Play. Premium is a continuing subscription with no fixed term: it renews until you cancel, and you can cancel any time in your store account. In the first 14 days you get a full refund; after that, a refund for the unused part. We remind you 30 to 60 days before a yearly renewal.'**
  String get paywallBilling;

  /// Shown only in a build that previews Premium with no store (issue #664), never in a store build.
  ///
  /// In en, this message translates to:
  /// **'Preview: no store is connected, so nothing is charged. Subscribing turns Premium on until the app restarts.'**
  String get paywallPreview;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'Premium is on. Thank you!'**
  String get paywallActive;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'No Premium subscription was found for this store account.'**
  String get paywallRestoredNone;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'The purchase was cancelled, so nothing was charged.'**
  String get paywallCancelled;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'Your purchase is waiting for the store to approve it. Premium turns on once it does.'**
  String get paywallPending;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'Premium isn\'t sold in this version of Komeet.'**
  String get paywallFailedNotSold;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'The store can\'t be reached on this device right now, so nothing was charged.'**
  String get paywallFailedStoreUnavailable;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'This plan isn\'t on sale in the store yet, so nothing was charged.'**
  String get paywallFailedProductNotFound;

  /// DRAFT copy (issue #664).
  ///
  /// In en, this message translates to:
  /// **'The store reported a problem with the purchase. Try again.'**
  String get paywallFailedStoreError;

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17). The yearly plan's price line when it has a free trial.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, one{1 day free} other{{days} days free}}, then {price} a year'**
  String paywallTrialThenPerYear(int days, String price);

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'The free trial is on the yearly plan. We remind you two days before it ends; cancel before then and nothing is charged.'**
  String get paywallTrialTerms;

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17). Why the paywall opened unasked: sign-in on a second device.
  ///
  /// In en, this message translates to:
  /// **'You\'re signed in on another device too. Premium keeps your history the same on all of them.'**
  String get paywallMilestoneSecondDevice;

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17). Why the paywall opened unasked: the third day with a menu opened.
  ///
  /// In en, this message translates to:
  /// **'You\'ve opened menus on three different days. Premium keeps the menus you choose, to open with no connection.'**
  String get paywallMilestoneThirdMenuDay;

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17). Why the paywall opened unasked: the fifth liked restaurant.
  ///
  /// In en, this message translates to:
  /// **'Five places in My places. Premium backs them up, so a new phone starts with them.'**
  String get paywallMilestoneFifthPlace;

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17). Why the paywall opened unasked: a menu failed to load offline.
  ///
  /// In en, this message translates to:
  /// **'That menu couldn\'t load without a connection. With Premium, the menus you keep open offline.'**
  String get paywallMilestoneOffline;

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17). A reminder before the trial's first charge; not a paywall.
  ///
  /// In en, this message translates to:
  /// **'Your free trial ends on {date}'**
  String premiumReminderTrialTitle(String date);

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Then {price} a year is charged through your store. Cancel before then and nothing is charged.'**
  String premiumReminderTrialBody(String price);

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17). A reminder 30 to 60 days before a yearly renewal; not a paywall.
  ///
  /// In en, this message translates to:
  /// **'Premium renews on {date}'**
  String premiumReminderRenewalTitle(String date);

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'{price} for another year is charged through your store. You can cancel any time before then.'**
  String premiumReminderRenewalBody(String price);

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17). Closes a reminder.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get premiumReminderDismiss;

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17). Opens the store's own subscriptions page, where Premium is cancelled.
  ///
  /// In en, this message translates to:
  /// **'Manage subscription'**
  String get premiumManageSubscription;

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'The store\'s subscriptions page couldn\'t open. Open it from your store app\'s account settings.'**
  String get premiumManageFailed;

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Free trial until {date}'**
  String premiumSettingsTrialEnds(String date);

  /// DRAFT copy (issue #664, D53, owner decisions of 2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Renews on {date}'**
  String premiumSettingsRenews(String date);

  /// No description provided for @dishConfirmShare.
  ///
  /// In en, this message translates to:
  /// **'Share with other diners'**
  String get dishConfirmShare;

  /// No description provided for @dishConfirmShareHint.
  ///
  /// In en, this message translates to:
  /// **'Adds you to the count of diners this dish worked for. The restaurant, the dish and a random number made on this device are sent, so that each device counts once. Your name is not sent, and a sent dish cannot be taken back. On until you turn it off; this device remembers your choice.'**
  String get dishConfirmShareHint;

  /// No description provided for @dishConfirmPrivacyShared.
  ///
  /// In en, this message translates to:
  /// **'Only that it worked is shared, as a count. The rest stays on this device.'**
  String get dishConfirmPrivacyShared;

  /// No description provided for @dishConfirmedCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 diner says it worked} other{{count} diners say it worked}}'**
  String dishConfirmedCount(int count);

  /// No description provided for @menuConfirmedDiners.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 diner shared what worked here} other{{count} diners shared what worked here}}'**
  String menuConfirmedDiners(int count);

  /// No description provided for @dishConfirmCounted.
  ///
  /// In en, this message translates to:
  /// **'Thanks. You are counted for this dish.'**
  String get dishConfirmCounted;

  /// No description provided for @dishConfirmRepeat.
  ///
  /// In en, this message translates to:
  /// **'You already shared this dish. It counts once.'**
  String get dishConfirmRepeat;

  /// No description provided for @dishConfirmFailureNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'This version of Komeet has no server, so sharing is not available.'**
  String get dishConfirmFailureNotConfigured;

  /// No description provided for @dishConfirmFailureTimeout.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server did not answer in time, so it was not shared. Try again.'**
  String get dishConfirmFailureTimeout;

  /// No description provided for @dishConfirmFailureBackendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not be reached, so it was not shared.'**
  String get dishConfirmFailureBackendUnreachable;

  /// No description provided for @dishConfirmFailureRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many shares for now. Try again later.'**
  String get dishConfirmFailureRateLimited;

  /// No description provided for @dishConfirmFailureRestaurantNotFound.
  ///
  /// In en, this message translates to:
  /// **'This restaurant is no longer on Komeet\'s map, so it was not shared.'**
  String get dishConfirmFailureRestaurantNotFound;

  /// No description provided for @dishConfirmFailureDishNotFound.
  ///
  /// In en, this message translates to:
  /// **'The shared menu no longer lists this dish, so it was not shared.'**
  String get dishConfirmFailureDishNotFound;

  /// No description provided for @dishConfirmFailureFull.
  ///
  /// In en, this message translates to:
  /// **'This restaurant cannot count more dishes for now.'**
  String get dishConfirmFailureFull;

  /// No description provided for @dishConfirmFailureRejected.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server refused this dish, so it was not shared.'**
  String get dishConfirmFailureRejected;

  /// No description provided for @dishConfirmFailureAppNotVerified.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server could not confirm this is the official Komeet app, so it was not shared. Update the app.'**
  String get dishConfirmFailureAppNotVerified;

  /// No description provided for @dishConfirmFailureNotOffered.
  ///
  /// In en, this message translates to:
  /// **'Komeet\'s server does not count shared dishes yet.'**
  String get dishConfirmFailureNotOffered;

  /// No description provided for @dishConfirmFailureBadResponse.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on Komeet\'s server, so it was not shared.'**
  String get dishConfirmFailureBadResponse;

  /// No description provided for @namePlaceShareFailedSignedOut.
  ///
  /// In en, this message translates to:
  /// **'The name is saved. Sign in to share menus on the map; until then the menu stays on this device.'**
  String get namePlaceShareFailedSignedOut;

  /// No description provided for @namePlaceDoneSentForReview.
  ///
  /// In en, this message translates to:
  /// **'Thanks! {name} already has a menu on the map, so yours goes to Komeet for review. The current menu stays until it is approved.'**
  String namePlaceDoneSentForReview(String name);

  /// No description provided for @namePlaceDoneKeptSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Named {name}. Sign in to put menus on the map; the menu stays on this device.'**
  String namePlaceDoneKeptSignedOut(String name);

  /// No description provided for @moderationKindMenuReplacement.
  ///
  /// In en, this message translates to:
  /// **'New menu for a place on the map'**
  String get moderationKindMenuReplacement;

  /// No description provided for @moderationDishCount.
  ///
  /// In en, this message translates to:
  /// **'{count} dishes'**
  String moderationDishCount(int count);

  /// No description provided for @moderationTrusted.
  ///
  /// In en, this message translates to:
  /// **'Trusted contributor'**
  String get moderationTrusted;

  /// No description provided for @moderationTrust.
  ///
  /// In en, this message translates to:
  /// **'Trust this contributor'**
  String get moderationTrust;

  /// No description provided for @moderationUntrust.
  ///
  /// In en, this message translates to:
  /// **'Stop trusting'**
  String get moderationUntrust;

  /// No description provided for @moderationTrustedTitle.
  ///
  /// In en, this message translates to:
  /// **'Trusted contributors'**
  String get moderationTrustedTitle;

  /// No description provided for @moderationTrustedIntro.
  ///
  /// In en, this message translates to:
  /// **'Their suggestions and new menus skip the queue. Only you add or remove someone here.'**
  String get moderationTrustedIntro;

  /// No description provided for @moderationTrustedEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nobody is trusted yet.'**
  String get moderationTrustedEmpty;

  /// No description provided for @moderationTrustedAnonymous.
  ///
  /// In en, this message translates to:
  /// **'An anonymous contributor'**
  String get moderationTrustedAnonymous;

  /// The dietary preferences picker (D64). The page's heading and browser-tab title. Approved in the mockup.
  ///
  /// In en, this message translates to:
  /// **'How do you eat?'**
  String get dietPreferencesTitle;

  /// The dietary preferences picker (D64). Approved in the mockup.
  ///
  /// In en, this message translates to:
  /// **'Pick what fits you. You can change it any time.'**
  String get dietPreferencesSubtitle;

  /// No description provided for @dietProfileKeto.
  ///
  /// In en, this message translates to:
  /// **'Keto'**
  String get dietProfileKeto;

  /// No description provided for @dietProfileKetoHint.
  ///
  /// In en, this message translates to:
  /// **'Very low carb'**
  String get dietProfileKetoHint;

  /// No description provided for @dietProfileLowCarb.
  ///
  /// In en, this message translates to:
  /// **'Low carb'**
  String get dietProfileLowCarb;

  /// No description provided for @dietProfileLowCarbHint.
  ///
  /// In en, this message translates to:
  /// **'Fewer carbs, without going keto'**
  String get dietProfileLowCarbHint;

  /// No description provided for @dietProfileNoAddedSugar.
  ///
  /// In en, this message translates to:
  /// **'No added sugar'**
  String get dietProfileNoAddedSugar;

  /// No description provided for @dietProfileNoAddedSugarHint.
  ///
  /// In en, this message translates to:
  /// **'Nothing sweetened'**
  String get dietProfileNoAddedSugarHint;

  /// No description provided for @dietProfileHighProtein.
  ///
  /// In en, this message translates to:
  /// **'High protein'**
  String get dietProfileHighProtein;

  /// No description provided for @dietProfileHighProteinHint.
  ///
  /// In en, this message translates to:
  /// **'Dishes built around protein'**
  String get dietProfileHighProteinHint;

  /// No description provided for @dietProfileDairyFree.
  ///
  /// In en, this message translates to:
  /// **'Dairy-free'**
  String get dietProfileDairyFree;

  /// No description provided for @dietProfileDairyFreeHint.
  ///
  /// In en, this message translates to:
  /// **'No milk, cheese, butter or cream'**
  String get dietProfileDairyFreeHint;

  /// No description provided for @dietProfileLactoseFree.
  ///
  /// In en, this message translates to:
  /// **'Lactose-free'**
  String get dietProfileLactoseFree;

  /// No description provided for @dietProfileLactoseFreeHint.
  ///
  /// In en, this message translates to:
  /// **'Butter and hard cheese are fine'**
  String get dietProfileLactoseFreeHint;

  /// No description provided for @dietProfileGlutenFree.
  ///
  /// In en, this message translates to:
  /// **'Gluten-free'**
  String get dietProfileGlutenFree;

  /// No description provided for @dietProfileGlutenFreeHint.
  ///
  /// In en, this message translates to:
  /// **'No wheat, barley or rye'**
  String get dietProfileGlutenFreeHint;

  /// No description provided for @dietProfileVegetarian.
  ///
  /// In en, this message translates to:
  /// **'Vegetarian'**
  String get dietProfileVegetarian;

  /// No description provided for @dietProfileVegetarianHint.
  ///
  /// In en, this message translates to:
  /// **'No meat or fish'**
  String get dietProfileVegetarianHint;

  /// No description provided for @dietProfilePescatarian.
  ///
  /// In en, this message translates to:
  /// **'Pescatarian'**
  String get dietProfilePescatarian;

  /// No description provided for @dietProfilePescatarianHint.
  ///
  /// In en, this message translates to:
  /// **'Fish, but no meat'**
  String get dietProfilePescatarianHint;

  /// No description provided for @dietProfileNoShellfish.
  ///
  /// In en, this message translates to:
  /// **'No shellfish'**
  String get dietProfileNoShellfish;

  /// No description provided for @dietProfileNoShellfishHint.
  ///
  /// In en, this message translates to:
  /// **'No shrimp, squid or mussels'**
  String get dietProfileNoShellfishHint;

  /// No description provided for @dietProfileVegan.
  ///
  /// In en, this message translates to:
  /// **'Vegan'**
  String get dietProfileVegan;

  /// No description provided for @dietProfileVeganHint.
  ///
  /// In en, this message translates to:
  /// **'Nothing from animals'**
  String get dietProfileVeganHint;

  /// No description provided for @dietProfilePaleo.
  ///
  /// In en, this message translates to:
  /// **'Paleo'**
  String get dietProfilePaleo;

  /// No description provided for @dietProfilePaleoHint.
  ///
  /// In en, this message translates to:
  /// **'No grains, legumes, dairy or sugar'**
  String get dietProfilePaleoHint;

  /// No description provided for @dietProfileWholeFood.
  ///
  /// In en, this message translates to:
  /// **'Whole food'**
  String get dietProfileWholeFood;

  /// No description provided for @dietProfileWholeFoodHint.
  ///
  /// In en, this message translates to:
  /// **'Nothing refined, deep-fried or processed'**
  String get dietProfileWholeFoodHint;

  /// The dietary preferences picker (D64). Under the list. The line for two is approved in the mockup; the lines for none, one and three or more are drafts.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Pick at least one.} =1{1 picked.} =2{2 picked. A dish has to fit both.} other{{count} picked. A dish has to fit all of them.}}'**
  String dietPreferencesPicked(int count);

  /// The dietary preferences picker (D64). Always shown. Approved in the mockup.
  ///
  /// In en, this message translates to:
  /// **'Preferences, not medical advice. Not for allergies or coeliac disease.'**
  String get dietPreferencesNotMedical;

  /// The dietary preferences picker (D64). The main button on first run. Approved in the mockup.
  ///
  /// In en, this message translates to:
  /// **'Show me where to eat'**
  String get dietPreferencesShow;

  /// The dietary preferences picker (D64). The main button when the page was opened from Settings, to which it returns. A draft.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get dietPreferencesSave;

  /// The dietary preferences picker (D64). The quiet button on first run: keeps keto alone. The Hebrew is a draft.
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get dietPreferencesSkip;

  /// The fixed safety wording of docs/DIET_PROFILES.md section 13; do not reword. {names} lists the chosen preferences among gluten-free, dairy-free, lactose-free and no shellfish. Approved word for word by the owner: gluten-free with dairy-free (2026-12-22); lactose-free, no shellfish, and the two together (2026-12-23, issue #841); every other mix of the four (2026-12-23, issue #872). lactose is yes when lactose-free is chosen, which names the intolerance. pronoun is masculine or feminine and is for the Hebrew alone: the two approved pairs differ in it.
  ///
  /// In en, this message translates to:
  /// **'This app reads menus, not kitchens. {names} here {count, plural, =1{is a preference} other{are preferences}}. Do not rely on this app if you have {lactose, select, yes{a lactose intolerance, } other{}}coeliac disease, an allergy or any medical diet. It cannot see cross-contamination, a shared fryer, or an ingredient the menu does not list. Always ask the restaurant.'**
  String dietSafetyNotice(
    String names,
    int count,
    String pronoun,
    String lactose,
  );

  /// One name inside dietSafetyNotice, mid-sentence.
  ///
  /// In en, this message translates to:
  /// **'gluten-free'**
  String get dietSafetyNameGlutenFree;

  /// No description provided for @dietSafetyNameDairyFree.
  ///
  /// In en, this message translates to:
  /// **'dairy-free'**
  String get dietSafetyNameDairyFree;

  /// No description provided for @dietSafetyNameLactoseFree.
  ///
  /// In en, this message translates to:
  /// **'lactose-free'**
  String get dietSafetyNameLactoseFree;

  /// No description provided for @dietSafetyNameNoShellfish.
  ///
  /// In en, this message translates to:
  /// **'“no shellfish”'**
  String get dietSafetyNameNoShellfish;

  /// Adds a name that is not the last to the list in dietSafetyNotice.
  ///
  /// In en, this message translates to:
  /// **'{names}, {next}'**
  String dietSafetyNamesNext(String names, String next);

  /// Adds the last name to the list in dietSafetyNotice.
  ///
  /// In en, this message translates to:
  /// **'{names} and {last}'**
  String dietSafetyNamesLast(String names, String last);

  /// Settings' first card (D64), naming the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'My preferences'**
  String get settingsDietTitle;

  /// Settings' preferences card. Shown only in a build that offers the preferences. The Hebrew is a draft.
  ///
  /// In en, this message translates to:
  /// **'Every menu and the map are judged by these.'**
  String get settingsDietNote;

  /// Settings' preferences card: opens the picker. The Hebrew is a draft.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get settingsDietChange;

  /// Badge and counter tile for a dish that suits every chosen dietary preference as it is.
  ///
  /// In en, this message translates to:
  /// **'Suitable'**
  String get dietVerdictSuitable;

  /// Badge and counter tile for a dish that suits the chosen preferences after a change or a question.
  ///
  /// In en, this message translates to:
  /// **'With a change'**
  String get dietVerdictWithChange;

  /// Badge for a dish that suits the chosen preferences if the waiter's answer is the right one.
  ///
  /// In en, this message translates to:
  /// **'Ask first'**
  String get dietVerdictAskFirst;

  /// Badge and counter tile for a dish that does not suit the chosen preferences.
  ///
  /// In en, this message translates to:
  /// **'Not suitable'**
  String get dietVerdictNotSuitable;

  /// The share of a menu's dishes that suit the chosen preferences, the large number of its badge.
  ///
  /// In en, this message translates to:
  /// **'{percent}%'**
  String dietFitPercent(int percent);

  /// The small label under dietFitPercent.
  ///
  /// In en, this message translates to:
  /// **'Fit you'**
  String get dietFitLabel;

  /// What a screen reader hears for the badge of dietFitPercent and dietFitLabel.
  ///
  /// In en, this message translates to:
  /// **'{percent}% of the dishes fit your preferences'**
  String dietFitSemanticLabel(int percent);

  /// What a screen reader hears for the chips of the chosen preferences on a menu. names is a comma-separated list.
  ///
  /// In en, this message translates to:
  /// **'Your preferences: {names}'**
  String dietChosenSemanticLabel(String names);

  /// Opens the preferences from a menu.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get dietEditAction;

  /// What a screen reader hears for dietEditAction.
  ///
  /// In en, this message translates to:
  /// **'Edit your preferences'**
  String get dietEditSemanticLabel;

  /// Heading over the lines that ask for a change.
  ///
  /// In en, this message translates to:
  /// **'Say to the waiter'**
  String get dietSayToWaiter;

  /// Heading over the lines that only ask a question.
  ///
  /// In en, this message translates to:
  /// **'Ask the waiter'**
  String get dietAskWaiter;

  /// Opens the full-screen card with the lines for the waiter.
  ///
  /// In en, this message translates to:
  /// **'Show as a waiter card'**
  String get dietShowWaiterCard;

  /// Badge beside the verdict of a dish with a lot of protein.
  ///
  /// In en, this message translates to:
  /// **'High protein'**
  String get dietHighProtein;

  /// Why a dish is not simply suitable. evidence is the menu's own words, as in 'Dairy: parmesan'.
  ///
  /// In en, this message translates to:
  /// **'{group}: {evidence}'**
  String dietReasonEvidence(String group, String evidence);

  /// Why a dish needs a question: such dishes often hold the ingredient, and the menu does not say.
  ///
  /// In en, this message translates to:
  /// **'{group}: not written, worth asking'**
  String dietReasonPossible(String group);

  /// Why a dish does not simply suit low carb.
  ///
  /// In en, this message translates to:
  /// **'Carbs'**
  String get dietReasonCarbs;

  /// Why a dish is not simply keto. reason is a short sentence.
  ///
  /// In en, this message translates to:
  /// **'Keto: {reason}'**
  String dietReasonKeto(String reason);

  /// Why a dish does not suit high protein.
  ///
  /// In en, this message translates to:
  /// **'Little protein'**
  String get dietReasonProteinLow;

  /// Why a dish suits high protein only with an addition.
  ///
  /// In en, this message translates to:
  /// **'Some protein, but not a lot'**
  String get dietReasonProteinMedium;

  /// Why a dish has to be asked about.
  ///
  /// In en, this message translates to:
  /// **'The menu says too little'**
  String get dietReasonUnknown;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Dairy'**
  String get dietGroupDairy;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Gluten'**
  String get dietGroupGluten;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Grains'**
  String get dietGroupGrains;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'White flour or rice'**
  String get dietGroupRefinedGrain;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Legumes'**
  String get dietGroupLegumes;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Meat'**
  String get dietGroupMeat;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Fish or seafood'**
  String get dietGroupFishSeafood;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Shellfish'**
  String get dietGroupShellfish;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Egg'**
  String get dietGroupEgg;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Honey'**
  String get dietGroupHoney;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Sugar'**
  String get dietGroupAddedSugar;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Deep-fried'**
  String get dietGroupDeepFried;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Processed meat'**
  String get dietGroupProcessedMeat;

  /// An ingredient a dietary preference avoids, as a dish card names it.
  ///
  /// In en, this message translates to:
  /// **'Gelatin'**
  String get dietGroupGelatin;

  /// On the card of a dish that does not fit because its bread is the dish (a sandwich, a wrap, a taco), and for no other reason. The owner's words of 2026-12-23 (D80); she approved the English the same evening (issue #872).
  ///
  /// In en, this message translates to:
  /// **'The bread is part of the dish. Look for a similar salad or plate on the menu.'**
  String get dietBreadIsTheDish;

  /// A remark on a dish that does not change its verdict.
  ///
  /// In en, this message translates to:
  /// **'Legumes: on low carb, some people eat them and some avoid them.'**
  String get dietNoteLowCarbLegumes;

  /// A remark on a dish that does not change its verdict.
  ///
  /// In en, this message translates to:
  /// **'A little butter or ghee, which is dairy. Worth asking if it can be made with oil.'**
  String get dietNoteDairyCookingFat;

  /// A remark on a dish that does not change its verdict.
  ///
  /// In en, this message translates to:
  /// **'Butter: it depends on your version of paleo.'**
  String get dietNotePaleoButter;

  /// A remark on a dish that does not change its verdict.
  ///
  /// In en, this message translates to:
  /// **'Honey: it depends on your version of paleo.'**
  String get dietNotePaleoHoney;

  /// A remark on a dish that does not change its verdict.
  ///
  /// In en, this message translates to:
  /// **'Date syrup or maple: it depends on your version of paleo.'**
  String get dietNotePaleoSyrup;

  /// A remark on a dish that does not change its verdict.
  ///
  /// In en, this message translates to:
  /// **'Sausage or cured meat: it depends on your version of paleo.'**
  String get dietNotePaleoProcessedMeat;

  /// A remark on a dish that does not change its verdict (approved by the owner, issue #843).
  ///
  /// In en, this message translates to:
  /// **'Potato: it depends on your version of paleo.'**
  String get dietNotePaleoPotato;

  /// A remark on a dish that suits lactose-free: its cheese has a little lactose. {food} is the menu's own word for it, such as Mozzarella (approved by the owner, issue #843).
  ///
  /// In en, this message translates to:
  /// **'{food}: a little lactose'**
  String dietNoteLowLactose(String food);

  /// Stands for {food} in dietNoteLowLactose when the menu gave no word of its own. DRAFT until the owner approves it.
  ///
  /// In en, this message translates to:
  /// **'Cheese'**
  String get dietNoteLowLactoseCheese;

  /// Why a menu shows no verdicts under the chosen dietary preferences. The build or the server cannot read dishes for other preferences.
  ///
  /// In en, this message translates to:
  /// **'For now the app can judge menus for keto only, so this one is shown without verdicts.'**
  String get dietFactsNotConfigured;

  /// Why a menu shows no verdicts under the chosen dietary preferences. The server's monthly money limit is reached.
  ///
  /// In en, this message translates to:
  /// **'New menus cannot be checked for your preferences until next month. This one is shown without verdicts.'**
  String get dietFactsBudgetSpent;

  /// Why a menu shows no verdicts under the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'Allow analysis in Settings to check this menu for your preferences.'**
  String get dietFactsConsentWithheld;

  /// Why a menu shows no verdicts under the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'You are offline, so this menu could not be checked for your preferences.'**
  String get dietFactsOffline;

  /// Why a menu shows no verdicts under the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'Checking this menu took too long. It is shown without verdicts.'**
  String get dietFactsTimeout;

  /// Why a menu shows no verdicts under the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'This device has checked as many new menus as it can for now. Try again later.'**
  String get dietFactsRateLimited;

  /// Why a menu shows no verdicts under the chosen dietary preferences. Nothing on it could be read, and the server will not try again for a day. No Retry is offered.
  ///
  /// In en, this message translates to:
  /// **'The dishes on this menu could not be read. It is shown without verdicts. Open it again tomorrow for another try.'**
  String get dietFactsNothingRead;

  /// Why a menu shows no verdicts under the chosen dietary preferences. The server's answer was unusable.
  ///
  /// In en, this message translates to:
  /// **'The dishes on this menu could not be read. It is shown without verdicts.'**
  String get dietFactsBadResponse;

  /// Why a menu shows no verdicts under the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'The server could not be reached, so this menu is shown without verdicts.'**
  String get dietFactsBackendUnreachable;

  /// Why a menu shows no verdicts under the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'The server is busy right now, so this menu is shown without verdicts. Try again in a minute.'**
  String get dietFactsUnavailable;

  /// Why a menu shows no verdicts under the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'This menu is too large to be checked. It is shown without verdicts.'**
  String get dietFactsTooLarge;

  /// Why a menu shows no verdicts under the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'No dishes were found on this menu.'**
  String get dietFactsNoDishes;

  /// Why a menu shows no verdicts under the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'This menu is in English. Only Hebrew menus can be checked for now, so it shows no verdicts.'**
  String get dietFactsEnglish;

  /// Why a menu shows no verdicts under the chosen dietary preferences.
  ///
  /// In en, this message translates to:
  /// **'This menu is not in Hebrew. Only Hebrew menus can be checked for now, so it shows no verdicts.'**
  String get dietFactsOtherLanguage;

  /// Over the dish list, filtered to suitable dishes.
  ///
  /// In en, this message translates to:
  /// **'Showing dishes that suit you'**
  String get dietShowingSuitable;

  /// Over the dish list, filtered to dishes that need a change.
  ///
  /// In en, this message translates to:
  /// **'Showing dishes that need a change or a question'**
  String get dietShowingWithChange;

  /// Over the dish list, filtered to unsuitable dishes.
  ///
  /// In en, this message translates to:
  /// **'Showing dishes that do not suit you'**
  String get dietShowingNotSuitable;

  /// Over the dish list, filtered to suitable dishes and dishes that need a change.
  ///
  /// In en, this message translates to:
  /// **'Showing dishes that suit you, as they are or with a change'**
  String get dietShowingSuitableOrChange;

  /// What the green verdict means, in the legend.
  ///
  /// In en, this message translates to:
  /// **'Nothing on the menu goes against your preferences.'**
  String get dietLegendSuitable;

  /// What the amber verdict means, in the legend.
  ///
  /// In en, this message translates to:
  /// **'It suits you after a change or a question: the card says which.'**
  String get dietLegendWithChange;

  /// What the red verdict means, in the legend.
  ///
  /// In en, this message translates to:
  /// **'What goes against your preferences is part of the dish.'**
  String get dietLegendNotSuitable;

  /// Closes the legend.
  ///
  /// In en, this message translates to:
  /// **'A dish has to suit every preference you chose. The verdicts are worked out from the menu\'s text alone.'**
  String get dietLegendNote;

  /// The map under the chosen dietary preferences (D64). The chip over the map that shows only restaurants with dishes that suit the person. Approved in the mockup.
  ///
  /// In en, this message translates to:
  /// **'Fits me'**
  String get mapFitsMe;

  /// The map under the chosen dietary preferences (D64). A small note over the pins. Approved in the mockup; the Hebrew is a draft.
  ///
  /// In en, this message translates to:
  /// **'Pins: % of dishes that fit you'**
  String get mapFitPinsNote;

  /// The map under the chosen dietary preferences (D64). On a restaurant's card. The line for several is approved in the mockup; the others and the Hebrew are drafts.
  ///
  /// In en, this message translates to:
  /// **'{suitable, plural, =0{No dish fits you as it is} =1{1 dish fits you} other{{suitable} dishes fit you}} · {withChange} with a change'**
  String mapFitCounts(int suitable, int withChange);

  /// The map under the chosen dietary preferences (D64). Under a restaurant's counts. names is the chosen preferences joined by a plus sign. Approved in the mockup; the Hebrew is a draft.
  ///
  /// In en, this message translates to:
  /// **'Counted for {names}.'**
  String mapFitCountedFor(String names);

  /// The map under the chosen dietary preferences (D64). In place of the percentage on a card whose dishes were not judged by the preferences. A draft.
  ///
  /// In en, this message translates to:
  /// **'Not checked yet'**
  String get mapFitUnknown;

  /// The map under the chosen dietary preferences (D64). On a restaurant's card and page, in place of its counts. A draft.
  ///
  /// In en, this message translates to:
  /// **'This menu has not been checked for your preferences yet. Open it to check its dishes.'**
  String get mapFitUnknownBody;

  /// The map under the chosen dietary preferences (D64). Beside the percentage on a restaurant's page. A draft.
  ///
  /// In en, this message translates to:
  /// **'Dishes that fit your preferences as they are'**
  String get mapFitCaption;

  /// The map under the chosen dietary preferences (D64). What a screen reader hears for a pin.
  ///
  /// In en, this message translates to:
  /// **'{name}, {percent}% of the dishes fit you'**
  String mapPinFitSemantic(String name, int percent);

  /// The map under the chosen dietary preferences (D64). What a screen reader hears for a pin with no number.
  ///
  /// In en, this message translates to:
  /// **'{name}, not checked for your preferences yet'**
  String mapPinNoFitSemantic(String name);

  /// The map under the chosen dietary preferences (D64). The filter sheet's first switch. Approved in the mockup.
  ///
  /// In en, this message translates to:
  /// **'Matches my preferences'**
  String get mapFiltersMatchTitle;

  /// The map under the chosen dietary preferences (D64). Under mapFiltersMatchTitle. Approved in the mockup.
  ///
  /// In en, this message translates to:
  /// **'Only places with dishes that fit you'**
  String get mapFiltersMatchCaption;

  /// The map under the chosen dietary preferences (D64). The filter sheet's heading over the lowest percentage. Approved in the mockup.
  ///
  /// In en, this message translates to:
  /// **'Dishes that fit you'**
  String get mapFiltersFitHeading;

  /// The map under the chosen dietary preferences (D64). One step of the lowest percentage.
  ///
  /// In en, this message translates to:
  /// **'{percent}%+'**
  String mapFiltersFitAtLeast(int percent);

  /// The map under the chosen dietary preferences (D64). What a screen reader hears for mapFiltersFitAtLeast.
  ///
  /// In en, this message translates to:
  /// **'{percent}% or more of the dishes fit you'**
  String mapFiltersFitSemantic(int percent);

  /// The map under the chosen dietary preferences (D64). Under the lowest percentage. Approved in the mockup.
  ///
  /// In en, this message translates to:
  /// **'The number on each pin is the % of dishes that fit you.'**
  String get mapFiltersFitCaption;

  /// The map under the chosen dietary preferences (D64). The removable chip of the lowest percentage. A draft.
  ///
  /// In en, this message translates to:
  /// **'{percent}%+ fit you'**
  String mapChipFit(int percent);

  /// A row of the Recent tab under the chosen dietary preferences (D64), when the device holds no verdicts for its menu. A draft.
  ///
  /// In en, this message translates to:
  /// **'Not checked for your preferences on this device.'**
  String get savedNotCheckedForYou;

  /// No description provided for @dishReportAction.
  ///
  /// In en, this message translates to:
  /// **'Report a wrong mark'**
  String get dishReportAction;

  /// No description provided for @dishReportActionSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Report that {dish} is marked wrong'**
  String dishReportActionSemanticLabel(String dish);

  /// No description provided for @dishReportDoneSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'You reported {dish}'**
  String dishReportDoneSemanticLabel(String dish);

  /// No description provided for @dishReportDone.
  ///
  /// In en, this message translates to:
  /// **'You reported this dish'**
  String get dishReportDone;

  /// No description provided for @dishReportTitle.
  ///
  /// In en, this message translates to:
  /// **'What is wrong here?'**
  String get dishReportTitle;

  /// No description provided for @dishReportShown.
  ///
  /// In en, this message translates to:
  /// **'Marked in the app: {verdict}'**
  String dishReportShown(String verdict);

  /// No description provided for @dishReportShownModifiable.
  ///
  /// In en, this message translates to:
  /// **'With a change or a question'**
  String get dishReportShownModifiable;

  /// No description provided for @dishReportUnsuitable.
  ///
  /// In en, this message translates to:
  /// **'Something in it does not suit'**
  String get dishReportUnsuitable;

  /// No description provided for @dishReportSuitable.
  ///
  /// In en, this message translates to:
  /// **'It does suit'**
  String get dishReportSuitable;

  /// No description provided for @dishReportWaiterLine.
  ///
  /// In en, this message translates to:
  /// **'The line for the waiter is wrong'**
  String get dishReportWaiterLine;

  /// No description provided for @dishReportMisread.
  ///
  /// In en, this message translates to:
  /// **'The name or description was misread'**
  String get dishReportMisread;

  /// No description provided for @dishReportContains.
  ///
  /// In en, this message translates to:
  /// **'What is in it? (optional)'**
  String get dishReportContains;

  /// No description provided for @dishContentSugar.
  ///
  /// In en, this message translates to:
  /// **'Sugar'**
  String get dishContentSugar;

  /// No description provided for @dishContentFlour.
  ///
  /// In en, this message translates to:
  /// **'Flour or bread'**
  String get dishContentFlour;

  /// No description provided for @dishContentDairy.
  ///
  /// In en, this message translates to:
  /// **'Dairy'**
  String get dishContentDairy;

  /// No description provided for @dishContentEgg.
  ///
  /// In en, this message translates to:
  /// **'Egg'**
  String get dishContentEgg;

  /// No description provided for @dishContentMeat.
  ///
  /// In en, this message translates to:
  /// **'Meat or poultry'**
  String get dishContentMeat;

  /// No description provided for @dishContentFish.
  ///
  /// In en, this message translates to:
  /// **'Fish'**
  String get dishContentFish;

  /// No description provided for @dishContentShellfish.
  ///
  /// In en, this message translates to:
  /// **'Shellfish'**
  String get dishContentShellfish;

  /// No description provided for @dishReportPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Only the dish, its mark and what you chose are kept, with the restaurant\'s name if the menu is on the map. Not who reported, and not your preferences.'**
  String get dishReportPrivacy;

  /// No description provided for @moderationKindDishReport.
  ///
  /// In en, this message translates to:
  /// **'Wrong mark on a dish'**
  String get moderationKindDishReport;

  /// No description provided for @moderationDishShown.
  ///
  /// In en, this message translates to:
  /// **'Shown: {counts}'**
  String moderationDishShown(String counts);

  /// No description provided for @moderationDishContains.
  ///
  /// In en, this message translates to:
  /// **'Reporters say it holds: {counts}'**
  String moderationDishContains(String counts);

  /// No description provided for @moderationActionUphold.
  ///
  /// In en, this message translates to:
  /// **'Confirm the mistake'**
  String get moderationActionUphold;

  /// No description provided for @moderationUpholdNote.
  ///
  /// In en, this message translates to:
  /// **'This records the mistake so that it can be fixed. Nothing changes in the app by itself.'**
  String get moderationUpholdNote;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'This code is not right. Check it and try again.'**
  String get accountFailurePassCodeUnknown;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'This code was used already. Each code works once.'**
  String get accountFailurePassCodeUsed;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'This code is too old and no longer works.'**
  String get accountFailurePassCodeEnded;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Your pass is deleted too, with the new menus left in it. It cannot be given back.'**
  String get accountDeletePassLost;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'This menu is new here, and checking a new menu takes a free account. The map and the menus on it stay open to everyone.'**
  String get dietFactsSignInRequired;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'You have used your free new menus. A code for a pass opens more. The map and the menus on it stay free.'**
  String get dietFactsTasteSpent;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'You have opened all the new menus of your pass. Another code opens more. The map and the menus on it stay free.'**
  String get dietFactsPassSpent;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'You have opened all the new menus your pass gives for now. There will be more on {date}. The map and the menus on it stay free.'**
  String dietFactsPassSpentUntil(String date);

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No free new menus left} one{1 free new menu left} other{{count} free new menus left}}'**
  String menusLeftFree(int count);

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No new menus left in your pass for now} one{1 new menu left in your pass} other{{count} new menus left in your pass}}'**
  String menusLeftPass(int count);

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'The map and the menus on it are free and are not counted.'**
  String get menusLeftFreeNote;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Your pass is open until {date}.'**
  String menusLeftPassUntil(String date);

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Your pass is open until {date}. More new menus come on {again}.'**
  String menusLeftPassAgain(String date, String again);

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Enter a code'**
  String get passCodeAction;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Enter the code of your pass'**
  String get passCodeTitle;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get passCodeLabel;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'12 letters and digits. Each code works once.'**
  String get passCodeHelper;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Open the pass'**
  String get passCodeOpen;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Codes for passes'**
  String get moderationPassTitle;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Make a code and send it to the person who paid.'**
  String get moderationPassIntro;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Code for 30 days'**
  String get moderationPassDays30;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Code for a year'**
  String get moderationPassYear;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Copy it now: it is not kept anywhere and cannot be shown again. It works once, within a year.'**
  String get moderationPassOnce;

  /// The limit on new menus and the pass (architecture.md D105).
  ///
  /// In en, this message translates to:
  /// **'Passes are switched off on this server, so a code would open nothing.'**
  String get moderationFailurePassesOff;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'he'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'he':
      return AppLocalizationsHe();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
