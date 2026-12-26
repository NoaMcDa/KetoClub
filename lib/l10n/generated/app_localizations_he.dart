// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hebrew (`he`).
class AppLocalizationsHe extends AppLocalizations {
  AppLocalizationsHe([String locale = 'he']) : super(locale);

  @override
  String get settingsTitle => 'הגדרות';

  @override
  String get actionRetry => 'נסו שוב';

  @override
  String get actionReport => 'דיווח על התקלה';

  @override
  String get actionOpenSettings => 'פתיחת ההגדרות';

  @override
  String get actionCopy => 'העתקה';

  @override
  String get actionCopied => 'הועתק';

  @override
  String get actionRefreshMenu => 'רענון התפריט';

  @override
  String get actionBackToExplore => 'חזרה לגילוי';

  @override
  String get actionBackToScan => 'חזרה לסריקה';

  @override
  String get actionCopyLink => 'העתקת הקישור';

  @override
  String get linkCopied => 'הקישור הועתק.';

  @override
  String get linkCopyFailed => 'לא ניתן היה להעתיק את הקישור כאן.';

  @override
  String get actionOpenScan => 'הדבקה או סריקה של תפריט';

  @override
  String get offlineBannerMessage => 'אין חיבור לאינטרנט.';

  @override
  String get actionShareMenu => 'שיתוף התפריט';

  @override
  String get menuShareCopied =>
      'אי אפשר לשתף מכאן, ולכן סיכום התפריט הועתק. הדביקו אותו איפה שתרצו לשתף.';

  @override
  String get menuShareFailed =>
      'לא ניתן היה לשתף או להעתיק כאן את סיכום התפריט.';

  @override
  String get actionMoreMenuOptions => 'אפשרויות נוספות';

  @override
  String get actionCancel => 'ביטול';

  @override
  String get venueSearchLabelWeb => 'האתר של המסעדה';

  @override
  String get venueSearchHintWeb => 'www.restaurant.co.il';

  @override
  String get venueSearchInvalidWeb =>
      'זו לא כתובת של אתר. הדביקו כתובת כמו www.restaurant.co.il, או השתמשו בלשונית הסריקה.';

  @override
  String get venueSearchOpenLink => 'פתיחת הקישור';

  @override
  String venueSearchContinueWith(String venue) {
    return 'המשיכו עם $venue';
  }

  @override
  String get menuLoading => 'קורא את התפריט…';

  @override
  String get menuEmpty => 'בתפריט הזה אין מנות.';

  @override
  String get menuProgressAnalysing => 'מנתח את התפריט…';

  @override
  String get menuProgressApplyingRules => 'מפעיל את הכללים…';

  @override
  String get filterGreenOnly => 'רק מנות להזמנה כמו שהן';

  @override
  String get filterGreenAndYellow => 'כמו שהן ועם שינוי';

  @override
  String get filterAll => 'הכול';

  @override
  String redGroupTitle(int count) {
    return 'לדלג ($count)';
  }

  @override
  String unclassifiedTitle(int count) {
    return 'לא נקראו ($count)';
  }

  @override
  String get unclassifiedExplain =>
      'Komeet ראה את המנות האלה אבל לא הצליח לסווג אותן. קראו אותן בעצמכם לפני שאתם מזמינים.';

  @override
  String get unclassifiedBadge => 'לא סווג';

  @override
  String get engineChipRules => 'כללים';

  @override
  String get rulesNotVerifiedHint => 'תוצאה על בסיס מילות מפתח בלבד.';

  @override
  String cachedFrom(String date) {
    return 'מוצג התפריט שנשמר בתאריך $date.';
  }

  @override
  String get verdictOrderAsIs => 'להזמין כמו שהוא';

  @override
  String get verdictModifiable => 'עם שינויים';

  @override
  String get verdictNonKeto => 'לדלג';

  @override
  String get dishCardFullScreen => 'מסך מלא';

  @override
  String dishCardFullScreenSemanticLabel(String dish) {
    return 'הצגת כרטיס למלצר עבור $dish';
  }

  @override
  String get waiterCardTitle => 'זה מה שאומרים למלצר';

  @override
  String get settingsAiPrivacy => 'ניתוח ופרטיות';

  @override
  String get settingsConsentTitle => 'מה יוצא מהמכשיר הזה';

  @override
  String get settingsConsentBody =>
      'הניתוח בשרת של Komeet פועל כברירת מחדל: כשאתם פותחים או מדביקים תפריט, שמות המנות, התיאורים ושמות התוספות נשלחים לשרת של Komeet, שמנתח אותם בעצמו. גם עמודים שסרקתם וכתובת האתר של מסעדה נשלחים אליו לקריאה. תפריט משותף עם אחרים רק אם ציינתם מאיזו מסעדה הוא והשארתם את השיתוף מסומן: אז הוא מופיע במפה עם הניתוח שלו ועם השם והכתובת של המסעדה, בלי שום פרט שמזהה אתכם. בלי זה, תפריט שהדבקתם או סרקתם נשאר במכשיר הזה, ותפריט שנקרא מאתר נשמר בשרת אבל לא מופיע במפה. השרת עשוי גם לשמור את טקסט המנות ואת התוצאות שנתן, בלי שום פרט שמזהה אתכם, כדי למדוד ולשפר את המסווג שלו. כשאתם משתפים שמנה עבדה לכם, נשלח גם מספר אקראי שנוצר במכשיר הזה, רק כדי לספור כל מכשיר פעם אחת. אין מעקב אחרי השימוש שלכם באפליקציה. בטלו את הסימון כדי להשאיר כל תפריט במכשיר.';

  @override
  String settingsPhotosMayLeave(String provider) {
    return 'תמונות שקשה לקרוא יכולות להישלח לחברת $provider';
  }

  @override
  String settingsPhotosNote(String provider) {
    return 'כשקשה לקרוא תמונה של תפריט, השרת של Komeet שולח אותה לחברת $provider, שמודל הבינה המלאכותית שלה מעתיק ממנה את המנות ויכול לטעות. כל עוד זה כבוי, התמונות שלכם נקראות רק בשרת של Komeet.';
  }

  @override
  String photosQuestionTitle(String provider) {
    return 'אפשר לשלוח תמונות שקשה לקרוא לחברת $provider?';
  }

  @override
  String photosQuestionBody(String provider) {
    return 'השרת של Komeet קורא את התמונות שלכם בעצמו. כשקשה לקרוא תמונה, הוא יכול לשלוח אותה לחברת $provider, שמודל הבינה המלאכותית שלה מעתיק ממנה את המנות ויכול לטעות. כדאי לצלם רק את התפריט, בלי אנשים ובלי פרטים אישיים. אפשר לשנות את התשובה בהגדרות.';
  }

  @override
  String get photosQuestionAllow => 'אישור';

  @override
  String get photosQuestionServerOnly => 'לקרוא רק בשרת של Komeet';

  @override
  String get dishCardCopied => 'המנה נקראה מתמונה. כדאי לבדוק אותה בתפריט.';

  @override
  String get dishCardUnsure =>
      'היה קשה לקרוא את המנה הזאת בתמונה. כדאי לבדוק אותה בתפריט.';

  @override
  String factsProviderNote(String provider) {
    return 'יוצא מן הכלל אחד: כשאתם פותחים תפריט, השרת של Komeet שולח את שמות המנות, התיאורים, הכותרות והתוספות לחברת $provider, שמודל הבינה המלאכותית שלה קורא מה יש בכל מנה ויכול לטעות. לא נשלח איתם שום פרט שמזהה אתכם, את המסעדה או את ההעדפות שלכם.';
  }

  @override
  String get settingsConsentBodyOnDevice =>
      'הגרסה הזאת לא מחוברת לשרת של Komeet, ולכן כל תפריט מנותח על המכשיר הזה לפי הכללים של Komeet, ושום טקסט של מנה לא יוצא ממנו. אין איסוף נתונים. בטלו את הסימון כדי לכבות את הניתוח.';

  @override
  String get settingsConsentAccept => 'אישור ניתוח';

  @override
  String get consentTurnedOff =>
      'הניתוח בשרת של Komeet כבוי. מעכשיו התפריטים נשארים במכשיר.';

  @override
  String get consentTurnedOffOnDevice => 'הניתוח כבוי.';

  @override
  String get privacyTitle => 'מדיניות הפרטיות';

  @override
  String get legalLoadFailed =>
      'לא הצלחנו לטעון את הטקסט הזה. בדקו את החיבור לאינטרנט ונסו שוב.';

  @override
  String get legalOperatorMissing => '[שם מלא]';

  @override
  String get legalContactLink => 'טופס הפנייה';

  @override
  String get legalPrivacyLink => 'מדיניות הפרטיות';

  @override
  String get contactTitle => 'פנייה אלינו';

  @override
  String get contactIntro =>
      'לשאלה על הפרטים האישיים שלכם, למסעדה שצריך לתקן או להסיר, או לכל דבר אחר. לא צריך חשבון.';

  @override
  String get contactUnavailable =>
      'לגרסה הזו של Komeet אין טופס פנייה, ולכן אי אפשר לשלוח ממנה הודעה.';

  @override
  String get contactKindHeading => 'במה מדובר?';

  @override
  String get contactKindPrivacy => 'הפרטים האישיים שלי';

  @override
  String get contactKindRestaurant => 'תיקון או הסרה של מסעדה';

  @override
  String get contactKindOther => 'משהו אחר';

  @override
  String get contactHintPrivacy =>
      'כתבו מה אתם מבקשים: לראות, לתקן או למחוק את הפרטים שנשמרו עליכם.';

  @override
  String get contactHintRestaurant =>
      'כתבו את השם והכתובת של המסעדה, מה התפקיד שלכם בה, ומה צריך לתקן או להסיר.';

  @override
  String get contactHintOther =>
      'אם משהו לא עבד, כתבו באיזה עמוד ובאיזה מכשיר.';

  @override
  String get contactMessageLabel => 'הודעה';

  @override
  String get contactReplyLabel => 'כתובת אימייל לתשובה (לא חובה)';

  @override
  String get contactReplyHint => 'בלי כתובת אי אפשר לענות לכם.';

  @override
  String get contactKept =>
      'מה נשמר: ההודעה, הנושא שלה, הכתובת לתשובה אם נתתם, שפת האפליקציה והשעה. השם והחשבון שלכם לא נשלחים איתה. ההודעה נשמרת אצל Google, שמקבלת גם את כתובת ה‑IP שלכם, כמו בכל אתר. בעלת האפליקציה קוראת את ההודעות ומשתמשת בהן רק כדי לטפל בהן ולענות.';

  @override
  String get contactSend => 'שליחה';

  @override
  String get contactSending => 'שולח…';

  @override
  String get contactSent => 'ההודעה הגיעה. התשובה תישלח לכתובת שנתתם.';

  @override
  String get contactSentNoReply =>
      'ההודעה הגיעה. לא נתתם כתובת, ולכן לא תישלח תשובה.';

  @override
  String get contactProblemEmpty => 'כתבו קודם הודעה.';

  @override
  String contactProblemTooLong(int max) {
    return 'ההודעה ארוכה מדי. אפשר לכתוב עד $max תווים.';
  }

  @override
  String get contactProblemReply =>
      'זו לא נראית כתובת אימייל. תקנו אותה, או השאירו את השדה ריק.';

  @override
  String get contactFailureUnreachable =>
      'לא הצלחנו להגיע לטופס הפנייה, ולכן ההודעה לא נשלחה. בדקו את החיבור לאינטרנט ונסו שוב. מה שכתבתם עדיין כאן.';

  @override
  String get contactFailureTimeout =>
      'לא הגיעה תשובה בזמן, ולכן אנחנו לא יודעים אם ההודעה הגיעה. אפשר לשלוח אותה שוב. מה שכתבתם עדיין כאן.';

  @override
  String get contactFailureFull =>
      'טופס הפנייה קיבל היום את כל ההודעות שהוא יכול לקבל, ולכן ההודעה לא נשלחה. נסו שוב מחר, והעתיקו את מה שכתבתם כדי שיישאר אצלכם.';

  @override
  String get contactFailureRefused =>
      'טופס הפנייה לא קיבל את ההודעה, ולכן היא לא נשלחה. העתיקו את מה שכתבתם, עדכנו את האפליקציה או טענו את העמוד מחדש, ונסו שוב.';

  @override
  String get contactFailureBadResponse =>
      'משהו השתבש בטופס הפנייה, וכנראה ההודעה לא התקבלה. נסו שוב מאוחר יותר. מה שכתבתם עדיין כאן.';

  @override
  String get termsTitle => 'תנאי שימוש';

  @override
  String get settingsLanguage => 'שפה';

  @override
  String get settingsLanguageSystem => 'לפי המכשיר';

  @override
  String get settingsLanguageEnglish => 'אנגלית';

  @override
  String get settingsLanguageHebrew => 'עברית';

  @override
  String get settingsAppearance => 'מראה';

  @override
  String get settingsAppearanceSystem => 'לפי המכשיר';

  @override
  String get settingsAppearanceLight => 'בהיר';

  @override
  String get settingsAppearanceDark => 'כהה';

  @override
  String get settingsFilter => 'סינון ברירת מחדל';

  @override
  String get settingsCacheSection => 'תפריטים אחרונים';

  @override
  String settingsCacheSummary(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count תפריטים ברשימת האחרונים',
      two: 'שני תפריטים ברשימת האחרונים',
      one: 'תפריט אחד ברשימת האחרונים',
    );
    return '$_temp0';
  }

  @override
  String get settingsClearCache => 'ניקוי התפריטים';

  @override
  String get settingsClearCacheConfirmTitle => 'לנקות את התפריטים השמורים?';

  @override
  String get settingsClearCacheConfirmBody =>
      'פעולה זו תמחק את כל התפריטים השמורים במכשיר הזה ותנקה את רשימת האחרונים ואת המקומות שלי: המסעדות שאהבתם והמנות שסימנתם. תפריט שהדבקתם או סרקתם לא ייפתח שוב: כדי לראות אותו, הדביקו או סרקו אותו מחדש.';

  @override
  String get settingsClearCacheConfirmAction => 'ניקוי';

  @override
  String get settingsCacheCleared =>
      'התפריטים השמורים, רשימת האחרונים והמקומות שלי נוקו.';

  @override
  String get settingsAboutSection => 'אודות';

  @override
  String get settingsAboutVersion => 'גרסה';

  @override
  String settingsAboutVersionValue(String version, String build) {
    return '$version (בנייה $build)';
  }

  @override
  String get settingsAboutLicences => 'רישיונות קוד פתוח';

  @override
  String licencesPackageCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count רישיונות',
      two: 'שני רישיונות',
      one: 'רישיון אחד',
    );
    return '$_temp0';
  }

  @override
  String get settingsAboutReport => 'דיווח על תקלה';

  @override
  String get settingsAboutReportHint =>
      'פותח את מעקב התקלות של Komeet ב-GitHub';

  @override
  String get settingsAboutLinkFailed => 'לא ניתן היה לפתוח את הקישור.';

  @override
  String get supportTitle => 'תמיכה ב-Komeet';

  @override
  String get supportSettingsHint => 'לקנות קפה לנועה, שבונה את Komeet';

  @override
  String get supportStoryHeading => 'למה Komeet קיים';

  @override
  String get supportStory =>
      '[כאן יבוא הסיפור של נועה. זה טקסט זמני עד שהיא תכתוב אותו.]';

  @override
  String get supportUnlocksNothing =>
      'טיפ הוא תודה ולא פותח שום דבר: Komeet נשאר אותו דבר לכולם, עם טיפ או בלי.';

  @override
  String get supportTipsHeading => 'להשאיר טיפ';

  @override
  String get supportTipSmall => 'טיפ קטן';

  @override
  String get supportTipMedium => 'טיפ בינוני';

  @override
  String get supportTipLarge => 'טיפ גדול';

  @override
  String supportTipLabel(String name, String price) {
    return '$name, $price';
  }

  @override
  String get supportTipBusy => 'ממתינים לחנות…';

  @override
  String get supportThanksTitle => 'תודה!';

  @override
  String get supportThanksBody => 'הטיפ התקבל. תודה על התמיכה ב-Komeet.';

  @override
  String get supportPending => 'הטיפ ממתין לאישור החנות. תודה!';

  @override
  String get supportUnavailable =>
      'אי אפשר להגיע לחנות במכשיר הזה כרגע, ולכן לא נגבה טיפ.';

  @override
  String get supportFailedProductMissing =>
      'הטיפ הזה עדיין לא למכירה בחנות, ולכן לא היה חיוב.';

  @override
  String get supportFailedNotStarted =>
      'החנות לא הצליחה להתחיל את הרכישה, ולכן לא היה חיוב. נסו שוב.';

  @override
  String get supportFailedStoreError => 'החנות דיווחה על בעיה ברכישה. נסו שוב.';

  @override
  String get supportWebButton => 'לקנות לנועה קפה';

  @override
  String get supportWebHint => 'הדף של Buy Me a Coffee ייפתח בדפדפן.';

  @override
  String get fetchFailedOffline =>
      'אין חיבור, ולכן לא היה אפשר לקרוא את התפריט.';

  @override
  String get fetchFailedPlatformNotReadTitle => 'לא זמין ב-Komeet';

  @override
  String fetchFailedPlatformNotRead(String platform) {
    return 'Komeet לא פותח תפריטים מ‑$platform. במקום זה הדביקו או צלמו את התפריט בלשונית הסריקה, או פתחו את האתר של המסעדה.';
  }

  @override
  String fetchFailedNotFound(String platform) {
    return 'לא נמצאה מסעדה ב$platform. בדקו את הקישור.';
  }

  @override
  String fetchFailedNotARestaurant(String platform) {
    return 'המקום הזה מופיע ב$platform כחנות ולא כמסעדה, ולכן אין בו תפריט ש-Komeet יכול לקרוא.';
  }

  @override
  String fetchFailedPlatformChanged(String platform, String statusCode) {
    return '$platform שינתה את מבנה התפריט (HTTP $statusCode), ולכן Komeet לא הצליח לקרוא אותו. אנא דווחו על זה.';
  }

  @override
  String get fetchFailedUnsupportedSource =>
      'Komeet לא יודע לקרוא תפריטים מהאתר הזה עדיין.';

  @override
  String get fetchFailedBackendUnreachable =>
      'לא ניתן היה להתחבר לשרת של Komeet, ולכן לא ניתן היה לקרוא את התפריט.';

  @override
  String get fetchFailedBackendUnavailable =>
      'השרת של Komeet אינו זמין כרגע, ולכן לא ניתן היה לקרוא את התפריט. נסו שוב בעוד דקה.';

  @override
  String get analysisNotConfigured =>
      'התוצאות כאן מבוססות על מילות מפתח בלבד. כדאי לוודא עם המלצר.';

  @override
  String get analysisOffline => 'לא מחוברים. מוצגות תוצאות על בסיס כללים.';

  @override
  String get analysisTimeout =>
      'השרת של Komeet לא ענה בזמן. מוצגות תוצאות על בסיס כללים.';

  @override
  String get analysisRateLimited =>
      'המכשיר הזה הגיע למגבלת הניתוחים של Komeet לעת עתה. מוצגות תוצאות על בסיס כללים.';

  @override
  String analysisBadResponse(String detail) {
    return 'הניתוח של Komeet נכשל ($detail). מוצגות תוצאות על בסיס כללים.';
  }

  @override
  String get analysisBadResponseNoDetail =>
      'השרת של Komeet החזיר תשובה שאי אפשר להשתמש בה. מוצגות תוצאות על בסיס כללים.';

  @override
  String get analysisUnavailable =>
      'השרת של Komeet עמוס כרגע. מוצגות תוצאות על בסיס כללים. נסו שוב בעוד דקה.';

  @override
  String get analysisNoDishesFound => 'Komeet לא הצליח לזהות מנות בתפריט הזה.';

  @override
  String get analysisBackendUnreachable =>
      'לא ניתן היה להתחבר לשרת של Komeet. מוצגות תוצאות על בסיס כללים.';

  @override
  String get analysisConsentWithheld =>
      'אשרו ניתוח בהגדרות כדי לנתח את התפריט הזה. מוצגות תוצאות על בסיס כללים.';

  @override
  String get analysisTooLarge =>
      'התפריט הזה גדול מדי עבור השרת של Komeet. מוצגות תוצאות על בסיס כללים.';

  @override
  String get analysisUnsupportedLanguage =>
      'התפריט הזה כתוב באנגלית. בינתיים Komeet קורא רק תפריטים בעברית, ולכן לא מוצגות בו פסיקות.';

  @override
  String get analysisOtherLanguage =>
      'התפריט הזה לא כתוב בעברית. בינתיים Komeet קורא רק תפריטים בעברית, ולכן לא מוצגות בו פסיקות.';

  @override
  String pillSemanticLabel(String verdict) {
    return 'פסיקה: $verdict';
  }

  @override
  String get dishCardAskWaiter => 'שאלו את המלצר';

  @override
  String get dishCardHideScript => 'הסתירו את הטקסט למלצר';

  @override
  String dishCardAskWaiterSemanticLabel(String dish) {
    return 'שאלו את המלצר על המנה $dish';
  }

  @override
  String dishCardHideScriptSemanticLabel(String dish) {
    return 'הסתירו את הטקסט למלצר של המנה $dish';
  }

  @override
  String get dishCardScriptFallback =>
      'שאלו את המלצר לגבי תחליף שמתאים לקיטו למנה הזו.';

  @override
  String engineChipModelSemanticLabel(String name, String version) {
    return 'מסווג $name, גרסה $version';
  }

  @override
  String get navExplore => 'גילוי';

  @override
  String get navScan => 'סריקה';

  @override
  String get navSaved => 'המקומות שלי';

  @override
  String get navSettings => 'הגדרות';

  @override
  String get notFoundTitle => 'הדף לא נמצא';

  @override
  String get notFoundBody => 'אין דף בכתובת הזאת. ייתכן שהקישור ישן או שגוי.';

  @override
  String get notFoundAction => 'מעבר למפה';

  @override
  String get savedPlaceholderBody =>
      'כל תפריט שאתם פותחים מופיע כאן עם הציון ומספרי המנות שלו, עד שתסירו אותו. ליד כל אחד כתוב כמה זמן העותק שלו נשמר במכשיר.';

  @override
  String get savedEmptyFindOnMap => 'חיפוש מסעדה במפה';

  @override
  String get myPlacesTitle => 'המקומות שלי';

  @override
  String get myPlacesIntro =>
      'מסעדות שאהבתם ומה שעבד לכם שם. נשמר במכשיר הזה בלבד.';

  @override
  String get myPlacesChipLiked => 'אהבתי';

  @override
  String get myPlacesChipDishes => 'מנות שעבדו';

  @override
  String get myPlacesChipRecent => 'אחרונים';

  @override
  String myPlacesLikedHeading(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'אהבתי, $count מקומות',
      two: 'אהבתי, שני מקומות',
      one: 'אהבתי, מקום אחד',
    );
    return '$_temp0';
  }

  @override
  String get myPlacesLikedEmpty =>
      'עוד אין מקומות שאהבתם. הקישו על הלב בתפריט כדי לשמור כאן את המסעדה.';

  @override
  String myPlacesVisits(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ביקורים',
      two: 'שני ביקורים',
      one: 'ביקור אחד',
    );
    return '$_temp0';
  }

  @override
  String myPlacesUsualLine(String dish) {
    return 'ההזמנה הקבועה: $dish';
  }

  @override
  String myPlacesWorkedLine(String dish) {
    return 'עבד: $dish';
  }

  @override
  String myPlacesWorkedHeading(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מנות עבדו',
      two: 'שתי מנות עבדו',
      one: 'מנה אחת עבדה',
    );
    return '$_temp0';
  }

  @override
  String get myPlacesDishesEmpty =>
      'עוד אין מנות. אחרי הארוחה, הקישו על סמל האגודלים במנה בתפריט כדי לספר איך היה.';

  @override
  String get myPlacesDidNotWorkHeading => 'לא עבד';

  @override
  String myPlacesSaidToWaiter(String line) {
    return 'אמרתם למלצר: $line';
  }

  @override
  String myPlacesNoteLine(String note) {
    return 'הערה: $note';
  }

  @override
  String get myPlacesUnknownPlace => 'תפריט שפתחתם';

  @override
  String get myPlacesLikeAction => 'אהבתי את המסעדה הזו';

  @override
  String get myPlacesUnlikeAction => 'ביטול הסימון אהבתי';

  @override
  String myPlacesLastTimeHeading(String date) {
    return 'בפעם הקודמת, $date';
  }

  @override
  String myPlacesLastTimeWorked(String dish) {
    return '$dish. זה עבד.';
  }

  @override
  String get myPlacesLastTimeOtherPreferences =>
      'אז היו לכם העדפות תזונה אחרות. בדקו את המנה בתפריט לפני שאתם מזמינים.';

  @override
  String get myPlacesShowUsualCard => 'הצגת ההזמנה הקבועה שלי ככרטיס למלצר';

  @override
  String get myPlacesShowWorkedCard => 'הצגה ככרטיס למלצר';

  @override
  String get myPlacesFeedbackAction => 'איך היה?';

  @override
  String myPlacesFeedbackSemanticLabel(String dish) {
    return 'ספרו איך הייתה המנה $dish';
  }

  @override
  String get myPlacesDishWorked => 'עבד לכם';

  @override
  String get myPlacesDishDidNotWork => 'לא עבד לכם';

  @override
  String get myPlacesDishUsual => 'ההזמנה הקבועה שלכם כאן';

  @override
  String myPlacesOutcomeSemanticLabel(String status, String dish) {
    return '$status: $dish. שינוי מה שאמרתם';
  }

  @override
  String myPlacesFeedbackTitle(String dish) {
    return 'איך הייתה המנה $dish?';
  }

  @override
  String get myPlacesFeedbackPrivacy => 'התשובה שלכם נשמרת במכשיר הזה בלבד.';

  @override
  String get myPlacesFeedbackWorked => 'זה עבד';

  @override
  String get myPlacesFeedbackDidNotWork => 'זה לא עבד';

  @override
  String get myPlacesFeedbackWaiterLabel => 'מה אמרתם למלצר';

  @override
  String get myPlacesFeedbackNoteLabel => 'הערה לעצמכם (לא חובה)';

  @override
  String get myPlacesFeedbackNoteHint => 'לדוגמה: היה סוכר ברוטב.';

  @override
  String get myPlacesFeedbackUsual => 'שמירה כהזמנה הקבועה שלי כאן';

  @override
  String get myPlacesFeedbackUsualHint => 'תוצג ככרטיס מוכן למלצר בפעם הבאה';

  @override
  String get myPlacesFeedbackSave => 'שמירה';

  @override
  String get myPlacesFeedbackClear => 'מחיקת התשובה';

  @override
  String myPlacesSettingsSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מקומות במקומות שלי',
      two: 'שני מקומות במקומות שלי',
      one: 'מקום אחד במקומות שלי',
    );
    return '$_temp0';
  }

  @override
  String get savedLoading => 'טוען את התפריטים האחרונים שלך…';

  @override
  String savedEntryDishCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מנות',
      two: 'שתי מנות',
      one: 'מנה אחת',
    );
    return '$_temp0';
  }

  @override
  String savedEntryDishCountAndExtras(num count, num extras) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מנות',
      two: 'שתי מנות',
      one: 'מנה אחת',
    );
    String _temp1 = intl.Intl.pluralLogic(
      extras,
      locale: localeName,
      other: 'ועוד $extras משקאות ותוספות',
      two: 'ועוד שני משקאות ותוספות',
      one: 'ועוד משקה או תוספת אחת',
    );
    return '$_temp0, $_temp1';
  }

  @override
  String get savedEntryNoVerdictsEnglish => 'אין פסיקות: תפריט באנגלית';

  @override
  String get savedRemove => 'הסרה';

  @override
  String savedRemoveSemanticLabel(String venue) {
    return 'הסרת $venue';
  }

  @override
  String savedRemovedMessage(String venue) {
    return 'התפריט הוסר: ⁨$venue⁩';
  }

  @override
  String savedExpiresMinutes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'יפוג בעוד $count דקות',
      two: 'יפוג בעוד שתי דקות',
      one: 'יפוג בעוד דקה',
    );
    return '$_temp0';
  }

  @override
  String savedExpiresHours(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'יפוג בעוד $count שעות',
      two: 'יפוג בעוד שעתיים',
      one: 'יפוג בעוד שעה',
    );
    return '$_temp0';
  }

  @override
  String savedExpiresDays(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'יפוג בעוד $count ימים',
      two: 'יפוג בעוד יומיים',
      one: 'יפוג בעוד יום',
    );
    return '$_temp0';
  }

  @override
  String get savedExpired => 'פג תוקף, יתרענן בפתיחה';

  @override
  String get savedKept => 'נשמר, ללא תפוגה';

  @override
  String get savedScanKept => 'נשמר: העותק היחיד';

  @override
  String get savedKeep => 'שמירה';

  @override
  String savedKeepSemanticLabel(String venue) {
    return 'שמירת $venue מעבר לתפוגה';
  }

  @override
  String get savedUnkeep => 'ביטול השמירה';

  @override
  String savedUnkeepSemanticLabel(String venue) {
    return 'ביטול השמירה של $venue';
  }

  @override
  String get savedUndo => 'ביטול';

  @override
  String get savedOpenedJustNow => 'נפתח הרגע';

  @override
  String savedOpenedAgo(String age) {
    return 'נפתח $age';
  }

  @override
  String savedOpenCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'נפתח $count פעמים',
      two: 'נפתח פעמיים',
      one: 'נפתח פעם אחת',
    );
    return '$_temp0';
  }

  @override
  String get savedNotOnDevice => 'לא שמור במכשיר הזה, ייפתח כשיש חיבור';

  @override
  String get savedScanGone => 'כבר לא שמור במכשיר הזה';

  @override
  String get savedRename => 'שינוי שם';

  @override
  String savedRenameSemanticLabel(String venue) {
    return 'שינוי השם של $venue';
  }

  @override
  String get discoveryTitle => 'איפה לאכול';

  @override
  String get discoveryWebBody =>
      'Komeet לא פותח תפריטים מ‑Wolt ומ‑10bis. כאן הוא קורא תפריט בשתי דרכים.';

  @override
  String get discoveryWebWebsiteTitle => 'מהאתר של המסעדה';

  @override
  String get discoveryWebWebsiteBody =>
      'הזינו את הכתובת, ו-Komeet יחפש שם את התפריט.';

  @override
  String get discoveryWebScanTitle => 'מהתפריט עצמו';

  @override
  String get discoveryWebScanBody =>
      'הדביקו את הטקסט שלו, או העלו תמונות של העמודים או קובץ PDF בלשונית הסריקה.';

  @override
  String get discoveryDrinksGuideCard => 'מזמינים משקה? מדריך בר וקפה';

  @override
  String get discoveryAroundYou => 'המיקום שלך';

  @override
  String get discoveryChooseLocation => 'בחירת מיקום';

  @override
  String discoveryChipWithinKm(int km) {
    return 'עד $km ק״מ';
  }

  @override
  String get locationPickerTitle => 'איפה תרצו לאכול?';

  @override
  String get locationPickerUseDevice => 'שימוש במיקום הנוכחי שלי';

  @override
  String get locationPickerSearchLabel => 'חיפוש עיר או רחוב';

  @override
  String get locationPickerNoMatch => 'לא נמצאה עיר מתאימה. נסו איות אחר.';

  @override
  String get locationPickerNoCityTryStreets =>
      'אין עיר בשם הזה. אפשר לחפש ברחובות:';

  @override
  String locationPickerStreetSearch(String query) {
    return 'חיפוש רחובות עבור \"$query\"';
  }

  @override
  String get locationPickerStreetCaptionBackend =>
      'מה שהקלדתם יישלח לשרת של Komeet ול‑Photon, שירות חיפוש של OpenStreetMap.';

  @override
  String get locationPickerStreetCaptionDirect =>
      'מה שהקלדתם יישלח ל‑Photon, שירות חיפוש של OpenStreetMap.';

  @override
  String get locationPickerStreetSearching => 'מחפשים רחובות…';

  @override
  String get locationPickerStreetsHeading => 'רחובות';

  @override
  String locationPickerStreetNoMatch(String query) {
    return 'לא נמצא רחוב עבור \"$query\". בדקו את האיות, או הוסיפו את שם העיר.';
  }

  @override
  String get placeSearchFailedOffline =>
      'אין חיבור, ולכן לא ניתן היה לחפש רחובות.';

  @override
  String get placeSearchFailedTimeout =>
      'חיפוש הרחובות לא ענה בזמן. נסו שוב בעוד רגע.';

  @override
  String get placeSearchFailedRateLimited =>
      'יותר מדי חיפושי רחובות ברצף. חכו דקה ונסו שוב.';

  @override
  String get placeSearchFailedBackendUnreachable =>
      'לא ניתן היה להגיע לחיפוש הרחובות. בדקו את החיבור ונסו שוב.';

  @override
  String get placeSearchFailedSearchDown =>
      'חיפוש הרחובות לא עובד כרגע. נסו שוב מאוחר יותר.';

  @override
  String get placeSearchFailedProviderChanged =>
      'שירות חיפוש הרחובות ענה בצורה ש-Komeet לא הצליח לקרוא. אנא דווחו על זה.';

  @override
  String get namePlaceTitle => 'איזו מסעדה זו?';

  @override
  String get namePlaceCardBody =>
      'בחרו את המקום המדויק כדי שהתפריט יופיע במפה של Komeet, וכולם יוכלו למצוא אותו.';

  @override
  String get namePlaceCardBodyKept =>
      'עם שם יהיה קל למצוא את התפריט אחר כך ב\"המקומות שלי\". תפריטים בשפה הזו עדיין לא עולים למפה של Komeet, ולכן הוא נשאר במכשיר הזה.';

  @override
  String get namePlaceCardAction => 'תנו שם למסעדה';

  @override
  String namePlaceCardShared(String place) {
    return 'במפה בתור $place.';
  }

  @override
  String namePlaceCardKept(String place) {
    return 'נשמר בשם $place. התפריט נשאר במכשיר הזה.';
  }

  @override
  String get namePlaceCardChange => 'שינוי';

  @override
  String namePlaceIntro(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'בחרו את המקום המדויק כדי שהתפריט יגיע לנקודה הנכונה במפה. בתפריט שלכם $count מנות.',
      two: 'בחרו את המקום המדויק כדי שהתפריט יגיע לנקודה הנכונה במפה. בתפריט שלכם שתי מנות.',
      one: 'בחרו את המקום המדויק כדי שהתפריט יגיע לנקודה הנכונה במפה. בתפריט שלכם מנה אחת.',
    );
    return '$_temp0';
  }

  @override
  String namePlaceIntroKept(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'בחרו את המסעדה כדי למצוא את התפריט אחר כך ב\"המקומות שלי\". בתפריט שלכם $count מנות.',
      two: 'בחרו את המסעדה כדי למצוא את התפריט אחר כך ב\"המקומות שלי\". בתפריט שלכם שתי מנות.',
      one: 'בחרו את המסעדה כדי למצוא את התפריט אחר כך ב\"המקומות שלי\". בתפריט שלכם מנה אחת.',
    );
    return '$_temp0';
  }

  @override
  String get namePlaceNameLabel => 'שם המסעדה';

  @override
  String namePlaceSearchAction(String query) {
    return 'חיפוש מקומות עבור \"$query\"';
  }

  @override
  String get namePlaceSearchCaption =>
      'מה שהקלדתם יישלח ל‑Photon, שירות חיפוש של OpenStreetMap.';

  @override
  String get namePlaceSearching => 'מחפשים מקומות…';

  @override
  String get namePlaceResultsHeading => 'מקומות מתאימים';

  @override
  String namePlaceNoMatch(String query) {
    return 'לא נמצא מקום עבור \"$query\". נסו את השם באנגלית או בעברית, או הוסיפו את העיר אחרי השם. אפשר גם להוסיף את המקום ידנית.';
  }

  @override
  String get namePlaceNotListedTip =>
      'זה לא המקום? נסו את השם באנגלית או בעברית, או הוסיפו את העיר אחרי השם.';

  @override
  String get namePlaceAttribution => 'המקומות מ‑OpenStreetMap';

  @override
  String get namePlaceSearchFailedOffline =>
      'אין חיבור, ולכן לא ניתן היה לחפש מקומות.';

  @override
  String get namePlaceSearchFailedTimeout =>
      'חיפוש המקומות לא ענה בזמן. נסו שוב בעוד רגע.';

  @override
  String get namePlaceSearchFailedRateLimited =>
      'יותר מדי חיפושי מקומות ברצף. חכו דקה ונסו שוב.';

  @override
  String get namePlaceSearchFailedBackendUnreachable =>
      'לא ניתן היה להגיע לחיפוש המקומות. בדקו את החיבור ונסו שוב.';

  @override
  String get namePlaceSearchFailedSearchDown =>
      'חיפוש המקומות לא עובד כרגע. נסו שוב מאוחר יותר.';

  @override
  String get namePlaceSearchFailedProviderChanged =>
      'שירות חיפוש המקומות ענה בצורה ש-Komeet לא הצליח לקרוא. אנא דווחו על זה.';

  @override
  String get namePlaceAddByHand => 'המקום לא ברשימה. הוסיפו אותו ידנית';

  @override
  String get namePlaceByHandHeading => 'הוספת המקום ידנית';

  @override
  String get namePlaceByHandStreetLabel => 'רחוב ומספר';

  @override
  String get namePlaceBackToList => 'חזרה לרשימת המקומות';

  @override
  String get namePlaceCheckingMap => 'בודקים במפה…';

  @override
  String namePlaceOnMapNote(String date) {
    return 'המסעדה הזו כבר במפה עם תפריט מ‑$date. התפריט שלכם יחליף אותו אחרי שהבעלים של Komeet יאשרו אותו.';
  }

  @override
  String get namePlaceShareLabel =>
      'שתפו את התפריט עם כולם. בלי זה הוא יישאר רק ברשימת האחרונים שלכם.';

  @override
  String get namePlaceShareUnavailable =>
      'תפריטים בשפה הזו עדיין לא משותפים, ולכן התפריט הזה נשאר במכשיר.';

  @override
  String get namePlaceSubmitShare => 'הוסיפו למפה';

  @override
  String get namePlaceSubmitKeep => 'שמרו את השם';

  @override
  String get namePlaceMissingPlace =>
      'כדי להמשיך, חפשו את המסעדה ובחרו אותה מהרשימה.';

  @override
  String get namePlaceMissingName => 'כדי להמשיך, כתבו את שם המסעדה.';

  @override
  String get namePlaceMissingStreet =>
      'כדי להמשיך, חפשו את הרחוב ובחרו אותו מהרשימה.';

  @override
  String get namePlaceShareFailedNotConfigured =>
      'השם נשמר. לאפליקציה הזו לא מוגדר שרת של Komeet, ולכן התפריט לא שותף.';

  @override
  String get namePlaceShareFailedTooLarge =>
      'השם נשמר. התפריט גדול מכדי לשתף אותו.';

  @override
  String get namePlaceShareFailedTimeout =>
      'השם נשמר. השרת של Komeet לא ענה בזמן. נסו שוב בעוד רגע.';

  @override
  String get namePlaceShareFailedBackendUnreachable =>
      'השם נשמר. לא ניתן היה להגיע לשרת של Komeet. בדקו את החיבור ונסו שוב.';

  @override
  String get namePlaceShareFailedRateLimited =>
      'השם נשמר. שותפו יותר מדי תפריטים ברצף. חכו דקה ונסו שוב.';

  @override
  String get namePlaceShareFailedRejected =>
      'השם נשמר. השרת של Komeet לא קיבל את התפריט הזה.';

  @override
  String get namePlaceShareFailedAppNotVerified =>
      'השם נשמר. השרת של Komeet לא הצליח לאשר שזו האפליקציה הרשמית של Komeet, ולכן התפריט לא שותף. עדכנו את האפליקציה ונסו שוב.';

  @override
  String get namePlaceShareFailedBadResponse =>
      'השם נשמר. השרת של Komeet ענה בצורה שהאפליקציה לא הצליחה לקרוא. אנא דווחו על זה.';

  @override
  String namePlaceDoneShared(String name) {
    return '$name במפה.';
  }

  @override
  String namePlaceDoneReplaced(String name) {
    return '$name במפה, והתפריט שלכם החליף את הקודם.';
  }

  @override
  String namePlaceDoneKeptNotShared(String name) {
    return 'נשמר בשם $name. התפריט נשאר במכשיר הזה.';
  }

  @override
  String namePlaceDoneKeptConsentOff(String name) {
    return 'נשמר בשם $name. הניתוח בשרת של Komeet כבוי בהגדרות, ולכן התפריט נשאר במכשיר הזה.';
  }

  @override
  String namePlaceDoneKeptLanguage(String name) {
    return 'נשמר בשם $name. תפריטים בשפה הזו עדיין לא משותפים, ולכן התפריט נשאר במכשיר הזה.';
  }

  @override
  String namePlaceDoneKeptOutsideMap(String name) {
    return 'נשמר בשם $name. רק מקומות בישראל נכנסים למפה, ולכן התפריט נשאר במכשיר הזה.';
  }

  @override
  String namePlaceDoneKeptNoStore(String name) {
    return 'נשמר בשם $name. לאפליקציה הזו אין מפה לשתף בה, ולכן התפריט נשאר במכשיר הזה.';
  }

  @override
  String get loadingTalkCarbs => 'סופרים פחמימות…';

  @override
  String get loadingTalkSauces => 'בודקים את הרטבים…';

  @override
  String get loadingTalkFries => 'מחליפים צ׳יפס בסלט…';

  @override
  String get loadingTalkSugar => 'מחפשים סוכר נסתר…';

  @override
  String get loadingTalkBun => 'מוותרים על הלחמנייה…';

  @override
  String get venueCardOpenNow => 'פתוח עכשיו';

  @override
  String get venueCardClosed => 'סגור';

  @override
  String venueCardMinutes(int minutes) {
    return '$minutes דק׳';
  }

  @override
  String venueCardWalkMinutes(int minutes) {
    return '$minutes דק׳ הליכה';
  }

  @override
  String venueCardDistanceMetres(String distance) {
    return '$distance מ׳';
  }

  @override
  String venueCardDistanceKm(String distance) {
    return '$distance ק״מ';
  }

  @override
  String venueCardGreenCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מנות כמו שהן',
      one: 'מנה אחת כמו שהיא',
    );
    return '$_temp0';
  }

  @override
  String venueCardYellowCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מנות עם שינויים',
      one: 'מנה אחת עם שינויים',
    );
    return '$_temp0';
  }

  @override
  String get menuKetoScoreLabel => 'ציון קיטו';

  @override
  String menuKetoScoreSemanticLabel(String score) {
    return 'ציון קיטו: $score מתוך 10';
  }

  @override
  String menuSourceLine(String platform, String age) {
    return '$platform · $age';
  }

  @override
  String menuOpenOnPlatform(String platform) {
    return 'פתיחה ב-$platform';
  }

  @override
  String menuShowingAll(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'מוצגות $count מנות',
      two: 'מוצגות שתי מנות',
      one: 'מוצגת מנה אחת',
    );
    return '$_temp0';
  }

  @override
  String menuShowingAllAndExtras(num count, num extras) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'מוצגות $count מנות',
      two: 'מוצגות שתי מנות',
      one: 'מוצגת מנה אחת',
    );
    String _temp1 = intl.Intl.pluralLogic(
      extras,
      locale: localeName,
      other: 'ועוד $extras משקאות ותוספות',
      two: 'ועוד שני משקאות ותוספות',
      one: 'ועוד משקה או תוספת אחת',
    );
    return '$_temp0, $_temp1';
  }

  @override
  String get menuShowingGreen => 'מוצגות מנות שאפשר להזמין כמו שהן';

  @override
  String get menuShowingYellow => 'מוצגות מנות שדורשות שינוי';

  @override
  String get menuShowingRed => 'מוצג מה כדאי לדלג עליו';

  @override
  String get menuShowingGreenAndYellow =>
      'מוצגות מנות שאפשר להזמין כמו שהן או עם שינוי';

  @override
  String get tileGreenLabel => 'להזמין כמו שהוא';

  @override
  String get tileYellowLabel => 'עם שינויים';

  @override
  String get tileRedLabel => 'לדלג';

  @override
  String tileSemanticLabel(String label, int count) {
    return '$label: $count';
  }

  @override
  String get tileSemanticHintFilter => 'הקשה כפולה כדי לסנן';

  @override
  String get tileSemanticHintClear => 'הקשה כפולה כדי לנקות את הסינון';

  @override
  String get ageJustNow => 'הרגע';

  @override
  String ageMinutes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'לפני $count דקות',
      two: 'לפני שתי דקות',
      one: 'לפני דקה',
    );
    return '$_temp0';
  }

  @override
  String ageHours(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'לפני $count שעות',
      two: 'לפני שעתיים',
      one: 'לפני שעה',
    );
    return '$_temp0';
  }

  @override
  String ageDays(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'לפני $count ימים',
      two: 'לפני יומיים',
      one: 'לפני יום',
    );
    return '$_temp0';
  }

  @override
  String get legendToggle => 'מה משמעות הצבעים?';

  @override
  String get legendHide => 'הסתרת המקרא';

  @override
  String get legendNote => 'כך הכללים של Komeet מגדירים כל תוצאה.';

  @override
  String get legendEngines =>
      'כללים: בדיקות מילות מפתח של Komeet על טקסט המנה, בלי הערכת פחמימות.';

  @override
  String get legendKetonOrderAsIs =>
      'שום דבר בטקסט לא מצביע על פחמימות: להזמין כמו שהוא.';

  @override
  String get legendKetonModifiable =>
      'מתאימה לקיטו אחרי שינוי או שאלה למטבח: לפעול לפי ההנחיה בכרטיס.';

  @override
  String get legendKetonNonKeto => 'בנויה על פחמימות ששום שינוי לא יתקן: לדלג.';

  @override
  String legendEngineModel(String name) {
    return '$name: המסווג של Komeet. הוא קורא את הטקסט של כל מנה בשרת של Komeet ואינו נותן הערכת פחמימות.';
  }

  @override
  String get legendFoodOnly =>
      'הציון והמונים מתייחסים למנות אוכל בלבד. משקאות, רטבים ותוספות עדיין מסווגים ומוצגים, אך אינם נספרים.';

  @override
  String get waiterCardCopyButton => 'העתקת הטקסט';

  @override
  String get waiterCardCopied => 'הועתק';

  @override
  String get waiterCardCopyFailed => 'לא ניתן היה להעתיק את הטקסט כאן.';

  @override
  String get waiterCardDone => 'סיום';

  @override
  String get dishCardAddNote => 'הוספת הערה';

  @override
  String dishCardAddNoteSemanticLabel(String dish) {
    return 'הוספת הערה למנה $dish';
  }

  @override
  String dishCardEditNoteSemanticLabel(String note) {
    return 'עריכת ההערה שלכם: $note';
  }

  @override
  String dishCardEditNoteOfDishSemanticLabel(String dish, String note) {
    return 'עריכת ההערה שלכם למנה $dish: $note';
  }

  @override
  String get noteEditorTitle => 'הערה אישית';

  @override
  String get noteEditorHint => 'לדוגמה: הצוות החליף בשמחה לכרובית';

  @override
  String get noteEditorSave => 'שמירה';

  @override
  String get noteEditorClear => 'מחיקת ההערה';

  @override
  String get menuFilters => 'סינון';

  @override
  String menuFiltersActive(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'סינון · $count פעילים',
      one: 'סינון · 1 פעיל',
    );
    return '$_temp0';
  }

  @override
  String menuRestaurantNotices(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count הודעות מהמסעדה',
      one: 'הודעה אחת מהמסעדה',
    );
    return '$_temp0';
  }

  @override
  String get menuSearchHint => 'חפשו מנות';

  @override
  String get menuSearchSemanticLabel => 'חיפוש מנות לפי שם או תיאור';

  @override
  String get menuSearchClear => 'ניקוי החיפוש';

  @override
  String get menuNoResults => 'אין מנות שמתאימות לחיפוש שלכם.';

  @override
  String get menuNoResultsInGroup => 'אין מנות בקבוצה הזאת.';

  @override
  String get menuNoResultsAllUnread =>
      'Komeet לא הצליח לסווג אף מנה בתפריט הזה. כולן מופיעות למטה.';

  @override
  String get menuUncountedHeading => 'משקאות ותוספות, לא נכללים בספירה';

  @override
  String get menuClearFilter => 'ניקוי הסינון';

  @override
  String get menuRenameAction => 'שינוי שם';

  @override
  String get menuRenameTitle => 'תנו שם לתפריט';

  @override
  String get menuRenameHint => 'שם המסעדה';

  @override
  String get menuRenameCityHint => 'עיר';

  @override
  String get menuRenameSave => 'שמירה';

  @override
  String categoryChipSemanticLabel(String category) {
    return 'עברו אל $category';
  }

  @override
  String get scanTitle => 'סריקת תפריט';

  @override
  String get scanPasteIntro =>
      'הדביקו תפריט מכל מקור, מנה בכל שורה. Komeet קורא את המנות ובודק כל אחת.';

  @override
  String get scanPasteLabel => 'טקסט התפריט';

  @override
  String get scanPasteHint =>
      'סלמון על הגריל\nסלט קיסר, בלי קרוטונים\nפסטה קרבונרה';

  @override
  String get scanPasteDisclosure =>
      'כשהניתוח בשרת של Komeet פועל, הטקסט נשלח לשרת של Komeet לניתוח. התפריט משותף עם אחרים רק אם תציינו מאיזו מסעדה הוא ותשאירו את השיתוף מסומן.';

  @override
  String get scanAnalyse => 'ניתוח התפריט';

  @override
  String get scanEmptyPaste =>
      'Komeet לא מצא מנות בטקסט הזה. הדביקו את התפריט עם מנה אחת בכל שורה.';

  @override
  String get scanPasteLinkNotice => 'זה קישור, לא טקסט של תפריט.';

  @override
  String get scanPasteOpenSite => 'פתחו את התפריט מהאתר';

  @override
  String get sourceScanned => 'תפריט סרוק';

  @override
  String get sourcePasted => 'תפריט שהודבק';

  @override
  String get sourceScanOrPaste => 'תפריט שנסרק או הודבק';

  @override
  String get sourceWebsite => 'אתר המסעדה';

  @override
  String sourceWithCity(String platform, String city) {
    return '$platform · ⁨$city⁩';
  }

  @override
  String get fetchFailedScanNotSaved =>
      'התפריט הזה כבר לא שמור במכשיר הזה. הדביקו או סרקו אותו שוב כדי לראות אותו.';

  @override
  String get fetchFailedScanNotSavedTitle => 'התפריט כבר לא שמור';

  @override
  String get fetchFailedPlaceMenuNotFound =>
      'התפריט של המסעדה הזו כבר לא נמצא במפה של Komeet.';

  @override
  String get fetchFailedPlaceMenuNotFoundTitle => 'כבר לא במפה';

  @override
  String get fetchFailedPlaceMenuNoServer =>
      'התפריט הזה מגיע מהמפה של Komeet, וגרסה זו של האפליקציה לא יכולה לפתוח אותה.';

  @override
  String get fetchFailedPlaceMenuNoServerTitle => 'המפה לא זמינה';

  @override
  String get fetchFailedPlaceMenuUnreadable =>
      'השרת של Komeet שלח את התפריט של המסעדה הזו בצורה שגרסה זו של האפליקציה לא יודעת לקרוא.';

  @override
  String get fetchFailedPlaceMenuUnreadableTitle => 'התפריט לא קריא';

  @override
  String get fetchFailedOfflineTitle => 'אין חיבור';

  @override
  String get fetchFailedNotFoundTitle => 'המסעדה לא נמצאה';

  @override
  String get fetchFailedNotARestaurantTitle => 'לא מסעדה';

  @override
  String get fetchFailedPlatformChangedTitle => 'מבנה התפריט השתנה';

  @override
  String get fetchFailedUnsupportedSourceTitle => 'האתר עדיין לא נתמך';

  @override
  String get fetchFailedBackendUnreachableTitle => 'לא ניתן להתחבר לשרת';

  @override
  String get fetchFailedBackendUnavailableTitle => 'השרת אינו זמין';

  @override
  String get fetchFailedBackendRateLimitedTitle => 'יותר מדי בקשות';

  @override
  String get websiteMenuNotFoundTitle => 'לא נמצא תפריט';

  @override
  String get websitePageNotFoundTitle => 'הדף לא נמצא';

  @override
  String get websiteDisallowedByRobotsTitle => 'האתר לא מתיר קריאה';

  @override
  String get websiteJsOnlyPageTitle => 'נדרש JavaScript';

  @override
  String get websiteUnreachableTitle => 'לא ניתן להגיע לאתר';

  @override
  String get websiteRefusedTitle => 'האתר דחה את הבקשה';

  @override
  String get websiteTooLargeTitle => 'התפריט גדול מדי';

  @override
  String get websiteRateLimitedTitle => 'האתר נקרא לפני רגע';

  @override
  String get websitePdfUnreadTitle => 'תפריט ה־PDF לא נקרא';

  @override
  String get scannedMenuReadFromPages => 'נקרא מהעמודים שלכם';

  @override
  String get scannedMenuViewPages => 'הצגת העמודים';

  @override
  String get scannedMenuPagesTitle => 'העמודים שלכם';

  @override
  String get scannedMenuPagesNote =>
      'השוו את שמות המנות לעמודים שלכם: ייתכן שמילה נקראה לא נכון.';

  @override
  String scannedMenuPageLabel(int number) {
    return 'עמוד $number';
  }

  @override
  String get scannedMenuPdfPage => 'מסמך PDF';

  @override
  String get scannedMenuPagesClose => 'סגירה';

  @override
  String get scannedMenuPreviousPage => 'העמוד הקודם';

  @override
  String get scannedMenuNextPage => 'העמוד הבא';

  @override
  String scannedPageHeader(int number, int total) {
    return 'עמוד $number מתוך $total';
  }

  @override
  String get scannedPageUnknown => 'עמוד לא ידוע';

  @override
  String get scannedPageUnknownExplain =>
      'הקורא של Komeet לא זיהה באיזה עמוד נמצאות המנות האלה.';

  @override
  String scannedPageDishCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מנות',
      two: 'שתי מנות',
      one: 'מנה אחת',
    );
    return '$_temp0';
  }

  @override
  String get scannedPageHeaderOpen => 'הצגת העמוד הזה';

  @override
  String get scannedPageChipAll => 'כל העמודים';

  @override
  String scannedPageChipSemanticLabel(String page) {
    return 'הצגת מנות שנקראו מ$page';
  }

  @override
  String get scannedMenuPagesGone =>
      'התמונות של הסריקה הזאת כבר אינן במכשיר, ולכן העמודים מוצגים לפי מספר בלבד.';

  @override
  String get scannedPagesReadFromPage => 'נקרא מהעמוד הזה';

  @override
  String get scannedMenuPhotoTooSmall =>
      'התמונה קטנה מכדי לקרוא אותה היטב, ולכן ייתכן שחסרות מנות או שחלקן נקראו לא נכון. צלמו אותה שוב, קרוב יותר לתפריט.';

  @override
  String scannedMenuPagesTooSmall(int count, String pages) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'עמודים $pages קטנים מכדי לקרוא אותם היטב, ולכן ייתכן שחסרות בהם מנות או שחלקן נקראו לא נכון. צלמו אותם שוב, קרוב יותר לתפריט.',
      one:
          'עמוד $pages קטן מכדי לקרוא אותו היטב, ולכן ייתכן שחסרות בו מנות או שחלקן נקראו לא נכון. צלמו אותו שוב, קרוב יותר לתפריט.',
    );
    return '$_temp0';
  }

  @override
  String scannedMenuPagesUnread(int count, String pages) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'לא ניתן היה לקרוא את עמודים $pages, ולכן המנות שבהם חסרות בתפריט הזה. צלמו אותם שוב.',
      one:
          'לא ניתן היה לקרוא את עמוד $pages, ולכן המנות שבו חסרות בתפריט הזה. צלמו אותו שוב.',
    );
    return '$_temp0';
  }

  @override
  String menuDishCapNotice(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Komeet קורא עד $countString מנות מתפריט אחד, ולכן מנות שבאות אחרי האחרונה שמוצגת כאן לא נקראו.';
  }

  @override
  String get scannedMenuPhotoDoubtful =>
      'היה קשה לקרוא חלק מהתמונה, ולכן ייתכן שחסרה כאן מנה. בדקו בתפריט עצמו, או צלמו שוב.';

  @override
  String scannedMenuPagesDoubtful(int count, String pages) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'היה קשה לקרוא חלק מעמודים $pages, ולכן ייתכן שחסרות כאן מנות. בדקו בתפריט עצמו, או צלמו את העמודים שוב.',
      one:
          'היה קשה לקרוא חלק מעמוד $pages, ולכן ייתכן שחסרה כאן מנה. בדקו בתפריט עצמו, או צלמו את העמוד שוב.',
    );
    return '$_temp0';
  }

  @override
  String get scannedMenuRetakeAction => 'צילום מחדש';

  @override
  String get menuImprovingLine => 'Komeet עדיין בודק את שאר המנות…';

  @override
  String menuImprovingCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Komeet עדיין בודק $count מנות, ולכן הן עוד לא נספרות במונים ובציון…',
      two: 'Komeet עדיין בודק שתי מנות, ולכן הן עוד לא נספרות במונים ובציון…',
      one: 'Komeet עדיין בודק מנה אחת, ולכן היא עוד לא נספרת במונים ובציון…',
    );
    return '$_temp0';
  }

  @override
  String get menuImprovedNotice =>
      'Komeet סיים לבדוק את כל המנות ועדכן את התפריט.';

  @override
  String get menuImproveStoppedNotice =>
      'Komeet לא הצליח לסיים לבדוק את שאר המנות, ולכן התוצאות שלהן מבוססות על הכללים בלבד.';

  @override
  String get provisionalBadge => 'עדיין בבדיקה';

  @override
  String get provisionalBadgeSemanticLabel =>
      'עדיין לא סופי: Komeet עדיין בודק את המנה הזאת';

  @override
  String get scanScreenIntro =>
      'צלמו את עמודי התפריט, בחרו תמונות מהגלריה או בחרו קובץ PDF. Komeet קורא את המנות מהעמודים ומנתח אותן.';

  @override
  String get scanScreenIntroNoCamera =>
      'בחרו תמונות של עמודי התפריט או קובץ PDF. Komeet קורא את המנות מהעמודים ומנתח אותן.';

  @override
  String get scanScreenModePages => 'תמונות ו-PDF';

  @override
  String get scanScreenModePaste => 'הדבקת טקסט';

  @override
  String get scanScreenModeQr => 'קוד QR';

  @override
  String get scanScreenQrIntro =>
      'סרקו את קוד ה-QR שעל השולחן כדי לפתוח את התפריט של המסעדה.';

  @override
  String get scanScreenModeWebsite => 'אתר';

  @override
  String get scanWebsiteIntro =>
      'הדביקו את הכתובת של האתר של המסעדה. Komeet ימצא בו את התפריט, בעמוד באתר או בקובץ PDF, ויקרא אותו.';

  @override
  String get scanWebsiteLabel => 'כתובת האתר';

  @override
  String get scanWebsiteHint => 'www.restaurant.co.il';

  @override
  String get scanWebsiteOpen => 'פתיחת התפריט';

  @override
  String get scanWebsiteInvalid =>
      'זו לא כתובת של אתר. הדביקו כתובת כמו www.restaurant.co.il.';

  @override
  String get scanScreenActionTakePhoto => 'צילום';

  @override
  String get scanScreenActionChoosePhotos => 'בחירת תמונות';

  @override
  String get scanScreenActionChoosePdf => 'בחירת PDF';

  @override
  String get scanScreenPagesHeading => 'עמודים';

  @override
  String scanScreenPageCount(int count, int max) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count עמודים (עד $max)',
      one: 'עמוד אחד (עד $max)',
    );
    return '$_temp0';
  }

  @override
  String get scanScreenCapReached =>
      'זה המספר המרבי של עמודים בסריקה אחת. הסירו עמוד כדי להוסיף אחר.';

  @override
  String scanScreenPageLabel(int number) {
    return 'עמוד $number';
  }

  @override
  String get scanScreenPdfLabel => 'מסמך PDF';

  @override
  String scanScreenPageSizeKb(int kb) {
    return '⁦$kb KB⁩';
  }

  @override
  String scanScreenRemovePage(int number) {
    return 'הסרת עמוד $number';
  }

  @override
  String scanScreenReorderPage(int number) {
    return 'גררו כדי להזיז את עמוד $number';
  }

  @override
  String scanScreenMovePageUp(int number) {
    return 'הזזת עמוד $number למעלה';
  }

  @override
  String scanScreenMovePageDown(int number) {
    return 'הזזת עמוד $number למטה';
  }

  @override
  String scanScreenPageMoved(int from, int to, int total) {
    return 'עמוד $from הוא עכשיו עמוד $to מתוך $total';
  }

  @override
  String get scanScreenActionChooseAgain => 'בחירת תמונות מחדש';

  @override
  String get scanScreenActionPasteInstead => 'הדבקת טקסט במקום';

  @override
  String get scanScreenPageMarkTooSmall =>
      'קטן מכדי לקרוא אותו. צלמו אותו שוב, קרוב יותר לתפריט.';

  @override
  String get scanScreenPageMarkTooSmallShort => 'קטן מכדי לקרוא אותו';

  @override
  String get scanScreenPageMarkUnread =>
      'לא ניתן היה לקרוא דבר מהעמוד הזה. צלמו אותו שוב.';

  @override
  String scanScreenPreviewPage(int number) {
    return 'תצוגה מקדימה של עמוד $number';
  }

  @override
  String scanScreenTooManyPages(int max) {
    return 'סריקה אחת כוללת עד $max עמודים. העמודים שמעבר למגבלה לא נוספו.';
  }

  @override
  String scanScreenPageTooLarge(int mb) {
    return 'העמוד גדול מ-⁦$mb MB⁩ ולכן לא נוסף. נסו תמונה קטנה יותר או PDF קטן יותר.';
  }

  @override
  String get scanScreenAnalysePages => 'ניתוח העמודים';

  @override
  String get scanScreenSettingsLink => 'הגדרות';

  @override
  String get scanScreenFailureOffline =>
      'נראה שאין חיבור לאינטרנט. העמודים נשמרו; התחברו ונסו שוב.';

  @override
  String get scanScreenFailureTimeout =>
      'השרת של Komeet לא סיים לקרוא את העמודים בזמן. העמודים נשמרו; נסו שוב.';

  @override
  String get scanScreenFailureRateLimited =>
      'המכשיר הזה הגיע למגבלת הסריקות של Komeet לעת עתה. העמודים נשמרו; נסו שוב מאוחר יותר.';

  @override
  String get scanScreenFailureBadResponse =>
      'השרת של Komeet החזיר תשובה שאי אפשר להשתמש בה. העמודים נשמרו; נסו שוב.';

  @override
  String get scanScreenFailureUnavailable =>
      'השרת של Komeet עמוס כרגע. העמודים נשמרו; נסו שוב בעוד דקה.';

  @override
  String get scanScreenFailureNoDishesFound =>
      'לא ניתן היה לקרוא מנות מהעמודים האלה. ודאו שהתמונות חדות ומוארות היטב, או הדביקו את הטקסט במקום.';

  @override
  String scanScreenFailureNoDishesInPdf(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'לא ניתן היה לקרוא מנות מקובצי ה-PDF האלה. ייתכן שהקבצים פגומים. צלמו את התפריט, או הדביקו את הטקסט שלו במקום.',
      one: 'לא ניתן היה לקרוא מנות מה-PDF הזה. ייתכן שהקובץ פגום. צלמו את התפריט, או הדביקו את הטקסט שלו במקום.',
    );
    return '$_temp0';
  }

  @override
  String get scanScreenFailureBackendUnreachable =>
      'לא ניתן להגיע לשרת של Komeet. העמודים נשמרו; נסו שוב.';

  @override
  String get scanScreenFailureConsentWithheld =>
      'סריקה שולחת את העמודים לשרת של Komeet לקריאה. אשרו ניתוח בהגדרות כדי לסרוק תפריט.';

  @override
  String get scanScreenDisclosure =>
      'העמודים נשלחים לשרת של Komeet, שקורא ומנתח אותם. התפריט משותף עם אחרים רק אם תציינו מאיזו מסעדה הוא ותשאירו את השיתוף מסומן.';

  @override
  String get scanScreenPhotosNotAvailable =>
      'קריאת תמונות וקובצי PDF עדיין אינה זמינה. הדביקו את טקסט התפריט במקום, או פתחו את האתר של המסעדה.';

  @override
  String scanScreenFailurePagesTooLarge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'העמודים גדולים מכדי להישלח יחד, גם לאחר הקטנתם. הסירו עמוד ונסו שוב.',
      one: 'העמוד גדול מכדי להישלח, גם לאחר הקטנתו. בחרו תמונה או PDF קטנים יותר.',
    );
    return '$_temp0';
  }

  @override
  String scanScreenFailureTooLarge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'השרת של Komeet מסר שהעמודים גדולים מכדי להישלח. הסירו עמוד ונסו שוב.',
      one: 'השרת של Komeet מסר שהעמוד גדול מכדי להישלח. בחרו תמונה או PDF קטנים יותר.',
    );
    return '$_temp0';
  }

  @override
  String get scanScreenFailureUnsupportedLanguage =>
      'התפריט הזה כתוב באנגלית. בינתיים Komeet קורא רק תפריטים בעברית.';

  @override
  String get scanScreenFailureOtherLanguage =>
      'התפריט הזה לא כתוב בעברית. בינתיים Komeet קורא רק תפריטים בעברית.';

  @override
  String scanScreenFailureTooSmall(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'לא ניתן היה לקרוא מנות: העמודים המסומנים קטנים מכדי לקרוא אותם. צלמו אותם שוב, קרוב יותר לתפריט.',
      one: 'התמונה קטנה מכדי לקרוא אותה. צלמו אותה שוב, קרוב יותר לתפריט.',
    );
    return '$_temp0';
  }

  @override
  String scanScreenFailureNoText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'לא הצלחנו לקרוא כתב בעמודים האלה. צלמו את התפריט עצמו, ישר ובאור טוב, או הדביקו את הטקסט שלו במקום.',
      one: 'לא הצלחנו לקרוא כתב בעמוד הזה. צלמו את התפריט עצמו, ישר ובאור טוב, או הדביקו את הטקסט שלו במקום.',
    );
    return '$_temp0';
  }

  @override
  String scanScreenFailureNotAMenu(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'העמודים האלה לא נראים כמו תפריט. צלמו את התפריט עצמו, או הדביקו את הטקסט שלו במקום.',
      one: 'העמוד הזה לא נראה כמו תפריט. צלמו את התפריט עצמו, או הדביקו את הטקסט שלו במקום.',
    );
    return '$_temp0';
  }

  @override
  String get scanScreenShrinkingPdf => 'מקטינים את ה־PDF לשליחה…';

  @override
  String get scanScreenPdfNotShrunk =>
      'לא ניתן היה להקטין את ה־PDF הזה מספיק כדי לשלוח אותו, ולכן הוא לא נוסף. נסו לצלם את העמודים שלו במקום.';

  @override
  String scanScreenPdfPagesLeftOut(int sent, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      sent,
      locale: localeName,
      other:
          'ב־PDF הזה יש $total עמודים. רק $sent העמודים הראשונים שלו ייקראו.',
      one: 'ב־PDF הזה יש $total עמודים. רק העמוד הראשון שלו ייקרא.',
    );
    return '$_temp0';
  }

  @override
  String scanScreenPdfPicturesNotRead(int count, int max) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'עוד $count עמודים ב־PDF הזה הם תמונות בלי טקסט. נקראים רק $max עמודים כאלה בכל פעם, ולכן הם לא ייקראו.',
      one:
          'עמוד נוסף ב־PDF הזה הוא תמונה בלי טקסט. נקראים רק $max עמודים כאלה בכל פעם, ולכן הוא לא ייקרא.',
    );
    return '$_temp0';
  }

  @override
  String websiteMenuNotFound(String site) {
    return 'Komeet לא מצא ב־⁦$site⁩ תפריט שאפשר לקרוא.';
  }

  @override
  String websitePageNotFound(String site) {
    return 'ב־⁦$site⁩ אין דף בכתובת הזו. בדקו את הכתובת.';
  }

  @override
  String websiteDisallowedByRobots(String site) {
    return '⁦$site⁩ מבקש מאפליקציות כמו Komeet לא לקרוא את הדפים שלו, ולכן Komeet לא קורא אותו.';
  }

  @override
  String websiteJsOnlyPage(String site) {
    return '⁦$site⁩ מציג את התפריט רק באמצעות JavaScript, ש-Komeet עדיין לא יודע לקרוא.';
  }

  @override
  String websiteUnreachable(String site) {
    return 'Komeet לא הצליח להגיע אל ⁦$site⁩ כרגע. בדקו את הכתובת ונסו שוב מאוחר יותר, או הדביקו או צלמו את התפריט בלשונית הסריקה.';
  }

  @override
  String websiteRefused(String site) {
    return '⁦$site⁩ דחה את הבקשה של Komeet, ולכן אי אפשר לקרוא את התפריט מהאתר. במקום זה הדביקו או צלמו את התפריט בלשונית הסריקה.';
  }

  @override
  String websiteTooLarge(String site) {
    return 'התפריט ב־⁦$site⁩ גדול מדי בשביל Komeet.';
  }

  @override
  String websiteRateLimited(String site) {
    return 'Komeet קרא את ⁦$site⁩ לפני רגע. חכו דקה ונסו שוב.';
  }

  @override
  String get websiteNoServerTitle => 'אתרים לא זמינים';

  @override
  String websiteNoServer(String site) {
    return 'הגרסה הזאת לא מחוברת לשרת של Komeet, שקורא אתרים של מסעדות, ולכן ⁦$site⁩ לא נקרא. במקום זה הדביקו את הטקסט של התפריט בלשונית הסריקה.';
  }

  @override
  String get websiteNoConsentTitle => 'הניתוח כבוי';

  @override
  String websiteNoConsent(String site) {
    return 'הניתוח כבוי, ולכן שום דבר לא נשלח ו־⁦$site⁩ לא נקרא. הדביקו את הטקסט של התפריט בלשונית הסריקה, או אשרו ניתוח בהגדרות.';
  }

  @override
  String websitePdfUnread(String site) {
    return 'התפריט ב־⁦$site⁩ הוא קובץ PDF, שרק השרת של Komeet יכול לקרוא, והוא לא נקרא כרגע. נסו שוב מאוחר יותר.';
  }

  @override
  String websitePdfUnreadBecause(String site, String why) {
    return 'התפריט ב־⁦$site⁩ הוא קובץ PDF, שרק השרת של Komeet יכול לקרוא. $why';
  }

  @override
  String get websitePdfWhyNotConfigured =>
      'קריאת קובצי PDF אינה זמינה בגרסה הזו או בשרת.';

  @override
  String get websitePdfWhyOffline => 'נראה שאין חיבור. התחברו ונסו שוב.';

  @override
  String get websitePdfWhyTimeout =>
      'השרת של Komeet לא סיים לקרוא אותו בזמן. נסו שוב.';

  @override
  String get websitePdfWhyRateLimited =>
      'המכשיר הזה הגיע למגבלה של Komeet לעת עתה. נסו שוב מאוחר יותר.';

  @override
  String get websitePdfWhyBadResponse =>
      'השרת של Komeet החזיר תשובה שאי אפשר להשתמש בה. נסו שוב.';

  @override
  String get websitePdfWhyUnavailable =>
      'השרת של Komeet עמוס כרגע. נסו שוב בעוד דקה.';

  @override
  String get websitePdfWhyNoDishesFound => 'לא ניתן היה לקרוא ממנו אף מנה.';

  @override
  String get websitePdfWhyBackendUnreachable =>
      'לא ניתן היה להתחבר לשרת של Komeet. נסו שוב.';

  @override
  String get websitePdfWhyConsentWithheld =>
      'אשרו ניתוח בהגדרות כדי לקרוא אותו.';

  @override
  String get websitePdfWhyTooLarge => 'הוא גדול מדי עבור השרת של Komeet.';

  @override
  String get websitePdfWhyUnsupportedLanguage =>
      'הוא כתוב באנגלית, ובינתיים Komeet קורא רק תפריטים בעברית.';

  @override
  String get websitePdfWhyOtherLanguage =>
      'הוא לא כתוב בעברית, ובינתיים Komeet קורא רק תפריטים בעברית.';

  @override
  String get fetchFailedBackendRateLimited =>
      'השרת של Komeet קיבל ממכשיר זה בקשות רבות בדקה האחרונה. חכו דקה ונסו שוב.';

  @override
  String get scanPickCameraDenied =>
      'ל-Komeet אין הרשאה להשתמש במצלמה. אפשרו גישה למצלמה בהגדרות המכשיר ונסו שוב.';

  @override
  String get scanPickLibraryDenied =>
      'ל-Komeet אין הרשאה לפתוח את התמונות או הקבצים שלכם. אפשרו גישה בהגדרות המכשיר ונסו שוב.';

  @override
  String get scanPickFailed => 'לא ניתן היה לפתוח את הקובץ. נסו שוב.';

  @override
  String get scanPickNotAnImage =>
      'הקובץ הזה אינו תמונה, ולכן הוא לא נוסף. בחרו תמונה מסוג JPEG, PNG או WebP.';

  @override
  String get scanPickNotAPdf => 'הקובץ הזה אינו PDF, ולכן הוא לא נוסף.';

  @override
  String scanPickSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count קבצים אינם תמונות, ולכן הם לא נוספו.',
      one: 'קובץ אחד אינו תמונה, ולכן הוא לא נוסף.',
    );
    return '$_temp0';
  }

  @override
  String get scanQrAction => 'סריקת קוד QR';

  @override
  String get scanQrTitle => 'סריקת קוד QR';

  @override
  String get scanQrInstruction => 'כוונו את המצלמה אל קוד ה-QR שעל השולחן.';

  @override
  String get scanQrCameraDenied =>
      'Komeet לא יכול להשתמש במצלמה. אפשרו גישה למצלמה בהגדרות המכשיר, או הדביקו את קישור התפריט.';

  @override
  String get scanQrCameraUnavailable =>
      'לא ניתן היה להפעיל את המצלמה. סגרו את המסך והדביקו את קישור התפריט.';

  @override
  String scanQrUnsupportedSource(String name) {
    return 'תפריטי $name עדיין לא נתמכים. צלמו את התפריט במקום.';
  }

  @override
  String get scanQrPhotographInstead =>
      'קוד ה-QR הזה לא מוביל לתפריט ש-Komeet יכול לקרוא. צלמו את התפריט במקום.';

  @override
  String get hiddenCarbsSectionLabel => 'פחמימות נסתרות אפשריות';

  @override
  String get hiddenCarbsCertaintySuspected => 'חשד';

  @override
  String get hiddenCarbsCertaintyLikely => 'סביר';

  @override
  String get drinksGuideTitle => 'מדריך שתייה';

  @override
  String get drinksGuideTitleCarbs => 'פחמימות במשקאות';

  @override
  String get drinksGuideCarbsOnly =>
      'המדריך הזה בודק רק פחמימות, לא את שאר ההעדפות שלך.';

  @override
  String get drinksGuideDisclaimer =>
      'טווחי פחמימות נטו טיפוסיים למנה סטנדרטית. כל הנתונים הם הערכות — הערכים האמיתיים משתנים לפי מותג, גודל ומתכון.';

  @override
  String get drinksGuideSectionOrderAsIs => 'להזמין כמו שהוא';

  @override
  String get drinksGuideSectionSwap => 'לבקש החלפה';

  @override
  String get drinksGuideSectionSkip => 'לדלג';

  @override
  String drinksGuideCarbsSemanticLabel(String range) {
    return 'הערכת פחמימות נטו, לא מאומתת: $range';
  }

  @override
  String drinksGuideCopySemanticLabel(String drink) {
    return 'העתיקו את הטקסט עבור $drink';
  }

  @override
  String get mapNavLabel => 'מפה';

  @override
  String get mapSearchHint => 'חיפוש מסעדה לפי שם';

  @override
  String get mapSearchClear => 'ניקוי החיפוש';

  @override
  String get mapSearchSearching => 'מחפשים בכל המפה…';

  @override
  String mapSearchElsewhere(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מסעדות במקומות אחרים במפה',
      two: 'שתי מסעדות במקומות אחרים במפה',
      one: 'מסעדה אחת במקום אחר במפה',
    );
    return '$_temp0';
  }

  @override
  String mapSearchNear(String place) {
    return 'ליד $place';
  }

  @override
  String get mapSearchMore => 'יש עוד מסעדות מתאימות. אפשר להקליד עוד מהשם.';

  @override
  String get mapSearchNone => 'אין במפה מסעדה בשם הזה.';

  @override
  String mapSearchFailed(String reason) {
    return 'לא הצלחנו לחפש בכל המפה. $reason';
  }

  @override
  String get mapFiltersButton => 'סינון';

  @override
  String mapFiltersButtonCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'סינון, $count מסננים פעילים',
      one: 'סינון, מסנן אחד פעיל',
    );
    return '$_temp0';
  }

  @override
  String get mapShowList => 'רשימה';

  @override
  String get mapShowMap => 'מפה';

  @override
  String get mapCentreOnMe => 'מרכוז במיקום שלי';

  @override
  String get mapLocationDenied =>
      'ל-Komeet אין גישה למיקום שלך. אפשר לבחור מיקום במקום.';

  @override
  String get mapLocationUnavailable =>
      'לא הצלחנו למצוא את המיקום שלך. אפשר לבחור מיקום במקום.';

  @override
  String mapAround(String place) {
    return 'באזור $place';
  }

  @override
  String mapPinSemantic(String name, String score) {
    return '$name, ציון קיטו $score';
  }

  @override
  String mapPinNoScoreSemantic(String name) {
    return '$name, עדיין אין ציון קיטו';
  }

  @override
  String get mapPinSelectedHint => 'נבחרה';

  @override
  String get mapUnnamedRestaurant => 'מסעדה ללא שם';

  @override
  String get mapNoScore => 'עדיין אין ציון קיטו';

  @override
  String get mapOpenMenu => 'פתיחת התפריט';

  @override
  String get mapAboutPlace => 'על המקום';

  @override
  String get mapCloseCard => 'סגירה';

  @override
  String get mapSourceScan => 'צולם או הודבק';

  @override
  String get mapSourceWebsite => 'מאתר המסעדה';

  @override
  String get mapLoading => 'מחפשים מסעדות…';

  @override
  String get mapNoBackendTitle => 'עדיין אין מסעדות במפה';

  @override
  String get mapNoBackendBody =>
      'מסעדות יופיעו כאן כשסועדים יוסיפו את התפריטים שלהן. בינתיים אפשר לסרוק או להדביק תפריט ולבדוק את המנות.';

  @override
  String get mapScanAction => 'סריקת תפריט';

  @override
  String get mapEmptyArea =>
      'עדיין אין כאן מסעדות. אפשר לסרוק תפריט ולהוסיף את הראשונה.';

  @override
  String get mapNoMatches => 'אף מסעדה כאן לא מתאימה לחיפוש ולמסננים.';

  @override
  String mapUncheckedHidden(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מקומות כאן עוד לא נבדקו לפי ההעדפות שלך.',
      two: 'שני מקומות כאן עוד לא נבדקו לפי ההעדפות שלך.',
      one: 'מקום אחד כאן עוד לא נבדק לפי ההעדפות שלך.',
    );
    return '$_temp0';
  }

  @override
  String mapNoMatchesUnchecked(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'אף מקום שנבדק כאן לא מתאים. עוד $count מקומות לא נבדקו לפי ההעדפות שלך.',
      two: 'אף מקום שנבדק כאן לא מתאים. עוד שני מקומות לא נבדקו לפי ההעדפות שלך.',
      one: 'אף מקום שנבדק כאן לא מתאים. עוד מקום אחד לא נבדק לפי ההעדפות שלך.',
    );
    return '$_temp0';
  }

  @override
  String get mapUncheckedShow => 'הצגת המקומות האלה';

  @override
  String get mapResetFilters => 'איפוס המסננים';

  @override
  String mapTruncated(num count) {
    return 'מוצגות כאן $count מסעדות. אפשר להתקרב כדי לראות את השאר.';
  }

  @override
  String mapClusterSemantic(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מסעדות כאן. אפשר להתקרב כדי לראות אותן.',
      two: 'שתי מסעדות כאן. אפשר להתקרב כדי לראות אותן.',
      one: 'מסעדה אחת כאן. אפשר להתקרב כדי לראות אותה.',
    );
    return '$_temp0';
  }

  @override
  String get mapClustersTruncated =>
      'התצוגה רחבה מדי כדי לספור את כל המסעדות: נספרות רק אלה שקרובות למרכז. אפשר להתקרב כדי לראות את השאר.';

  @override
  String mapClustersZoomIn(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count מסעדות בתצוגה.',
      two: 'שתי מסעדות בתצוגה.',
      one: 'מסעדה אחת בתצוגה.',
    );
    return '$_temp0 אפשר להתקרב במפה כדי לראות אותן ברשימה ולסנן אותן.';
  }

  @override
  String get mapClustersGo => 'מעבר אל המסעדות';

  @override
  String get mapFailureNotConfigured =>
      'בגרסה הזו של האפליקציה אין מפת מסעדות.';

  @override
  String get mapFailureTimeout => 'המסעדות של המפה התעכבו יותר מדי.';

  @override
  String get mapFailureUnreachable =>
      'לא הצלחנו להגיע לשרת של Komeet, ולכן ייתכן שחסרות מסעדות במפה.';

  @override
  String get mapFailureRateLimited =>
      'המפה הוזזה הרבה פעמים ברצף. כדאי לחכות רגע ולנסות שוב.';

  @override
  String get mapMayBeOutdated => 'ייתכן שהרשימה המוצגת אינה מעודכנת.';

  @override
  String get mapFailureNotFound => 'המסעדה הזו כבר לא במפה.';

  @override
  String get mapFailureBadResponse =>
      'משהו השתבש בשרת של Komeet. נסו שוב בעוד רגע.';

  @override
  String get mapReadFailureTimeout => 'השרת של Komeet לא ענה בזמן.';

  @override
  String get mapReadFailureUnreachable => 'לא הצלחנו להגיע לשרת של Komeet.';

  @override
  String get mapReadFailureRateLimited =>
      'נשלחו יותר מדי בקשות ברצף. כדאי לחכות רגע ולנסות שוב.';

  @override
  String get mapExploreLink => 'עוד דרכים לפתוח תפריט';

  @override
  String get mapFiltersTitle => 'סינון המפה';

  @override
  String get mapFiltersClose => 'סגירה';

  @override
  String get mapFiltersScoreHeading => 'ציון קיטו';

  @override
  String get mapFiltersAny => 'הכול';

  @override
  String mapFiltersScoreAtLeast(int score) {
    return '$score+';
  }

  @override
  String mapFiltersScoreSemantic(int score) {
    return 'ציון קיטו $score ומעלה';
  }

  @override
  String get mapFiltersDistanceHeading => 'מרחק';

  @override
  String mapFiltersDistanceKm(int km) {
    return '$km ק״מ';
  }

  @override
  String get mapFiltersDistanceNeedsPlace =>
      'כדי לסנן לפי מרחק צריך לבחור מיקום או למרכז את המפה במיקום שלך.';

  @override
  String get mapFiltersShowOnlyHeading => 'להציג רק';

  @override
  String get mapFiltersOrderAsIs => 'יש מנות להזמין כמו שהן';

  @override
  String get mapFiltersOrderAsIsCaption => 'לפחות מנה אחת בלי שינויים';

  @override
  String get mapFiltersSourceHeading => 'נוסף מ';

  @override
  String get mapFiltersSourceAny => 'מכל מקור';

  @override
  String get mapFiltersReset => 'איפוס';

  @override
  String mapFiltersApply(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'הצגת $count מסעדות',
      one: 'הצגת מסעדה אחת',
      zero: 'אין מסעדות מתאימות',
    );
    return '$_temp0';
  }

  @override
  String get mapFiltersApplyUncounted => 'החלת הסינון';

  @override
  String mapChipScore(int score) {
    return 'ציון $score+';
  }

  @override
  String mapChipRemove(String name) {
    return 'הסרת המסנן $name';
  }

  @override
  String get mapRestaurantTitle => 'מסעדה';

  @override
  String get mapRestaurantLoading => 'טוענים את המסעדה…';

  @override
  String get mapRestaurantScoreCaption => 'ציון קיטו, לפי התפריט';

  @override
  String get mapRestaurantNoAnalysis =>
      'לתפריט הזה עדיין אין הכרעות. אפשר לפתוח אותו ולבדוק את המנות.';

  @override
  String mapRestaurantOpenFullMenu(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'פתיחת התפריט המלא ($count מנות)',
      one: 'פתיחת התפריט המלא (מנה אחת)',
    );
    return '$_temp0';
  }

  @override
  String mapRestaurantUpdated(String date) {
    return 'התפריט נוסף או עודכן ב-$date';
  }

  @override
  String get mapRestaurantCountsHeading => 'המנות בתפריט';

  @override
  String mapOpenMenuFailed(String reason) {
    return 'לא הצלחנו לפתוח את התפריט. $reason';
  }

  @override
  String get reportRestaurantAction => 'דיווח על המסעדה';

  @override
  String get reportSheetTitle => 'מה לא בסדר?';

  @override
  String get reportSheetIntro =>
      'הבעלים של Komeet בודקים כל דיווח. נשמרים מה דיווחתם ומה הסיבה, ולא מי דיווח. אם אתם מחוברים ומדווחים על משפט של סועד, נשלח גם אישור ההתחברות שלכם, רק כדי לבדוק אם החשבון סומן כאמין.';

  @override
  String get reportReasonIncorrect => 'מקום, שם או תפריט שגויים';

  @override
  String get reportReasonClosed => 'נסגרה לצמיתות';

  @override
  String get reportReasonOffensive => 'פוגעני או לא הולם';

  @override
  String get reportReasonSpam => 'ספאם או פרסומת';

  @override
  String get reportReasonOther => 'משהו אחר';

  @override
  String get reportSend => 'שליחת הדיווח';

  @override
  String get reportSent => 'תודה. הדיווח ממתין לבדיקה.';

  @override
  String get reportFailureNotConfigured =>
      'לגרסה הזו של Komeet אין שרת, ולכן אי אפשר לשלוח ממנה דיווחים.';

  @override
  String get reportFailureBackendUnreachable =>
      'לא הצלחנו להגיע לשרת של Komeet, ולכן הדיווח לא נשלח. נסו שוב מאוחר יותר.';

  @override
  String get reportFailureTimeout =>
      'השרת של Komeet לא ענה בזמן, ולכן הדיווח לא נשלח. נסו שוב.';

  @override
  String get reportFailureRateLimited =>
      'יותר מדי דיווחים מהמכשיר הזה כרגע. חכו קצת ונסו שוב.';

  @override
  String get reportFailureNotFound => 'זה כבר לא במפה, ולכן אין על מה לדווח.';

  @override
  String get reportFailureAppNotVerified =>
      'השרת של Komeet לא הצליח לאשר שזו האפליקציה הרשמית של Komeet, ולכן הדיווח לא נשלח. עדכנו את האפליקציה ונסו שוב.';

  @override
  String get reportFailureBadResponse =>
      'משהו השתבש בשרת של Komeet, ולכן הדיווח לא נשלח. נסו שוב.';

  @override
  String get moderationTitle => 'תור הבדיקה';

  @override
  String get moderationIntro =>
      'דיווחים ותרומות ממתינים כאן להחלטת הבעלים. כדי לפתוח את התור יש להזין את קוד המפעיל. הקוד נשמר רק בזיכרון של העמוד הזה ונשכח כשיוצאים ממנו.';

  @override
  String get moderationTokenLabel => 'קוד מפעיל';

  @override
  String get moderationUnlock => 'פתיחת התור';

  @override
  String get moderationLock => 'נעילת התור';

  @override
  String get moderationRefresh => 'רענון';

  @override
  String get moderationShowLog => 'יומן';

  @override
  String get moderationShowQueue => 'תור';

  @override
  String moderationWaiting(int count) {
    return 'ממתינים: $count';
  }

  @override
  String moderationOverdueCount(int count) {
    return 'באיחור: $count';
  }

  @override
  String moderationReviewWithin(int hours) {
    return 'להחליט תוך $hours שעות';
  }

  @override
  String get moderationEmpty => 'אין שום דבר שממתין לבדיקה.';

  @override
  String get moderationMore =>
      'יש עוד פריטים שממתינים. אחרי ההחלטה על אלה יופיעו השאר.';

  @override
  String get moderationKindRestaurantReport => 'דיווח על מסעדה';

  @override
  String moderationKindOther(String kind) {
    return 'תרומה: $kind';
  }

  @override
  String moderationReports(int count) {
    return 'דווח $count פעמים';
  }

  @override
  String moderationAuthor(String nickname) {
    return 'מאת $nickname';
  }

  @override
  String get moderationAuthorAnonymous => 'מאת תורם אנונימי';

  @override
  String get moderationNoAccount => 'נשלח בלי חשבון';

  @override
  String moderationWaitingSince(String date) {
    return 'ממתין מאז $date';
  }

  @override
  String moderationDue(String date) {
    return 'עד $date';
  }

  @override
  String get moderationOverdue => 'באיחור';

  @override
  String get moderationActionTakeDown => 'הסרה מהמפה';

  @override
  String get moderationActionDismiss => 'דחיית הדיווח';

  @override
  String get moderationActionApprove => 'אישור';

  @override
  String get moderationActionReject => 'דחייה';

  @override
  String get moderationActionRemove => 'הסרה';

  @override
  String get moderationActionEdit => 'עריכה';

  @override
  String get moderationActionKeep => 'השארה מוצגת';

  @override
  String get moderationStillShown =>
      'עדיין מוצג: דווח על ידי מי שלא סומן כאמין, ולכן נשאר עד להחלטה';

  @override
  String get moderationTakeDownWarning =>
      'כל התפריטים של המסעדה הזו יימחקו מהמפה. כל אחד יוכל להוסיף אותה שוב בהמשך.';

  @override
  String get moderationNoteLabel => 'הערה ליומן (לא חובה)';

  @override
  String get moderationConfirm => 'אישור';

  @override
  String get moderationDone => 'בוצע.';

  @override
  String get moderationLogEmpty => 'עדיין אין שום דבר ביומן.';

  @override
  String moderationLogFailed(String reason) {
    return 'לא הצלחנו לקרוא את היומן. $reason';
  }

  @override
  String get moderationFailureNotConfigured =>
      'לגרסה הזו של Komeet אין שרת, ולכן אין תור.';

  @override
  String get moderationFailureBackendUnreachable =>
      'לא הצלחנו להגיע לשרת של Komeet, או שאין בו תור בדיקה.';

  @override
  String get moderationFailureTimeout => 'השרת של Komeet לא ענה בזמן. נסו שוב.';

  @override
  String get moderationFailureTokenRejected => 'השרת דחה את הקוד הזה.';

  @override
  String get moderationFailureTooManyAttempts =>
      'יותר מדי קודים שגויים. השרת הפסיק להקשיב לזמן מה.';

  @override
  String get moderationFailureServerNotConfigured =>
      'לא הוגדר בשרת קוד מפעיל, ולכן התור שלו סגור.';

  @override
  String get moderationFailureNotFound => 'הפריט הזה כבר לא קיים.';

  @override
  String get moderationFailureAlreadyDecided =>
      'כבר הוחלט על הפריט הזה. רעננו כדי לראות את התור כמו שהוא עכשיו.';

  @override
  String get moderationFailureNotEditable => 'אי אפשר לשנות את הפריט הזה כך.';

  @override
  String get moderationFailureBadResponse =>
      'השרת של Komeet ענה בצורה שהאפליקציה לא הצליחה לקרוא.';

  @override
  String get moderationCorrectionWarning =>
      'אישור משנה את השם, הכתובת או העיר של המסעדה במפה, לכולם.';

  @override
  String get moderationNewRestaurantWarning =>
      'האישור רק מתעד את ההצעה: הוספת המסעדה והתפריט שלה עדיין בידיים שלכם.';

  @override
  String moderationForDish(String dish) {
    return 'עבור: $dish';
  }

  @override
  String get suggestChangeAction => 'הצעת שינוי';

  @override
  String get suggestSheetTitle => 'הצעת שינוי';

  @override
  String get suggestSheetIntro =>
      'הבעלים של Komeet בודקים כל הצעה לפני שמישהו רואה אותה. היא מוצגת עם הכינוי שלכם, או כאנונימית.';

  @override
  String get suggestKindWaiterLine => 'משפט טוב יותר למלצר';

  @override
  String get suggestKindOutdatedMenu => 'התפריט לא מעודכן';

  @override
  String get suggestKindPlaceCorrection => 'השם או המיקום שגויים';

  @override
  String get suggestKindNewRestaurant => 'מסעדה להוספה';

  @override
  String get suggestDishLabel => 'מנה';

  @override
  String get suggestWaiterLineLabel => 'מה לומר למלצר';

  @override
  String get suggestNoteLabel => 'מה השתנה? (לא חובה)';

  @override
  String get suggestNameLabel => 'שם';

  @override
  String get suggestAddressLabel => 'כתובת';

  @override
  String get suggestCityLabel => 'עיר';

  @override
  String get suggestLinkLabel => 'קישור לתפריט או לאתר (לא חובה)';

  @override
  String get suggestSend => 'שליחת ההצעה';

  @override
  String get suggestSent => 'תודה. ההצעה שלכם ממתינה לבדיקה.';

  @override
  String get suggestNoDishes => 'אין בתפריט הזה מנות שאפשר להציע להן משפט.';

  @override
  String get suggestProblemDishRequired => 'צריך לבחור מנה.';

  @override
  String get suggestProblemTextTooShort => 'צריך לכתוב לפחות 5 תווים.';

  @override
  String get suggestProblemTextTooLong => 'אפשר לכתוב עד 300 תווים.';

  @override
  String get suggestProblemFieldTooLong => 'אחד השדות ארוך מדי.';

  @override
  String get suggestProblemNothingToChange =>
      'צריך לכתוב את השם, הכתובת או העיר הנכונים.';

  @override
  String get suggestProblemNameRequired => 'צריך שם.';

  @override
  String get suggestProblemLinkInvalid => 'קישור צריך להתחיל ב-https://.';

  @override
  String get suggestProblemDishNotFound => 'המנה הזו כבר לא בתפריט.';

  @override
  String get suggestProblemOther =>
      'השרת של Komeet לא קיבל את ההצעה כפי שנכתבה.';

  @override
  String get suggestFailureNotConfigured =>
      'לגרסה הזו של Komeet אין שרת, ולכן אי אפשר לשלוח ממנה הצעות.';

  @override
  String get suggestFailureSignInUnavailable =>
      'כדי להציע צריך חשבון, ובגרסה הזו של Komeet אין התחברות.';

  @override
  String get suggestFailureSignedOut =>
      'התנתקתם. כדי לשלוח הצעה צריך להתחבר שוב.';

  @override
  String get suggestFailureBackendUnreachable =>
      'לא הצלחנו להגיע לשרת של Komeet, ולכן שום דבר לא נשלח. נסו שוב מאוחר יותר.';

  @override
  String get suggestFailureTimeout =>
      'השרת של Komeet לא ענה בזמן, ולכן ההצעה לא נשלחה. נסו שוב.';

  @override
  String get suggestFailureRateLimited =>
      'יותר מדי הצעות מהמכשיר הזה כרגע. חכו קצת ונסו שוב.';

  @override
  String get suggestFailureNotFound => 'המסעדה הזו כבר לא במפה.';

  @override
  String get suggestFailureAppNotVerified =>
      'השרת של Komeet לא הצליח לאשר שזו האפליקציה הרשמית של Komeet, ולכן ההצעה לא נשלחה. עדכנו את האפליקציה ונסו שוב.';

  @override
  String get suggestFailureBadResponse =>
      'משהו השתבש בשרת של Komeet, וייתכן שההצעה לא נשלחה. אפשר לבדוק בהצעות שלי.';

  @override
  String get suggestedLinesHeading => 'משפטים למלצר מסועדים';

  @override
  String suggestedLineBy(String dish, String author) {
    return 'ל$dish, מאת $author';
  }

  @override
  String suggestedLineAnonymous(String dish) {
    return 'ל$dish, מאת סועד אנונימי';
  }

  @override
  String suggestedOutdated(String date) {
    return 'סועדים אומרים שהתפריט הזה לא מעודכן מאז $date.';
  }

  @override
  String get reportLineAction => 'דיווח על המשפט';

  @override
  String get mySuggestionsTitle => 'ההצעות שלי';

  @override
  String get mySuggestionsSettingsHint => 'מה הצעתם, ומה מצב כל הצעה';

  @override
  String get mySuggestionsSignIn => 'כדי לראות את ההצעות שלך צריך להתחבר.';

  @override
  String get mySuggestionsEmpty => 'עדיין לא הצעתם שום דבר.';

  @override
  String get mySuggestionStatusPending => 'ממתינה לבדיקה';

  @override
  String get mySuggestionStatusApproved => 'אושרה';

  @override
  String get mySuggestionStatusRejected => 'לא התקבלה';

  @override
  String get mySuggestionStatusRemoved => 'הוסרה';

  @override
  String mySuggestionSent(String date) {
    return 'נשלחה ב-$date';
  }

  @override
  String get suggestRestaurantAction => 'הצעת מסעדה';

  @override
  String get accountSectionTitle => 'חשבון';

  @override
  String get accountSectionNote =>
      'חשבון מאפשר להוסיף טיפים, דירוגים ושינויים למפה המשותפת. המפה, התפריטים שבה והמקומות שלי לא צריכים חשבון אף פעם.';

  @override
  String get accountSignInRow => 'התחברות';

  @override
  String get accountSignInRowSubtitle => 'עם Google, כדי לתרום למפה';

  @override
  String get accountSignInRowSubtitleWithApple =>
      'עם Google או Apple, כדי לתרום למפה';

  @override
  String get accountUnavailable => 'ההתחברות עדיין לא זמינה.';

  @override
  String get accountChecking => 'בודקים את החשבון שלך…';

  @override
  String get accountSignInTitle => 'התחברות כדי לתרום';

  @override
  String get accountSignInBody =>
      'חשבון נדרש כדי לשתף תפריט במפה או להציע שינוי. המפה, התפריטים שבה והמקומות שלי לא צריכים חשבון אף פעם.';

  @override
  String get accountSignInPrivacy =>
      'התרומות שלך מוצגות עם כינוי שבחרת, או בלי שם בכלל. אף פעם לא השם האמיתי או האימייל שלך.';

  @override
  String get accountSignInLegal =>
      'שירות ההתחברות של Google שומר את כתובת האימייל שלך. השרת של Komeet לא שומר אותה. חשבון מיועד לבני 14 ומעלה, ומתחת לגיל 18 צריך אישור של הורה או אפוטרופוס.';

  @override
  String get accountContinueGoogle => 'המשך עם Google';

  @override
  String get accountContinueApple => 'המשך עם Apple';

  @override
  String get accountSigningIn => 'מתחברים…';

  @override
  String get accountNotNow => 'לא עכשיו';

  @override
  String accountShownAs(String nickname) {
    return 'התרומות שלך מוצגות בשם $nickname';
  }

  @override
  String get accountShownAnonymous => 'התרומות שלך מוצגות בלי שם';

  @override
  String get accountStayAnonymous => 'להישאר אנונימי';

  @override
  String get accountStayAnonymousSubtitle => 'בלי שם ליד הטיפים והדירוגים שלך';

  @override
  String get accountNicknameLabel => 'כינוי';

  @override
  String get accountNicknameHelper => '3 עד 24 אותיות, ספרות, רווחים, _ - או .';

  @override
  String get accountSave => 'שמירה';

  @override
  String get accountSaved => 'נשמר.';

  @override
  String get accountSignOut => 'התנתקות';

  @override
  String get accountDelete => 'מחיקת החשבון';

  @override
  String get accountDeleteConfirmTitle => 'למחוק את החשבון?';

  @override
  String get accountDeleteConfirmBody =>
      'החשבון והכינוי שלך יימחקו מהשרת של Komeet, והמכשיר יתנתק מהחשבון. מה שתרמת, כמו הצעות, משפטים למלצר, דיווחים ומנות ששיתפת, נשאר, בלי שום דבר שמזהה אותך. הפרטים יכולים להישאר בגיבויים של Komeet עד 4 שבועות. לפי Google, המחיקה המלאה אצלה יכולה לקחת עד 180 יום. מה שנשמר במכשיר הזה נשאר. אי אפשר לבטל את זה.';

  @override
  String get accountDeleteConfirmAction => 'מחיקה';

  @override
  String get accountDeleted => 'החשבון שלך נמחק.';

  @override
  String get authFailureCancelled => 'ההתחברות בוטלה.';

  @override
  String get authFailureNetwork =>
      'אין חיבור לשירות ההתחברות. כדאי לבדוק את האינטרנט ולנסות שוב.';

  @override
  String get authFailureNotConfigured =>
      'ההתחברות עדיין לא הוגדרה בגרסה הזו של Komeet.';

  @override
  String get authFailureRejected =>
      'ההתחברות נדחתה. אפשר לנסות שוב עם חשבון אחר.';

  @override
  String get authFailureRejectedOtherProvider =>
      'ההתחברות נדחתה. אם התחברת בעבר עם הספק השני, כדאי להשתמש בו.';

  @override
  String get authFailureUnsupported => 'דרך ההתחברות הזו לא זמינה במכשיר הזה.';

  @override
  String get authFailureSignedOut => 'אף אחד לא מחובר במכשיר הזה.';

  @override
  String get authFailurePopupBlocked =>
      'הדפדפן חסם את חלון ההתחברות. אפשר לאשר חלונות קופצים לאתר הזה ולנסות שוב.';

  @override
  String get authFailureFailed => 'ההתחברות לא הצליחה. נסו שוב.';

  @override
  String get accountFailureNotConfigured =>
      'לגרסה הזו של Komeet אין שרת, ולכן חשבונות לא זמינים.';

  @override
  String get accountFailureSignedOut => 'נותקת מהחשבון. אפשר להתחבר שוב.';

  @override
  String get accountFailureBackendUnreachable =>
      'אי אפשר להגיע לשרת של Komeet. נסו שוב מאוחר יותר.';

  @override
  String get accountFailureTimeout => 'השרת של Komeet לא ענה בזמן. נסו שוב.';

  @override
  String get accountFailureRateLimited =>
      'יותר מדי ניסיונות כרגע. כדאי לחכות דקה ולנסות שוב.';

  @override
  String get accountFailureServerNotConfigured =>
      'השרת של Komeet עדיין לא מציע חשבונות.';

  @override
  String get accountFailureIdentityUnavailable =>
      'שירות ההתחברות לא עונה לשרת של Komeet כרגע. נסו שוב מאוחר יותר.';

  @override
  String get accountFailureNicknameTooShort => 'כינוי צריך לפחות 3 תווים.';

  @override
  String get accountFailureNicknameTooLong => 'כינוי יכול להכיל עד 24 תווים.';

  @override
  String get accountFailureNicknameCharacters =>
      'אפשר להשתמש באותיות, ספרות, רווחים, _ - או ., ולהתחיל באות או בספרה.';

  @override
  String get accountFailureNicknameReserved =>
      'הכינוי הזה שמור ל-Komeet. כדאי לבחור כינוי אחר.';

  @override
  String get accountFailureNicknameRequired =>
      'צריך לבחור כינוי, או להישאר אנונימי.';

  @override
  String get accountFailureAppNotVerified =>
      'השרת של Komeet לא הצליח לאשר שזו האפליקציה הרשמית של Komeet. עדכנו את האפליקציה ונסו שוב.';

  @override
  String get accountFailureBadResponse => 'משהו השתבש בשרת של Komeet. נסו שוב.';

  @override
  String get accountFailurePassRequired =>
      'לסנכרון צריך כרטיס בתוקף. מה שכבר שמור בחשבון עדיין מגיע למכשיר הזה.';

  @override
  String get accountFailureOtherAccount =>
      'המכשיר הזה הסתנכרן עם חשבון אחר, ולכן הסנכרון כובה ושום דבר לא התערבב. אפשר להפעיל אותו שוב כדי לסנכרן עם החשבון הזה.';

  @override
  String get accountFailureHistoryFull =>
      'החשבון שומר כבר את הכמות המרבית. אפשר להסיר מנות או הערות ולנסות שוב.';

  @override
  String get historySyncTitle => 'סנכרון בין המכשירים שלי';

  @override
  String get historySyncWhat =>
      'עותק של המסעדות שאהבתם, המנות שסימנתם, ההזמנות הקבועות וההערות שלכם נשמר בשרת של Komeet, כדי שתראו אותם בכל מכשיר שתתחברו בו. משתמשים אחרים לא רואים את העותק. התפריטים שפתחתם, ההעדפות והמיקום לא נשלחים.';

  @override
  String get historySyncMedical =>
      'הערה נשמרת בדיוק כמו שכתבתם אותה, ולכן עדיף לא לכתוב בה פרטים רפואיים.';

  @override
  String get historySyncWorking => 'מסתנכרן…';

  @override
  String get historySyncDone => 'הכול מעודכן.';

  @override
  String get historySyncPaused =>
      'הסנכרון בין המכשירים שלכם פועל, וימתין עד שתתחברו שוב.';

  @override
  String get historySyncOffTitle => 'לכבות את הסנכרון?';

  @override
  String get historySyncOffBody =>
      'מה שנמצא במכשיר הזה נשאר. גם העותק בחשבון נשאר, אלא אם תמחקו אותו. המחיקה עוצרת את הסנכרון גם במכשירים האחרים שלכם, וכל אחד מהם שומר את מה שיש בו.';

  @override
  String get historySyncOffAction => 'כיבוי';

  @override
  String get historySyncOffDeleteAction => 'כיבוי ומחיקת העותק';

  @override
  String get historySyncCopyDeleted => 'העותק בחשבון שלכם נמחק.';

  @override
  String get historySyncDeleteCopy => 'מחיקת העותק בחשבון שלי';

  @override
  String get historySyncDeleteCopyTitle => 'למחוק את העותק בחשבון?';

  @override
  String get historySyncDeleteCopyBody =>
      'העותק יימחק מהשרת של Komeet והסנכרון ייעצר במכשירים האחרים שלכם. כל מכשיר שומר את מה שיש בו.';

  @override
  String get historySyncClearNote =>
      'הסנכרון פועל, ולכן הוא יכובה קודם: העותק בחשבון שלכם נשאר, וגם מה שיש במכשירים האחרים.';

  @override
  String get historySyncAccountDeleteNote =>
      'גם העותק שהסנכרון שומר בחשבון יימחק.';

  @override
  String get myPlacesIntroSynced =>
      'מסעדות שאהבתם ומה שעבד לכם שם. נשמר במכשיר הזה, עם עותק בחשבון שלכם.';

  @override
  String get myPlacesFeedbackPrivacySynced =>
      'התשובה שלכם נשמרת במכשיר הזה, עם עותק בחשבון שלכם.';

  @override
  String get dishConfirmPrivacySharedSynced =>
      'רק העובדה שזה עבד משותפת עם אחרים, כספירה. כל השאר נשמר במכשיר הזה, עם עותק בחשבון שלכם.';

  @override
  String get premiumTitle => 'Komeet פרימיום';

  @override
  String get premiumSectionTitle => 'פרימיום';

  @override
  String get premiumMark => 'פרימיום';

  @override
  String get premiumSettingsHint =>
      'היסטוריה מסונכרנת, תפריטים בלי חיבור ומסננים מתקדמים';

  @override
  String get premiumSettingsActive => 'פרימיום פעיל';

  @override
  String get paywallReasonSync =>
      'סנכרון ההיסטוריה בין מכשירים הוא חלק מפרימיום.';

  @override
  String get paywallReasonOffline =>
      'שמירת תפריט לפתיחה בלי חיבור היא חלק מפרימיום.';

  @override
  String get paywallReasonFilters => 'המסנן הזה הוא חלק מפרימיום.';

  @override
  String get paywallIntro =>
      'כל מה שצריך כדי למצוא מה לאכול נשאר בחינם. פרימיום מוסיף כמה נוחויות ועוזר להחזיק את Komeet.';

  @override
  String get paywallFeaturesHeading => 'מה פרימיום מוסיף';

  @override
  String get paywallFeatureSync => 'ההיסטוריה שלך מגובה, ובכל המכשירים שלך';

  @override
  String get paywallFeatureOffline => 'שמירת תפריטים לפתיחה בלי חיבור לאינטרנט';

  @override
  String get paywallFeatureFilters => 'עוד מסננים במפה';

  @override
  String get paywallFeatureSoon => 'בקרוב';

  @override
  String get paywallFreeForever =>
      'תמיד בחינם: המפה, כל תפריט וכל סריקה, מה שאומרים למלצר וכל מה שהקהילה מוסיפה.';

  @override
  String get paywallPlansHeading => 'בחירת מסלול';

  @override
  String get paywallPlanYearly => 'שנתי';

  @override
  String get paywallPlanMonthly => 'חודשי';

  @override
  String paywallPricePerYear(String price) {
    return '$price לשנה';
  }

  @override
  String paywallPricePerMonth(String price) {
    return '$price לחודש';
  }

  @override
  String paywallPlanLabel(String plan, String price) {
    return '$plan, $price';
  }

  @override
  String get paywallSubscribe => 'הצטרפות למינוי';

  @override
  String get paywallRestore => 'שחזור רכישות';

  @override
  String get paywallContinueFree => 'להמשיך במסלול החינמי';

  @override
  String get paywallBilling =>
      'החיוב נעשה דרך App Store או Google Play. פרימיום הוא עסקה מתמשכת ללא תקופה קצובה: הוא מתחדש עד שמבטלים, ואפשר לבטל בכל עת בהגדרות החשבון בחנות. ב-14 הימים הראשונים מקבלים החזר מלא; אחר כך, החזר על החלק שלא נוצל. נזכיר לכם 30 עד 60 יום לפני חידוש שנתי.';

  @override
  String get paywallPreview =>
      'תצוגה מקדימה: אין חנות מחוברת, ולכן אין חיוב. הצטרפות מפעילה פרימיום עד שהאפליקציה תיפתח מחדש.';

  @override
  String get paywallActive => 'פרימיום פעיל. תודה!';

  @override
  String get paywallRestoredNone => 'לא נמצא מינוי פרימיום לחשבון החנות הזה.';

  @override
  String get paywallCancelled => 'הרכישה בוטלה, ולכן לא היה חיוב.';

  @override
  String get paywallPending =>
      'הרכישה ממתינה לאישור החנות. פרימיום יופעל ברגע שהיא תאושר.';

  @override
  String get paywallFailedNotSold => 'פרימיום לא נמכר בגרסה הזו של Komeet.';

  @override
  String get paywallFailedStoreUnavailable =>
      'אי אפשר להגיע לחנות במכשיר הזה כרגע, ולכן לא היה חיוב.';

  @override
  String get paywallFailedProductNotFound =>
      'המסלול הזה עדיין לא למכירה בחנות, ולכן לא היה חיוב.';

  @override
  String get paywallFailedStoreError => 'החנות דיווחה על בעיה ברכישה. נסו שוב.';

  @override
  String paywallTrialThenPerYear(int days, String price) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days ימים חינם',
      two: 'יומיים חינם',
      one: 'יום אחד חינם',
    );
    return '$_temp0, ואחר כך $price לשנה';
  }

  @override
  String get paywallTrialTerms =>
      'תקופת הניסיון בחינם היא במסלול השנתי. נזכיר לכם יומיים לפני שהיא נגמרת; מבטלים לפני כן ולא מחויבים בכלום.';

  @override
  String get paywallMilestoneSecondDevice =>
      'התחברתם גם במכשיר נוסף. עם פרימיום ההיסטוריה שלכם זהה בכולם.';

  @override
  String get paywallMilestoneThirdMenuDay =>
      'פתחתם תפריטים בשלושה ימים שונים. פרימיום שומר את התפריטים שתבחרו, לפתיחה גם בלי חיבור.';

  @override
  String get paywallMilestoneFifthPlace =>
      'חמישה מקומות ב\"המקומות שלי\". פרימיום מגבה אותם, כך שטלפון חדש מתחיל איתם.';

  @override
  String get paywallMilestoneOffline =>
      'התפריט הזה לא נטען בלי חיבור. עם פרימיום, התפריטים ששמרתם נפתחים גם בלי חיבור.';

  @override
  String premiumReminderTrialTitle(String date) {
    return 'תקופת הניסיון בחינם נגמרת ב-$date';
  }

  @override
  String premiumReminderTrialBody(String price) {
    return 'אחר כך יחויבו $price לשנה דרך החנות. מבטלים לפני כן ולא מחויבים בכלום.';
  }

  @override
  String premiumReminderRenewalTitle(String date) {
    return 'פרימיום מתחדש ב-$date';
  }

  @override
  String premiumReminderRenewalBody(String price) {
    return '$price לשנה נוספת יחויבו דרך החנות. אפשר לבטל בכל עת לפני כן.';
  }

  @override
  String get premiumReminderDismiss => 'הבנתי';

  @override
  String get premiumManageSubscription => 'ניהול המינוי';

  @override
  String get premiumManageFailed =>
      'לא הצלחנו לפתוח את דף המינויים של החנות. אפשר לפתוח אותו מהגדרות החשבון באפליקציית החנות.';

  @override
  String premiumSettingsTrialEnds(String date) {
    return 'ניסיון בחינם עד $date';
  }

  @override
  String premiumSettingsRenews(String date) {
    return 'מתחדש ב-$date';
  }

  @override
  String get dishConfirmShare => 'שיתוף עם סועדים אחרים';

  @override
  String get dishConfirmShareHint =>
      'מוסיף אתכם לספירת הסועדים שהמנה עבדה להם. נשלחים המסעדה, המנה ומספר אקראי שנוצר במכשיר הזה, כדי שכל מכשיר ייספר פעם אחת. השם שלכם לא נשלח, ואחרי השליחה אי אפשר לבטל. פועל עד שתכבו אותו; המכשיר הזה זוכר את הבחירה שלכם.';

  @override
  String get dishConfirmPrivacyShared =>
      'רק העובדה שזה עבד משותפת, כספירה. כל השאר נשמר במכשיר הזה.';

  @override
  String dishConfirmedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count סועדים אומרים שזה עבד',
      two: 'שני סועדים אומרים שזה עבד',
      one: 'סועד אחד אומר שזה עבד',
    );
    return '$_temp0';
  }

  @override
  String menuConfirmedDiners(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count סועדים שיתפו מה עבד להם כאן',
      two: 'שני סועדים שיתפו מה עבד להם כאן',
      one: 'סועד אחד שיתף מה עבד לו כאן',
    );
    return '$_temp0';
  }

  @override
  String get dishConfirmCounted => 'תודה. נספרתם עבור המנה הזו.';

  @override
  String get dishConfirmRepeat => 'כבר שיתפתם את המנה הזו. היא נספרת פעם אחת.';

  @override
  String get dishConfirmFailureNotConfigured =>
      'בגרסה הזו של Komeet אין שרת, ולכן אי אפשר לשתף.';

  @override
  String get dishConfirmFailureTimeout =>
      'השרת של Komeet לא ענה בזמן, ולכן זה לא שותף. נסו שוב.';

  @override
  String get dishConfirmFailureBackendUnreachable =>
      'לא הצלחנו להגיע לשרת של Komeet, ולכן זה לא שותף.';

  @override
  String get dishConfirmFailureRateLimited =>
      'יותר מדי שיתופים כרגע. נסו שוב מאוחר יותר.';

  @override
  String get dishConfirmFailureRestaurantNotFound =>
      'המסעדה הזו כבר לא במפה של Komeet, ולכן זה לא שותף.';

  @override
  String get dishConfirmFailureDishNotFound =>
      'התפריט המשותף כבר לא כולל את המנה הזו, ולכן זה לא שותף.';

  @override
  String get dishConfirmFailureFull =>
      'המסעדה הזו לא יכולה לספור מנות נוספות כרגע.';

  @override
  String get dishConfirmFailureRejected =>
      'השרת של Komeet דחה את המנה הזו, ולכן היא לא שותפה.';

  @override
  String get dishConfirmFailureAppNotVerified =>
      'השרת של Komeet לא הצליח לאשר שזו האפליקציה הרשמית של Komeet, ולכן זה לא שותף. עדכנו את האפליקציה.';

  @override
  String get dishConfirmFailureNotOffered =>
      'השרת של Komeet עדיין לא סופר מנות משותפות.';

  @override
  String get dishConfirmFailureBadResponse =>
      'משהו השתבש בשרת של Komeet, ולכן זה לא שותף.';

  @override
  String get namePlaceShareFailedSignedOut =>
      'השם נשמר. כדי לשתף תפריטים במפה צריך להתחבר; עד אז התפריט נשאר במכשיר הזה.';

  @override
  String namePlaceDoneSentForReview(String name) {
    return 'תודה! ל$name כבר יש תפריט במפה, אז התפריט שלכם נשלח לבדיקה של Komeet. התפריט הנוכחי נשאר עד שיאושר.';
  }

  @override
  String namePlaceDoneKeptSignedOut(String name) {
    return 'נשמר בשם $name. כדי להוסיף תפריטים למפה צריך להתחבר; התפריט נשאר במכשיר הזה.';
  }

  @override
  String get moderationKindMenuReplacement => 'תפריט חדש למקום שכבר במפה';

  @override
  String moderationDishCount(int count) {
    return '$count מנות';
  }

  @override
  String get moderationTrusted => 'תורם/ת מהימן/ה';

  @override
  String get moderationTrust => 'לסמן כמהימן/ה';

  @override
  String get moderationUntrust => 'להסיר סימון מהימנות';

  @override
  String get moderationTrustedTitle => 'תורמים מהימנים';

  @override
  String get moderationTrustedIntro =>
      'ההצעות והתפריטים החדשים שלהם לא עוברים בתור. רק הבעלים של Komeet מוסיפים או מסירים כאן.';

  @override
  String get moderationTrustedEmpty => 'עדיין אין אף אחד מהימן.';

  @override
  String get moderationTrustedAnonymous => 'תורם/ת אנונימי/ת';

  @override
  String get dietPreferencesTitle => 'מה סגנון האכילה שלך?';

  @override
  String get dietPreferencesSubtitle =>
      'אפשר לבחור כל מה שמתאים, ולשנות בכל רגע.';

  @override
  String get dietProfileKeto => 'קיטו';

  @override
  String get dietProfileKetoHint => 'מעט מאוד פחמימות';

  @override
  String get dietProfileLowCarb => 'דל פחמימות';

  @override
  String get dietProfileLowCarbHint => 'פחות פחמימות, בלי להגיע לקיטו';

  @override
  String get dietProfileNoAddedSugar => 'ללא תוספת סוכר';

  @override
  String get dietProfileNoAddedSugarHint => 'שום דבר ממותק';

  @override
  String get dietProfileHighProtein => 'עתיר חלבון';

  @override
  String get dietProfileHighProteinHint => 'מנות שהחלבון במרכז שלהן';

  @override
  String get dietProfileDairyFree => 'ללא מוצרי חלב';

  @override
  String get dietProfileDairyFreeHint => 'בלי חלב, גבינה, חמאה ושמנת';

  @override
  String get dietProfileLactoseFree => 'ללא לקטוז';

  @override
  String get dietProfileLactoseFreeHint => 'חמאה וגבינה קשה זה בסדר';

  @override
  String get dietProfileGlutenFree => 'ללא גלוטן';

  @override
  String get dietProfileGlutenFreeHint => 'בלי חיטה, שעורה ושיפון';

  @override
  String get dietProfileVegetarian => 'צמחוני';

  @override
  String get dietProfileVegetarianHint => 'בלי בשר ובלי דגים';

  @override
  String get dietProfilePescatarian => 'פסקטריאני';

  @override
  String get dietProfilePescatarianHint => 'דגים כן, בשר לא';

  @override
  String get dietProfileNoShellfish => 'בלי פירות ים';

  @override
  String get dietProfileNoShellfishHint => 'בלי שרימפס, קלמרי או מולים';

  @override
  String get dietProfileVegan => 'טבעוני';

  @override
  String get dietProfileVeganHint => 'שום דבר מן החי';

  @override
  String get dietProfilePaleo => 'פליאו';

  @override
  String get dietProfilePaleoHint => 'בלי דגנים, קטניות, מוצרי חלב וסוכר';

  @override
  String get dietProfileWholeFood => 'מזון מלא';

  @override
  String get dietProfileWholeFoodHint =>
      'שום דבר מזוקק, מטוגן בשמן עמוק או מעובד';

  @override
  String dietPreferencesPicked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'נבחרו $count. מנה צריכה להתאים לכולן.',
      two: 'נבחרו 2. מנה צריכה להתאים לשתיהן.',
      one: 'נבחרה אחת.',
      zero: 'צריך לבחור לפחות אחת.',
    );
    return '$_temp0';
  }

  @override
  String get dietPreferencesNotMedical =>
      'אלה העדפות, לא ייעוץ רפואי. לא מיועד לאלרגיות או לצליאק.';

  @override
  String get dietPreferencesShow => 'להראות לי איפה לאכול';

  @override
  String get dietPreferencesSave => 'שמירה';

  @override
  String get dietPreferencesSkip => 'לדלג בינתיים';

  @override
  String dietSafetyNotice(
    String names,
    int count,
    String pronoun,
    String lactose,
  ) {
    String _temp0 = intl.Intl.selectLogic(pronoun, {
      'feminine': 'הן',
      'other': 'הם',
    });
    String _temp1 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$_temp0 כאן העדפות',
      one: 'היא כאן העדפה',
    );
    String _temp2 = intl.Intl.selectLogic(lactose, {
      'yes': 'אי-סבילות ללקטוז, ',
      'other': '',
    });
    return 'האפליקציה קוראת תפריטים, לא מטבחים. $names $_temp1. אין להסתמך על האפליקציה במקרה של $_temp2צליאק, אלרגיה או תזונה רפואית. היא לא רואה זיהום צולב, מטגנת משותפת או מרכיב שלא כתוב בתפריט. תמיד כדאי לשאול במסעדה.';
  }

  @override
  String get dietSafetyNameGlutenFree => 'ללא גלוטן';

  @override
  String get dietSafetyNameDairyFree => 'ללא חלב';

  @override
  String get dietSafetyNameLactoseFree => '״ללא לקטוז״';

  @override
  String get dietSafetyNameNoShellfish => '״בלי פירות ים״';

  @override
  String dietSafetyNamesNext(String names, String next) {
    return '$names, $next';
  }

  @override
  String dietSafetyNamesLast(String names, String last) {
    return '$names ו$last';
  }

  @override
  String get settingsDietTitle => 'ההעדפות שלי';

  @override
  String get settingsDietNote => 'כל תפריט והמפה נשפטים לפיהן.';

  @override
  String get settingsDietChange => 'לשנות';

  @override
  String get dietVerdictSuitable => 'מתאים';

  @override
  String get dietVerdictWithChange => 'עם שינוי';

  @override
  String get dietVerdictAskFirst => 'לשאול קודם';

  @override
  String get dietVerdictNotSuitable => 'לא מתאים';

  @override
  String dietFitPercent(int percent) {
    return '$percent%';
  }

  @override
  String get dietFitLabel => 'מתאים לך';

  @override
  String dietFitSemanticLabel(int percent) {
    return '$percent% מהמנות מתאימות להעדפות שלך';
  }

  @override
  String dietChosenSemanticLabel(String names) {
    return 'ההעדפות שלך: $names';
  }

  @override
  String get dietEditAction => 'עריכה';

  @override
  String get dietEditSemanticLabel => 'עריכת ההעדפות שלך';

  @override
  String get dietSayToWaiter => 'לומר למלצר';

  @override
  String get dietAskWaiter => 'לשאול את המלצר';

  @override
  String get dietShowWaiterCard => 'להציג ככרטיס למלצר';

  @override
  String get dietHighProtein => 'עתיר חלבון';

  @override
  String dietReasonEvidence(String group, String evidence) {
    return '$group: $evidence';
  }

  @override
  String dietReasonPossible(String group) {
    return '$group: לא כתוב, כדאי לשאול';
  }

  @override
  String get dietReasonCarbs => 'פחמימות';

  @override
  String dietReasonKeto(String reason) {
    return 'קיטו: $reason';
  }

  @override
  String get dietReasonProteinLow => 'מעט חלבון';

  @override
  String get dietReasonProteinMedium => 'יש חלבון, אבל לא הרבה';

  @override
  String get dietReasonUnknown => 'אין מספיק פרטים בתפריט';

  @override
  String get dietGroupDairy => 'מוצרי חלב';

  @override
  String get dietGroupGluten => 'גלוטן';

  @override
  String get dietGroupGrains => 'דגנים';

  @override
  String get dietGroupRefinedGrain => 'קמח לבן או אורז לבן';

  @override
  String get dietGroupLegumes => 'קטניות';

  @override
  String get dietGroupMeat => 'בשר';

  @override
  String get dietGroupFishSeafood => 'דגים או פירות ים';

  @override
  String get dietGroupShellfish => 'פירות ים';

  @override
  String get dietGroupEgg => 'ביצה';

  @override
  String get dietGroupHoney => 'דבש';

  @override
  String get dietGroupAddedSugar => 'סוכר';

  @override
  String get dietGroupDeepFried => 'טיגון עמוק';

  @override
  String get dietGroupProcessedMeat => 'בשר מעובד';

  @override
  String get dietGroupGelatin => 'ג\'לטין';

  @override
  String get dietBreadIsTheDish =>
      'הלחם הוא חלק מהמנה. אפשר לחפש בתפריט סלט או צלחת דומים.';

  @override
  String get dietNoteLowCarbLegumes =>
      'קטניות: בתזונה דלת פחמימות יש מי שאוכלים אותן ויש מי שנמנעים.';

  @override
  String get dietNoteDairyCookingFat =>
      'מעט חמאה או גהי, שהם מוצרי חלב. כדאי לשאול אם אפשר להכין בשמן.';

  @override
  String get dietNotePaleoButter => 'חמאה: תלוי בגרסת הפליאו שלך.';

  @override
  String get dietNotePaleoHoney => 'דבש: תלוי בגרסת הפליאו שלך.';

  @override
  String get dietNotePaleoSyrup => 'סילאן או מייפל: תלוי בגרסת הפליאו שלך.';

  @override
  String get dietNotePaleoProcessedMeat =>
      'נקניק או בשר מעובד: תלוי בגרסת הפליאו שלך.';

  @override
  String get dietNotePaleoPotato => 'תפוח אדמה: תלוי בגרסת הפליאו שלך.';

  @override
  String dietNoteLowLactose(String food) {
    return '$food: מעט לקטוז';
  }

  @override
  String get dietNoteLowLactoseCheese => 'גבינה';

  @override
  String get dietFactsNotConfigured =>
      'בינתיים האפליקציה יודעת לשפוט תפריטים רק לפי קיטו, ולכן התפריט הזה מוצג בלי תוצאות.';

  @override
  String get dietFactsBudgetSpent =>
      'אי אפשר לבדוק תפריטים חדשים לפי ההעדפות שלך עד החודש הבא. התפריט מוצג בלי תוצאות.';

  @override
  String get dietFactsConsentWithheld =>
      'כדי לבדוק את התפריט לפי ההעדפות שלך צריך לאשר ניתוח בהגדרות.';

  @override
  String get dietFactsOffline =>
      'אין חיבור לאינטרנט, ולכן לא היה אפשר לבדוק את התפריט לפי ההעדפות שלך.';

  @override
  String get dietFactsTimeout =>
      'בדיקת התפריט ארכה יותר מדי זמן. הוא מוצג בלי תוצאות.';

  @override
  String get dietFactsRateLimited =>
      'המכשיר הזה הגיע למספר התפריטים החדשים שאפשר לבדוק כרגע. אפשר לנסות שוב מאוחר יותר.';

  @override
  String get dietFactsNothingRead =>
      'לא היה אפשר לקרוא את המנות בתפריט הזה. הוא מוצג בלי תוצאות. אפשר לפתוח אותו שוב מחר לניסיון נוסף.';

  @override
  String get dietFactsBadResponse =>
      'לא היה אפשר לקרוא את המנות בתפריט הזה. הוא מוצג בלי תוצאות.';

  @override
  String get dietFactsBackendUnreachable =>
      'לא היה אפשר להתחבר לשרת, ולכן התפריט מוצג בלי תוצאות.';

  @override
  String get dietFactsUnavailable =>
      'השרת עמוס כרגע, ולכן התפריט מוצג בלי תוצאות. אפשר לנסות שוב בעוד דקה.';

  @override
  String get dietFactsTooLarge =>
      'התפריט הזה גדול מדי לבדיקה. הוא מוצג בלי תוצאות.';

  @override
  String get dietFactsNoDishes => 'לא נמצאו מנות בתפריט הזה.';

  @override
  String get dietFactsEnglish =>
      'התפריט הזה כתוב באנגלית. בינתיים אפשר לבדוק רק תפריטים בעברית, ולכן אין בו תוצאות.';

  @override
  String get dietFactsOtherLanguage =>
      'התפריט הזה לא כתוב בעברית. בינתיים אפשר לבדוק רק תפריטים בעברית, ולכן אין בו תוצאות.';

  @override
  String get dietShowingSuitable => 'מוצגות מנות שמתאימות לך';

  @override
  String get dietShowingWithChange => 'מוצגות מנות שדורשות שינוי או שאלה';

  @override
  String get dietShowingNotSuitable => 'מוצגות מנות שלא מתאימות לך';

  @override
  String get dietShowingSuitableOrChange =>
      'מוצגות מנות שמתאימות לך, כמו שהן או עם שינוי';

  @override
  String get dietLegendSuitable => 'שום דבר בתפריט לא נוגד את ההעדפות שלך.';

  @override
  String get dietLegendWithChange =>
      'מתאים אחרי שינוי או שאלה: הכרטיס אומר מה.';

  @override
  String get dietLegendNotSuitable => 'מה שנוגד את ההעדפות שלך הוא חלק מהמנה.';

  @override
  String get dietLegendNote =>
      'מנה צריכה להתאים לכל ההעדפות שנבחרו. התוצאות מבוססות רק על הטקסט של התפריט.';

  @override
  String get mapFitsMe => 'מתאים לי';

  @override
  String get mapFitPinsNote => 'על הסיכות: % המנות שמתאימות לך';

  @override
  String mapFitCounts(int suitable, int withChange) {
    String _temp0 = intl.Intl.pluralLogic(
      suitable,
      locale: localeName,
      other: '$suitable מנות מתאימות לך',
      one: 'מנה אחת מתאימה לך',
      zero: 'אין מנה שמתאימה לך כמו שהיא',
    );
    return '$_temp0 · $withChange עם שינוי';
  }

  @override
  String mapFitCountedFor(String names) {
    return 'מחושב לפי $names.';
  }

  @override
  String get mapFitUnknown => 'עוד לא נבדק';

  @override
  String get mapFitUnknownBody =>
      'התפריט הזה עוד לא נבדק לפי ההעדפות שלך. אפשר לפתוח אותו ולבדוק את המנות.';

  @override
  String get mapFitCaption => 'מנות שמתאימות להעדפות שלך כמו שהן';

  @override
  String mapPinFitSemantic(String name, int percent) {
    return '$name, $percent% מהמנות מתאימות לך';
  }

  @override
  String mapPinNoFitSemantic(String name) {
    return '$name, עוד לא נבדק לפי ההעדפות שלך';
  }

  @override
  String get mapFiltersMatchTitle => 'מתאים להעדפות שלי';

  @override
  String get mapFiltersMatchCaption => 'רק מקומות שיש בהם מנות שמתאימות לך';

  @override
  String get mapFiltersFitHeading => 'מנות שמתאימות לך';

  @override
  String mapFiltersFitAtLeast(int percent) {
    return '‎$percent%+‎';
  }

  @override
  String mapFiltersFitSemantic(int percent) {
    return '$percent% או יותר מהמנות מתאימות לך';
  }

  @override
  String get mapFiltersFitCaption =>
      'המספר על כל סיכה הוא אחוז המנות שמתאימות לך.';

  @override
  String mapChipFit(int percent) {
    return '$percent% ומעלה מתאימות לך';
  }

  @override
  String get savedNotCheckedForYou => 'לא נבדק לפי ההעדפות שלך במכשיר הזה.';

  @override
  String get dishReportAction => 'דיווח על סימון שגוי';

  @override
  String dishReportActionSemanticLabel(String dish) {
    return 'דיווח על סימון שגוי של המנה $dish';
  }

  @override
  String dishReportDoneSemanticLabel(String dish) {
    return 'דיווחתם על המנה $dish';
  }

  @override
  String get dishReportDone => 'דיווחתם על המנה הזו';

  @override
  String get dishReportTitle => 'מה לא נכון כאן?';

  @override
  String dishReportShown(String verdict) {
    return 'באפליקציה מסומן: $verdict';
  }

  @override
  String get dishReportShownModifiable => 'עם שינוי או שאלה';

  @override
  String get dishReportUnsuitable => 'יש בה משהו שלא מתאים';

  @override
  String get dishReportSuitable => 'היא דווקא כן מתאימה';

  @override
  String get dishReportWaiterLine => 'המשפט למלצר לא נכון';

  @override
  String get dishReportMisread => 'השם או התיאור נקראו לא נכון';

  @override
  String get dishReportContains => 'מה יש בה? (לא חובה)';

  @override
  String get dishContentSugar => 'סוכר';

  @override
  String get dishContentFlour => 'קמח או לחם';

  @override
  String get dishContentDairy => 'חלב';

  @override
  String get dishContentEgg => 'ביצה';

  @override
  String get dishContentMeat => 'בשר או עוף';

  @override
  String get dishContentFish => 'דג';

  @override
  String get dishContentShellfish => 'פירות ים';

  @override
  String get dishReportPrivacy =>
      'נשמרים רק המנה, הסימון שלה ומה שבחרתם, ושם המסעדה אם התפריט במפה. לא נשמר מי דיווח ולא נשלחות ההעדפות שלכם.';

  @override
  String get moderationKindDishReport => 'דיווח על מנה';

  @override
  String moderationDishShown(String counts) {
    return 'הוצג: $counts';
  }

  @override
  String moderationDishContains(String counts) {
    return 'לפי המדווחים יש בה: $counts';
  }

  @override
  String get moderationActionUphold => 'אישור הטעות';

  @override
  String get moderationUpholdNote =>
      'האישור רושם את הטעות כדי שאפשר יהיה לתקן אותה. שום דבר לא משתנה באפליקציה מעצמו.';

  @override
  String get accountFailurePassCodeUnknown =>
      'הקוד לא נכון. כדאי לבדוק אותו ולנסות שוב.';

  @override
  String get accountFailurePassCodeUsed =>
      'כבר השתמשו בקוד הזה. כל קוד עובד פעם אחת.';

  @override
  String get accountFailurePassCodeEnded => 'הקוד ישן מדי וכבר לא עובד.';

  @override
  String get accountDeletePassLost =>
      'גם המנוי שלך יימחק, עם התפריטים החדשים שנשארו בו. אי אפשר להחזיר אותו.';

  @override
  String get dietFactsSignInRequired =>
      'התפריט הזה חדש כאן, ובשביל בדיקה של תפריט חדש צריך חשבון, בחינם. המפה והתפריטים שעליה פתוחים לכולם.';

  @override
  String get dietFactsTasteSpent =>
      'התפריטים החדשים שלך בחינם נגמרו. קוד של מנוי פותח עוד. המפה והתפריטים שעליה נשארים בחינם.';

  @override
  String get dietFactsPassSpent =>
      'כל התפריטים החדשים של המנוי שלך נגמרו. קוד נוסף פותח עוד. המפה והתפריטים שעליה נשארים בחינם.';

  @override
  String dietFactsPassSpentUntil(String date) {
    return 'התפריטים החדשים שהמנוי נותן בינתיים נגמרו. עוד תפריטים יהיו ב-$date. המפה והתפריטים שעליה נשארים בחינם.';
  }

  @override
  String menusLeftFree(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'נשארו $count תפריטים חדשים בחינם',
      two: 'נשארו שני תפריטים חדשים בחינם',
      one: 'נשאר תפריט חדש אחד בחינם',
      zero: 'לא נשארו תפריטים חדשים בחינם',
    );
    return '$_temp0';
  }

  @override
  String menusLeftPass(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'נשארו $count תפריטים חדשים במנוי',
      two: 'נשארו שני תפריטים חדשים במנוי',
      one: 'נשאר תפריט חדש אחד במנוי',
      zero: 'לא נשארו כרגע תפריטים חדשים במנוי',
    );
    return '$_temp0';
  }

  @override
  String get menusLeftFreeNote => 'המפה והתפריטים שעליה בחינם ולא נספרים.';

  @override
  String menusLeftPassUntil(String date) {
    return 'המנוי פתוח עד $date.';
  }

  @override
  String menusLeftPassAgain(String date, String again) {
    return 'המנוי פתוח עד $date. עוד תפריטים חדשים יהיו ב-$again.';
  }

  @override
  String get passCodeAction => 'הזנת קוד';

  @override
  String get passCodeTitle => 'הזנת הקוד של המנוי';

  @override
  String get passCodeLabel => 'קוד';

  @override
  String get passCodeHelper =>
      '12 אותיות ומספרים באנגלית. כל קוד עובד פעם אחת.';

  @override
  String get passCodeOpen => 'פתיחת המנוי';

  @override
  String get moderationPassTitle => 'קודים למנוי';

  @override
  String get moderationPassIntro => 'יצירת קוד ושליחה שלו למי ששילם.';

  @override
  String get moderationPassDays30 => 'קוד ל-30 יום';

  @override
  String get moderationPassYear => 'קוד לשנה';

  @override
  String get moderationPassOnce =>
      'כדאי להעתיק עכשיו: הקוד לא נשמר בשום מקום ואי אפשר להציג אותו שוב. הוא עובד פעם אחת, תוך שנה.';

  @override
  String get moderationFailurePassesOff =>
      'המנויים כבויים בשרת הזה, ולכן קוד לא יפתח כלום.';
}
