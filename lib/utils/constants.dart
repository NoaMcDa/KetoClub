/// Project-wide constants (architecture.md §5, §18.3).
///
/// Every number and string with meaning lives here or in an enum, with a
/// name and a note on where it came from. The keto vocabulary below is
/// the authoritative dataset from `vocabulary_spec.md` (the four D-V1..D-V4
/// product decisions that deliberately depart from README.md); where this
/// file and README.md disagree, this file wins.
library;

// ---------------------------------------------------------------------------
// App identity
// ---------------------------------------------------------------------------

/// The product name as shown in the app bar and the browser tab.
const String appName = 'Komeet';

// ---------------------------------------------------------------------------
// Cache and request tuning (architecture.md §6.4)
// ---------------------------------------------------------------------------

/// How long a cached menu is considered fresh before it is refetched
/// (architecture.md §6.4, §17.5).
const Duration menuCacheTtl = Duration(hours: 24);

/// How long the app waits for Komeet's server where the device has no answer
/// of its own: scanned pages, where a scan may need Tesseract at about 2 s a
/// page (D33), a website, or what a menu's dishes hold. A menu that the
/// device can judge for keto has [ketoAnswerWait]. A slow server is not an
/// offline device, so running out maps to `timeout`, never to `offline`.
const Duration analysisRequestTimeout = Duration(seconds: 120);

/// The part of [ketoAnswerWait] that does not depend on the menu: a server
/// that slept, starting (15 s, the guess of `docs/DEPLOY_CLOUD_RUN.md`).
const Duration ketoAnswerWaitBase = Duration(seconds: 15);

/// What [ketoAnswerWait] adds for each dish. The slowest 110-dish menu Keton
/// read alone took 20.05 s on the measuring desktop, 182 ms a dish, and a
/// cloud processor is taken to need twice as long.
const Duration ketoAnswerWaitPerDish = Duration(milliseconds: 400);

/// The dishes [ketoAnswerWait] counts: Keton reads no more of one menu in a
/// request (`KETON_MAX_DISHES` on the server).
const int ketoAnswerWaitMaxDishes = 110;

/// How long the app waits for Komeet's server to judge a menu of [dishes]
/// for keto before the device's own rules answer (D112): 19 s for 10 dishes,
/// 39 s for 60 and 59 s at most. Only for a request that the device can
/// answer itself; every other one has [analysisRequestTimeout].
Duration ketoAnswerWait(int dishes) =>
    ketoAnswerWaitBase +
    ketoAnswerWaitPerDish * dishes.clamp(0, ketoAnswerWaitMaxDishes);

/// The most dishes a pasted or website menu keeps (`TextMenuSource`, and
/// the backend's readers, which take the number from the golden vocabulary,
/// D25).
///
/// A sanity bound, not a menu size: real Israeli Wolt venues list many
/// hundreds of dishes (a supermarket), so it sits well above any real menu
/// (issue #188).
const int maxAnalysedDishes = 1000;

/// The longest `why`, in UTF-16 code units, Keton's composer writes for
/// one dish (`MAX_WHY_UNITS` in `backend/app/model/word_bank.py`, pinned
/// to this value through the golden vocabulary, D25).
const int maxWhyLength = 300;

/// The longest waiter instruction, in UTF-16 code units, Keton's composer
/// writes for one dish (`backend/app/model/keto_choice.py`, which reads it
/// from the golden vocabulary, D25).
const int maxModificationLength = 300;

// ---------------------------------------------------------------------------
// Net-carb limit and verdict definitions (issue #57)
// ---------------------------------------------------------------------------

/// The net-carb limit, in grams, a dish must not exceed to be green
/// (`DishVerdict.orderAsIs`) when the user has not chosen one (issue #57).
/// README.md lines 64-69's traffic-light table sets it at 6 g.
const int defaultNetCarbLimitGrams = 6;

/// The lowest net-carb limit the Settings stepper offered (issue #57),
/// removed with that stepper; kept because the golden vocabulary (D25)
/// exports it.
const int minNetCarbLimitGrams = 2;

/// The highest net-carb limit the Settings stepper offered (issue #57);
/// see [minNetCarbLimitGrams].
const int maxNetCarbLimitGrams = 25;

/// The placeholder [verdictDefinitionsTemplate] carries where the
/// net-carb limit goes, replaced by [verdictDefinitionsFor].
const String netCarbLimitPlaceholder = '{limit}';

/// The three verdicts and their definitions, as the menu screen's legend
/// shows them for a rules result. Sourced from README.md lines 64-69 (the
/// Traffic-Light Classification table).
///
/// A template: the green definition's net-carb figure is
/// [netCarbLimitPlaceholder], filled by [verdictDefinitionsFor] with the
/// user's limit (issue #57). One line per verdict, in `DishVerdict` order;
/// the legend splits on that.
const String verdictDefinitionsTemplate = '''
orderAsIs — net carbohydrates {limit}g or less, a healthy fat-and-protein base, and no starchy side, sugary sauce, or flour coating: order it exactly as printed.
modifiable — the core protein, fish, egg, or salad is keto-compliant, but the dish arrives with a starchy side (fries, mash, rice, bread), a root vegetable (carrot, beet, corn), or a sugary sauce or glaze (teriyaki, honey, barbecue): order it with the stated substitution or removal.
nonKeto — the dish is built on a high-carbohydrate foundation no substitution can fix, such as pasta, pizza crust, a rice bowl, noodles, a breaded or battered protein, or a pastry or dessert base: skip it.''';

/// [verdictDefinitionsTemplate] with [netCarbLimitGrams] in place of
/// [netCarbLimitPlaceholder]: the text the menu screen's legend shows
/// (issue #57).
String verdictDefinitionsFor(int netCarbLimitGrams) =>
    verdictDefinitionsTemplate.replaceAll(
      netCarbLimitPlaceholder,
      '$netCarbLimitGrams',
    );

// ---------------------------------------------------------------------------
// Dietary rule toggles (issue #56)
// ---------------------------------------------------------------------------

/// The dietary constraint the "Strict seed-oil free" toggle records.
///
/// It is the toggle's identity, not copy the user reads: the value in
/// `ClassificationOptions.dietaryConstraints`, sent to Komeet's server
/// with a menu, recorded in a cached analysis's options snapshot, and
/// looked for by the rule engine on the device and on the server (D25,
/// through the golden vocabulary). Editing it re-analyses every menu
/// cached under the old text and stops an older app build's toggle from
/// matching, so it is kept word for word.
const String seedOilFreeConstraint =
    'Strict seed-oil free: the user avoids industrial seed oils (canola, '
    'rapeseed, soybean, sunflower, corn, cottonseed and generic vegetable '
    'oil). A dish that is fried, deep-fried or cooked in one of them is '
    'modifiable, with a modification asking for it to be cooked in olive '
    'oil, butter or tallow instead, unless it is already nonKeto.';

/// The dietary constraint the "Dairy-free keto" toggle records. See
/// [seedOilFreeConstraint] for why it is kept word for word.
const String dairyFreeConstraint =
    'Dairy-free keto: the user eats no dairy. A dish containing cheese, '
    'cream, butter, milk or yogurt is modifiable, with a modification '
    'asking for it without the dairy component, unless it is already '
    'nonKeto.';

/// The dietary constraint the "Carnivore only" toggle records. See
/// [seedOilFreeConstraint] for why it is kept word for word.
const String carnivoreOnlyConstraint =
    'Carnivore only: the user eats only animal foods (meat, fish, seafood, '
    'eggs and animal fats). A dish that includes any vegetable, salad, '
    'fruit, legume, herb garnish or other plant is modifiable, with a '
    'modification asking for only the meat, fish or eggs, with no plants, '
    'unless it is already nonKeto.';

// ---------------------------------------------------------------------------
// Verdict explanation strings (`vocabulary_spec.md` "why strings")
// ---------------------------------------------------------------------------
//
// A dish's reason (its `why`) is shown in the app's interface language,
// not the menu's (issue #601, architecture.md D41): both engines write it
// in every language of [reasonLanguages] (`AnalysedDish.whyByLanguage`).
// The waiter sentences stay in the menu's language (§12).

/// The interface languages a dish's reason is written in: the keys of
/// `AnalysedDish.whyByLanguage`, in the order both engines write them
/// (issue #601, architecture.md D41). They are the language codes of the
/// app's two UI locales (a test pins them to `AppLocalizations`), and the
/// server reads them through the golden vocabulary (D25).
const List<String> reasonLanguages = <String>['en', 'he'];

/// [en] and [he], one reason in each interface language, as an
/// `AnalysedDish.whyByLanguage` map keyed by [reasonLanguages] (issue
/// #601). The server's `reasons_by_language` builds the same map.
Map<String, String> reasonsByLanguage({
  required String en,
  required String he,
}) {
  final byLanguage = <String, String>{'en': en, 'he': he};
  return Map<String, String>.unmodifiable(<String, String>{
    for (final language in reasonLanguages) language: byLanguage[language]!,
  });
}

/// Shown for a `DishVerdict.orderAsIs` (green) dish, English.
const String greenWhyEn =
    'Nothing starchy, sweet or breaded turned up in this dish. Order it as '
    'printed.';

/// Shown for a `DishVerdict.orderAsIs` (green) dish, Hebrew.
const String greenWhyHe =
    'לא נמצאו במנה פחמימות, סוכר או ציפוי קמח. אפשר '
    'להזמין אותה כמו שהיא.';

/// Shown for a `DishVerdict.modifiable` (yellow) dish, English.
const String yellowWhyEn =
    'The core of this dish is keto, but it arrives with a carb component. '
    'Ask for the change below.';

/// Shown for a `DishVerdict.modifiable` (yellow) dish, Hebrew.
const String yellowWhyHe =
    'בסיס המנה מתאים לקיטו, אבל מוגש איתה רכיב עתיר '
    'פחמימות. בקשו את השינוי שמופיע כאן.';

/// Shown for a `DishVerdict.nonKeto` (red) dish, English. `{base}` is
/// replaced by the matched trigger's display label (see
/// [nonKetoBaseLabelsEn]) by whichever service renders this string.
const String redWhyEn = 'Built on {base}, which cannot be made keto.';

/// Shown for a `DishVerdict.nonKeto` (red) dish, Hebrew. `{base}` is
/// replaced by the matched trigger's display label (see
/// [nonKetoBaseLabelsHe]). Grammatical for every label with no gender or
/// number agreement needed: do not prefix the label with `ה`.
const String redWhyHe = 'המנה מבוססת על {base}, ואי אפשר להתאים אותה לקיטו.';

// ---------------------------------------------------------------------------
// Shareable menu card text (issue #54)
// ---------------------------------------------------------------------------

/// Heading for the "order as-is" (green) group in `MenuShareText`'s
/// output, English. Bilingual and Dart-literal like the waiter templates
/// above, and for the same documented reason (this file's own doc
/// comment): the shared text follows the **menu's** language, detected
/// from the dish text, not the reader's UI locale, so it cannot be an ARB
/// key resolved against the current `Locale`.
const String shareGreenHeadingEn = 'Order as-is:';

/// Heading for the "order as-is" (green) group in `MenuShareText`'s
/// output, Hebrew. See [shareGreenHeadingEn].
const String shareGreenHeadingHe = 'להזמין כמו שהוא:';

/// Heading for the "with changes" (yellow) group in
/// `MenuShareText`'s output, English. See [shareGreenHeadingEn].
const String shareYellowHeadingEn = 'With changes:';

/// Heading for the "with changes" (yellow) group in
/// `MenuShareText`'s output, Hebrew. See [shareGreenHeadingEn].
const String shareYellowHeadingHe = 'עם שינויים:';

/// The line under the restaurant's name in `MenuShareText`'s output: which
/// preferences the dishes were chosen for (#930), English. See
/// [shareGreenHeadingEn].
const String sharePreferencesEn = 'Dietary preferences: {preferences}';

/// The line under the restaurant's name in `MenuShareText`'s output: which
/// preferences the dishes were chosen for (#930), Hebrew.
const String sharePreferencesHe = 'העדפות תזונה: {preferences}';

/// The line under the dishes in `MenuShareText`'s output: what the list does
/// not hold (#930), English. See [shareGreenHeadingEn].
const String shareLeftOutNoteEn =
    'Dishes to skip, and dishes that were not read, are not on this list.';

/// The line under the dishes in `MenuShareText`'s output: what the list does
/// not hold (#930), Hebrew.
const String shareLeftOutNoteHe =
    'מנות שכדאי לדלג עליהן, ומנות שלא נקראו, לא מופיעות ברשימה.';

/// The last line of `MenuShareText`'s output when a model copied a dish of
/// it off a photograph (architecture.md D107), English. See
/// [shareGreenHeadingEn].
const String shareCopiedNoteEn =
    'Read from a photo. Check the dishes on the menu.';

/// The last line of `MenuShareText`'s output when a model copied a dish of
/// it off a photograph (architecture.md D107), Hebrew.
const String shareCopiedNoteHe = 'המנות נקראו מתמונה. כדאי לבדוק אותן בתפריט.';

// ---------------------------------------------------------------------------
// Keton's reasons and waiter lines (issue #523)
// ---------------------------------------------------------------------------
//
// Keton, the trained dish classifier, predicts facts, flags and a rule code
// but writes no text; the server's `app.model.templates` picks these
// templates for it. They are Dart literals for the reason the waiter
// templates above are: a script follows the dish's language, not the UI
// locale. The `why` sentences are written in both languages for every dish
// instead, and shown in the UI's (issue #601, D41). The server reads them,
// through `vocabulary.json`'s `keton`
// section (`tool/golden/golden_export.dart`), so this file stays the one
// place the copy is written. The app reads only the `Y6` sentence of
// [ketonWhyEn] and [ketonWhyHe]: an unsure dish's reason line (`DishCard`,
// issue #600). The fact, flag and rule-code keys are those of
// the training code (`ml/tags/derive.py`). Each map's order is the order its
// lines are shown in, and the exporter keeps it.

// --- Approved by the owner (2026-12-01): change only with the owner. -------

/// Keton's waiter line for each fact that has one, English, in the order
/// a script lists them. The `adjustable_drink` line is treated as
/// approved, to confirm (#523).
const Map<String, String> ketonWaiterLinesEn = <String, String>{
  'in_bread': 'Without the bread, on a plate',
  'fixed_carb_side': 'Swap the side for a ketogenic option',
  'carb_choice': 'Choose the option without carbs',
  'carb_base_or_topping': 'Without the base / without the topping',
  'sweet_sauce_separable': 'Without the sweet sauce, or sauce on the side',
  'adjustable_drink': 'With cream or unsweetened almond milk, no sugar',
  'missing_info': 'Ask what the dish contains',
};

/// Keton's waiter line for each fact that has one, Hebrew. Same keys and
/// order as [ketonWaiterLinesEn].
const Map<String, String> ketonWaiterLinesHe = <String, String>{
  'in_bread': 'בלי הלחם, בצלחת',
  'fixed_carb_side': 'להחליף את התוספת באחת שמתאימה לקיטו',
  'carb_choice': 'לבחור את האפשרות בלי פחמימה',
  'carb_base_or_topping': 'בלי המצע / בלי התוספת מעל',
  'sweet_sauce_separable': 'בלי הרוטב המתוק, או רוטב בצד',
  'adjustable_drink': 'עם שמנת או חלב שקדים לא ממותק, בלי סוכר',
  'missing_info': 'לברר מה המנה מכילה',
};

/// The hidden carb's waiter question for each of Keton's check flags,
/// English, in the order a dish lists its hidden carbs.
const Map<String, String> ketonHiddenCarbQuestionsEn = <String, String>{
  'check_binder': 'Ask whether the meat has breadcrumbs or starch',
  'check_coating': 'Check that it is fried without flour or batter',
  'check_sugar_or_starch': 'Ask whether it has sugar, starch or potato',
};

/// The hidden carb's waiter question for each of Keton's check flags,
/// Hebrew. Same keys and order as [ketonHiddenCarbQuestionsEn].
const Map<String, String> ketonHiddenCarbQuestionsHe = <String, String>{
  'check_binder': 'לשאול אם יש פירורי לחם או עמילן בבשר',
  'check_coating': 'לוודא שהטיגון בלי קמח או בלילה',
  'check_sugar_or_starch': 'לשאול אם יש סוכר, עמילן או תפוח אדמה',
};

/// Keton's question for a yellow dish with no waiter line and no flag, and
/// for an unsure dish, English.
const String ketonFallbackQuestionEn =
    'Ask the kitchen whether the dish has hidden carbs';

/// Keton's question for a yellow dish with no waiter line and no flag, and
/// for an unsure dish, Hebrew.
const String ketonFallbackQuestionHe =
    'לשאול את המטבח אם יש במנה פחמימות נסתרות';

// --- Approved by the owner on 2026-12-08 (was a draft, #523's open point). -

/// The `unsure` key of [ketonWhyEn] and [ketonWhyHe].
const String ketonUnsureKey = 'unsure';

/// **Approved 2026-12-08.** Keton's `why` for each restaurant-mode rule
/// code that gives a verdict, plus [ketonUnsureKey], English.
const Map<String, String> ketonWhyEn = <String, String>{
  'G1': 'Keto as served',
  'G2': 'A keto dip',
  'G3': 'A drink without sugar',
  'Y1': 'Comes with a carb side',
  'Y2': 'Served in bread',
  'Y3': 'Has a base, a topping or a sweet sauce that can be left off',
  'Y4': 'A drink that can be adjusted',
  'Y5': 'Not enough information about the dish',
  'Y6': 'One detail to check with the kitchen',
  'R1': 'The dish itself is a carb',
  'R2': 'Has a carb coating',
  'R3': 'Cooked with sugar or starch',
  'R4': 'In bread, with no keto core',
  'R5': 'A carb dip',
  'R6': 'A combo with no keto core',
  ketonUnsureKey: 'Not sure this dish is keto',
};

/// **Approved 2026-12-08**, with the diet's name respelled `קיטו` on
/// 2026-12-22 (issue #797). Keton's `why` per rule code, Hebrew. Same keys
/// and order as [ketonWhyEn].
const Map<String, String> ketonWhyHe = <String, String>{
  'G1': 'מתאימה לקיטו כמו שהיא',
  'G2': 'מטבל שמתאים לקיטו',
  'G3': 'משקה בלי סוכר',
  'Y1': 'מגיעה עם תוספת פחמימתית',
  'Y2': 'מוגשת בתוך לחם',
  'Y3': 'יש מצע, תוספת מעל או רוטב מתוק שאפשר להוריד',
  'Y4': 'משקה שאפשר להתאים',
  'Y5': 'חסר מידע על המנה',
  'Y6': 'יש פרט לברר עם המטבח',
  'R1': 'המנה עצמה פחמימה',
  'R2': 'מצופה בציפוי פחמימתי',
  'R3': 'מבושלת עם סוכר או עמילן',
  'R4': 'בתוך לחם, בלי עיקר שמתאים לקיטו',
  'R5': 'מטבל פחמימתי',
  'R6': 'ארוחה משולבת בלי עיקר שמתאים לקיטו',
  ketonUnsureKey: 'לא בטוח שהמנה מתאימה לקיטו',
};

/// **Approved 2026-12-08.** The hidden carb's `source` for each of Keton's
/// check flags, English. Same keys and order as
/// [ketonHiddenCarbQuestionsEn].
const Map<String, String> ketonHiddenCarbSourcesEn = <String, String>{
  'check_binder': 'Binder in the meat',
  'check_coating': 'Flour or batter coating',
  'check_sugar_or_starch': 'Sugar, starch or potato',
};

/// **Approved 2026-12-08.** The hidden carb's `source` for each of Keton's
/// check flags, Hebrew. Same keys and order as
/// [ketonHiddenCarbQuestionsEn].
const Map<String, String> ketonHiddenCarbSourcesHe = <String, String>{
  'check_binder': 'חומר מקשר בבשר',
  'check_coating': 'ציפוי של קמח או בלילה',
  'check_sugar_or_starch': 'סוכר, עמילן או תפוח אדמה',
};

/// **Approved 2026-12-08.** The sentence that names the word of a dish
/// that explains its verdict (issue #548), for each fact and check flag a
/// word can explain, English. `{words}` is one or two words from the
/// server's word bank, joined with ", ". One sentence per kind; a fact's
/// sentence asserts, a flag's sentence only raises the question.
const Map<String, String> ketonNamedWhyEn = <String, String>{
  'carb_body': 'Based on {words}',
  'coated': 'Breaded or battered: {words}',
  'sweet_or_starch_cooked_in': 'Cooked with {words}',
  'in_bread': 'Served in {words}',
  'fixed_carb_side': 'Comes with {words}',
  'carb_choice': 'The choices include {words}',
  'carb_base_or_topping': 'Has {words} as a base or topping',
  'sweet_sauce_separable': 'The sauce is sweet: {words}',
  'adjustable_drink': 'A drink with milk or syrup: {words}',
  'check_binder': 'May have breadcrumbs or starch: {words}',
  'check_coating': 'May be coated in flour or batter: {words}',
  'check_sugar_or_starch': 'May have sugar or starch: {words}',
};

/// **Approved 2026-12-08.** The naming sentence per fact and check flag,
/// Hebrew. Same keys and order as [ketonNamedWhyEn].
const Map<String, String> ketonNamedWhyHe = <String, String>{
  'carb_body': 'מבוססת על {words}',
  'coated': 'מצופה בפירורים או בבלילה: {words}',
  'sweet_or_starch_cooked_in': 'מבושלת עם {words}',
  'in_bread': 'מוגשת בתוך {words}',
  'fixed_carb_side': 'מגיעה עם {words}',
  'carb_choice': 'בין האפשרויות: {words}',
  'carb_base_or_topping': 'יש {words} כמצע או כתוספת מעל',
  'sweet_sauce_separable': 'הרוטב מתוק: {words}',
  'adjustable_drink': 'משקה עם חלב או סירופ: {words}',
  'check_binder': 'ייתכן שיש פירורי לחם או עמילן: {words}',
  'check_coating': 'ייתכן שיש ציפוי קמח או בלילה: {words}',
  'check_sugar_or_starch': 'ייתכן שיש סוכר או עמילן: {words}',
};

/// The placeholder of [ketonChooseOptionsEn] and [ketonChooseOptionsHe]
/// that the named values replace.
const String ketonChooseOptionsPlaceholder = '{options}';

/// **Approved 2026-12-08.** The waiter line that names the keto values of
/// a mandatory choice (#525), in place of the generic `carb_choice` or
/// `sweet_sauce_separable` line. The values are joined with `, `. English.
const String ketonChooseOptionsEn = 'Choose: $ketonChooseOptionsPlaceholder';

/// **Approved 2026-12-08.** [ketonChooseOptionsEn], Hebrew.
const String ketonChooseOptionsHe = 'לבחור: $ketonChooseOptionsPlaceholder';

// ---------------------------------------------------------------------------
// What to say to the waiter under a preference (architecture.md D64)
// ---------------------------------------------------------------------------
//
// Dart literals for the reason Keton's lines above are: they are read aloud
// in the restaurant, so they follow the dish's language, not the UI's. The
// text is `docs/DIET_PROFILES.md` section 12's. The keys of the maps are the
// wire names of `FactGroup`.
//
// **Approved by the owner on 2026-12-23 (issue #841): change only with
// the owner.** `test/widgets/diet_approved_copy_test.dart` pins every line,
// down to the questions of D78 below, which she approved the same evening
// (issue #872).

/// The place of the dish's own words in [dietWithoutEn].
const String dietEvidencePlaceholder = '{evidence}';

/// Leaves an ingredient out, English.
const String dietWithoutEn = 'Without $dietEvidencePlaceholder';

/// Leaves an ingredient out, Hebrew.
const String dietWithoutHe = 'בלי $dietEvidencePlaceholder';

/// Picks the menu's own option without an ingredient, English.
const String dietChooseEn =
    'The option without $dietEvidencePlaceholder, please';

/// Picks the menu's own option without an ingredient, Hebrew.
const String dietChooseHe = 'את האפשרות בלי $dietEvidencePlaceholder, בבקשה';

/// Orders a filling that comes in bread on a plate instead, when the menu
/// offers it, English.
const String dietChoosePlateEn = 'The plate version, please';

/// Orders a filling that comes in bread on a plate instead, when the menu
/// offers it, Hebrew.
const String dietChoosePlateHe = 'את המנה בצלחת, בבקשה';

/// Asks whether a filling that is sold in a pita comes on a plate too, in the
/// owner's words (D80), English.
const String dietAskForPlateEn = 'Do you have this on a plate?';

/// Asks whether a filling that is sold in a pita comes on a plate too, in the
/// owner's words (D80), Hebrew.
const String dietAskForPlateHe = 'יש את זה בצלחת?';

/// Drops, swaps or halves the starch beside a dish (low carb), English.
const String dietSwapSideEn =
    'Swap the side for a salad or vegetables, or have half of it';

/// Drops, swaps or halves the starch beside a dish (low carb), Hebrew.
const String dietSwapSideHe =
    'להחליף את התוספת בסלט או בירקות, או לקבל חצי ממנה';

/// Leaves out the starch over or under a dish (low carb), English.
const String dietWithoutToppingEn =
    'Without the starchy part, such as mash, rice or croutons';

/// Leaves out the starch over or under a dish (low carb), Hebrew.
const String dietWithoutToppingHe =
    'בלי הפחמימה שבמנה, כמו פירה, אורז או קרוטונים';

/// Asks for more protein (high protein), English.
const String dietMoreProteinEn =
    'Can I add a protein, or have more of the one in the dish?';

/// Asks for more protein (high protein), Hebrew.
const String dietMoreProteinHe =
    'אפשר להוסיף חלבון, או להגדיל את כמות החלבון במנה?';

/// Asks about a dish the menu says too little of, English. Not the
/// `missing_info` line of [ketonWaiterLinesEn], which keto's own menus
/// keep.
const String dietAskContentsEn = 'What is in this dish?';

/// Asks about a dish the menu says too little of, Hebrew.
const String dietAskContentsHe = 'מה יש במנה הזאת?';

/// What each ingredient group is called to the waiter, English.
const Map<String, String> dietGroupNamesEn = <String, String>{
  'dairy': 'dairy',
  'gluten': 'gluten',
  'grains': 'grains',
  'refined_grain': 'white flour or white rice',
  'legumes': 'legumes',
  'meat': 'meat',
  'fish_seafood': 'fish or seafood',
  'shellfish': 'shellfish',
  'egg': 'egg',
  'honey': 'honey',
  'added_sugar': 'sugar',
  'deep_fried': 'the fried part',
  'processed_meat': 'sausage or cured meat',
  'gelatin': 'gelatin',
};

/// What each ingredient group is called to the waiter, Hebrew. Same keys
/// and order as [dietGroupNamesEn].
const Map<String, String> dietGroupNamesHe = <String, String>{
  'dairy': 'מוצרי חלב',
  'gluten': 'גלוטן',
  'grains': 'דגנים',
  'refined_grain': 'קמח לבן או אורז לבן',
  'legumes': 'קטניות',
  'meat': 'בשר',
  'fish_seafood': 'דגים או פירות ים',
  'shellfish': 'פירות ים',
  'egg': 'ביצה',
  'honey': 'דבש',
  'added_sugar': 'סוכר',
  'deep_fried': 'החלק המטוגן',
  'processed_meat': 'נקניק או בשר מעובד',
  'gelatin': "ג'לטין",
};

/// The question that finds out whether a dish holds each group, English.
/// Same keys and order as [dietGroupNamesEn].
const Map<String, String> dietGroupQuestionsEn = <String, String>{
  'dairy': 'Does it contain dairy: milk, butter, cream or cheese?',
  'gluten': 'Does it contain wheat flour, breadcrumbs or soy sauce?',
  'grains': 'Does it contain flour, breadcrumbs, rice or corn?',
  'refined_grain': 'Does it contain white flour or breadcrumbs?',
  'legumes': 'Does it contain legumes, soy or peanuts?',
  'meat': 'Is it made with meat, chicken, or a meat or chicken stock?',
  'fish_seafood': 'Does it contain fish, anchovy or fish sauce?',
  'shellfish': 'Does it contain shrimp, oyster sauce or other shellfish?',
  'egg': 'Does it contain egg or mayonnaise?',
  'honey': 'Does it contain honey?',
  'added_sugar': 'Is sugar, honey, date syrup or a sweet sauce added?',
  'deep_fried': 'Is it deep-fried?',
  'processed_meat': 'Does it contain sausage or cured meat?',
  'gelatin': 'Is there gelatin in it?',
};

/// The question that finds out whether a dish holds each group, Hebrew.
/// Same keys and order as [dietGroupNamesEn].
const Map<String, String> dietGroupQuestionsHe = <String, String>{
  'dairy': 'יש במנה מוצרי חלב: חלב, חמאה, שמנת או גבינה?',
  'gluten': 'יש במנה קמח חיטה, פירורי לחם או רוטב סויה?',
  'grains': 'יש במנה קמח, פירורי לחם, אורז או תירס?',
  'refined_grain': 'יש במנה קמח לבן או פירורי לחם?',
  'legumes': 'יש במנה קטניות, סויה או בוטנים?',
  'meat': 'יש במנה בשר, עוף, או ציר של בשר או עוף?',
  'fish_seafood': 'יש במנה דג, אנשובי או רוטב דגים?',
  'shellfish': 'יש במנה שרימפס, רוטב צדפות או פירות ים אחרים?',
  'egg': 'יש במנה ביצה או מיונז?',
  'honey': 'יש במנה דבש?',
  'added_sugar': 'מוסיפים למנה סוכר, דבש, סילאן או רוטב מתוק?',
  'deep_fried': 'המנה מטוגנת בשמן עמוק?',
  'processed_meat': 'יש במנה נקניק או בשר מעובד?',
  'gelatin': "יש בזה ג'לטין?",
};

// --- Asking for a change on a menu that says it makes none (D78). ----------
//
// **Approved by the owner on 2026-12-23 (issue #872): change only with the
// owner.** Each says as a question what the app otherwise says as a change.

/// [dietWithoutEn] as a question.
const String dietMayBeWithoutEn =
    'Could I have it without $dietEvidencePlaceholder?';

/// [dietWithoutHe] as a question.
const String dietMayBeWithoutHe =
    'אפשר לקבל את המנה בלי $dietEvidencePlaceholder?';

/// Asks for a dish without its bread, English.
const String dietMayBeOnPlateEn =
    'Could I have it on a plate, without the bread?';

/// Asks for a dish without its bread, Hebrew.
const String dietMayBeOnPlateHe = 'אפשר לקבל את המנה בצלחת, בלי הלחם?';

/// Asks for another side than the starchy one, English.
const String dietMaySwapSideEn =
    'Could I have a salad or vegetables instead of the side?';

/// Asks for another side than the starchy one, Hebrew.
const String dietMaySwapSideHe = 'אפשר לקבל סלט או ירקות במקום התוספת?';

/// Asks for a dish without its starchy topping or base, English.
const String dietMayBeWithoutToppingEn =
    'Could I have it without the starchy part, such as mash, rice or croutons?';

/// Asks for a dish without its starchy topping or base, Hebrew.
const String dietMayBeWithoutToppingHe =
    'אפשר לקבל את המנה בלי הפחמימה שבה, כמו פירה, אורז או קרוטונים?';

/// Asks for a dish without its sweet sauce, English.
const String dietMayBeWithoutSauceEn =
    'Could I have it without the sweet sauce, or with the sauce on the side?';

/// Asks for a dish without its sweet sauce, Hebrew.
const String dietMayBeWithoutSauceHe =
    'אפשר לקבל את המנה בלי הרוטב המתוק, או עם הרוטב בצד?';

/// Asks for a drink without its sugar and milk, English.
const String dietMayAdjustDrinkEn =
    'Could I have it with cream or unsweetened almond milk, and no sugar?';

/// Asks for a drink without its sugar and milk, Hebrew.
const String dietMayAdjustDrinkHe =
    'אפשר לקבל את המשקה עם שמנת או חלב שקדים לא ממותק, בלי סוכר?';

// ---------------------------------------------------------------------------
// Guard and suppression relation shapes (`vocabulary_spec.md`)
// ---------------------------------------------------------------------------

/// Words that cancel a trigger's match when they sit near it (D-V1 keto-
/// substitute guards): `before` looks up to two words to the left of the
/// trigger, `after` up to two words to the right. Most guards are
/// `before`-only; `spaghetti`'s is `after`-only (`spaghetti squash`).
typedef GuardWords = ({List<String> before, List<String> after});

// ---------------------------------------------------------------------------
// carbModifiers — English (trigger → waiter sentence)
// ---------------------------------------------------------------------------

const String _sSwapPotato =
    'Please swap the potatoes for a green salad or steamed vegetables.';
const String _sSwapMash = 'Swap the mash for leafy greens';
const String _sOmitBeetroot = 'Omit the beetroot from the dish';
const String _sBbq = 'Ask for barbecue glaze to be omitted (high in sugar)';
const String _sHashBrowns =
    'Please swap the hash browns for a green salad or extra eggs.';
const String _sOnionRings =
    'Please swap the onion rings for a green salad; they are battered.';
const String _sFlatbread = 'Please serve it on a plate, without the flatbread.';
const String _sPortSauce =
    'Please leave out the port wine sauce; it reduces to sugar.';
const String _sChocolateSauce =
    'Please leave out the chocolate sauce; it is sweetened.';
const String _sSweetSour =
    'Please leave out the sweet and sour sauce; it contains sugar.';
const String _sCaramelised =
    'Please leave out the caramelised part; it is cooked with sugar.';
const String _sToastSlices =
    'Please leave out the bread and add salad or vegetables instead.';
const String _sBeans =
    'Please leave out the beans and add steamed vegetables instead.';

const String _sSabich = 'Please serve the sabich on a plate, without the pita.';
const String _sPoke = 'Please serve the poke on green leaves instead of rice.';
const String _sFriedFish = 'Please grill the fish, with no coating.';
const String _sFriedCheese = 'Please grill the cheese, with no coating.';
const String _sOrange = 'Please leave out the orange sauce; it contains sugar.';
const String _sPomegranate =
    'Please leave out the pomegranate sauce; it contains sugar.';
const String _sKungPao =
    'Please leave out the kung pao sauce; it contains sugar.';
const String _sMongolian =
    'Please leave out the Mongolian sauce; it contains sugar.';
const String _sMiso =
    'Please leave out the miso sauce; it usually contains sugar.';
const String _sSoy =
    'Please leave out the soy sauce; it is often cooked with sugar.';
const String _sMeatballs =
    'Are there breadcrumbs or flour in the meatballs? If so, I will '
    'choose another dish.';
const String _sKebab =
    'Are there breadcrumbs or flour in the kebab? If so, I will '
    'choose another dish.';
const String _sApples = 'Please leave out the apples.';
const String _sIcedTea = 'Iced tea with no sugar, please.';
const String _sRedBull =
    'Please use soda water instead of the Red Bull; it is full of sugar.';

/// Carb-modifier triggers (waiter-script templates) in English, from
/// README's 13 verbatim, plus the false-green-gap additions, the D-V3
/// bread-carrier triggers, and the D-V4 additions (`vocabulary_spec.md`
/// "carbModifiers — English"), the #216 drinks and the #273/#274 sides.
const Map<String, String> carbModifiersEn = <String, String>{
  // README's 13, verbatim.
  'puree': 'Swap potato purée for green salad or steamed vegetables',
  'mashed potatoes': 'Swap mashed potatoes for leafy greens',
  'fries': 'Replace French fries with a fresh green salad or a fried egg',
  'chips': 'Replace chips with fresh vegetables or salad',
  'rice': 'Omit rice and request double vegetables or salad',
  'carrot': 'Ask to leave out carrots from the dish/salad',
  'carrots': 'Ask to leave out carrots from the dish/salad',
  'corn': 'Ask to leave out sweet corn',
  'beets': 'Omit beets from the dish',
  'sweet potato': 'Omit sweet potato or substitute with zucchini/broccoli',
  'teriyaki': 'Request without teriyaki sauce (contains sugar/mirin)',
  'honey': 'Ask for the dish to be prepared without honey',
  'bbq': _sBbq,

  // False-green-gap additions: verified to classify GREEN today without
  // these.
  'potato': _sSwapPotato,
  'potatoes': _sSwapPotato,
  'mash': _sSwapMash,
  'mashed potato': _sSwapMash,
  'potato mash': _sSwapMash,
  'beet': _sOmitBeetroot,
  'beetroot': _sOmitBeetroot,
  'sweet potatoes': 'Omit sweet potato or substitute with zucchini/broccoli',
  'barbecue': _sBbq,
  'barbeque': _sBbq,
  'bbqed': _sBbq,
  'maple': 'Please prepare it without the maple syrup.',
  'balsamic glaze':
      'Please leave out the balsamic glaze; it is reduced with sugar.',

  // D-V3: bread that only carries the dish is removable, so it is a
  // yellow carb modifier, not a red non-keto base.
  // Issue #190: a bare "Burger" classified green because only `bun` was
  // a trigger and menus rarely print the word. A burger arrives on a bun
  // unless it says otherwise, so the burger words carry the bun sentence.
  'burger':
      'Please serve the burger without the bun, wrapped in lettuce, and '
      'swap the fries for a green salad or a fried egg.',
  'burgers':
      'Please serve the burger without the bun, wrapped in lettuce, and '
      'swap the fries for a green salad or a fried egg.',
  'hamburger':
      'Please serve the burger without the bun, wrapped in lettuce, and '
      'swap the fries for a green salad or a fried egg.',
  'cheeseburger':
      'Please serve the burger without the bun, wrapped in lettuce, and '
      'swap the fries for a green salad or a fried egg.',
  'bun':
      'Please serve the burger without the bun, wrapped in lettuce, and '
      'swap the fries for a green salad or a fried egg.',
  'buns':
      'Please serve the burger without the bun, wrapped in lettuce, and '
      'swap the fries for a green salad or a fried egg.',
  'burger bun':
      'Please serve the burger without the bun, wrapped in lettuce, and '
      'swap the fries for a green salad or a fried egg.',
  'sandwich': 'Please serve the filling on a plate, without the bread.',
  'sandwiches': 'Please serve the filling on a plate, without the bread.',
  'toast':
      'Please serve it without the bread, with salad or vegetables '
      'instead.',
  'toasts':
      'Please serve it without the bread, with salad or vegetables '
      'instead.',
  'bread':
      'Please leave out the bread and bring salad or vegetables '
      'instead.',
  'pita': 'Please serve it on a plate, without the pita.',
  'laffa': 'Please serve it on a plate, without the laffa.',
  'tortilla': 'Please serve the filling in a bowl, without the tortilla.',
  'wrap': 'Please serve the filling in a bowl, without the tortilla.',
  'baguette': 'Please serve the filling on a plate, without the baguette.',

  // D-V4 additions.
  'hummus':
      'Please leave out the hummus and add tahini or a green salad instead.',
  'bulgur': 'Please leave out the bulgur and add double vegetables instead.',
  'quinoa': 'Please leave out the quinoa and add leafy greens instead.',
  'lentils': 'Please leave out the lentils and add steamed vegetables instead.',
  'silan':
      'Please prepare it without the date syrup — it is almost pure '
      'sugar.',
  // Mirrors the Hebrew "דבש תמרים → דבש" suppression relation
  // (vocabulary_spec.md "triggerSuppresses"): see the English
  // triggerSuppresses entry below for why.
  'date honey':
      'Please prepare it without the date honey — it is almost '
      'pure sugar.',
  'sweet tahini': 'Please use plain tahini instead of the sweet tahini.',
  'sweet chili': 'Please leave out the sweet chili sauce; it is high in sugar.',
  'ketchup':
      'Please leave out the ketchup; mayonnaise or tahini instead is '
      'perfect.',
  'croutons': 'Please prepare the salad without croutons.',
  // Issue #279: the English side of `צנוברים מסוכרים`, which had none.
  'candied nuts': 'Please leave out the candied nuts.',
  'candied pine nuts': 'Please leave out the candied nuts.',
  'cranberries': 'Please leave out the dried cranberries.',
  'dates': 'Please leave out the dates.',
  'thousand island':
      'Please bring olive oil and lemon on the side instead of the '
      'thousand island.',
  'house dressing':
      'Please bring olive oil and lemon on the side instead of the house '
      'dressing.',
  'vinaigrette':
      'Please bring olive oil and lemon on the side instead of the '
      'vinaigrette.',
  'peas': 'Please leave out the peas.',
  'crispy onion':
      'Please leave out the crispy onions — they are coated in flour.',
  'tamarind': 'Please leave out the tamarind sauce; it contains sugar.',
  'hoisin': 'Please leave out the hoisin sauce; it contains sugar.',

  // Issue #274: sides and carriers that came back green. A side of hash
  // browns or onion rings, or a naan or flatbread that carries a curry or
  // a kebab, is removable like fries or a pita; named alone, the
  // carb-only rule makes them red ([carbOnlyEligibleTriggers]).
  'hash brown': _sHashBrowns,
  'hash browns': _sHashBrowns,
  'onion ring': _sOnionRings,
  'onion rings': _sOnionRings,
  'naan':
      'Please serve it without the naan, with salad or vegetables '
      'instead.',
  'flatbread': _sFlatbread,
  'flatbreads': _sFlatbread,
  'cranberry sauce':
      'Please leave out the cranberry sauce; it is mostly '
      'sugar.',
  // Issue #273: a port wine reduction is a sauce, not a drink, so the
  // base no longer makes the dish red (see the guard on `port wine`);
  // it is reduced sugar, so it is yellow like `balsamic glaze`.
  'port wine reduction': _sPortSauce,
  'port reduction': _sPortSauce,
  'port wine sauce': _sPortSauce,
  'port sauce': _sPortSauce,
  'port wine glaze': _sPortSauce,
  // Issue #469: chocolate is red as the dish itself (see the guard on
  // `chocolate`), but a chocolate sauce on a plate is something to leave
  // off, like the port wine sauce above.
  'chocolate sauce': _sChocolateSauce,
  'chocolate drizzle': _sChocolateSauce,

  // Issue #525: the English twins the Hebrew words added from the
  // labelled menus need as counterparts ([carbModifierCounterpartsHe]).
  // The labelled menus are Hebrew, so these have next to no dishes of
  // their own behind them; each is a sauce, a legume, a grain or a
  // topping the owner's labelling rules name. `chutney` is guarded
  // against the mint, coriander and coconut ones, which are not sweet.
  'amba': 'Please leave out the amba; it has sugar in it.',
  'plum sauce': 'Please leave out the plum sauce; it is high in sugar.',
  'sweet and sour': _sSweetSour,
  // "sweet & sour" once the normaliser drops the ampersand.
  'sweet sour': _sSweetSour,
  'gochujang': 'Please leave out the gochujang sauce; it contains sugar.',
  'satay': 'Please leave out the satay sauce; it contains sugar.',
  'peanut sauce': 'Please leave out the peanut sauce; it contains sugar.',
  'jam': 'Please leave out the jam; it is mostly sugar.',
  'caramelized': _sCaramelised,
  'caramelised': _sCaramelised,
  'oyster sauce': 'Please leave out the oyster sauce; it contains sugar.',
  'sweet sauce': 'Please leave out the sweet sauce, or bring it on the side.',
  'chutney': 'Please leave out the chutney; most are sweetened.',
  'fruit': 'Please leave out the fruit.',
  'granola': 'Please leave out the granola.',
  'crumble': 'Please leave out the crumble.',
  'white beans': _sBeans,
  'black beans': _sBeans,
  'red beans': _sBeans,
  // More legumes, bread slices and a floured coating (D91).
  'fava beans': _sBeans,
  'refried beans': _sBeans,
  'black-eyed peas': _sBeans,
  'frijoles': _sBeans,
  'bruschetta': _sToastSlices,
  'bruschettas': _sToastSlices,
  'crostini': _sToastSlices,
  'floured': 'Please cook it without the flour coating.',
  'buckwheat':
      'Please leave out the buckwheat and add double vegetables '
      'instead.',

  // Drink triggers — yellow with a swap script (#216). Latte/cappuccino:
  // the dairy rule (dairyTriggersEn `milk`/`cream`) fires separately when
  // dairy-free is on, so the swap sentence here names non-dairy options only.
  // Tonic water: the drink is high in sugar; ask for plain soda water.
  // Syrup: any flavoured syrup in a drink or dessert — ask to skip it.
  'latte':
      'Please make it with black coffee or unsweetened almond milk, no '
      'added sugar.',
  'iced latte':
      'Please make it with black coffee or unsweetened almond milk, '
      'no added sugar.',
  'cappuccino':
      'Please make it with black coffee or unsweetened almond milk, '
      'no added sugar.',
  'iced coffee':
      'Please make it without sugar or flavoured syrup; just '
      'espresso and ice.',
  'frappe':
      'Please skip the sugar and any flavoured syrup; just espresso, '
      'ice, and water or unsweetened almond milk.',
  'tonic':
      'Please substitute soda water for the tonic; tonic is high in '
      'sugar.',
  'tonic water':
      'Please substitute soda water for the tonic; tonic is high '
      'in sugar.',
  'syrup': 'Please leave out the flavoured syrup.',
  'flavoured syrup': 'Please leave out the flavoured syrup.',
  // Issue #926 (D109): dishes whose name alone says bread, a coating, a
  // sweet sauce or a binder. The owner chose a change for these.
  'sabich': _sSabich,
  'poke': _sPoke,
  'fried fish': _sFriedFish,
  'fried cheese': _sFriedCheese,
  'orange sauce': _sOrange,
  'orange chicken': _sOrange,
  'pomegranate sauce': _sPomegranate,
  'kung pao': _sKungPao,
  'mongolian': _sMongolian,
  'miso glaze': _sMiso,
  'miso glazed': _sMiso,
  'soy glazed': _sSoy,
  'meatball': _sMeatballs,
  'meatballs': _sMeatballs,
  'kebab': _sKebab,
  'kebabs': _sKebab,
  'kofta': _sMeatballs,
  'with apples': _sApples,
  'and apples': _sApples,
  'iced tea': _sIcedTea,
  'red bull': _sRedBull,
};

// ---------------------------------------------------------------------------
// carbModifiers — Hebrew (trigger → waiter sentence)
// ---------------------------------------------------------------------------

const String _sPirePotato =
    'אפשר בבקשה להחליף את הפירה בסלט ירוק או בירקות '
    'מאודים?';
const String _sMechitPotato =
    'אפשר בבקשה להחליף את המחית בסלט ירוק או '
    'בירקות מאודים?';
const String _sPireTapuachAdama =
    'אפשר בבקשה להחליף את פירה תפוחי האדמה '
    'בעלים ירוקים או בסלט?';
const String _sChipsHe = "אפשר בבקשה להחליף את הצ'יפס בסלט ירוק או בביצת עין?";
const String _sTapuchimMetuganim =
    'אפשר בבקשה להחליף את תפוחי האדמה '
    'המטוגנים בסלט ירוק או בביצת עין?';
const String _sOrez = 'אפשר בבקשה בלי האורז, ועם כפול ירקות או סלט במקום?';
const String _sGezer = 'אפשר בבקשה להכין את המנה בלי גזר?';
const String _sTiras = 'אפשר בבקשה בלי התירס?';
const String _sSelek = 'אפשר בבקשה להוציא את הסלק מהמנה?';
const String _sBatata =
    'אפשר בבקשה בלי הבטטה, או להחליף אותה בקישואים או בברוקולי?';
const String _sTeriyakiHe = 'אפשר בבקשה בלי רוטב הטריאקי? יש בו סוכר.';
const String _sDvash = 'אפשר בבקשה להכין את המנה בלי דבש?';
const String _sBarbecueHe = 'אפשר בבקשה בלי זיגוג הברביקיו? יש בו הרבה סוכר.';
const String _sTapuchAdama =
    'אפשר בבקשה להחליף את תפוחי האדמה בסלט ירוק או '
    'בירקות מאודים?';
const String _sLachmaniya =
    'אפשר בבקשה את ההמבורגר בלי לחמנייה, עטוף '
    "בחסה, ובמקום הצ'יפס סלט ירוק או ביצת עין?";
const String _sKarich = 'אפשר בבקשה את המילוי בצלחת, בלי הלחם?';
const String _sFlouredHe = 'אפשר בבקשה להכין את המנה בלי הקמח?';
const String _sToastHe = 'אפשר בבקשה בלי הלחם, ועם סלט או ירקות במקום?';
const String _sTortiyaHe = 'אפשר בבקשה לקבל את המנה בקערה, בלי הטורטייה?';
const String _sPitaHe = 'אפשר בבקשה לקבל את זה בצלחת, בלי הפיתה?';
const String _sPortSauceHe = 'אפשר בבקשה בלי רוטב הפורט? הוא מצטמצם לסוכר.';
const String _sLaffaHe = 'אפשר בבקשה לקבל את זה בצלחת, בלי הלאפה?';
const String _sBaguetteHe = 'אפשר בבקשה את המילוי בצלחת, בלי הבאגט?';
const String _sSilanHe = 'אפשר בבקשה בלי הסילן? הוא סוכר כמעט לגמרי.';
const String _sDatesHe = 'אפשר בבקשה בלי התמרים?';
const String _sFriedOnionHe = 'אפשר בבקשה בלי הבצל המטוגן? הוא מקומח.';
const String _sTamarindHe = 'אפשר בבקשה בלי רוטב התמרינד? יש בו סוכר.';
const String _sHomeFriesHe =
    'אפשר בבקשה להחליף את ההום פרייז בסלט ירוק או בביצת עין?';
const String _sPotatoesHe =
    'אפשר בבקשה להחליף את הפוטטוס בסלט ירוק או בירקות מאודים?';
const String _sCrackersHe = 'אפשר בבקשה בלי הקרקרים?';
const String _sBeansHe = 'אפשר בבקשה בלי השעועית, ועם ירקות מאודים במקום?';
const String _sGochujangHe = "אפשר בבקשה בלי רוטב הגוצ'וג'אנג? יש בו סוכר.";
const String _sJamHe = 'אפשר בבקשה בלי הריבה? היא כמעט כולה סוכר.';
const String _sCaramelisedHe =
    'אפשר בבקשה בלי המרכיב המקורמל? הוא מבושל עם סוכר.';
const String _sSweetishHe = 'אפשר בבקשה בלי הרוטב המתקתק, או רוטב בצד?';
const String _sCrispyShallotHe = 'אפשר בבקשה בלי השאלוט הקריספי? הוא מקומח.';
const String _sGranolaHe = 'אפשר בבקשה בלי הגרנולה?';
const String _sCrumbleHe = 'אפשר בבקשה בלי הקראמבל?';
const String _sFruitHe = 'אפשר בבקשה בלי הפרי?';

const String _sSabichHe = 'אפשר בבקשה את הסביח בצלחת, בלי הפיתה?';
const String _sPokeHe = 'אפשר בבקשה את הפוקה על עלים ירוקים במקום האורז?';
const String _sFriedFishHe = 'אפשר בבקשה את הדג על הגריל, בלי ציפוי?';
const String _sFriedCheeseHe = 'אפשר בבקשה את הגבינה על הגריל, בלי ציפוי?';
const String _sOrangeHe = 'אפשר בבקשה בלי רוטב התפוזים? יש בו סוכר.';
const String _sPomegranateHe = 'אפשר בבקשה בלי רוטב הרימונים? יש בו סוכר.';
const String _sKungPaoHe = 'אפשר בבקשה בלי רוטב הקונג פאו? יש בו סוכר.';
const String _sMongolianHe = 'אפשר בבקשה בלי הרוטב המונגולי? יש בו סוכר.';
const String _sMisoHe = 'אפשר בבקשה בלי רוטב המיסו? לרוב יש בו סוכר.';
const String _sSoyHe = 'אפשר בבקשה בלי רוטב הסויה? לרוב מבשלים אותו עם סוכר.';
const String _sMeatballsHe =
    'יש בקציצות פירורי לחם או קמח? אם כן, אבחר מנה אחרת.';
const String _sKebabHe = 'יש בקבב פירורי לחם או קמח? אם כן, אבחר מנה אחרת.';
const String _sApplesHe = 'אפשר בבקשה בלי התפוחים?';
const String _sIcedTeaHe = 'אפשר בבקשה תה קר בלי סוכר?';
const String _sRedBullHe = 'אפשר בבקשה סודה במקום הרד בול? יש בו הרבה סוכר.';

/// Carb-modifier triggers (waiter-script templates) in Hebrew
/// (`vocabulary_spec.md` "carbModifiers — Hebrew"). The
/// "/"-separated variants in the spec are flattened here into one map
/// entry per variant, sharing the same sentence. Includes three #12
/// audit additions (agent 1D): `מייפל` and `זיגוג בלסמי`, which had no
/// Hebrew counterpart at all, and `ראפ`, moved here from
/// [nonKetoBasesHe] to match its English counterpart `wrap` (D-V3).
const Map<String, String> carbModifiersHe = <String, String>{
  'פירה': _sPirePotato,
  'מחית תפוחי אדמה': _sMechitPotato,
  'מחית תפו"א': _sMechitPotato,
  'פירה תפוחי אדמה': _sPireTapuachAdama,
  'פירה תפו"א': _sPireTapuachAdama,
  "צ'יפס": _sChipsHe,
  'תפוחי אדמה מטוגנים': _sTapuchimMetuganim,
  'קריספס': 'אפשר בבקשה להחליף את הקריספס בירקות טריים או בסלט?',
  'אורז': _sOrez,
  'אורז יסמין': _sOrez,
  'אורז מלא': _sOrez,
  'גזר': _sGezer,
  'גזרים': _sGezer,
  'גזר גמדי': _sGezer,
  'תירס': _sTiras,
  'גרעיני תירס': _sTiras,
  'תירס גמדי': _sTiras,
  'סלק': _sSelek,
  'סלקים': _sSelek,
  'סלק צלוי': _sSelek,
  'בטטה': _sBatata,
  'בטטות': _sBatata,
  'תפוח אדמה מתוק': _sBatata,
  'טריאקי': _sTeriyakiHe,
  'טריקי': _sTeriyakiHe,
  'טריאיקי': _sTeriyakiHe,
  'דבש': _sDvash,
  'זיגוג דבש': 'אפשר בבקשה להכין את המנה בלי זיגוג הדבש?',
  'חרדל דבש': 'אפשר בבקשה בלי רוטב חרדל־דבש? אפשר שמן זית ולימון בצד במקום.',
  'ברביקיו': _sBarbecueHe,
  'בבקיו': _sBarbecueHe,
  'רוטב ברביקיו': 'אפשר בבקשה בלי רוטב הברביקיו? יש בו הרבה סוכר.',
  'תפוח אדמה': _sTapuchAdama,
  'תפוחי אדמה': _sTapuchAdama,
  'תפו"א': _sTapuchAdama,
  'תפוד': _sTapuchAdama,
  'תפודים': _sTapuchAdama,

  // D-V3 bread carriers. `לחמניית`/`לחמנית` are the construct forms
  // ("לחמניית מחמצת", a sourdough bun): the trigger pattern is strict on
  // the right, so `לחמניה` never matches inside them and each needs its
  // own key, the way `גבינת` and `חמאת` do in the dairy list (issue #190).
  'לחמנייה': _sLachmaniya,
  'לחמניה': _sLachmaniya,
  'לחמניות': _sLachmaniya,
  'לחמניית': _sLachmaniya,
  'לחמנית': _sLachmaniya,
  // Issue #190, mirroring `burger` above: a bare "המבורגר" was green.
  // `צ'יזבורגר` needs its own key — a letter precedes `בורגר` inside it,
  // so the strict-left pattern never finds the shorter trigger there.
  'המבורגר': _sLachmaniya,
  'בורגר': _sLachmaniya,
  "צ'יזבורגר": _sLachmaniya,
  'כריך': _sKarich,
  'כריכים': _sKarich,
  "סנדוויץ'": _sKarich,
  "סנדוויצ'ים": _sKarich,
  'סנדביץ': _sKarich,
  'טוסט': _sToastHe,
  'טוסטים': _sToastHe,
  'לחם': _sToastHe,
  'פיתה': _sPitaHe,
  // Issue #274: the plural, which the strict right boundary keeps `פיתה`
  // from finding.
  'פיתות': _sPitaHe,
  'לאפה': _sLaffaHe,
  'טורטייה': _sTortiyaHe,
  'טורטיה': _sTortiyaHe,
  'טורטיות': _sTortiyaHe,
  'באגט': _sBaguetteHe,

  // D-V4 additions.
  'חומוס': 'אפשר בבקשה בלי החומוס, ועם טחינה או סלט ירוק במקום?',
  'בורגול': 'אפשר בבקשה בלי הבורגול, ועם כפול ירקות במקום?',
  'קינואה': 'אפשר בבקשה בלי הקינואה, ועם עלים ירוקים במקום?',
  'עדשים': 'אפשר בבקשה בלי העדשים, ועם ירקות מאודים במקום?',
  'סילן': _sSilanHe,
  // Suppresses bare "דבש" — see triggerSuppresses below.
  'דבש תמרים': 'אפשר בבקשה בלי דבש התמרים? הוא סוכר כמעט לגמרי.',
  'טחינה מתוקה': 'אפשר בבקשה טחינה רגילה במקום הטחינה המתוקה?',
  "צ'ילי מתוק": "אפשר בבקשה בלי רוטב הצ'ילי המתוק? יש בו הרבה סוכר.",
  'קטשופ': 'אפשר בבקשה בלי קטשופ? אפשר מיונז או טחינה במקום.',
  'קרוטונים': 'אפשר בבקשה סלט בלי קרוטונים?',
  'צנוברים מסוכרים': 'אפשר בבקשה בלי הפיצוחים המסוכרים?',
  'חמוציות': 'אפשר בבקשה בלי החמוציות המיובשות?',
  'תמרים': _sDatesHe,
  'אלף האיים': 'אפשר בבקשה שמן זית ולימון בצד במקום רוטב אלף האיים?',
  'רוטב הבית': 'אפשר בבקשה שמן זית ולימון בצד במקום רוטב הבית?',
  'ויניגרט': 'אפשר בבקשה שמן זית ולימון בצד במקום הוויניגרט?',
  'אפונה': 'אפשר בבקשה בלי האפונה?',
  'בצל מטוגן': _sFriedOnionHe,
  'תמרינד': _sTamarindHe,
  'הויסין': 'אפשר בבקשה בלי רוטב ההויסין? יש בו סוכר.',

  // Issue #274, mirroring the English additions: removable sides and
  // carriers, and cranberry sauce (which suppresses the bare dried
  // `חמוציות` sentence, see [triggerSuppresses]).
  'האש בראון': 'אפשר בבקשה להחליף את האש בראון בסלט ירוק או בביצה נוספת?',
  'טבעות בצל': 'אפשר בבקשה להחליף את טבעות הבצל בסלט ירוק? הן מצופות בבלילה.',
  'נאן': 'אפשר בבקשה בלי הנאן, ועם סלט או ירקות במקום?',
  'רוטב חמוציות': 'אפשר בבקשה בלי רוטב החמוציות? הוא כמעט כולו סוכר.',
  // Issue #273, mirroring the English port wine sauces.
  'רוטב יין פורט': _sPortSauceHe,
  'רוטב פורט': _sPortSauceHe,
  'רדוקציית פורט': _sPortSauceHe,
  'רדוקציית יין פורט': _sPortSauceHe,
  // Issue #469, mirroring `chocolate sauce`.
  'רוטב שוקולד': 'אפשר בבקשה בלי רוטב השוקולד? יש בו סוכר.',

  // Issue #525: words found green on labelled menus (21,000 dishes whose
  // labels call nearly every dish holding one a carb), most of them as an
  // option the diner is asked to choose. Each was checked one at a time
  // for how many verdicts it changes and which way.
  //
  // Potato sides, transliterated. `פרייז` covers "קרינקל פרייז"; the two
  // share a sentence, so a dish that fires both asks once.
  'הום פרייז': _sHomeFriesHe,
  'פרייז': _sHomeFriesHe,
  'פוטטוס': _sPotatoesHe,
  'פוטטו': _sPotatoesHe,
  // Breads. `בגט` is the commoner spelling of `באגט`, which the strict
  // pattern never finds inside it.
  'בגט': _sBaguetteHe,
  'בגטים': _sBaguetteHe,
  "ג'בטה": "אפשר בבקשה את המילוי בצלחת, בלי הג'בטה?",
  'פרנה': 'אפשר בבקשה לקבל את זה בצלחת, בלי הפרנה?',
  'פרעצל': 'אפשר בבקשה בלי לחמניית הפרעצל?',
  'לחוח': 'אפשר בבקשה בלי הלחוח?',
  'לאפות': _sLaffaHe,
  "אינג'רה": "אפשר בבקשה בלי האינג'רה?",
  'טוסטונים': 'אפשר בבקשה בלי הטוסטונים?',
  'קרקרים': _sCrackersHe,
  'קרקר': _sCrackersHe,
  // Legumes and grains as a side. Bare `שעועית` is not here: on its own
  // it is as often green beans (`שעועית ירוקה`), which are keto.
  'שעועית לבנה': _sBeansHe,
  'שעועית שחורה': _sBeansHe,
  'שעועית אדומה': _sBeansHe,
  // More legumes, bread slices and a floured coating (D91). `פול` finds the
  // dish of fava beans; `פולי סויה` is another word to the strict pattern.
  'פול': 'אפשר בבקשה בלי הפול, ועם ירקות מאודים במקום?',
  'לוביה': 'אפשר בבקשה בלי הלוביה, ועם ירקות מאודים במקום?',
  'לובייה': 'אפשר בבקשה בלי הלוביה, ועם ירקות מאודים במקום?',
  'פריחולס': _sBeansHe,
  'ברוסקטה': _sToastHe,
  'ברוסקטות': _sToastHe,
  'ברוסקטת': _sToastHe,
  'מקומח': _sFlouredHe,
  'מקומחת': _sFlouredHe,
  'מקומחים': _sFlouredHe,
  'מקומחות': _sFlouredHe,
  'כוסמת': 'אפשר בבקשה בלי הכוסמת, ועם כפול ירקות במקום?',
  'רייס': _sOrez,
  'מסבחה': 'אפשר בבקשה בלי המסבחה, ועם טחינה או סלט ירוק במקום?',
  // Sweet sauces and spreads. `עמבה` is the owner's rule Y8 ("some
  // sugar"), and the labellers left it out of the keto choice 67 times
  // and named it 4 times; it is yellow, never the carb-only red.
  'עמבה': 'אפשר בבקשה בלי העמבה? יש בה סוכר.',
  'שזיפים': 'אפשר בבקשה בלי רוטב השזיפים? יש בו הרבה סוכר.',
  'חמוץ מתוק': 'אפשר בבקשה בלי הרוטב החמוץ־מתוק? יש בו סוכר.',
  'סילאן': _sSilanHe,
  "גוצ'וג'אנג": _sGochujangHe,
  "גוצ'וג'נג": _sGochujangHe,
  'סאטה': 'אפשר בבקשה בלי רוטב הסאטה? יש בו סוכר.',
  'חמאת בוטנים': 'אפשר בבקשה בלי חמאת הבוטנים?',
  'רוטב בוטנים': 'אפשר בבקשה בלי רוטב הבוטנים? יש בו סוכר.',
  'מירין': 'אפשר בבקשה בלי המירין? יש בו סוכר.',
  'בלסמי מצומצם': 'אפשר בבקשה בלי הבלסמי המצומצם? הוא מצומצם עם סוכר.',
  'קרם בלסמי': 'אפשר בבקשה בלי קרם הבלסמי? הוא מצומצם עם סוכר.',
  'ריבת': _sJamHe,
  'ריבה': _sJamHe,
  'מקורמל': _sCaramelisedHe,
  'מקורמלים': _sCaramelisedHe,
  'רוטב צדפות': 'אפשר בבקשה בלי רוטב הצדפות? יש בו סוכר.',
  'תמרינדי': _sTamarindHe,
  'מתקתק': _sSweetishHe,
  'מתקתקה': _sSweetishHe,
  'גלייז': 'אפשר בבקשה בלי הגלייז? יש בו סוכר.',
  'קריספי שאלוט': _sCrispyShallotHe,
  'שאלוט קריספי': _sCrispyShallotHe,
  'בצל קריספי': _sFriedOnionHe,
  // Guarded against the mint, coriander and coconut ones, which the
  // owner's rules call green (see [ketoQualifierGuardsHe]).
  "צ'אטני": "אפשר בבקשה בלי הצ'אטני? לרוב יש בו סוכר.",
  // Guarded against "ללא סוכר" and its kin.
  'סוכר': 'אפשר בבקשה בלי סוכר?',
  // A spelling of `ברביקיו`.
  'ברבקיו': _sBarbecueHe,
  // Toppings.
  'גרנולה': _sGranolaHe,
  'מוזלי': _sGranolaHe,
  'קראמבל': _sCrumbleHe,
  'קרמבל': _sCrumbleHe,
  // Fruit, as a topping, a side or a sauce. One sentence for all of
  // them. The berries are left out (a plain portion is labelled keto),
  // and so are the fruits that are nearly always a drink flavour in an
  // option list (grape, peach, orange, apple). Bare `פרי` is left out:
  // with a particle in front it is `כפרי` ("rustic"). `פירות` is guarded
  // against `פירות ים` (seafood).
  'מנגו': _sFruitHe,
  'אננס': _sFruitHe,
  'בננה': _sFruitHe,
  'פפאיה': _sFruitHe,
  'פסיפלורה': _sFruitHe,
  "ליצ'י": _sFruitHe,
  'פירות': _sFruitHe,
  'פרי עונתי': _sFruitHe,
  'אגס': _sFruitHe,
  'אגסים': _sFruitHe,
  'דובדבן': _sFruitHe,
  'צימוקים': _sFruitHe,
  'פומלה': _sFruitHe,
  // The singular of `תמרים`.
  'תמר': _sDatesHe,

  // #12 audit additions (agent 1D): `maple` and `balsamic glaze` had no
  // Hebrew counterpart at all, the exact silent-vocabulary-gap failure
  // mode CLAUDE.md warns about.
  'מייפל': 'אפשר בבקשה בלי סירופ המייפל?',
  'זיגוג בלסמי': 'אפשר בבקשה בלי זיגוג הבלסמי? הוא מצומצם עם סוכר.',

  // #12 audit fix (agent 1D): `ראפ` ("wrap") was in [nonKetoBasesHe]
  // (red, unsalvageable) while its English counterpart `wrap` is a
  // [carbModifiersEn] trigger (yellow, D-V3 — a wrap's tortilla merely
  // carries the filling and is removable, same as `tortilla`/`טורטייה`
  // above). Moved here to match D-V3 and the English vocabulary.
  'ראפ': 'אפשר בבקשה לקבל את המילוי בקערה, בלי הראפ?',

  // Drink triggers — yellow with a swap script (#216). `הפוך` ("hafuch",
  // Israeli upside-down latte) is registered without a permissive prefix
  // (see classification_rules.dart `_noPrefixHebrewTriggers`) so the
  // grammatical particle ב/ה ("בהפוך") or ל ("להפוך" — "to flip") does
  // not false-yellow an unrelated phrase.
  'הפוך':
      'אפשר בבקשה קפה הפוך עם חלב שקדים ללא סוכר, בלי '
      'תוספת סירופ?',
  'הפוך קר':
      'אפשר בבקשה קפה הפוך קר עם חלב שקדים ללא סוכר, בלי '
      'תוספת סירופ?',
  'לאטה':
      'אפשר בבקשה להכין את הלאטה עם חלב שקדים ללא סוכר, בלי '
      'תוספת סירופ?',
  "קפוצ'ינו": "אפשר בבקשה להכין את הקפוצ'ינו עם חלב שקדים ללא סוכר?",
  'קפה קר': 'אפשר בבקשה קפה קר בלי סוכר ובלי סירופ?',
  'סירופ': 'אפשר בבקשה בלי הסירופ?',
  'טוניק': 'אפשר בבקשה לשים סודה במקום הטוניק? הטוניק עתיר סוכר.',
  // Issue #926 (D109): dishes whose name alone says bread, a coating, a
  // sweet sauce or a binder. The owner chose a change for these.
  'סביח': _sSabichHe,
  'פוקה': _sPokeHe,
  'דג מטוגן': _sFriedFishHe,
  'דגים מטוגנים': _sFriedFishHe,
  'גבינה מטוגנת': _sFriedCheeseHe,
  'גבינות מטוגנות': _sFriedCheeseHe,
  'רוטב תפוזים': _sOrangeHe,
  'בתפוזים': _sOrangeHe,
  'רוטב רימונים': _sPomegranateHe,
  'ברימונים': _sPomegranateHe,
  'קונג פאו': _sKungPaoHe,
  'מונגולי': _sMongolianHe,
  'מונגולית': _sMongolianHe,
  'במיסו': _sMisoHe,
  'רוטב מיסו': _sMisoHe,
  'בסויה': _sSoyHe,
  'קציצות': _sMeatballsHe,
  'קציצה': _sMeatballsHe,
  'קציצת': _sMeatballsHe,
  'כדורי בשר': _sMeatballsHe,
  'מיטבולס': _sMeatballsHe,
  'קבב': _sKebabHe,
  'קבבים': _sKebabHe,
  'קבבוני': _sKebabHe,
  'קופתה': _sMeatballsHe,
  'ותפוחים': _sApplesHe,
  'עם תפוחים': _sApplesHe,
  'תפוח ירוק': _sApplesHe,
  'ריבות': _sJamHe,
  'תה קר': _sIcedTeaHe,
  'רד בול': _sRedBullHe,
  'רדבול': _sRedBullHe,
};

// ---------------------------------------------------------------------------
// carbModifiers — the other language's sentence (issue #279)
// ---------------------------------------------------------------------------

/// Each [carbModifiersEn] trigger's counterpart in [carbModifiersHe]:
/// the Hebrew trigger whose sentence a Hebrew dish is given when the
/// English word fires in it (issue #279). Israeli menus write English
/// words inside Hebrew names ("המבורגר BBQ"), and the waiter script is
/// read aloud in the dish's language (architecture.md §12), so a
/// trigger's sentence cannot simply come from its own table. Every
/// English trigger has an entry, and every value is a Hebrew trigger;
/// `classification_rules_test.dart` pins both.
const Map<String, String> carbModifierCounterpartsEn = <String, String>{
  'puree': 'פירה',
  'mashed potatoes': 'פירה תפוחי אדמה',
  'fries': "צ'יפס",
  'chips': "צ'יפס",
  'rice': 'אורז',
  'carrot': 'גזר',
  'carrots': 'גזר',
  'corn': 'תירס',
  'beets': 'סלק',
  'sweet potato': 'בטטה',
  'teriyaki': 'טריאקי',
  'honey': 'דבש',
  'bbq': 'ברביקיו',
  'potato': 'תפוחי אדמה',
  'potatoes': 'תפוחי אדמה',
  'mash': 'פירה',
  'mashed potato': 'פירה תפוחי אדמה',
  'potato mash': 'פירה תפוחי אדמה',
  'beet': 'סלק',
  'beetroot': 'סלק',
  'sweet potatoes': 'בטטה',
  'barbecue': 'ברביקיו',
  'barbeque': 'ברביקיו',
  'bbqed': 'ברביקיו',
  'maple': 'מייפל',
  'balsamic glaze': 'זיגוג בלסמי',
  'burger': 'המבורגר',
  'burgers': 'המבורגר',
  'hamburger': 'המבורגר',
  'cheeseburger': 'המבורגר',
  'bun': 'לחמנייה',
  'buns': 'לחמנייה',
  'burger bun': 'לחמנייה',
  'sandwich': 'כריך',
  'sandwiches': 'כריך',
  'toast': 'טוסט',
  'toasts': 'טוסט',
  'bread': 'לחם',
  'pita': 'פיתה',
  'laffa': 'לאפה',
  'tortilla': 'טורטייה',
  'wrap': 'ראפ',
  'baguette': 'באגט',
  'hummus': 'חומוס',
  'bulgur': 'בורגול',
  'quinoa': 'קינואה',
  'lentils': 'עדשים',
  'silan': 'סילן',
  'date honey': 'דבש תמרים',
  'sweet tahini': 'טחינה מתוקה',
  'sweet chili': "צ'ילי מתוק",
  'ketchup': 'קטשופ',
  'croutons': 'קרוטונים',
  'candied nuts': 'צנוברים מסוכרים',
  'candied pine nuts': 'צנוברים מסוכרים',
  'cranberries': 'חמוציות',
  'dates': 'תמרים',
  'thousand island': 'אלף האיים',
  'house dressing': 'רוטב הבית',
  'vinaigrette': 'ויניגרט',
  'peas': 'אפונה',
  'crispy onion': 'בצל מטוגן',
  'tamarind': 'תמרינד',
  'hoisin': 'הויסין',
  'hash brown': 'האש בראון',
  'hash browns': 'האש בראון',
  'onion ring': 'טבעות בצל',
  'onion rings': 'טבעות בצל',
  'naan': 'נאן',
  'flatbread': 'לחם',
  'flatbreads': 'לחם',
  'cranberry sauce': 'רוטב חמוציות',
  'port wine reduction': 'רוטב יין פורט',
  'port reduction': 'רוטב יין פורט',
  'port wine sauce': 'רוטב יין פורט',
  'port sauce': 'רוטב יין פורט',
  'port wine glaze': 'רוטב יין פורט',
  'chocolate sauce': 'רוטב שוקולד',
  'chocolate drizzle': 'רוטב שוקולד',
  'amba': 'עמבה',
  'plum sauce': 'שזיפים',
  'sweet and sour': 'חמוץ מתוק',
  'sweet sour': 'חמוץ מתוק',
  'gochujang': "גוצ'וג'אנג",
  'satay': 'סאטה',
  'peanut sauce': 'רוטב בוטנים',
  'jam': 'ריבה',
  'caramelized': 'מקורמל',
  'caramelised': 'מקורמל',
  'oyster sauce': 'רוטב צדפות',
  'sweet sauce': 'מתקתק',
  'chutney': "צ'אטני",
  'fruit': 'פירות',
  'granola': 'גרנולה',
  'crumble': 'קראמבל',
  'white beans': 'שעועית לבנה',
  'black beans': 'שעועית שחורה',
  'red beans': 'שעועית אדומה',
  'fava beans': 'פול',
  'refried beans': 'פריחולס',
  'black-eyed peas': 'לוביה',
  'frijoles': 'פריחולס',
  'bruschetta': 'ברוסקטה',
  'bruschettas': 'ברוסקטה',
  'crostini': 'ברוסקטה',
  'floured': 'מקומח',
  'buckwheat': 'כוסמת',
  'latte': 'לאטה',
  'iced latte': 'הפוך קר',
  'cappuccino': "קפוצ'ינו",
  'iced coffee': 'קפה קר',
  'frappe': 'קפה קר',
  'tonic': 'טוניק',
  'tonic water': 'טוניק',
  'syrup': 'סירופ',
  'flavoured syrup': 'סירופ',
  'sabich': 'סביח',
  'poke': 'פוקה',
  'fried fish': 'דג מטוגן',
  'fried cheese': 'גבינה מטוגנת',
  'orange sauce': 'רוטב תפוזים',
  'orange chicken': 'רוטב תפוזים',
  'pomegranate sauce': 'רוטב רימונים',
  'kung pao': 'קונג פאו',
  'mongolian': 'מונגולי',
  'miso glaze': 'במיסו',
  'miso glazed': 'במיסו',
  'soy glazed': 'בסויה',
  'meatball': 'קציצות',
  'meatballs': 'קציצות',
  'kebab': 'קבב',
  'kebabs': 'קבב',
  'kofta': 'קופתה',
  'with apples': 'ותפוחים',
  'and apples': 'ותפוחים',
  'iced tea': 'תה קר',
  'red bull': 'רד בול',
};

/// Each [carbModifiersHe] trigger's counterpart in [carbModifiersEn],
/// the mirror of [carbModifierCounterpartsEn]: an English dish with a
/// Hebrew word in it ("Burger בלחמנייה") is given the English sentence.
const Map<String, String> carbModifierCounterpartsHe = <String, String>{
  'פירה': 'puree',
  'מחית תפוחי אדמה': 'mashed potatoes',
  'מחית תפו"א': 'mashed potatoes',
  'פירה תפוחי אדמה': 'mashed potatoes',
  'פירה תפו"א': 'mashed potatoes',
  "צ'יפס": 'fries',
  'תפוחי אדמה מטוגנים': 'fries',
  'קריספס': 'chips',
  'אורז': 'rice',
  'אורז יסמין': 'rice',
  'אורז מלא': 'rice',
  'גזר': 'carrots',
  'גזרים': 'carrots',
  'גזר גמדי': 'carrots',
  'תירס': 'corn',
  'גרעיני תירס': 'corn',
  'תירס גמדי': 'corn',
  'סלק': 'beetroot',
  'סלקים': 'beetroot',
  'סלק צלוי': 'beetroot',
  'בטטה': 'sweet potato',
  'בטטות': 'sweet potato',
  'תפוח אדמה מתוק': 'sweet potato',
  'טריאקי': 'teriyaki',
  'טריקי': 'teriyaki',
  'טריאיקי': 'teriyaki',
  'דבש': 'honey',
  'זיגוג דבש': 'honey',
  'חרדל דבש': 'honey',
  'ברביקיו': 'bbq',
  'בבקיו': 'bbq',
  'רוטב ברביקיו': 'bbq',
  'תפוח אדמה': 'potatoes',
  'תפוחי אדמה': 'potatoes',
  'תפו"א': 'potatoes',
  'תפוד': 'potatoes',
  'תפודים': 'potatoes',
  'לחמנייה': 'burger',
  'לחמניה': 'burger',
  'לחמניות': 'burger',
  'לחמניית': 'burger',
  'לחמנית': 'burger',
  'המבורגר': 'burger',
  'בורגר': 'burger',
  "צ'יזבורגר": 'burger',
  'כריך': 'sandwich',
  'כריכים': 'sandwich',
  "סנדוויץ'": 'sandwich',
  "סנדוויצ'ים": 'sandwich',
  'סנדביץ': 'sandwich',
  'טוסט': 'toast',
  'טוסטים': 'toast',
  'לחם': 'toast',
  'פיתה': 'pita',
  'פיתות': 'pita',
  'לאפה': 'laffa',
  'טורטייה': 'tortilla',
  'טורטיה': 'tortilla',
  'טורטיות': 'tortilla',
  'באגט': 'baguette',
  'חומוס': 'hummus',
  'בורגול': 'bulgur',
  'קינואה': 'quinoa',
  'עדשים': 'lentils',
  'סילן': 'silan',
  'דבש תמרים': 'date honey',
  'טחינה מתוקה': 'sweet tahini',
  "צ'ילי מתוק": 'sweet chili',
  'קטשופ': 'ketchup',
  'קרוטונים': 'croutons',
  'צנוברים מסוכרים': 'candied nuts',
  'חמוציות': 'cranberries',
  'תמרים': 'dates',
  'אלף האיים': 'thousand island',
  'רוטב הבית': 'house dressing',
  'ויניגרט': 'vinaigrette',
  'אפונה': 'peas',
  'בצל מטוגן': 'crispy onion',
  'תמרינד': 'tamarind',
  'הויסין': 'hoisin',
  'האש בראון': 'hash browns',
  'טבעות בצל': 'onion rings',
  'נאן': 'naan',
  'רוטב חמוציות': 'cranberry sauce',
  'רוטב יין פורט': 'port wine sauce',
  'רוטב פורט': 'port wine sauce',
  'רדוקציית פורט': 'port wine sauce',
  'רדוקציית יין פורט': 'port wine sauce',
  'רוטב שוקולד': 'chocolate sauce',
  'הום פרייז': 'fries',
  'פרייז': 'fries',
  'פוטטוס': 'potatoes',
  'פוטטו': 'potatoes',
  'בגט': 'baguette',
  'בגטים': 'baguette',
  "ג'בטה": 'bread',
  'פרנה': 'flatbread',
  'פרעצל': 'bun',
  'לחוח': 'flatbread',
  'לאפות': 'laffa',
  "אינג'רה": 'flatbread',
  'טוסטונים': 'toast',
  'קרקרים': 'bread',
  'קרקר': 'bread',
  'שעועית לבנה': 'white beans',
  'שעועית שחורה': 'black beans',
  'שעועית אדומה': 'red beans',
  'פול': 'fava beans',
  'לוביה': 'black-eyed peas',
  'לובייה': 'black-eyed peas',
  'פריחולס': 'frijoles',
  'ברוסקטה': 'bruschetta',
  'ברוסקטות': 'bruschetta',
  'ברוסקטת': 'bruschetta',
  'מקומח': 'floured',
  'מקומחת': 'floured',
  'מקומחים': 'floured',
  'מקומחות': 'floured',
  'כוסמת': 'buckwheat',
  'רייס': 'rice',
  'מסבחה': 'hummus',
  'עמבה': 'amba',
  'שזיפים': 'plum sauce',
  'חמוץ מתוק': 'sweet and sour',
  'סילאן': 'silan',
  "גוצ'וג'אנג": 'gochujang',
  "גוצ'וג'נג": 'gochujang',
  'סאטה': 'satay',
  'חמאת בוטנים': 'peanut sauce',
  'רוטב בוטנים': 'peanut sauce',
  'מירין': 'teriyaki',
  'בלסמי מצומצם': 'balsamic glaze',
  'קרם בלסמי': 'balsamic glaze',
  'ריבת': 'jam',
  'ריבה': 'jam',
  'מקורמל': 'caramelized',
  'מקורמלים': 'caramelized',
  'רוטב צדפות': 'oyster sauce',
  'תמרינדי': 'tamarind',
  'מתקתק': 'sweet sauce',
  'מתקתקה': 'sweet sauce',
  'גלייז': 'sweet sauce',
  'קריספי שאלוט': 'crispy onion',
  'שאלוט קריספי': 'crispy onion',
  'בצל קריספי': 'crispy onion',
  "צ'אטני": 'chutney',
  'סוכר': 'syrup',
  'ברבקיו': 'bbq',
  'גרנולה': 'granola',
  'מוזלי': 'granola',
  'קראמבל': 'crumble',
  'קרמבל': 'crumble',
  'מנגו': 'fruit',
  'אננס': 'fruit',
  'בננה': 'fruit',
  'פפאיה': 'fruit',
  'פסיפלורה': 'fruit',
  "ליצ'י": 'fruit',
  'פירות': 'fruit',
  'פרי עונתי': 'fruit',
  'אגס': 'fruit',
  'אגסים': 'fruit',
  'דובדבן': 'fruit',
  'צימוקים': 'fruit',
  'פומלה': 'fruit',
  'תמר': 'dates',
  'מייפל': 'maple',
  'זיגוג בלסמי': 'balsamic glaze',
  'ראפ': 'wrap',
  'הפוך': 'latte',
  'הפוך קר': 'iced latte',
  'לאטה': 'latte',
  "קפוצ'ינו": 'cappuccino',
  'קפה קר': 'iced coffee',
  'סירופ': 'syrup',
  'טוניק': 'tonic',
  'סביח': 'sabich',
  'פוקה': 'poke',
  'דג מטוגן': 'fried fish',
  'דגים מטוגנים': 'fried fish',
  'גבינה מטוגנת': 'fried cheese',
  'גבינות מטוגנות': 'fried cheese',
  'רוטב תפוזים': 'orange sauce',
  'בתפוזים': 'orange sauce',
  'רוטב רימונים': 'pomegranate sauce',
  'ברימונים': 'pomegranate sauce',
  'קונג פאו': 'kung pao',
  'מונגולי': 'mongolian',
  'מונגולית': 'mongolian',
  'במיסו': 'miso glaze',
  'רוטב מיסו': 'miso glaze',
  'בסויה': 'soy glazed',
  'קציצות': 'meatballs',
  'קציצה': 'meatballs',
  'קציצת': 'meatballs',
  'כדורי בשר': 'meatballs',
  'מיטבולס': 'meatballs',
  'קבב': 'kebab',
  'קבבים': 'kebab',
  'קבבוני': 'kebab',
  'קופתה': 'kofta',
  'ותפוחים': 'and apples',
  'עם תפוחים': 'and apples',
  'תפוח ירוק': 'and apples',
  'ריבות': 'jam',
  'תה קר': 'iced tea',
  'רד בול': 'red bull',
  'רדבול': 'red bull',
};

/// The drink entries of [nonKetoBasesEn] — red (#216): sugary drinks that
/// cannot be made keto. Spread into [nonKetoBasesEn] at the position they
/// have always had, and reused on their own by `utils/dish_kind.dart` to
/// tell a drink named in a food category from a dish (D21). Guards in
/// [ketoQualifierGuardsEn] rescue zero/diet variants. `beer batter` is a
/// breading trigger (D-V2), so a bare `beer` here is safe — the longer
/// trigger takes priority when both match the same text. `juice` is the
/// generic form; `orange juice` and `apple juice` are included for
/// display-label precision. Lemon or lime juice and a juice in a
/// dressing are seasoning, not a drink, and are guarded (issue #273);
/// so are a beer or a port cooked into a dish ("beer-braised").
/// `smoothie` lives here only (the milkshake cluster above has
/// `milkshake`, not `smoothie`).
const List<String> nonKetoDrinkBasesEn = <String>[
  'cola',
  'coke',
  'pepsi',
  'sprite',
  'fanta',
  'lemonade',
  'juice',
  'orange juice',
  'apple juice',
  'beer',
  'lager',
  'stout',
  'ale',
  'liqueur',
  'smoothie',
  'sweet wine',
  'moscato',
  'port wine',
  // Issue #474: sweetened drinks and beers named by brand, found green on
  // real menus whatever their heading.
  'fuze tea',
  'fuzetea',
  'flavoured water',
  'flavored water',
  'goldstar',
  'heineken',
  'carlsberg',
  'tuborg',
  'corona',
  'stella artois',
  'guinness',
  'paulaner',
  'weihenstephan',
  'peroni',
  'becks',
  'blue moon',
  // Issue #525: `milkshake` is a base of its own; a "vanilla shake" or a
  // "protein shake" was green on labelled menus.
  'shake',
  // Cocktails that are always made with sugar or syrup (D91).
  'mojito',
  'spritz',
];

/// Dough, English: a dish built on dough — a pizza, a calzone, dough
/// sticks, a filled roll — cannot be made keto by leaving something off.
/// Spread into [nonKetoBasesEn], and read on their own by
/// `ClassificationRules.matchDish`, which treats an option group *named*
/// after one ("Choose your dough") as what the dish is made of rather
/// than something it can be ordered with. `sourdough` and `doughnut` are
/// other words to the word-boundary pattern and never match. Guards in
/// [ketoQualifierGuardsEn] rescue a cauliflower, almond or keto dough.
const List<String> doughBasesEn = <String>['dough'];

/// [doughBasesEn] in Hebrew. A real Domino's menu on Wolt lists fourteen
/// pizzas ("בקרנה MIX משפחתית") whose name and description hold toppings
/// only; the one thing that says "pizza" is the option group "בחרו סוג
/// בצק". Guards in [ketoQualifierGuardsHe] rescue "בצק כרובית" and "ללא
/// בצק" (a crustless quiche).
const List<String> doughBasesHe = <String>['בצק'];

/// The other bases a dish can be *made of* when the menu lists the dish
/// by its sauce and asks for the base in an option group, English (issue
/// #473): a pasta bar's "Bolognese" with a required "Choose your pasta".
/// Unlike a dough word, one of these in a group's name makes the group a
/// choice of base only beside a choice word ([choiceGroupWordsEn]): "Add
/// pasta" is an add-on, "Choose your pasta" is what the dish is. Matched
/// with the regular plural, like every English base.
const List<String> choiceBasesEn = <String>['pasta', 'noodle', 'spaghetti'];

/// [choiceBasesEn] in Hebrew: "בחרו סוג פסטה".
const List<String> choiceBasesHe = <String>[
  'פסטה',
  'פסטת',
  'נודלס',
  'אטריות',
  'אטריה',
];

/// The words that make an option group named after a [choiceBasesEn]
/// word a choice of what the dish is made of (issue #473).
const List<String> choiceGroupWordsEn = <String>[
  'choose',
  'choice',
  'select',
  'pick',
  'type',
];

/// [choiceGroupWordsEn] in Hebrew: "בחר", "בחרו", "סוג".
const List<String> choiceGroupWordsHe = <String>[
  'בחר',
  'בחרו',
  'בחרי',
  'בחירת',
  'בחירה',
  'סוג',
];

// ---------------------------------------------------------------------------
// nonKetoBases — English
// ---------------------------------------------------------------------------

/// Non-keto-base triggers in English: any match makes a dish red with no
/// waiter script (`vocabulary_spec.md` "nonKetoBases — English"):
/// README's 16, minus the three D-V3 moves (`sandwich`, `brioche bun`,
/// `toast`, now [carbModifiersEn]), plus irregular plural and spelling
/// variants, D-V2 breading, D-V4 families and the issue #190 and #274
/// additions. Every entry also matches its regular `s`/`es` plural
/// (issue #274), so a regular plural is never an entry of its own.
///
/// Bare `brioche` is deliberately NOT here. It reads like a red pastry, but
/// on a real menu it almost always qualifies a bun ("beef burger on a brioche
/// bun"), and as a red base it overrode D-V3 and turned every such burger red
/// and hidden — the exact outcome D-V3 exists to prevent. Brioche as an actual
/// pastry is caught by the dessert cluster (`cake`, `tart`, `puff pastry`).
const List<String> nonKetoBasesEn = <String>[
  // Battered-fish dishes name no breading word, so D-V2's `battered` and
  // `breaded` triggers miss them. Without these two phrases the dish returns
  // YELLOW "replace the chips" and leaves the batter, which is an instruction
  // that cannot make it keto. `fish & chips` normalises to `fish chips`.
  'fish and chips',
  'fish chips',
  // Issue #274: "Fish 'n' Chips" once the quote marks are deleted.
  'fish n chips',
  // README's 16, minus sandwich / brioche bun / toast (D-V3). Their
  // regular plurals (`pastas`, `pizzas`, `noodles`, ...) were entries of
  // their own until issue #274 taught every base here its `s`/`es`
  // plural (`latinTriggerPattern`'s `allowPlural`), so they are gone.
  'pasta', 'spaghetti', 'penne', 'fettuccine', 'gnocchi',
  'pizza', 'calzone', 'risotto', 'noodle', 'ramen',
  'pancake', 'waffle',

  // D-V2: breading cannot be made keto by removing a side.
  'breaded', 'battered', 'crumbed', 'panko', 'tempura', 'beer batter',
  'schnitzel', 'nuggets', 'crispy coating', 'breadcrumbs', 'katsu',
  'milanese',

  // D-V4 families.
  'lasagna', 'lasagne', 'ravioli', 'tortellini', 'cannelloni',
  'tagliatelle', 'linguine', 'rigatoni', 'orzo', 'macaroni',
  'mac and cheese',
  'udon', 'soba', 'pad thai', 'lo mein', 'vermicelli',
  'couscous', 'mujadara', 'tabbouleh', 'freekeh', 'moghrabieh', 'polenta',
  'grits',
  'burekas', 'malawach', 'jachnun', 'sambusak', 'lahmajun', 'focaccia',
  'phyllo', 'filo',
  'puff pastry', 'empanada', 'dumpling', 'gyoza', 'bao', 'arancini',
  'croquette',
  'crepe', 'blintz', 'cake', 'cookie', 'brownie', 'tart', 'pie', 'baklava',
  'knafeh', 'malabi',
  'souffle', 'ice cream', 'milkshake',
  'challah', 'bagel', 'croissant', 'doughnut', 'donut', 'latkes',
  'burrito', 'quesadilla', 'taco shell',

  // Issue #274: compounds the plural rule cannot reach, and dishes that
  // had no trigger at all. `taco` is red with `burrito` and `taco shell`
  // rather than a D-V3 carrier; `sushi` and its forms are rice dishes
  // (the legend's "rice bowl"), guarded against `sushi grade`; `french
  // toast` is a soaked, fried bread, not bread that carries a dish, so
  // it beats the yellow `toast`; `fried chicken` is guarded against
  // pan-, stir- and air-fried chicken, which carry no breading; `crispy
  // chicken` is the breaded dish, now that `קריספי` alone is not red.
  'cheesecake', 'cupcake', 'taco', 'nachos', 'lentil soup', 'tiramisu',
  'crème brûlée', 'sushi', 'nigiri', 'maki', 'uramaki', 'french toast',
  'fried chicken', 'popcorn chicken', 'crispy chicken',
  // The Hebrew `חלבה` had no English twin (issue #273's `מחלבה` test).
  'halva',

  // Issue #469: desserts and sweets with no trigger at all, found green
  // on real menus. `chocolate` is red as the dish ("chocolate bar",
  // "hot chocolate") and guarded where it is sugar-free, dark or a sauce
  // (see [ketoQualifierGuardsEn]); `mousse` is guarded against the
  // savoury mousses. A truffle on its own is a mushroom, so only the
  // chocolate one is here.
  'khachapuri', 'mamaliga', // D91
  'chocolate', 'fudge', 'panna cotta', 'profiterole', 'candy', 'candies',
  'chocolate truffle', 'praline', 'mousse', 'biscuit', 'eclair',
  'cannoli', 'gelato', 'sorbet', 'marshmallow', 'toffee', 'nutella',

  // Issue #470: a sushi roll is rice, and asking for it without the rice
  // is not a roll any more. Bare `roll` is not here: a bread roll and a
  // lobster roll are carriers. A cucumber-wrapped (naruto) or riceless
  // roll is rescued by [ketoSubstituteNameWordsEn]; sashimi has no
  // trigger at all.
  'temaki', 'futomaki', 'hosomaki', 'hand roll', 'sushi roll',
  'california roll', 'inside out roll',
  // Rolls that are not sushi, and are red for their own wrapper.
  'spring roll', 'egg roll', 'cinnamon roll',

  // Issue #190: the pastry counter. A cinnamon danish classified green
  // on a real Aroma menu because none of these was a trigger. `danish`
  // is guarded against `danish blue`/`danish cheese` (see
  // [ketoQualifierGuardsEn]); `pastry` also covers `pastry cream` and
  // `pastry base`, both of which are red anyway.
  'danish', 'pastry', 'pastries', 'rugelach', 'muffin', 'scone',

  // Issue #525: the three English names that were green on labelled
  // menus (the Hebrew list has the rest; English dishes are too few in
  // the labelled data to test more). The owner's rules name all three.
  'acai', 'fried rice', 'onigiri',

  // Issue #926 (D109): the coating, the rice inside or the fruit is the
  // dish.
  'mozzarella stick', 'cheese ball', 'crispy cauliflower', 'general tso',
  'stuffed cabbage', 'stuffed zucchini', 'stuffed pepper', 'watermelon',
  'fruit salad', 'fruit platter', 'baked beans',

  // Dough itself: see [doughBasesEn].
  ...doughBasesEn,

  // Drink bases — red (#216): see [nonKetoDrinkBasesEn].
  ...nonKetoDrinkBasesEn,

  // See the doc comment above: required by D-V3's decision record and by
  // nonKetoBaseLabelsEn, missing from the spec's own enumeration.
];

/// The drink entries of [nonKetoBasesHe] — red (#216); the Hebrew
/// [nonKetoDrinkBasesEn], spread into [nonKetoBasesHe] at the position
/// they have always had and reused by `utils/dish_kind.dart` (D21).
/// Guards in [ketoQualifierGuardsHe] rescue zero/diet variants. `בירה`
/// catches `בירה שחורה` too (both red). `מיץ` is a bare trigger with the
/// compound forms added for label precision; if it ever false-reds a
/// proper name ("מיצי"), drop it and keep only the compounds. Lemon or
/// lime juice (`מיץ לימון`) and a juice in a dressing are guarded, and so
/// is a beer cooked into a dish (issue #273).
const List<String> nonKetoDrinkBasesHe = <String>[
  'קולה', // cola
  'קוקה קולה', // Coca-Cola (compound first — suppresses bare `קולה` match)
  'ספרייט', // sprite
  'פאנטה', // fanta
  'פריגת', // Prigat (Israeli juice brand)
  'מיץ', // juice (bare; see note above)
  'מיץ תפוזים', // orange juice
  'מיץ ענבים', // grape juice
  'לימונדה', // lemonade
  'בירה', // beer
  'בירה שחורה', // stout / dark beer
  'שיכר', // alcoholic malt drink
  'ליקר', // liqueur
  'סמוטי', // smoothie
  'יין מתוק', // sweet wine
  // Issue #474: the construct form, sweetened drinks and beers by brand.
  'לימונדת', // lemonade of ("לימונדת הבית")
  'פיוז טי', 'פיוזטי', // Fuze tea, a sweetened iced tea
  'טרופית', // Tropit, a juice drink
  'מים בטעם', // flavoured water
  'גולדסטאר', 'היינקן', 'קרלסברג', 'טובורג', 'קורונה', 'סטלה ארטואה',
  'גינס', 'פאולנר', 'ויינשטפן', 'פרוני', 'בקס', 'בלו מון',
  // Issue #525: soft drinks by brand that an option list offered beside
  // the zero ones and no labeller ever named as the keto drink; `פנטה`
  // is a spelling of `פאנטה`. Zero and diet are rescued by the guards.
  'סבן אפ', 'פפסי', 'פנטה', 'נסטי',
  'מאלטי', // a malt beer
  // Sweet drinks that are not a brand: a shake that is not written
  // `מילקשייק`, chocolate milk, a syrup soda.
  'שייק', 'שוקו', 'גזוז',
  // Cocktails that are always made with sugar or syrup (D91).
  'מוחיטו', 'ספריץ',
  // Issue #926: made with sugar before it is ordered.
  'אייס קפה', 'אייסקפה', 'יין פורט',
];

// ---------------------------------------------------------------------------
// nonKetoBases — Hebrew
// ---------------------------------------------------------------------------

/// Non-keto-base triggers in Hebrew (`vocabulary_spec.md` "nonKetoBases —
/// Hebrew"), including 20 #12 audit additions (agent 1D)
/// for English triggers that had no Hebrew counterpart at all —
/// `fish and chips`/`fish chips`, `pancake(s)`, `waffle(s)`, `katsu`,
/// `milanese`, `macaroni`, `mac and cheese`, `polenta`, `grits`,
/// `empanada`, `gyoza`, `bao`, `arancini`, `croquette`, `pie`,
/// `burrito`, `quesadilla`, `taco shell` — the exact silent-vocabulary
/// gap CLAUDE.md warns about. `penne`'s transliteration (`פנה`) is
/// deliberately absent: it is an ordinary Hebrew word ("turned"), so a
/// bare trigger would redden unrelated dishes; Israeli menus print
/// *Penne* in Latin and `פסטה` catches the rest.
const List<String> nonKetoBasesHe = <String>[
  'פסטה', 'פסטות', 'ספגטי', 'ספאגטי', "פטוצ'יני", 'פטוצייני', 'ניוקי',
  'גנוקי',
  'פיצה', 'פיצות', 'קלצונה', 'קלזונה', 'ריזוטו', 'רזוטו',
  'נודלס', 'נודל', 'אטריות', 'אטריה', 'ראמן', 'רמן', 'בריוש',

  // Issue #274: the construct and plural forms the strict right
  // boundary keeps `פסטה` from finding ("פסטת פומודורו").
  'פסטת',

  // D-V2 breading. Issue #273: bare `בלילה` was here and reddened "at
  // night" (ב + לילה); `בבלילה` ("in batter") is the breading sense.
  // Bare `קריספי` reddened crispy skin and crispy bacon, which carry no
  // coating, so only the coating itself is red, as `crispy coating` is.
  'שניצל', 'שניצלים', 'פאנקו', 'טמפורה', 'בציפוי פריך', 'פירורי לחם',
  'בבלילה', 'בבלילת', 'נאגטס', 'ציפוי קריספי', 'בבלילת בירה',
  'מטוגן בפירורים',

  // D-V4 families.
  'בורקס', 'בורקסים', 'מלווח', 'מלאווח', "ג'חנון", 'סמבוסק', "לחמג'ון",
  'פוקצה', "פוקצ'ה",
  'קובה', 'סיגרים', 'פילו', 'בצק עלים',
  'קוסקוס', 'פתיתים', "מג'דרה", 'מגדרה', 'טאבולה', 'פריקה', 'מוגרבייה',
  'לזניה', 'רביולי', 'טורטליני', 'קנלוני', 'טליאטלה', 'לינגוויני',
  'ריגטוני', 'אורזו',
  'אודון', 'סובה', 'פאד תאי', 'לו מיין', 'ורמישלי',
  'קרפ', 'קראפ', "בלינצ'ס", 'מלבי', 'קנאפה', 'בקלאווה', 'סופלה', 'בראוניז',
  'עוגה', 'עוגיות', 'טארט', 'קרם ברולה', 'גלידה', 'מילקשייק',
  // Compiled with no permissive prefix (classification_rules.dart): the
  // prefixed form matched inside `מחלבה` ("dairy", issue #273). The
  // two commonest particles (and, in) are spelled out instead.
  'חלבה', 'וחלבה', 'בחלבה',
  'חלה', 'בייגל', 'קרואסון', 'דונאט', 'לביבות', 'ניוקי בטטה',
  // Issue #694: the geresh plural a menu writes "חלה'ס עוף" with. The
  // normaliser deletes the geresh, so this is the one word `חלהס`, which
  // `חלה` (strict on the right) never matches. Prefix-free like `חלה`.
  "חלה'ס", "בייגל'ס",

  // #12 audit additions (agent 1D): these English triggers had no Hebrew
  // counterpart at all — the exact silent-vocabulary-gap failure mode
  // CLAUDE.md warns about (English tests pass while the Hebrew
  // vocabulary is silently dead). `ראפ` ("wrap") used to be here too;
  // it moved to [carbModifiersHe] — see that map's doc comment.
  "פיש אנד צ'יפס", "דג וצ'יפס", // fish and chips / fish chips
  'פנקייק', 'פנקייקים', // pancake / pancakes
  'וופל', 'וופלים', // waffle / waffles
  'קטסו', // katsu
  'מילנז', // milanese
  'מקרוני', // macaroni
  "מק אנד צ'יז", // mac and cheese
  'פולנטה', // polenta
  'גריטס', // grits
  'אמפנדה', // empanada
  'גיוזה', // gyoza
  'באו', // bao
  "ארנצ'יני", // arancini
  'קרוקט', // croquette
  'פאי', // pie
  'בוריטו', // burrito
  'קסדיה', // quesadilla
  'קליפת טאקו', // taco shell
  // Issue #190: the pastry counter, found green on a real Aroma menu
  // (דניש קינמון, שמרים גבינה). `שמרים` here is the pastry (a yeast bun),
  // the only sense it has on a menu; `מאפה`/`מאפים` is the generic
  // pastry word Israeli bakeries name every counter item with.
  'דניש', // danish
  // Compiled with no permissive prefix (classification_rules.dart): the
  // prefixed form would match inside `משמרים` ("preservatives"), as in
  // "ללא חומרים משמרים" on a bread's description.
  'שמרים', // yeast pastry
  'מאפה', 'מאפים', // pastry / pastries
  'רוגלך', // rugelach
  'עוגיה', // cookie (singular; עוגיות is above)
  'מאפין', 'מאפינס', // muffin / muffins
  'סקון', // scone
  // The construct and plural forms of `עוגה` and `גלידה`. A menu writes
  // "עוגת שוקולד חמה" and "גלידת וניל", which the dictionary forms above
  // never match: the pattern is strict on the right. Found green on a
  // real Domino's menu (a chocolate fondant and three pints of ice cream).
  'עוגת', 'עוגות', // cake of / cakes
  'גלידת', 'גלידות', // ice cream of / ice creams
  // Issue #274: the cookie forms and dishes that had no Hebrew trigger
  // at all, mirroring the English additions.
  'עוגיית', 'עוגייה', // cookie of / cookie
  'בראוני', 'קרואסונים', 'בייגלים', 'דונאטס', 'אמפנדות', 'קרוקטים',
  'קרפים',
  'סופגנייה', 'סופגניה', 'סופגניות', // doughnut
  'כופתאות', 'כיסונים', // dumplings
  "צ'יזקייק", 'קאפקייק', 'קאפקייקס', // cheesecake / cupcake
  'טאקו', "נאצ'וס", 'מרק עדשים', 'טירמיסו', // taco, nachos, lentil soup
  'סושי', 'ניגירי', // sushi
  "פרנץ' טוסט", 'טוסט צרפתי', // french toast
  "פרייד צ'יקן", 'עוף פופקורן', 'פופקורן עוף', // fried / popcorn chicken
  // Crispy chicken: with bare `קריספי` gone (issue #273), the dish name
  // itself, which on an Israeli menu is always the breaded one.
  "קריספי צ'יקן", "צ'יקן קריספי", 'עוף קריספי',
  "פיש נ' צ'יפס", // fish 'n' chips
  // Issue #469: desserts and sweets found green on real menus. `שוקולד`
  // is red as the dish and guarded where it is sugar-free, dark or a
  // sauce; `מוס` is guarded against the savoury mousses (see
  // [ketoQualifierGuardsHe]). `חלת`/`חלות` are `חלה`'s construct and
  // plural, prefix-free like it (issue #694: `מחלת`, `מחלות`, `החלת`).
  'שוקולד', "פאדג'", 'סוכריות', 'סוכריה', 'סוכרייה', 'טראפלס',
  'פרלינים', 'פרלין', 'פחזניות', 'פחזנית', 'בוואריה', 'קדאיף', 'פנקוטה',
  'פנה קוטה', 'מוס', 'גביע', 'גביעים', 'גביעי', 'ביסקיט', 'ביסקוויט',
  'ביסקוויטים', 'זיווה', 'זיוות', 'מלוואח', 'חלת', 'חלות', "פוקאצ'ה",
  "בן אנד ג'ריס", 'נוטלה', 'מרשמלו', 'טופי', 'אקלר', 'קנולי', "ג'לטו",
  'סורבה',
  // Issue #470: a sushi roll is rice (see the English list). The longer
  // non-sushi rolls come before bare `רול`, so where both start at the
  // same letter the dish is labelled by its own name, not sushi rice.
  'מאקי', 'טמאקי', 'אורמאקי', 'פוטומאקי', 'הוסומאקי', 'אינסייד אאוט',
  'אינסייד אווט', 'קליפורניה רול',
  'ספרינג רול', 'רול קינמון', 'קינמון רול', 'אגרול',
  'רול', 'רולים', 'רולס',
  // Issue #525: dishes and coatings found green on labelled menus, each
  // one a carb in nearly every labelled dish that holds it.
  //
  // Legumes, grains and dough as the dish. `פלאפל` is red in any form
  // (the owner's rule R8), as `קובה` is, though that also reddens a
  // platter that only comes with a few balls. `באן` is the steamed bun
  // (the plural form of `באו` on menus), guarded where it is a burger's
  // bun, which is the yellow `בורגר`.
  'פלאפל', 'סיגר', 'באן', 'נאמס', 'מפרום', 'עלי גפן', 'קרפלך', 'פסטל',
  'חינקלי', 'דים סאם', 'פפרדלה', 'קיש', 'פנקייקס',
  'מרק שעועית', 'תבשיל שעועית',
  // Soups whose base is a starch (the owner's rule R9). `מרק כתום` is
  // the orange soup: pumpkin, sweet potato or carrot.
  'מרק תירס', 'מרק בטטה', 'מרק אפונה', 'מרק דלעת', 'מרק כתום', 'בורשט',
  // Rice dishes that are not written `אורז`.
  'פרייד רייס', 'אוניגירי', 'טוקבוקי', 'ביבימבאפ',
  // Coatings. `שניצלונים` and `שניצלוני` are forms the strict pattern
  // keeps `שניצל` from finding; `פנקו` is a spelling of `פאנקו`.
  // `בציפוי` and `מצופה` name a coating outright, and are guarded where
  // the coating is nuts, seeds, cheese or bacon.
  'שניצלונים', 'שניצלוני', 'סטריפס', 'טנדרס', 'זינגר', 'פנקו', 'פקורה',
  'אגדאשי', 'אגאדשי', 'כדורי פירה', 'קורנפלקס', 'פופקורן',
  'בציפוי', 'מצופה', 'מצופות', 'מצופים',
  // Sweets, fruit bowls and a pumpkin dip. `לוטוס` is the biscuit,
  // guarded against the root; `כנאפה` and `בקלוואה` are spellings of
  // `קנאפה` and `בקלאווה`.
  'טפיוקה', 'קרמל', "מוצ'י", 'מרנג', "צ'ורוס", 'לוטוס', 'אוראו', 'כנאפה',
  'בקלוואה', 'שיבולת שועל', 'ריבת חלב', 'פודינג', 'אסאי',
  'סום טאם', "צ'ירשי",
  // Spellings and dishes the rules called safe (D91). The normaliser turns
  // every geresh into one, so `חצ׳פורי` is found too.
  'קרם בורלה', 'קרם ברולי', 'ממליגה', "חצ'פורי", "חאצ'פורי",
  // Issue #926 (D109): the coating, the rice inside or the fruit is the
  // dish.
  'מוצרלה סטיקס', 'מוצרלה סטיק', 'סטיקס מוצרלה', 'כדורי גבינה',
  'כרובית פריכה', 'כרובית קריספית', "ג'נרל טסו", "ג'נרל צו",
  'כרוב ממולא', 'קישוא ממולא', 'קישואים ממולאים', 'פלפל ממולא',
  'פלפלים ממולאים', 'עלי כרוב ממולאים', 'אבטיח', 'סלט פירות',
  'פלטת פירות', 'צלחת פירות', 'מגש פירות', 'שעועית ברוטב',
  // Dough itself: see [doughBasesHe]. After `בצק עלים` in this list, so
  // that longer trigger keeps its own label where both start together.
  ...doughBasesHe,
  // Drink bases — red (#216): see [nonKetoDrinkBasesHe].
  ...nonKetoDrinkBasesHe,
];

// ---------------------------------------------------------------------------
// Dish kinds (architecture.md D21)
// ---------------------------------------------------------------------------
//
// The keto score and every verdict count cover food only: a drink, a sauce
// or add-on, a non-edible line (cutlery, a deposit, delivery) or a notice
// entry is still classified and listed, but never counted. The kind is
// read by `utils/dish_kind.dart`, from the category heading first and the
// dish name second, and is computed, never stored. Entries are written in
// their natural spelling and normalised at compile time, like every other
// list here. Hebrew headings are matched without the permissive prefix:
// a heading is not a sentence, and `ורטבים` in "תוספות ורטבים" (sides and
// sauces) must not turn a sides category into extras.

/// Category headings that hold drinks, English.
const List<String> drinkCategoryWordsEn = <String>[
  'drinks',
  'drink',
  'beverages',
  'beverage',
  'soft drinks',
  'hot drinks',
  'cold drinks',
  'beer',
  'beers',
  'wine',
  'wines',
  'cocktails',
  'alcohol',
  'bar',
  'coffee',
  'coffees',
  'tea',
  'shakes',
  'smoothies',
  'juices',
];

/// Category headings that hold drinks, Hebrew.
const List<String> drinkCategoryWordsHe = <String>[
  'שתייה',
  'שתיה',
  'שתייה קלה',
  'שתייה חמה',
  'שתייה קרה',
  'משקאות',
  'משקה',
  'בירות',
  'בירה',
  'יינות',
  'יין',
  'אלכוהול',
  'קוקטיילים',
  'קפה',
  'תה',
  'שייקים',
  'מיצים',
  'בר',
];

/// Category headings that hold sauces, add-ons and non-edible lines,
/// English. Not `sides`: a side of fries or salad is food, and a mixed
/// "Sauces & Sides" heading stays food through [foodCategoryWordsEn].
const List<String> extraCategoryWordsEn = <String>[
  'sauces',
  'sauce',
  'dips',
  'dip',
  'add-ons',
  'add ons',
  'extras',
  'toppings',
  'cutlery',
  'utensils',
  'deposit',
  'delivery',
  'gift card',
  'gift cards',
  'packaging',
  // Issue #472: birthday candles and greeting cards sold beside a cake.
  'candles',
  'greeting card',
  'greeting cards',
];

/// [extraCategoryWordsEn] in Hebrew. **Not `תוספות`**: on an Israeli menu
/// it means sides (fries, salad, rice) — food — far more often than
/// add-ons; the test suite pins its absence. `סכום` is `סכו"ם` once the
/// normaliser has dropped the gershayim. `דיפים`/`דיפ` is how a menu
/// transliterates [extraCategoryWordsEn]'s `dips`/`dip`: a real Domino's
/// "דיפים ורטבים" category counted six dips as food without it (`ורטבים`
/// carries a prefix a heading is never matched with).
const List<String> extraCategoryWordsHe = <String>[
  'רטבים',
  'רוטב',
  'מטבלים',
  'דיפים',
  'דיפ',
  'סכום',
  'פיקדון',
  'משלוח',
  'דמי משלוח',
  'שובר',
  'שוברים',
  'גיפט קארד',
  'אריזה',
  // Issue #472: candles, greeting cards and the diner count a menu asks
  // for so the kitchen packs cutlery.
  'נרות',
  'נרות יום הולדת',
  'כרטיס ברכה',
  'כרטיסי ברכה',
  'ברכה להזמנה',
  'מספר סועדים',
];

/// Dish **names** that are a non-edible line whatever their heading,
/// English (issue #472): cutlery, chopsticks, a candle, a greeting card.
/// A cutlery line filed under "Mains" is still not food. Matched as whole
/// words, so "candlelight dinner" stays food; nothing ambiguous on a
/// menu (a fork, a spoon) is listed.
const List<String> extraNameWordsEn = <String>[
  'cutlery',
  'utensils',
  'chopsticks',
  'napkin',
  'napkins',
  'candle',
  'candles',
  'sparklers',
  'balloon',
  'balloons',
  'greeting card',
  'number of diners',
];

/// [extraNameWordsEn] in Hebrew, matched without the permissive prefix:
/// "סכו"ם חד"פ", "מזלג חד"פ", "סט צ'ופסטיקס ומפית", "נר מספר 5", "כרטיס
/// ברכה". A bare `ברכה` is not here: "קציצות בטעם של ברכה" is food.
const List<String> extraNameWordsHe = <String>[
  'סכו"ם',
  "צ'ופסטיקס",
  'מזלג',
  'מפית',
  'מפיות',
  'חד"פ',
  'נר',
  'נרות',
  'זיקוק',
  'זיקוקים',
  'בלון',
  'בלונים',
  'כרטיס ברכה',
  'מספר סועדים',
];

/// The category headings whose drinks take the heading's own red base
/// (issue #474), heading word to label, English: a brand or a fruit
/// under "Beers" or "Juices" is that drink even when its name says
/// nothing the vocabulary knows. A drink under such a heading stays as
/// it is only when its name is a plain drink ([plainDrinkWordsEn]: wine,
/// water, spirits) or carries a [drinkHeadingGuardWordsEn] word.
const Map<String, String> drinkHeadingBasesEn = <String, String>{
  'beer': 'beer',
  'beers': 'beer',
  'juice': 'juice',
  'juices': 'juice',
  'smoothie': 'smoothie',
  'smoothies': 'smoothie',
  'lemonades': 'lemonade',
};

/// [drinkHeadingBasesEn] in Hebrew: "בירות", "מיצים טבעיים", "שייקים".
const Map<String, String> drinkHeadingBasesHe = <String, String>{
  'בירות': 'בירה',
  'בירה': 'בירה',
  'מיצים': 'מיץ',
  'מיץ': 'מיץ',
  'סמוטי': 'סמוטי',
  'שייקים': 'שייק',
  'לימונדות': 'לימונדה',
};

/// Words in a drink's name that keep it from taking its heading's red
/// base (issue #474), English: a zero, diet or unsweetened drink. An
/// alcohol-free beer is not here: it is still brewed from malt.
const List<String> drinkHeadingGuardWordsEn = <String>[
  'zero',
  'diet',
  'sugar free',
  'no sugar',
  'unsweetened',
  'no added sugar',
];

/// [drinkHeadingGuardWordsEn] in Hebrew.
const List<String> drinkHeadingGuardWordsHe = <String>[
  'זירו',
  'דיאט',
  'ללא סוכר',
  'ללא סוכרים',
  'ללא תוספת סוכר',
  'בלי סוכר',
];

/// Headings that name food, English. When one of these sits beside a
/// drink or extras word ("Sauces & Sides", "Coffee & Pastries", "Beers &
/// Burgers") the heading decides nothing and each dish is read by its
/// own name instead: the croissant stays food, the latte reads as a
/// drink.
const List<String> foodCategoryWordsEn = <String>[
  'sides',
  'side dishes',
  'salads',
  'pastries',
  'pastry',
  'bakery',
  'breakfast',
  'brunch',
  'desserts',
  'dessert',
  'mains',
  'burgers',
  'sandwiches',
  'specials',
  'snacks',
];

/// [foodCategoryWordsEn] in Hebrew: "קפה ומאפה" is the common case.
const List<String> foodCategoryWordsHe = <String>[
  'תוספות',
  'סלטים',
  'מאפים',
  'מאפה',
  'קינוחים',
  'קינוח',
  'ארוחת בוקר',
  'בראנץ',
  'עיקריות',
  'המבורגרים',
  'סנדוויצים',
  'כריכים',
  'ספיישלים',
  'נשנושים',
];

/// Headings (and, at a price of zero, dish names) that are a notice to
/// the customer rather than something to order, English.
const List<String> noticeCategoryWordsEn = <String>[
  'dear customers',
  'notice',
  'announcement',
  'please note',
  'coming soon',
  'important',
  'allergen information',
  'allergy information',
  'allergen info',
  // Issue #472: the plural and the bare allergen line.
  'notices',
  'allergens',
];

/// [noticeCategoryWordsEn] in Hebrew.
const List<String> noticeCategoryWordsHe = <String>[
  'לקוחות יקרים',
  'הודעה',
  'שימו לב',
  'בקרוב',
  'חשוב',
  'מידע לאלרגנים',
  'מידע על אלרגנים',
  'מידע אלרגני',
  // Issue #472: the plural and feminine forms the strict right boundary
  // keeps the words above from finding, and the headings real menus use.
  'הודעות',
  'חשובה',
  'חשובות',
  'הערה',
  'הערות',
  'לתשומת לבכם',
  'לתשומת ליבכם',
  'אלרגנים',
];

/// Words of a line that speaks about the whole menu rather than naming
/// something to order, English (#613): `Prices include VAT`, `All dishes
/// are served with bread`. Read from a dish *name* only, never a heading
/// (a section called `All dishes` lists dishes), and only at a price of
/// zero, as a pasted or scanned line always is. Unlike
/// [noticeCategoryWordsEn], they decide before the heading does, so such a
/// line closing a drinks section is still a notice. None was seen in a
/// dish's name or a heading in the #602 pastes (269 menus).
///
/// The paste reader asks the same list first of all (`isNoticeLine`,
/// #620), so such a line is a notice wherever it stands in a paste and
/// never the description of the dish above it or a heading. That is why
/// the list keeps to phrases about the whole menu: a note about one dish
/// (`may contain nuts`, `ללא גלוטן`, `בהזמנה מראש`) belongs to that dish
/// and is left out. Besides prices and VAT it covers a service charge,
/// booking, kashrut, allergies and a marking legend.
const List<String> noticeLineWordsEn = <String>[
  'all dishes',
  'all prices',
  'prices include',
  'prices are',
  'vat',
  'service charge',
  'service not included',
  'service is not included',
  'gratuity',
  // Issue #620: tips, booking, kashrut, allergies, a marking legend.
  'tip not included',
  'tips not included',
  'reservation',
  'reservations',
  'book in advance',
  'minimum order',
  'not kosher',
  'kosher certificate',
  'kosher supervision',
  'allergies',
  'are marked',
  'marked with',
  // Issue #631: how to reach the restaurant, its hours, its chef and its
  // greeting. Never `chef` or `welcome` alone: `Chef's salad`, `Welcome
  // drink` are dishes.
  'phone',
  'call us',
  'whatsapp',
  'address',
  'opening hours',
  'open daily',
  'follow us',
  'instagram',
  'facebook',
  'tiktok',
  'website',
  'www',
  'head chef',
  'executive chef',
  'our chef',
  'welcome to',
  'enjoy your meal',
];

/// [noticeLineWordsEn] in Hebrew: `המחירים כוללים מע"מ`, `כל המנות מוגשות
/// עם סלט` (#613), `שירות 12% לא כלול`, `יש להזמין מראש`, `המסעדה אינה
/// כשרה`, `אין מנות ללא גלוטן`, `מנות צמחוניות מסומנות בעלה` (#620). The
/// only lines of the #602 pastes the #620 phrases match are notices a
/// restaurant listed among its dishes (`מינימום הזמנה 350 ש"ח`).
const List<String> noticeLineWordsHe = <String>[
  'כל המנות',
  'כל המחירים',
  'המחירים',
  'מחירים',
  'מע"מ',
  'דמי שירות',
  'שירות אינו כלול',
  'השירות אינו כלול',
  'שירות לא כלול',
  'השירות לא כלול',
  // Issue #620: a service charge or tip in other words.
  'לא כלול',
  'אינו כלול',
  'לא כלולים',
  'אינם כלולים',
  'כולל שירות',
  'כוללים שירות',
  'תוספת שירות',
  // Booking and orders.
  'להזמין מראש',
  'בתיאום מראש',
  'הזמנת מקומות',
  'מינימום הזמנה',
  'לא ניתן לבטל',
  // Kashrut: of the place, never of a dish (`כשר לפסח`).
  'אינה כשרה',
  'לא כשרה',
  'אינו כשר',
  'המסעדה כשרה',
  'המקום כשר',
  'כשרות',
  // Allergies and what the menu does not offer.
  'אין מנות',
  'אלרגיות',
  'רגישויות',
  // A marking legend, and the small print.
  'מסומנות',
  'מסומנים',
  'המסומנות',
  'המסומנים',
  'ט.ל.ח',
  // Issue #629: the feminine and plural of `לא כלול`.
  'לא כלולה',
  'אינה כלולה',
  'לא כלולות',
  'אינן כלולות',
  // Issue #631: how to reach the restaurant, its hours, its chef and its
  // greeting. Never `שף` alone: `סלט השף` and `מנת השף` are dishes.
  'טלפון',
  'וואטסאפ',
  'ווטסאפ',
  'כתובת',
  'כתובתנו',
  'שעות פתיחה',
  'שעות הפתיחה',
  'שעות פעילות',
  'שעות הפעילות',
  'עקבו אחרינו',
  'אינסטגרם',
  'פייסבוק',
  'טיקטוק',
  'אתר',
  'האתר',
  'www',
  'שף המסעדה',
  'השף שלנו',
  'שף ראשי',
  'בניצוח השף',
  'ברוכים הבאים',
  'ברוכות הבאות',
  'בתיאבון',
  'בתאבון',
  // R5: what may be asked of a dish, printed on a line of its own (`ניתן
  // להזמין את המנה כצמחונית`, `ניתן להחליף בטונה בתוספת`). Straight under
  // a priced dish it is that dish's description ([servingLineWords]).
  'ניתן להזמין',
  'ניתן להחליף',
  'אפשר להזמין',
  'אפשר להחליף',
];

/// The drink keys of [carbModifiersEn] — yellow drinks with a swap script
/// (#216) — as a list `utils/dish_kind.dart` can read. Every entry must
/// be a key of [carbModifiersEn]; a test pins it. `syrup` is left out:
/// it is a dessert word as often as a drink one.
const List<String> yellowDrinkTriggersEn = <String>[
  'latte',
  'iced latte',
  'cappuccino',
  'iced coffee',
  'iced tea',
  'frappe',
  'tonic',
  'tonic water',
];

/// [yellowDrinkTriggersEn] for [carbModifiersHe].
const List<String> yellowDrinkTriggersHe = <String>[
  'הפוך',
  'הפוך קר',
  'לאטה',
  "קפוצ'ינו",
  'קפה קר',
  'תה קר',
  'טוניק',
];

/// Drinks the rule engine has no trigger for because they are keto as
/// they are — water, black coffee, tea, dry wine, spirits — named so a
/// drink in a food category can still be told from a dish (D21).
const List<String> plainDrinkWordsEn = <String>[
  'water',
  'mineral water',
  'soda',
  'soda water',
  'sparkling water',
  'coffee',
  'espresso',
  'americano',
  'macchiato',
  'tea',
  'diet coke',
  'coke zero',
  'cocktail',
  'vodka',
  'whisky',
  'whiskey',
  'gin',
  'rum',
  'arak',
  'red wine',
  'white wine',
  'wine',
  'prosecco',
  'champagne',
  'milkshake',
];

/// [plainDrinkWordsEn] in Hebrew.
const List<String> plainDrinkWordsHe = <String>[
  'מים',
  'מים מינרלים',
  'סודה',
  'קפה',
  'אספרסו',
  'אמריקנו',
  'מקיאטו',
  'תה',
  'קוקטייל',
  'וודקה',
  'ויסקי',
  'גין',
  'רום',
  'ערק',
  'יין אדום',
  'יין לבן',
  'יין',
  'פרוסקו',
  'שמפניה',
  'מילקשייק',
  'קולה זירו',
];

/// Every word that marks a dish *name* as a drink, English: the red
/// drink bases, the yellow drink triggers and the plain drinks together.
const List<String> drinkNameTriggersEn = <String>[
  ...nonKetoDrinkBasesEn,
  ...yellowDrinkTriggersEn,
  ...plainDrinkWordsEn,
];

/// [drinkNameTriggersEn] in Hebrew.
const List<String> drinkNameTriggersHe = <String>[
  ...nonKetoDrinkBasesHe,
  ...yellowDrinkTriggersHe,
  ...plainDrinkWordsHe,
];

/// Words that mean a drink word in a dish name is an ingredient, not the
/// dish, English: "beer-battered fish", "wine-braised beef", "coffee-rubbed
/// steak" are food. Any one of them in the name keeps the dish food.
const List<String> drinkNameGuardWordsEn = <String>[
  'batter',
  'battered',
  'braised',
  'rubbed',
  'smoked',
  'glaze',
  'glazed',
  'sauce',
  'marinated',
  'marinade',
  'infused',
  'reduction',
];

/// [drinkNameGuardWordsEn] in Hebrew: "עוף ברוטב יין" is food.
const List<String> drinkNameGuardWordsHe = <String>[
  'בלילה',
  'בלילת',
  'ברוטב',
  'רוטב',
  'צלוי',
  'מעושן',
  'בציפוי',
  'זיגוג',
  'מרינדה',
  'מושרה',
];

// ---------------------------------------------------------------------------
// Carb-only dishes (issue #191)
// ---------------------------------------------------------------------------

/// Words that may sit beside a carb-modifier trigger in a dish **name**
/// without making it a different dish, English (issue #191): "Portion of
/// fries", "Plain pita", "Sourdough bun", "Large bag of chips". A name
/// made only of trigger words and these is the carb itself, not a dish
/// that arrives with it, so D-V3's "serve it without the bun" makes no
/// sense and the dish is red. Compared after normalisation.
const List<String> carbOnlyQualifiersEn = <String>[
  'a',
  'an',
  'of',
  'the',
  'and',
  'with',
  'portion',
  'side',
  'bag',
  'tray',
  'basket',
  'bowl',
  'extra',
  'plain',
  'regular',
  'large',
  'small',
  'big',
  'mini',
  'whole',
  'half',
  'fresh',
  'homemade',
  'home',
  'made',
  'house',
  'sourdough',
  'gluten',
  'free',
  'white',
  'brown',
  'wholemeal',
  'wholewheat',
  'crispy',
  'hot',
  'french',
  'steamed',
  'jasmine',
  'basmati',
  'curly',
  'thick',
  'thin',
  'cut',
  'seasoned',
  'salted',
  'baked',
  'roasted',
  'boiled',
  'fried',
  'style',
  'classic',
  'original',
];

/// The carb-modifier triggers the carb-only rule (issue #191) may fire on:
/// the starches and the breads — things that *are* the carb when nothing
/// else is on the plate. Every other modifier (a sauce, a root vegetable,
/// a dressing) is left out on purpose: "Carrots" or "Honey" as a dish name
/// is odd, but calling it "built on carrots, which cannot be made keto" is
/// wrong. The bread-*carried* dishes (burger, sandwich, wrap, toast) are
/// left out for the opposite reason: their filling exists even when the
/// name does not spell it out, and D-V3's yellow is the right answer.
/// Every entry must be a key of [carbModifiersEn] or [carbModifiersHe]; a
/// test asserts it.
const Set<String> carbOnlyEligibleTriggers = <String>{
  // Starches.
  'fries', 'chips', 'potato', 'potatoes', 'puree', 'mash', 'mashed potato',
  'mashed potatoes', 'potato mash', 'sweet potato', 'sweet potatoes',
  'rice', 'bulgur', 'quinoa', 'hummus',
  // Breads.
  'bread', 'pita', 'laffa', 'bun', 'buns', 'burger bun', 'baguette',
  'tortilla',
  // Issue #274: sides and breads that are the whole dish when named
  // alone ("Hash browns", "Naan").
  'hash brown', 'hash browns', 'onion ring', 'onion rings', 'naan',
  'flatbread', 'flatbreads',
  // Hebrew starches.
  'פירה', 'מחית תפוחי אדמה', 'מחית תפו"א', 'פירה תפוחי אדמה', 'פירה תפו"א',
  "צ'יפס", 'תפוחי אדמה מטוגנים', 'קריספס', 'אורז', 'אורז יסמין',
  'אורז מלא', 'בטטה', 'בטטות', 'תפוח אדמה מתוק', 'תפוח אדמה',
  'תפוחי אדמה', 'תפו"א', 'תפוד', 'תפודים', 'בורגול', 'קינואה', 'חומוס',
  // Hebrew breads.
  'לחם', 'פיתה', 'לאפה', 'לחמנייה', 'לחמניה', 'לחמניות', 'לחמניית',
  'לחמנית', 'באגט', 'טורטייה', 'טורטיה',
  // Issue #274, mirroring the English additions.
  'פיתות', 'טורטיות', 'האש בראון', 'טבעות בצל', 'נאן',
  // Issue #525: the sides and breads added from the labelled menus.
  'white beans', 'black beans', 'red beans', 'buckwheat',
  'הום פרייז', 'פרייז', 'פוטטוס', 'פוטטו', 'שעועית לבנה', 'שעועית שחורה',
  'שעועית אדומה', 'כוסמת', 'רייס', 'מסבחה',
  'בגט', 'בגטים', "ג'בטה", 'פרנה', 'פרעצל', 'לחוח', 'לאפות', "אינג'רה",
};

/// The breads of [carbOnlyEligibleTriggers] (issue #276): a bread named
/// alone is a carrier when its description names a filling ("Laffa" with
/// shawarma, D-V3's yellow), but a starch named alone ("Rice", "פירה") is
/// the dish whatever the description says, unless it names a protein
/// ("Rice bowl" with chicken). Holds every bread trigger and every bread
/// label ([carbOnlyBaseLabels]), since `ClassificationRules.matchDish`
/// tests the label.
const Set<String> carbOnlyBreadTriggers = <String>{
  'bread',
  'pita',
  'laffa',
  'bun',
  'buns',
  'burger bun',
  'baguette',
  'tortilla',
  'naan',
  'flatbread',
  'flatbreads',
  'לחם',
  'פיתה',
  'פיתות',
  'לאפה',
  'לחמנייה',
  'לחמניה',
  'לחמניות',
  'לחמניית',
  'לחמנית',
  'באגט',
  'טורטייה',
  'טורטיה',
  'טורטיות',
  'נאן',
  // Issue #525.
  'בגט',
  'בגטים',
  "ג'בטה",
  'פרנה',
  'פרעצל',
  'לחוח',
  'לאפות',
  "אינג'רה",
};

/// Display labels for a carb-only red's `{base}` (issue #191), for the
/// triggers whose dictionary key is not a form that reads well on its own
/// — a construct form ("לחמניית" needs a following word) or a shorthand.
/// Every other trigger is its own label.
const Map<String, String> carbOnlyBaseLabels = <String, String>{
  'לחמניית': 'לחמנייה',
  'לחמנית': 'לחמנייה',
  'תפו"א': 'תפוחי אדמה',
  'תפוד': 'תפוח אדמה',
  'תפודים': 'תפוחי אדמה',
  'מחית תפו"א': 'מחית תפוחי אדמה',
  'פירה תפו"א': 'פירה תפוחי אדמה',
  'buns': 'bun',
  'burger bun': 'bun',
  // Issue #525: plurals read as the bread itself.
  'בגטים': 'בגט',
  'לאפות': 'לאפה',
};

/// Protein and filling words, English, that mark a bread-named dish as
/// filled (issue #191): "Laffa" described as "shawarma, hummus, salad" is
/// a D-V3 yellow, not the carb itself. Read together with the plant and
/// dairy vocabularies (issue #56), which already name the salad half of
/// a filling. Compared after normalisation.
const List<String> fillingProteinTriggersEn = <String>[
  'chicken',
  'beef',
  'lamb',
  'steak',
  'meat',
  'meatballs',
  'shawarma',
  'kebab',
  'kebabs',
  'falafel',
  'sabich',
  'egg',
  'eggs',
  'omelette',
  'omelet',
  'tuna',
  'fish',
  'salmon',
  'turkey',
  'sausage',
  'pastrami',
  'bacon',
  'liver',
  'schnitzel',
  'burger',
  'patty',
];

/// Hebrew mirror of [fillingProteinTriggersEn] (issue #191).
const List<String> fillingProteinTriggersHe = <String>[
  'עוף',
  'בקר',
  'טלה',
  'סטייק',
  'בשר',
  'קציצה',
  'קציצות',
  'שווארמה',
  'שוארמה',
  'שווארמת',
  'קבב',
  'פלאפל',
  'סביח',
  'ביצה',
  'ביצים',
  'חביתה',
  'טונה',
  'דג',
  'דגים',
  'סלמון',
  'הודו',
  'נקניק',
  'נקניקיה',
  'פסטרמה',
  'בייקון',
  'כבד',
  'שניצל',
  'המבורגר',
  'קציצת',
];

/// Food a keto eater can order that no other list names, English: cuts,
/// fish, seafood, eggs, tofu, a few vegetables and spreads. A dish the
/// rules find nothing against is "order as it is" only when its name or
/// description holds one of these or of the protein, dairy and plant words;
/// any other is one they know nothing about, and say so
/// (`ClassificationRules.recognises`, D91).
///
/// Only a word that says what the dish is: no seasoning, cooking method or
/// word such as "soup" that can be anything. No dish mostly served in a
/// coating either (calamari). Compared after normalisation.
const List<String> knownFoodWordsEn = <String>[
  'sirloin',
  'ribeye',
  'rib eye',
  'entrecote',
  'fillet',
  'filet',
  'tenderloin',
  'ribs',
  'short rib',
  'brisket',
  'asado',
  'veal',
  'pork',
  'ham',
  'prosciutto',
  'salami',
  'chorizo',
  'merguez',
  'sausages',
  'steaks',
  'duck',
  'goose',
  'foie gras',
  'oxtail',
  'sweetbreads',
  'wings',
  'thigh',
  'thighs',
  'drumsticks',
  'skewer',
  'skewers',
  'cod',
  'sea bass',
  'bream',
  'trout',
  'mackerel',
  'herring',
  'sardines',
  'anchovies',
  'halibut',
  'snapper',
  'grouper',
  'tilapia',
  'caviar',
  'ceviche',
  'sashimi',
  'carpaccio',
  'tartare',
  'shrimp',
  'shrimps',
  'prawn',
  'prawns',
  'crab',
  'crabs',
  'lobster',
  'mussels',
  'clams',
  'oyster',
  'oysters',
  'scallops',
  'octopus',
  'seafood',
  'tofu',
  'tempeh',
  'edamame',
  'shakshuka',
  'frittata',
  'ghee',
  'fennel',
  'chard',
  'leeks',
  'mayonnaise',
  'mayo',
  'aioli',
  'pesto',
  'guacamole',
];

/// Hebrew mirror of [knownFoodWordsEn].
const List<String> knownFoodWordsHe = <String>[
  'סינטה',
  'אנטריקוט',
  'פילה',
  'נתח',
  'נתחי',
  'צלעות',
  'צלע',
  'אסאדו',
  'בריסקט',
  'רוסטביף',
  'אוסובוקו',
  'צלי',
  'עגל',
  'כבש',
  'חזיר',
  'לשון',
  'לבבות',
  'טחול',
  'פרגית',
  'פרגיות',
  'כנפיים',
  'כנפי',
  'שוקיים',
  'אווז',
  'ברווז',
  'סטייקים',
  'שיפוד',
  'שיפודי',
  'שיפודים',
  'קבבים',
  'מעורב ירושלמי',
  'נקניקיות',
  'נקנקיות',
  'נקניקיית',
  'נקניקי',
  'מרגז',
  "צ'וריסו",
  'סלמי',
  'פרושוטו',
  "קרפצ'יו",
  'טרטר',
  'דניס',
  'לברק',
  'מוסר ים',
  'מושט',
  'אמנון',
  'טרוטה',
  'פורל',
  'מקרל',
  'הרינג',
  'סרדינים',
  'אנשובי',
  'בקלה',
  'איקרה',
  "סביצ'ה",
  'סשימי',
  'שרימפס',
  'שרימפסים',
  'חסילונים',
  'סרטן',
  'סרטנים',
  'לובסטר',
  'צדפות',
  'מולים',
  'אויסטר',
  'אויסטרים',
  'תמנון',
  'פירות ים',
  'ביצת',
  'ביצי',
  'אומלט',
  'שקשוקה',
  'מקושקשת',
  'טופו',
  'טמפה',
  'אדממה',
  'אדמאמה',
  'לבנה',
  'סמנה',
  'מנגולד',
  'שומר',
  'כרישה',
  'זוקיני',
  'מיונז',
  'איולי',
  'פסטו',
  'גוואקמולה',
];

/// Plain drinks ([plainDrinkWordsEn]) that say nothing of what is in the
/// glass, so the rules cannot call one "order as it is" (D91).
const List<String> mixedDrinkWords = <String>[
  'cocktail',
  'milkshake',
  'קוקטייל',
  'מילקשייק',
];

/// The headings that say what every drink under them is: a wine list names
/// its wines by their makers (D91).
const List<String> wineHeadingWords = <String>['wine', 'wines', 'יין', 'יינות'];

/// The waiter sentence for a non-keto base that appears only among a
/// dish's options — a "choice of side" that offers pasta beside a salad
/// (issue #192). The dish itself is fine, so it is yellow, not red, and
/// the ask is to pick the other option. `{base}` is the base's label.
const String optionBaseModificationEn =
    'Among the options, skip the {base} and choose a salad or vegetables '
    'instead.';

/// Hebrew mirror of [optionBaseModificationEn] (issue #192).
const String optionBaseModificationHe =
    'מבין האפשרויות, בלי {base} — בחרו סלט או ירקות במקום.';

/// Hebrew mirror of [carbOnlyQualifiersEn] (issue #191): "פיתה רגילה",
/// "לחמניה ללא גלוטן", "מגש צ'יפס", "שקית צ'יפס", "לחמניית מחמצת". A
/// leftover word is looked up with a leading ה or ו stripped as well, so
/// "לחם הבית" and "הפיתה הרגילה" qualify through `בית` and `רגילה`.
const List<String> carbOnlyQualifiersHe = <String>[
  'מנת',
  'מנה',
  'מגש',
  'שקית',
  'סלסלת',
  'סלסלה',
  'קערת',
  'תוספת',
  'אקסטרה',
  'רגיל',
  'רגילה',
  'גדול',
  'גדולה',
  'קטן',
  'קטנה',
  'מיני',
  'ללא',
  'בלי',
  'גלוטן',
  'מחמצת',
  'מלא',
  'מלאה',
  'לבן',
  'לבנה',
  'טרי',
  'טריה',
  'טרייה',
  'בית',
  'ביתי',
  'ביתית',
  'חצי',
  'שלם',
  'שלמה',
  'חם',
  'חמה',
  'פריך',
  'פריכה',
  'עם',
  'מתובל',
  'מתובלים',
  'אפוי',
  'אפויים',
  'אפויות',
  'צלוי',
  'צלויים',
  'מבושל',
  'קלוי',
  'קלאסי',
  'קלאסית',
  'מטוגן',
  'מטוגנים',
  'מטוגנות',
  'דק',
  'עבה',
  'בתנור',
];

/// Seasonings and toppings, English, that leave a starch or a bread the
/// whole dish (issue #273): "Truffle parmesan fries" is fries. Each one
/// is a carb-only qualifier in the name ([carbOnlyQualifiersEn]), and is
/// not a filling when the description or an option names it again
/// ("fries tossed in truffle oil and parmesan"), so
/// `ClassificationRules.describesFilling` reads the text without them.
/// Single words, compared after normalisation. `pepper` is left out:
/// blanking it would hide `bell pepper`, a real filling.
const List<String> carbOnlyToppingsEn = <String>[
  'truffle',
  'parmesan',
  'garlic',
  'rosemary',
  'herb',
  'herbs',
  'paprika',
  'cajun',
  'salt',
  // Issue #276: a spread or an oil leaves a bread the bread ("Garlic
  // bread", "Pita with olive oil and za'atar").
  'butter',
  'oil',
  'olive',
  'zaatar',
];

/// Hebrew mirror of [carbOnlyToppingsEn]: "צ'יפס פרמז'ן כמהין". Matched
/// with the permissive prefix, so the description's `ופרמז'ן` is a
/// topping too. `פלפל` is left out for the reason `pepper` is: it would
/// hide `פלפל קלוי`.
const List<String> carbOnlyToppingsHe = <String>[
  'כמהין',
  'פרמזן',
  'שום',
  'רוזמרין',
  'פפריקה',
  'מלח',
  // Issue #276, mirroring the English spreads and oils.
  'חמאה',
  'שמן',
  'זית',
  'זעתר',
];

/// First words that mark an option value as a *removal* rather than an
/// ingredient, English (issue #192): "No onions", "Without the bun". A
/// value beginning with one names something the dish can be ordered
/// without, so the rule engine must not read it as something the dish
/// arrives with. Compared against the normalised value's first word.
const List<String> optionRemovalWordsEn = <String>['no', 'without', 'skip'];

/// Hebrew mirror of [optionRemovalWordsEn] (issue #192): "ללא חסה",
/// "בלי אלף האיים".
const List<String> optionRemovalWordsHe = <String>['ללא', 'בלי'];

/// Words that mark an option **group** as an upsell or paid extras rather
/// than a choice the dish is made with, English (issue #475): "Add a
/// drink?", "Paid extras", "A small discount", "Upgrade". Nothing in such
/// a group is something the diner ordered, so the rule engine reads
/// neither its name nor its values. A required choice ("Choice of side",
/// "Choose your dough") names none of these and still counts
/// (architecture.md §6.1). Each is a whole phrase, compared after
/// normalisation against the group's name padded with spaces.
const List<String> optionAddOnGroupWordsEn = <String>[
  'add a drink',
  'add drink',
  'add on',
  'add ons',
  'addons',
  'extra',
  'extras',
  'paid',
  'upgrade',
  'discount',
  'would you like',
];

/// [optionAddOnGroupWordsEn] in Hebrew: "תוספות בתשלום", "תרצו להוסיף
/// שתייה?", "תרצו משהו נוסף?", "שדרגו". Not `תוספות`, which is how a
/// required choice of side is named.
const List<String> optionAddOnGroupWordsHe = <String>[
  'בתשלום',
  'תרצו',
  'רוצים',
  'להוסיף',
  'הוסיפו',
  'שדרוג',
  'שדרגו',
  'הנחה',
  'בהנחה',
  'אקסטרה',
];

// ---------------------------------------------------------------------------
// nonKetoBaseLabels — for rendering {base} in redWhy
// ---------------------------------------------------------------------------

/// Display labels for [nonKetoBasesEn] triggers, for rendering `{base}`
/// in [redWhyEn]. Every trigger not listed here defaults to itself
/// (`vocabulary_spec.md`: "English: identity, except..."); looking a
/// trigger up should fall back to the trigger's own (already
/// correctly-spelled, non-normalised) text, e.g.
/// `nonKetoBaseLabelsEn[trigger] ?? trigger`.
const Map<String, String> nonKetoBaseLabelsEn = <String, String>{
  'fish and chips': 'battered fish',
  'fish chips': 'battered fish',
  'fish n chips': 'battered fish',
  'noodle': 'noodles',
  // Issue #470: a roll is red for its rice.
  'sushi': 'sushi rice',
  'nigiri': 'sushi rice',
  'maki': 'sushi rice',
  'uramaki': 'sushi rice',
  'temaki': 'sushi rice',
  'futomaki': 'sushi rice',
  'hosomaki': 'sushi rice',
  'hand roll': 'sushi rice',
  'sushi roll': 'sushi rice',
  'california roll': 'sushi rice',
  'inside out roll': 'sushi rice',
};

/// Display labels for [nonKetoBasesHe] triggers, for rendering `{base}`
/// in [redWhyHe]. Every trigger not listed here defaults to itself, same
/// fallback rule as [nonKetoBaseLabelsEn].
///
/// `לחמניות → לחמנייה` is *not* included here even though the spec's
/// "e.g." label list names it: `לחמניות` is a [carbModifiersHe] trigger
/// (a bun, D-V3, which is yellow, never red), so it is never the
/// `baseLabel` of a red `RuleMatch` and a label for it here would be
/// dead code.
const Map<String, String> nonKetoBaseLabelsHe = <String, String>{
  'ספאגטי': 'ספגטי',
  'רזוטו': 'ריזוטו',
  'רמן': 'ראמן',
  'פיצות': 'פיצה',
  // The construct and plural forms read aloud as the dish they inflect.
  'עוגת': 'עוגה',
  'עוגות': 'עוגה',
  'גלידת': 'גלידה',
  'גלידות': 'גלידה',
  // #12 audit addition (agent 1D), mirroring [nonKetoBaseLabelsEn]'s
  // `fish and chips`/`fish chips` → `battered fish`: names the batter,
  // not the chips.
  "פיש אנד צ'יפס": 'דג מצופה',
  "דג וצ'יפס": 'דג מצופה',
  "פיש נ' צ'יפס": 'דג מצופה',
  // Issue #274: a construct form needs the word after it, so the label
  // is the absolute form (`redWhyHe` reads "מבוססת על {base}").
  'עוגיית': 'עוגיה',
  'פסטת': 'פסטה',
  // Issue #273: the spelled-out particles of `חלבה` and the breading
  // sense of `בלילה` ("in batter").
  'וחלבה': 'חלבה',
  'בחלבה': 'חלבה',
  'בבלילה': 'בלילה',
  'בבלילת': 'בלילה',
  'לימונדת': 'לימונדה',
  // Issue #470: a roll is red for its rice, so the rice is what `why`
  // names.
  'מאקי': 'אורז סושי',
  'טמאקי': 'אורז סושי',
  'אורמאקי': 'אורז סושי',
  'פוטומאקי': 'אורז סושי',
  'הוסומאקי': 'אורז סושי',
  'אינסייד אאוט': 'אורז סושי',
  'אינסייד אווט': 'אורז סושי',
  'קליפורניה רול': 'אורז סושי',
  'רול': 'אורז סושי',
  'רולים': 'אורז סושי',
  'רולס': 'אורז סושי',
  'סושי': 'אורז סושי',
  'ניגירי': 'אורז סושי',
  // Issue #469: construct and plural forms read as the dish.
  'חלת': 'חלה',
  'חלות': 'חלה',
  // Issue #694: the geresh plural reads as the bread itself.
  "חלה'ס": 'חלה',
  "בייגל'ס": 'בייגל',
  'גביעים': 'גביע',
  'גביעי': 'גביע',
  // Issue #525: a coating is what `why` names; the other forms read as
  // the dish.
  'בציפוי': 'ציפוי',
  'מצופה': 'ציפוי',
  'מצופות': 'ציפוי',
  'מצופים': 'ציפוי',
  'שניצלוני': 'שניצלונים',
  'אגאדשי': 'אגדאשי',
  'פנקו': 'פאנקו',
  'פנקייקס': 'פנקייק',
};

// ---------------------------------------------------------------------------
// Guards (D-V1)
// ---------------------------------------------------------------------------

/// Keto-substitute guards, English (`vocabulary_spec.md` "Guards
/// (D-V1)"). `corn` is guarded only *after*, by `fed` ("corn-fed
/// chicken", issue #273): `baby corn` is a genuine trap, not a rescue,
/// so nothing before `corn` ever rescues it.
///
/// A non-keto base also matches its regular plural (issue #274), and the
/// plural is guarded by the singular's entry: `noodle` here guards
/// "zucchini noodles" too.
const Map<String, GuardWords> ketoQualifierGuardsEn = <String, GuardWords>{
  'rice': (
    before: [
      'cauliflower',
      'broccoli',
      'konjac',
      'shirataki',
      'keto',
      'cabbage',
    ],
    // Issue #273: rice vinegar is a vinegar.
    after: ['vinegar'],
  ),
  'corn': (before: [], after: ['fed']),
  'noodle': (before: _vegetableNoodleWords, after: []),
  // Issue #273: `pasta` had no guard while `noodles` did.
  'pasta': (before: _vegetableNoodleWords, after: []),
  'spaghetti': (before: [], after: ['squash']),
  'pizza': (
    before: ['cauliflower', 'keto', 'almond', 'fathead', 'low carb', 'lowcarb'],
    after: [],
  ),
  'risotto': (before: ['cauliflower', 'konjac', 'keto'], after: []),
  'chips': (
    before: [
      'kale',
      'parmesan',
      'cheese',
      'zucchini',
      'courgette',
      'cabbage',
      'coconut',
      'keto',
    ],
    after: [],
  ),
  'toast': (before: ['keto', 'cloud', 'almond'], after: []),
  'pancake': (before: ['keto', 'almond', 'coconut'], after: []),
  'waffle': (before: ['keto', 'chaffle', 'almond'], after: []),
  'bread': (before: ['keto', 'cloud', 'almond'], after: []),
  // `danish blue` is a cheese and `danish meatballs` a cuisine; `danish
  // cheese` stays red — it is how דניש גבינה, a cheese pastry, is printed.
  'danish': (before: [], after: ['blue', 'meatballs', 'rye', 'style']),
  // An egg muffin or a keto muffin is a breakfast, not a pastry.
  'muffin': (before: ['egg', 'keto', 'almond', 'coconut'], after: []),
  // A lettuce-wrapped or keto burger already has no bun (issue #190).
  // A cauliflower, almond-flour or keto dough is the substitute a keto
  // diner is looking for; "dough-free" normalises to `dough free`.
  'dough': (
    before: ['cauliflower', 'keto', 'almond', 'fathead', 'low carb', 'lowcarb'],
    after: ['free'],
  ),
  'burger': (before: _bunlessBurgerWords, after: []),
  'burgers': (before: _bunlessBurgerWords, after: []),
  'hamburger': (before: _bunlessBurgerWords, after: []),
  'cheeseburger': (before: _bunlessBurgerWords, after: []),

  // Drink guards (#216): zero, diet, and sugar-free rescue cola/sprite/
  // beer/tonic so "Coca-Cola Zero" and "Diet Beer" are not marked red.
  // `after`-only: the qualifier follows the drink name in English ("Cola
  // Zero", "Sprite Zero") more often than it precedes it.
  'cola': (before: _sugarFreeWords, after: _sugarFreeWords),
  'coke': (before: _sugarFreeWords, after: _sugarFreeWords),
  'pepsi': (before: _sugarFreeWords, after: _sugarFreeWords),
  'sprite': (before: _sugarFreeWords, after: _sugarFreeWords),
  'fanta': (before: _sugarFreeWords, after: _sugarFreeWords),
  // Issue #273: a beer cooked into a dish ("beer-braised short rib",
  // "short rib braised in stout") is an ingredient, not the drink.
  'beer': (before: _beerCookedWords, after: _beerCookedWords),
  'lager': (before: _beerCookedWords, after: _beerCookedWords),
  'ale': (before: _beerCookedWords, after: _beerCookedWords),
  'stout': (before: _cookedInWords, after: _cookedInWords),
  'tonic': (before: _sugarFreeWords, after: _sugarFreeWords),
  'tonic water': (before: _sugarFreeWords, after: _sugarFreeWords),
  // Issue #273: lemon or lime juice, or any juice in a dressing, is a
  // seasoning, not a glass of juice ("olive oil, lemon juice").
  'juice': (
    before: [..._sugarFreeWords, 'lemon', 'lime', 'yuzu'],
    after: [..._sugarFreeWords, ..._dressingWords],
  ),
  'orange juice': (before: [], after: _dressingWords),
  'apple juice': (before: [], after: _dressingWords),
  'lemonade': (before: _sugarFreeWords, after: _sugarFreeWords),
  'fuze tea': (before: _sugarFreeWords, after: _sugarFreeWords),
  // Issue #273: a port wine reduction is a sauce; the yellow
  // `port wine reduction` family in [carbModifiersEn] takes over.
  'port wine': (before: _cookedInWords, after: _cookedInWords),

  // Issue #274: sushi-grade fish is raw fish, and pan-, stir- or
  // air-fried chicken has no breading.
  'sushi': (before: [], after: ['grade']),
  'fried chicken': (before: ['pan', 'stir', 'air'], after: []),
  // Crispy chicken skin is skin, not a coating.
  'crispy chicken': (before: [], after: ['skin']),

  // Issue #469: sugar-free, keto or dark chocolate is not candy, and a
  // chocolate sauce is the yellow `chocolate sauce` modifier instead.
  'chocolate': (
    before: [..._sugarFreeWords, 'keto', 'dark'],
    after: [..._sugarFreeWords, 'sauce', 'drizzle', 'rub', 'mole'],
  ),
  // A savoury mousse is a pâté.
  'mousse': (
    before: ['salmon', 'liver', 'chicken', 'duck', 'fish', 'tuna', 'avocado'],
    after: [],
  ),
  // Issue #525: a mint, coriander or coconut chutney is not sweet.
  'chutney': (before: ['mint', 'coriander', 'cilantro', 'coconut'], after: []),
  // Issue #926: pan- or air-fried fish has no coating.
  'fried fish': (before: ['pan', 'stir', 'air'], after: []),
  'red bull': (before: _sugarFreeWords, after: _sugarFreeWords),
  'iced tea': (before: _sugarFreeWords, after: _sugarFreeWords),
};

/// The keto-substitute words before `noodle` and `pasta` (issue #273):
/// a vegetable or konjac noodle is not a wheat one.
const List<String> _vegetableNoodleWords = <String>[
  'zucchini',
  'courgette',
  'cauliflower',
  'konjac',
  'shirataki',
  'palmini',
  'keto',
  'cabbage',
  'kelp',
];

/// Words beside a drink base that mean it was cooked into the dish, not
/// poured (issue #273): "beer-braised", "port wine reduction".
const List<String> _cookedInWords = <String>[
  'braised',
  'braise',
  'marinated',
  'marinade',
  'glaze',
  'glazed',
  'sauce',
  'reduction',
  'jus',
  'gravy',
  'poached',
];

/// [_sugarFreeWords] and [_cookedInWords] together, for the beers.
const List<String> _beerCookedWords = <String>[
  ..._sugarFreeWords,
  ..._cookedInWords,
];

/// Words after a juice that make it a dressing (issue #273).
const List<String> _dressingWords = <String>[
  'dressing',
  'vinaigrette',
  'marinade',
  'marinated',
];

/// Words before a burger word that mean it already comes without a bun.
const List<String> _bunlessBurgerWords = <String>[
  'lettuce',
  'keto',
  'bunless',
  'naked',
];

/// Guard words that rescue a sugary drink base (#216): zero, diet, and
/// explicit "no sugar" / "sugar free" labels — "Coca-Cola Zero",
/// "Diet Sprite", "sugar-free tonic". Checked on **both** sides so
/// "Zero Cola" and "Cola Zero" are both rescued.
const List<String> _sugarFreeWords = <String>[
  'zero',
  'diet',
  'sugar-free',
  'sugar free',
  'no sugar',
  'zero sugar',
  'unsweetened',
  'light',
];

/// Builds a Hebrew guard's [GuardWords] from one word list, applied on
/// **both** sides. Unlike the English table, Hebrew guards are
/// bidirectional (the cheeses of [_heChipsGuard] are the one exception):
/// Hebrew adjectives conventionally
/// follow the noun they qualify ("פיצה כרובית", pizza cauliflower-ish,
/// not "כרובית פיצה"), the mirror image of the English word order these
/// guards were modelled on, so checking one side only would leave that
/// ordinary phrasing unguarded — which the required guard test (`פיצה
/// כרובית` must not come back red) rules out.
GuardWords _heGuard(List<String> words) => (before: words, after: words);

/// See [ketoQualifierGuardsHe] — shared by `אורז`. `חומץ` is issue
/// #273's rice vinegar (`חומץ אורז`).
final GuardWords _heCauliflowerLikeGuard = _heGuard(const [
  'כרובית',
  'קונגאק',
  'שיראטקי',
  'קטו',
  'קיטו',
  'כרוב',
  'חומץ',
]);

/// See [ketoQualifierGuardsHe] — `תירס`: corn-fed chicken (`עוף מוזן
/// תירס`, issue #273) names the bird's feed, not a side of corn.
final GuardWords _heCornFedGuard = _heGuard(const [
  'מוזן',
  'מוזנת',
  'מוזנים',
  'מוזנות',
]);

/// See [ketoQualifierGuardsHe] — shared by `נודלס`, `אטריות` and, since
/// issue #273, `פסטה` and its forms.
final GuardWords _heNoodleGuard = _heGuard(const [
  'קישואים',
  'קישוא',
  'כרובית',
  'קונגאק',
  'שיראטקי',
  'קטו',
  'קיטו',
]);

/// See [ketoQualifierGuardsHe] — `פיצה`.
final GuardWords _hePizzaGuard = _heGuard(const [
  'כרובית',
  'קטו',
  'קיטו',
  'שקדים',
  'דלת פחמימות',
]);

/// The keto words that rescue `בצק` on either side: "בצק כרובית", "בצק
/// קמח שקדים", "בצק דל פחמימות".
const List<String> _heKetoDoughWords = <String>[
  'כרובית',
  'קטו',
  'קיטו',
  'שקדים',
  'דל פחמימות',
];

/// See [ketoQualifierGuardsHe] — `בצק`. The one guard that is not built
/// by [_heGuard]: besides the keto words on both sides, a removal word
/// ([optionRemovalWordsHe]) *before* the dough rescues it — "קיש ללא בצק"
/// is a crustless quiche. Never after: "בצק ללא גלוטן" is still dough.
const GuardWords _heDoughGuard = (
  before: <String>[..._heKetoDoughWords, ...optionRemovalWordsHe],
  after: _heKetoDoughWords,
);

/// See [ketoQualifierGuardsHe] — `ריזוטו`.
final GuardWords _heRisottoGuard = _heGuard(const ['כרובית', 'קטו', 'קיטו']);

/// See [ketoQualifierGuardsHe] — `צ'יפס`. The one Hebrew guard that is
/// not fully bidirectional (see [_heGuard]): a vegetable or `קטו` rescues
/// from either side ("צ'יפס קישואים", zucchini chips), but the cheeses
/// only *before* the chips. An Israeli menu prints "צ'יפס פרמזן כמהין"
/// for truffle-parmesan fries, so a cheese after `צ'יפס` is a topping;
/// "פרמזן צ'יפס" before it is the parmesan crisp.
const GuardWords _heChipsGuard = (
  before: <String>['קישואים', 'כרוב', 'פרמזן', 'גבינה', 'קייל', 'קטו', 'קיטו'],
  after: <String>['קישואים', 'כרוב', 'קייל', 'קטו', 'קיטו'],
);

/// See [ketoQualifierGuardsHe] — shared by `לחמנייה` and `לחם`.
final GuardWords _heBreadGuard = _heGuard(const [
  'קטו',
  'קיטו',
  'ענן',
  'שקדים',
  'דלת פחמימות',
]);

/// See [ketoQualifierGuardsHe] — `טוסט`.
final GuardWords _heToastGuard = _heGuard(const [
  'קטו',
  'קיטו',
  'ענן',
  'שקדים',
]);

/// See [ketoQualifierGuardsHe] — the burger words (issue #190): wrapped
/// in lettuce, or keto, and it already has no bun.
final GuardWords _heBurgerGuard = _heGuard(const [
  'חסה',
  'בחסה',
  'קטו',
  'קיטו',
]);

/// See [ketoQualifierGuardsHe] — `שמרים`: nutritional yeast is a keto
/// seasoning, not a pastry.
final GuardWords _heYeastGuard = _heGuard(const ['תזונתיים', 'תזונתי']);

/// Guard words that rescue a sugary Hebrew drink base (#216): זירו,
/// דיאט, and explicit "no sugar" labels. Bidirectional per [_heGuard]
/// so "קוקה קולה זירו" and "זירו קוקה קולה" are both rescued.
final GuardWords _heDrinkGuard = _heGuard(const [
  'זירו',
  'דיאט',
  'ללא סוכר',
  'ללא סוכרים',
]);

/// See [ketoQualifierGuardsHe] — `פפסי`: [_heDrinkGuard]'s words, and
/// "פפסי מקס", which is the zero one (issue #525).
final GuardWords _hePepsiGuard = _heGuard(const [
  'זירו',
  'דיאט',
  'ללא סוכר',
  'ללא סוכרים',
  'מקס',
]);

/// See [ketoQualifierGuardsHe] — `בציפוי` and `מצופה` (issue #525): a
/// crust of nuts, seeds, cheese or bacon, or a roll wrapped in fish, is
/// not flour or crumbs.
final GuardWords _heKetoCoatingGuard = _heGuard(const [
  'פיסטוק',
  'פיסטוקים',
  'שומשום',
  'אגוזים',
  'שקדים',
  'פרמזן',
  'בייקון',
  'טונה',
]);

/// Dressing words beside `מיץ` (issue #273): juice in a dressing or a
/// marinade is a seasoning.
const List<String> _heDressingWords = <String>[
  'רוטב',
  'ברוטב',
  'ויניגרט',
  'בויניגרט',
  'מרינדה',
  'במרינדה',
  'מרינדת',
  'במרינדת',
];

/// Words beside a Hebrew drink base that mean it was cooked into the
/// dish (issue #273): `צלע בקר מבושלת בבירה`, `ברוטב בירה`.
const List<String> _heCookedInWords = <String>[
  'מבושל',
  'מבושלת',
  'מבושלים',
  'צלוי',
  'צלויה',
  'צלי',
  'רוטב',
  'ברוטב',
  'רדוקציה',
  'רדוקציית',
  'זיגוג',
  'בזיגוג',
  'מרינדה',
  'במרינדה',
  'במרינדת',
];

/// See [ketoQualifierGuardsHe] — `מיץ`: the drink words, plus lemon or
/// lime juice (`מיץ לימון`) and a dressing (issue #273).
final GuardWords _heJuiceGuard = _heGuard(const [
  'זירו',
  'דיאט',
  'ללא סוכר',
  'ללא סוכרים',
  'לימון',
  'לימונים',
  'ליים',
  ..._heDressingWords,
]);

/// See [ketoQualifierGuardsHe] — `בירה`: the drink words, plus a beer
/// cooked into the dish (issue #273).
final GuardWords _heBeerGuard = _heGuard(const [
  'זירו',
  'דיאט',
  'ללא סוכר',
  'ללא סוכרים',
  ..._heCookedInWords,
]);

/// Keto-substitute guards, Hebrew (`vocabulary_spec.md` "Guards
/// (D-V1)"). See [_heGuard] for why every entry is bidirectional here,
/// unlike [ketoQualifierGuardsEn]; `בצק` alone adds removal words on its
/// `before` side ([_heDoughGuard]).
final Map<String, GuardWords> ketoQualifierGuardsHe = <String, GuardWords>{
  'אורז': _heCauliflowerLikeGuard,
  'תירס': _heCornFedGuard,
  'נודלס': _heNoodleGuard,
  'אטריות': _heNoodleGuard,
  'פסטה': _heNoodleGuard,
  'פסטות': _heNoodleGuard,
  'פסטת': _heNoodleGuard,
  'פיצה': _hePizzaGuard,
  'ריזוטו': _heRisottoGuard,
  "צ'יפס": _heChipsGuard,
  'לחמנייה': _heBreadGuard,
  'לחמניית': _heBreadGuard,
  'לחמנית': _heBreadGuard,
  'לחם': _heBreadGuard,
  'טוסט': _heToastGuard,
  'המבורגר': _heBurgerGuard,
  'בורגר': _heBurgerGuard,
  "צ'יזבורגר": _heBurgerGuard,
  'שמרים': _heYeastGuard,
  'בצק': _heDoughGuard,

  // Drink guards (#216): זירו/דיאט/ללא סוכר rescue the drink bases.
  'קולה': _heDrinkGuard,
  'קוקה קולה': _heDrinkGuard,
  'ספרייט': _heDrinkGuard,
  'פאנטה': _heDrinkGuard,
  'פריגת': _heDrinkGuard,
  'מיץ': _heJuiceGuard,
  'מיץ תפוזים': _heGuard(_heDressingWords),
  'מיץ ענבים': _heGuard(_heDressingWords),
  'בירה': _heBeerGuard,
  'בירה שחורה': _heBeerGuard,
  'טוניק': _heDrinkGuard,
  'לימונדה': _heDrinkGuard,
  'לימונדת': _heDrinkGuard,
  'פיוז טי': _heDrinkGuard,
  'פיוזטי': _heDrinkGuard,

  // Issue #274: sushi-grade fish (`טונה באיכות סושי`) is raw fish.
  'סושי': _heGuard(const ['איכות', 'באיכות']),

  // Issue #469: sugar-free, keto or dark chocolate is not candy, and a
  // chocolate sauce is the yellow `רוטב שוקולד` modifier instead.
  'שוקולד': _heGuard(const [
    'ללא סוכר',
    'ללא סוכרים',
    'קטו',
    'קיטו',
    'מריר',
    'דל פחמימות',
    'רוטב',
    'ברוטב',
    'הרוטב',
  ]),
  // A savoury mousse is a pâté.
  'מוס': _heGuard(const [
    'כבד',
    'כבדי',
    'סלמון',
    'דגים',
    'עוף',
    'טונה',
    'אבוקדו',
    'חצילים',
  ]),

  // Issue #525. A burger in a steamed bun is a burger (yellow), and "באן
  // באן" is the bang bang sauce.
  'באן': _heGuard(const [
    'בורגר',
    'המבורגר',
    'לחמניית',
    'בלחמניית',
    'לחמנית',
    'בלחמנית',
    'באן',
  ]),
  // A crustless quiche ("קיש ללא בצק") has no pastry.
  'קיש': _heGuard(const ['ללא בצק']),
  // Lotus root is a vegetable, not the biscuit.
  'לוטוס': _heGuard(const ['שורש']),
  'בציפוי': _heKetoCoatingGuard,
  'מצופה': _heKetoCoatingGuard,
  'מצופות': _heKetoCoatingGuard,
  'מצופים': _heKetoCoatingGuard,
  // Seafood (`פירות ים`), and a plate that says it comes without fruit.
  'פירות': _heGuard(const ['ים', 'הים', 'ללא', 'בלי']),
  // "ללא סוכר", "דל סוכר", "זירו סוכר".
  'סוכר': _heGuard(const ['ללא', 'בלי', 'נטול', 'דל', 'מופחת', 'אפס', 'זירו']),
  // The chutneys the owner's rules call green.
  "צ'אטני": _heGuard(const ['נענע', 'כוסברה', 'קוקוס']),
  'סבן אפ': _heDrinkGuard,
  'פפסי': _hePepsiGuard,
  'פנטה': _heDrinkGuard,
  'נסטי': _heDrinkGuard,

  // Issue #926. Sugar-free drinks, a port cooked into a sauce,
  // seafood (`סלט פירות ים`), and a sabich on a plate.
  'אייס קפה': _heDrinkGuard,
  'אייסקפה': _heDrinkGuard,
  'תה קר': _heDrinkGuard,
  'יין פורט': _heGuard(const [..._heCookedInWords, 'הרוטב', 'הרדוקציית']),
  'רד בול': _heDrinkGuard,
  'רדבול': _heDrinkGuard,
  'סלט פירות': _heGuard(const ['ים', 'הים']),
  'פלטת פירות': _heGuard(const ['ים', 'הים']),
  'צלחת פירות': _heGuard(const ['ים', 'הים']),
  'מגש פירות': _heGuard(const ['ים', 'הים']),
  'סביח': _heGuard(const ['בצלחת', 'צלחת', 'ללא לחם', 'בלי לחם']),
};

// ---------------------------------------------------------------------------
// Keto substitutes named anywhere in the dish name (issue #273)
// ---------------------------------------------------------------------------

/// Phrases that cancel a non-keto base or carb modifier when they appear
/// **anywhere in the dish name**, not only in the two-word window of
/// [ketoQualifierGuardsEn] (issue #273): "Pizza with cauliflower crust"
/// names its substitute three words after `pizza`. A name containing
/// `keto` or `low carb` means the kitchen adapted the dish.
///
/// Only unambiguous phrases are name-wide. A bare `cauliflower` or
/// `zucchini` stays in the adjacent window alone, because "Chicken with
/// rice and roasted cauliflower" or "Pasta with zucchini" names a side
/// or a sauce, not a substitute base. Compared after normalisation, as
/// whole words; the description is never read for these.
const Map<String, List<String>> ketoSubstituteNameWordsEn =
    <String, List<String>>{
      'pizza': [
        ..._ketoNameWordsEn,
        'cauliflower crust',
        'cauliflower base',
        'almond crust',
        'almond flour',
        'fathead',
      ],
      'pasta': _konjacNameWordsEn,
      'noodle': _konjacNameWordsEn,
      'spaghetti': _konjacNameWordsEn,
      // Issue #470: a dish named "... no rice" asks for none.
      'rice': [..._ketoNameWordsEn, 'no rice', 'without rice'],
      'risotto': _ketoNameWordsEn,
      // Issue #470: a roll wrapped in cucumber (naruto) or rice paper, or
      // made with no rice, is not built on rice.
      'sushi': _ricelessRollWordsEn,
      'maki': _ricelessRollWordsEn,
      'uramaki': _ricelessRollWordsEn,
      'temaki': _ricelessRollWordsEn,
      'futomaki': _ricelessRollWordsEn,
      'hosomaki': _ricelessRollWordsEn,
      'hand roll': _ricelessRollWordsEn,
      'sushi roll': _ricelessRollWordsEn,
      'california roll': _ricelessRollWordsEn,
      'inside out roll': _ricelessRollWordsEn,
    };

/// The words that mark a sushi roll as riceless (issue #470).
const List<String> _ricelessRollWordsEn = <String>[
  'naruto',
  'no rice',
  'without rice',
  'riceless',
  'rice paper',
  'cucumber wrap',
  'cucumber wrapped',
];

/// The words that mark a whole dish name as adapted (issue #273).
const List<String> _ketoNameWordsEn = <String>['keto', 'low carb', 'lowcarb'];

/// [_ketoNameWordsEn] plus the konjac and palm substitutes, which exist
/// only as noodle and pasta replacements (issue #273).
const List<String> _konjacNameWordsEn = <String>[
  ..._ketoNameWordsEn,
  'shirataki',
  'konjac',
  'palmini',
];

/// [ketoSubstituteNameWordsEn] in Hebrew: `פיצה על בסיס כרובית`.
const Map<String, List<String>> ketoSubstituteNameWordsHe =
    <String, List<String>>{
      'פיצה': _hePizzaNameWords,
      'פיצות': _hePizzaNameWords,
      'פסטה': _heKonjacNameWords,
      'פסטות': _heKonjacNameWords,
      'פסטת': _heKonjacNameWords,
      'נודלס': _heKonjacNameWords,
      'אטריות': _heKonjacNameWords,
      // Issue #470: a dish named "... ללא אורז" asks for none.
      'אורז': [..._heKetoNameWords, 'ללא אורז', 'בלי אורז'],
      'ריזוטו': _heKetoNameWords,
      // Issue #470: see [ketoSubstituteNameWordsEn].
      'סושי': _heRicelessRollWords,
      'מאקי': _heRicelessRollWords,
      'טמאקי': _heRicelessRollWords,
      'אורמאקי': _heRicelessRollWords,
      'פוטומאקי': _heRicelessRollWords,
      'הוסומאקי': _heRicelessRollWords,
      'אינסייד אאוט': _heRicelessRollWords,
      'אינסייד אווט': _heRicelessRollWords,
      'רול': _heRicelessRollWords,
      'רולים': _heRicelessRollWords,
      'רולס': _heRicelessRollWords,
    };

/// The words that mark a sushi roll as riceless (issue #470): `נארוטו`
/// is the cucumber-wrapped roll. `מלפפון` alone is not: a cucumber maki
/// has the cucumber inside the rice.
const List<String> _heRicelessRollWords = <String>[
  'נארוטו',
  'ללא אורז',
  'בלי אורז',
  'נייר אורז',
  'עטוף במלפפון',
  'בעטיפת מלפפון',
];

/// The words that mark a whole Hebrew dish name as adapted (issue #273).
const List<String> _heKetoNameWords = <String>['קטו', 'קיטו', 'דלת פחמימות'];

/// See [ketoSubstituteNameWordsHe] — the pizza bases.
const List<String> _hePizzaNameWords = <String>[
  ..._heKetoNameWords,
  'בסיס כרובית',
  'בצק כרובית',
  'בסיס שקדים',
  'בצק שקדים',
  'קמח שקדים',
];

/// See [ketoSubstituteNameWordsHe] — the konjac noodles.
const List<String> _heKonjacNameWords = <String>[
  ..._heKetoNameWords,
  'שיראטקי',
  'קונגאק',
];

// ---------------------------------------------------------------------------
// triggerSuppresses
// ---------------------------------------------------------------------------

/// When the key trigger matches, drop these triggers' sentences too — the
/// more specific phrase wins, so `sweet potato` does not also emit the
/// bare `potato` sentence (`vocabulary_spec.md` "triggerSuppresses").
///
/// `mashed potato` and `potato mash` (variant spellings of the same
/// `mash`-cluster trigger the spec lists as one line) and `בטטות` /
/// `תפוח אדמה מתוק` (variants of the `בטטה` cluster) each get their own
/// entry here, mirroring how the spec itself gives `sweet potato` and
/// `sweet potatoes` separate entries rather than one.
///
/// `date honey → honey` is not in the spec's English table, but its
/// Hebrew mirror (`דבש תמרים → דבש`) is: leaving it out would have an
/// English "date honey" dish emit both "no date honey" and "no honey"
/// for the same word, which the Hebrew side explicitly avoids.
const Map<String, List<String>> triggerSuppresses = <String, List<String>>{
  'sweet potato': ['potato', 'potatoes'],
  'sweet potatoes': ['potato', 'potatoes'],
  'mashed potatoes': ['potato', 'potatoes', 'puree', 'mash'],
  'mash': ['potato', 'potatoes'],
  // "potato puree" matches both `puree` and `potato`; the puree sentence
  // already names the swap, so the generic potato one is noise.
  'puree': ['potato', 'potatoes'],
  'mashed potato': ['potato', 'potatoes'],
  'potato mash': ['potato', 'potatoes'],
  'date honey': ['honey'],
  'בטטה': ['תפוח אדמה', 'תפוחי אדמה'],
  'בטטות': ['תפוח אדמה', 'תפוחי אדמה'],
  'תפוח אדמה מתוק': ['תפוח אדמה', 'תפוחי אדמה'],
  'פירה תפוחי אדמה': ['פירה', 'תפוח אדמה', 'תפוחי אדמה'],
  'פירה תפו"א': ['פירה', 'תפוח אדמה', 'תפוחי אדמה'],
  "צ'יפס": ['תפוח אדמה', 'תפוחי אדמה'],
  'דבש תמרים': ['דבש'],
  // Issue #274: the sauce sentence already names the cranberries.
  'רוטב חמוציות': ['חמוציות'],
  // Issue #806: the bun sentence already swaps the fries.
  'burger': ['fries'],
  'burgers': ['fries'],
  'hamburger': ['fries'],
  'cheeseburger': ['fries'],
  'bun': ['fries'],
  'buns': ['fries'],
  'burger bun': ['fries'],
  'לחמנייה': ["צ'יפס"],
  'לחמניה': ["צ'יפס"],
  'לחמניות': ["צ'יפס"],
  'לחמניית': ["צ'יפס"],
  'לחמנית': ["צ'יפס"],
  'המבורגר': ["צ'יפס", 'קציצה', 'קציצת'],
  'בורגר': ["צ'יפס", 'קציצה', 'קציצת'],
  "צ'יזבורגר": ["צ'יפס", 'קציצה', 'קציצת'],
  // Issue #926: the dish's own sentence already names the bread or rice.
  'sabich': ['pita'],
  'poke': ['rice'],
  'סביח': ['פיתה', 'פיתות', 'לאפה'],
  'פוקה': ['אורז', 'אורז יסמין', 'אורז מלא'],
};

// ---------------------------------------------------------------------------
// Dietary rule toggles — rules-engine vocabulary (issue #56)
// ---------------------------------------------------------------------------
//
// Each toggle that Settings ("Your keto rules") offered until 2026-12-07
// adds one rule to the heuristic engine, active only while that toggle is
// on. The app no longer turns any on; the rules stay for the golden
// corpus (D25). A rule never
// turns a red dish into anything else; it turns a green dish yellow, and
// adds its sentence to a yellow one's script, whenever one of its
// triggers survives its guards. The triggers compile exactly like the
// carb vocabulary above (`classification_rules.dart`): a Latin word
// boundary for English, the unicode lookaround for Hebrew — never `\b`,
// which is ASCII-only in Dart.

/// Seed-oil triggers, English (issue #56): frying, and the industrial
/// seed oils by name. `fried` alone covers `deep fried`, `pan fried` and
/// `stir fried` once the normaliser has turned their hyphens into spaces.
/// Bare `corn`, `soy` and `sunflower` are deliberately absent: corn is
/// already a carb trigger, soy sauce is not an oil, and sunflower seeds
/// are not a cooking fat.
const List<String> seedOilTriggersEn = <String>[
  'fried',
  'deep fried',
  'canola',
  'rapeseed',
  'soybean oil',
  'soy oil',
  'sunflower oil',
  'vegetable oil',
  'corn oil',
  'cottonseed',
  'seed oil',
  'seed oils',
];

/// Seed-oil triggers, Hebrew (issue #56), mirroring [seedOilTriggersEn]:
/// the four forms of "fried", "frying" (`טיגון`, which also covers
/// `בטיגון עמוק`), and the oils by name. Bare `סויה` is absent for the
/// same reason as English `soy`: `רוטב סויה` is soy sauce.
const List<String> seedOilTriggersHe = <String>[
  'מטוגן',
  'מטוגנת',
  'מטוגנים',
  'מטוגנות',
  'טיגון',
  'קנולה',
  'שמן סויה',
  'שמן חמניות',
  'שמן צמחי',
  'שמן תירס',
  'שמן זרעים',
];

/// Dairy triggers, English (issue #56): the words the issue names —
/// cheese, cream, butter, yogurt — plus milk and the cheeses a menu names
/// without saying "cheese".
const List<String> dairyTriggersEn = <String>[
  'cheese',
  'cheeses',
  'cheesy',
  'cream',
  'creamy',
  'butter',
  'buttery',
  'buttermilk',
  'yogurt',
  'yoghurt',
  'milk',
  'feta',
  'parmesan',
  'mozzarella',
  'burrata',
  'cheddar',
  'ricotta',
  'labneh',
  'halloumi',
  'mascarpone',
  'gorgonzola',
  'brie',
  'camembert',
  'gouda',
  'creme fraiche',
  'kefir',
  'tzatziki',
  'paneer',
];

/// Dairy triggers, Hebrew (issue #56), mirroring [dairyTriggersEn]. The
/// construct forms `גבינת` and `חמאת` are their own keys ("goat cheese"
/// is `גבינת עיזים`, "garlic butter" `חמאת שום`), because the strict
/// right-hand boundary rightly refuses to match `גבינה` inside them.
/// `לבנה` (labneh) is absent: it is also the feminine "white", as in
/// `בירה לבנה`; `לאבנה` is the unambiguous spelling.
const List<String> dairyTriggersHe = <String>[
  'גבינה',
  'גבינות',
  'גבינת',
  'שמנת',
  'חמאה',
  'חמאת',
  'יוגורט',
  'חלב',
  'פטה',
  'פרמזן',
  'מוצרלה',
  'בוראטה',
  "צ'דר",
  'ריקוטה',
  'לאבנה',
  'חלומי',
  'מסקרפונה',
  'גורגונזולה',
  'קממבר',
  'גאודה',
  'רוקפור',
  'צפתית',
  'בולגרית',
  "קוטג'",
  'קרם',
  'קרמי',
  'קרמית',
  'קפיר',
  'צזיקי',
];

/// Plant words that make a dairy word something else: `coconut cream`,
/// `almond milk`, `peanut butter`, `vegan cheese`, `balsamic cream`
/// (issue #56). Same shape and window as [ketoQualifierGuardsEn].
const Map<String, GuardWords> dairyGuardsEn = <String, GuardWords>{
  'cream': (
    before: ['coconut', 'cashew', 'oat', 'soy', 'vegan', 'balsamic'],
    after: [],
  ),
  'milk': (
    before: ['coconut', 'almond', 'oat', 'soy', 'cashew', 'vegan'],
    after: [],
  ),
  'butter': (
    before: ['peanut', 'almond', 'cashew', 'nut', 'cocoa', 'vegan'],
    after: [],
  ),
  'cheese': (before: ['vegan', 'cashew'], after: []),
  'yogurt': (before: ['coconut', 'soy', 'almond', 'vegan'], after: []),
  'yoghurt': (before: ['coconut', 'soy', 'almond', 'vegan'], after: []),
};

/// See [dairyGuardsHe] — `חלב`, `יוגורט`, `שמנת`, `קרם`.
final GuardWords _hePlantMilkGuard = _heGuard(const [
  'קוקוס',
  'שקדים',
  'סויה',
  'שיבולת',
  'קשיו',
  'טבעוני',
  'טבעונית',
  'בלסמי',
  'בלסמית',
]);

/// See [dairyGuardsHe] — `חמאה`, `חמאת`.
final GuardWords _heNutButterGuard = _heGuard(const [
  'בוטנים',
  'שקדים',
  'קשיו',
  'קקאו',
  'טבעונית',
]);

/// See [dairyGuardsHe] — `גבינה`, `גבינות`, `גבינת`.
final GuardWords _heVeganCheeseGuard = _heGuard(const [
  'טבעונית',
  'טבעוניות',
  'קשיו',
]);

/// The Hebrew mirror of [dairyGuardsEn] (issue #56): `חלב קוקוס`,
/// `חמאת בוטנים`, `גבינה טבעונית`, `קרם בלסמי`. Bidirectional for the
/// reason [_heGuard] gives: a Hebrew modifier follows its noun.
final Map<String, GuardWords> dairyGuardsHe = <String, GuardWords>{
  'חלב': _hePlantMilkGuard,
  'יוגורט': _hePlantMilkGuard,
  'שמנת': _hePlantMilkGuard,
  'קרם': _hePlantMilkGuard,
  'חמאה': _heNutButterGuard,
  'חמאת': _heNutButterGuard,
  'גבינה': _heVeganCheeseGuard,
  'גבינות': _heVeganCheeseGuard,
  'גבינת': _heVeganCheeseGuard,
};

/// Plant triggers, English (issue #56): any vegetable, salad, fruit,
/// legume, herb or other plant a carnivore does not eat. Spices are
/// deliberately absent (`pepper` alone is almost always black pepper),
/// and so is `olive oil`: a cooking fat is not the plant this rule means.
const List<String> plantTriggersEn = <String>[
  'salad',
  'salads',
  'slaw',
  'coleslaw',
  'vegetable',
  'vegetables',
  'veggies',
  'greens',
  'lettuce',
  'tomato',
  'tomatoes',
  'cucumber',
  'cucumbers',
  'onion',
  'onions',
  'peppers',
  'bell pepper',
  'zucchini',
  'courgette',
  'eggplant',
  'aubergine',
  'mushroom',
  'mushrooms',
  'spinach',
  'broccoli',
  'cauliflower',
  'kale',
  'arugula',
  'cabbage',
  'avocado',
  'olives',
  'asparagus',
  'celery',
  'radish',
  'artichoke',
  'pickles',
  'beans',
  'chickpeas',
  'tahini',
  'herbs',
  'fruit',
];

/// Plant triggers, Hebrew (issue #56), mirroring [plantTriggersEn].
/// `פלפל` alone is absent for the same reason as English `pepper`
/// (`פלפל שחור` is black pepper); `פלפלים` and `פלפל קלוי` are kept.
const List<String> plantTriggersHe = <String>[
  'סלט',
  'סלטים',
  'ירק',
  'ירקות',
  'עלים',
  'חסה',
  'עגבניה',
  'עגבנייה',
  'עגבניות',
  'מלפפון',
  'מלפפונים',
  'בצל',
  'בצלים',
  'פלפלים',
  'פלפל קלוי',
  'קישוא',
  'קישואים',
  'חציל',
  'חצילים',
  'פטריה',
  'פטרייה',
  'פטריות',
  'תרד',
  'ברוקולי',
  'כרובית',
  'קייל',
  'ארוגולה',
  'רוקט',
  'כרוב',
  'אבוקדו',
  'זיתים',
  'אספרגוס',
  'סלרי',
  'צנון',
  'צנוניות',
  'ארטישוק',
  'חמוצים',
  'שעועית',
  'גרגרי חומוס',
  'טחינה',
  'עשבי תיבול',
  'פירות',
];

// ---------------------------------------------------------------------------
// Dietary rule toggles — waiter sentences and why strings (issue #56)
// ---------------------------------------------------------------------------
//
// Chosen by the dish's own language, like every other sentence the
// heuristic reads aloud (architecture.md §6.3, §12), which is why they
// live here and not in ARB.

/// The waiter sentence the seed-oil rule adds, English (issue #56).
const String seedOilFreeModificationEn =
    'Please cook it in olive oil, butter or tallow, with no canola, '
    'soybean, sunflower or other seed oil.';

/// The waiter sentence the seed-oil rule adds, Hebrew (issue #56).
const String seedOilFreeModificationHe =
    'אפשר בבקשה להכין את המנה בשמן זית, בחמאה או בשומן בקר, '
    'בלי שמן קנולה, סויה, חמניות או כל שמן זרעים אחר?';

/// The waiter sentence the dairy-free rule adds, English (issue #56).
const String dairyFreeModificationEn =
    'Please make it with no dairy: no cheese, cream, butter, milk or '
    'yogurt.';

/// The waiter sentence the dairy-free rule adds, Hebrew (issue #56).
const String dairyFreeModificationHe =
    'אפשר בבקשה להכין את המנה בלי מוצרי חלב: בלי גבינה, '
    'שמנת, חמאה, חלב או יוגורט?';

/// The waiter sentence the carnivore rule adds, English (issue #56).
const String carnivoreOnlyModificationEn =
    'Please serve only the meat, fish or eggs, with no vegetables, salad '
    'or other plants on the plate.';

/// The waiter sentence the carnivore rule adds, Hebrew (issue #56).
const String carnivoreOnlyModificationHe =
    'אפשר בבקשה להגיש רק את הבשר, הדג או הביצים, בלי ירקות, '
    'סלט או צמחים אחרים בצלחת?';

/// Shown for a dish a dietary rule alone made yellow, English (issue
/// #56). [yellowWhyEn] speaks of a carb component, which would be untrue
/// of a dairy or plant ingredient; a dish with a carb component as well
/// keeps [yellowWhyEn].
const String dietaryRuleWhyEn =
    'This dish is keto, but it breaks one of the rules you turned on in '
    'Settings. Ask for the change below.';

/// Shown for a dish a dietary rule alone made yellow, Hebrew (issue #56).
const String dietaryRuleWhyHe =
    'המנה מתאימה לקיטו, אבל לא לאחד הכללים שהפעלתם '
    'בהגדרות. בקשו את השינוי שמופיע כאן.';

// ---------------------------------------------------------------------------
// Pasted menus (architecture.md D18; issue #83)
// ---------------------------------------------------------------------------

/// The currency a menu price may carry, before or after the number: the
/// sign, `NIS`, `ILS`, the Hebrew abbreviation (`ש"ח`, `ש״ח`, `שח`, and
/// `ש”ח` with a typographic quote, as a word processor writes it, #717)
/// and the written word (`שקל`, `שקלים`, `shekel`, `shekels`, `shkalim`).
/// One source, so a paste (D18) and a website's page text (D19) read the
/// same prices (#282, #480). Matched case-insensitively wherever it is
/// used.
const String priceCurrencySource =
    r"(?:₪|NIS|ILS|ש[\x22״׳'”“]?ח|שקלים|שקל|shekels?|shkalim|sheqalim)";

/// A price a pasted line ends with, for `TextMenuSource` to strip: a
/// separator (whitespace, or a run of `-`, an en or em dash, `:`, `.`, `…`
/// or `|`, so dot leaders count), an optional `מחיר:`/`price:` label, an
/// optional opening parenthesis and leading currency, the number (`45`,
/// `45.90`, `45,90`, `32.-`), more numbers after a `/` (`48/56`), an
/// optional trailing currency ([priceCurrencySource]) and closing
/// parenthesis, and any trailing symbols ([pastedPriceTrailerSource],
/// `140 🔥`), anchored at the end of the line.
///
/// A bare trailing number counts as a price, so `Steak 300` loses its
/// `300`; that is the deliberate trade for never letting a price into the
/// text the classifier reads. The token must follow whitespace, a
/// separator or the start of the line, so a digit inside a word (`B12`)
/// is left alone. Matched case-insensitively.
///
/// A number straight after a digit and a `:` is a clock time's minutes,
/// not a price (R5): `פתוח א'-ה' 12:00-23:00` and `מוגשת עד השעה 12:00`
/// keep their `:00`.
///
/// A separator starts only where a run of whitespace or marks starts
/// (the lookbehinds), so a long run is scanned once, not once per
/// character: the pattern stays linear on a pasted line of 2 MB of
/// dashes (#268's trap, which `+` on the marks would reopen).
final RegExp pastedPriceSuffix = RegExp(
  r'(?:^|(?<!\s)\s+|(?<!\s)(?<![-–—:.…|])\s*[-–—:.…|]+\s*)'
  r'(?:(?:מחיר|price)\s*:?\s*)?(?:\(\s*)?'
  '(?:$priceCurrencySource'
  r'\s*)?(?<!\d:)\d+(?:[.,]\d{1,2})?(?:[.,]-)?(?:\s*/\s*\d+(?:[.,]\d{1,2})?)*(?:\s*'
  '$priceCurrencySource'
  r')?(?:\s*\))?(?:\s*'
  '$pastedPriceTrailerSource'
  r')*\s*$',
  caseSensitive: false,
);

/// One symbol a pasted price may be followed by (#697): an emoji or
/// pictograph, as menus copied from Instagram or WhatsApp put after a
/// price (`Steak 140 🔥`, `Salad 48 ✨`, `Soup 32 ⭐️`), with the joiner,
/// keycap and variation-selector marks emoji are built from. The pattern
/// it sits in is not a unicode one, so an emoji from the supplementary
/// planes (U+1F000 to U+1FBFF) is spelled as its two UTF-16 code units.
/// A symbol never makes a line priced on its own: it is stripped only
/// after a price.
const String pastedPriceTrailerSource =
    r'(?:[\u00A9\u00AE\u203C\u2049\u2122\u2139\u2190-\u21FF\u2300-\u23FF'
    r'\u25A0-\u27BF\u2900-\u297F\u2B00-\u2BFF\u3030\u303D\u3297\u3299'
    r'\u200D\u20E3\uFE0E\uFE0F]|[\uD83C-\uD83E][\uDC00-\uDFFF])';

/// A price a pasted line starts with (`45 Pasta`, `₪38 Omelette`,
/// `NIS 64 Burger`), for `TextMenuSource` to strip (#282): a currency and
/// a number, or a number of at least two digits with an optional currency,
/// then a separator and more text. A number followed by a unit
/// (`300 גרם`, `200 g`) is a weight, not a price, and stays; so does a
/// single digit (`2 eggs`).
final RegExp pastedPricePrefix = RegExp(
  '^(?:$priceCurrencySource'
  r'\s*\d+(?:[.,]\d{1,2})?|\d{2,}(?:[.,]\d{1,2})?(?:\s*'
  '$priceCurrencySource)?)'
  r'(?:\s*[-–—:.…|]+\s*|\s+)'
  '(?!(?:g|gr|grams?|kg|ml|cl|oz|pcs|pieces|ג|גר|גרם|יח|יחידות|מ"ל|ק"ג)'
  r'(?:\s|[.,)]|$))'
  r'(?=\S)',
  caseSensitive: false,
);

/// A price in the middle of a pasted line, with the dish's description
/// after it (R5): `המבורגר 68 כולל צ'יפס`, `שניצל 60 ₪ - מוגש עם פירה`.
/// `TextMenuSource` asks it only of a line with no price at either end,
/// and splits there only when a letter stands before it and a letter or
/// an opening bracket starts what follows. Two or three digits, after
/// whitespace, with an optional currency on either side, then a
/// separator (a run of `-`, an en or em dash, `:` or `|`, or a comma that
/// is no thousands mark: `קבב 62, עם פיתה`, #928) or whitespace.
/// A number followed by a unit ([pastedQuantityUnitSource]: `300 גרם`,
/// `12 שנה`, `30 ס"מ`) is a quantity, not a price, and stays.
final RegExp pastedInlinePrice = RegExp(
  r'(?<=\S)\s+(?:'
  '$priceCurrencySource'
  r'\s*)?\d{2,3}(?:[.,]\d{1,2})?(?![\d./]|,\d)(?:\s*'
  '$priceCurrencySource'
  r')?(?:\s*(?:[-–—:|]+|,(?!\d))\s*|\s+)'
  '(?!(?:$pastedQuantityUnitSource)'
  r'(?:\s|[.,)\x27"״׳]|$))(?=\S)',
  caseSensitive: false,
);

/// The units a number before them measures, so that the number is no
/// price ([pastedInlinePrice]): a weight, a volume, a size, a count, an
/// age, a length of time or a share.
const String pastedQuantityUnitSource =
    'g|gr|grams?|kg|ml|cl|oz|cm|inch|pcs|pieces|people|persons?|years?|yo|'
    'months?|weeks?|days?|hours?|minutes?|min|'
    'ג|גר|גרם|גרמים|יח|יחידה|יחידות|מ"ל|מ״ל|ק"ג|ק״ג|ס"מ|ס״מ|ליטר|שנה|שנים|'
    'אחוז|%|מנות|סועדים|איש|חודש|חודשים|שבוע|שבועות|יום|ימים|שעה|שעות|דקה|'
    'דקות';

/// A size's price inside a pasted line, before a `/` and the next size
/// (`Salad small 38 / large 52`): stripped after [pastedPriceSuffix]
/// takes the last one (#282). At least two digits, so `4 / 8 slices`
/// stays.
final RegExp pastedSizedPrice = RegExp(
  r'(?<!\s)\s+\d{2,}(?:[.,]\d{1,2})?(?:\s*'
  '$priceCurrencySource'
  r')?(?=\s*/)',
  caseSensitive: false,
);

/// The sender prefix of a line copied from a WhatsApp chat (#479):
/// `[12/11/2026, 14:02] Dana: ` (iOS) or `12/11/2026, 14:02 - Dana: `
/// (Android), with optional seconds, `AM`/`PM` and leading direction
/// marks. Removed, so neither the time nor the sender's name reaches a
/// dish's text.
final RegExp pastedChatPrefix = RegExp(
  r'^[\u200E\u200F]*(?:\[\d{1,4}[./-]\d{1,2}[./-]\d{1,4},?\s+\d{1,2}:\d{2}'
  r'(?::\d{2})?(?:\s*[AaPp]\.?[Mm]\.?)?\]\s*'
  r'|\d{1,4}[./-]\d{1,2}[./-]\d{1,4},?\s+\d{1,2}:\d{2}'
  r'(?::\d{2})?(?:\s*[AaPp]\.?[Mm]\.?)?\s+[-–]\s+)'
  r'[^:\[\]]{1,60}?:\s*',
);

/// The id of the category a pasted menu files the dishes before its
/// first heading under (`TextMenuSource`); each heading's own category is
/// this with `-N` appended. Its name is a placeholder the caller chooses,
/// so the menu screen heads those dishes with nothing (#622).
const String pastedCategoryId = 'pasted';

/// The most words a line may have and still be read as a section header
/// when it is followed by a blank line (`TextMenuSource`).
const int pastedHeaderMaxWords = 4;

/// The words a pasted line about how a dish is served starts with (#629):
/// `מוגש עם אורז וסלט`, `Served with fries`. Straight after a priced dish
/// such a line is that dish's description, in a paste of any shape, even
/// when it also holds a notice's words (`לא כלול בעסקית`).
const List<String> servingLineWords = <String>[
  'מוגש',
  'מוגשת',
  'מוגשים',
  'מוגשות',
  'בליווי',
  // No dish's name starts with one of these (#927).
  'עם',
  'בציפוי',
  'בתוספת',
  'ברוטב',
  'with',
  'served',
  'comes with',
  // R5: what may be asked of the dish above ([noticeLineWordsHe]).
  'ניתן להזמין',
  'ניתן להחליף',
  'אפשר להזמין',
  'אפשר להחליף',
];

/// Section names a pasted or scanned line may be, all of it, Hebrew: an
/// unpriced line that is one of these, once normalised, is a heading
/// wherever it stands, in a paste with prices or without (#612). Only
/// names no real dish was seen to carry: five plural names the #602
/// pastes (269 menus) also hold as a dish's whole name, `סלטים` among
/// them (a grill's salads course), are left out, as is every singular
/// (`סלט`, `קינוח`, `בירה`), which names a dish as often as a section.
const List<String> sectionNamesHe = <String>[
  'ראשונות',
  'מנות ראשונות',
  'מנה ראשונה',
  'עיקריות',
  'מנות עיקריות',
  'מנה עיקרית',
  'מנות פתיחה',
  'פתיחים',
  'קינוחים',
  'מנות אחרונות',
  'מרקים',
  'תוספות',
  'תוספות בצד',
  'תוספות צד',
  'שתייה',
  'שתיה',
  'שתייה קלה',
  'שתיה קלה',
  'שתייה קרה',
  'שתיה קרה',
  'משקאות',
  'משקאות חמים',
  'משקאות קרים',
  'אלכוהול',
  'בירות',
  'יינות',
  'קוקטיילים',
  'כריכים',
  "סנדוויצ'ים",
  'טוסטים',
  'פסטות',
  'פיצות',
  'המבורגרים',
  'מאפים',
  'נשנושים',
  'ספיישלים',
  'מיוחדים',
  'המיוחדים שלנו',
  'מנות ילדים',
  'ארוחות ילדים',
  'ילדים',
  'עסקיות',
  'ארוחות עסקיות',
  'ארוחות בוקר',
  'דגים',
  'דגים ופירות ים',
  'בשרים',
  'מתוקים',
  'גלידות',
];

/// [sectionNamesHe] in English (#612): `Starters` and `Mains` head a
/// paste with no prices too.
const List<String> sectionNamesEn = <String>[
  'starters',
  'appetizers',
  'first courses',
  'mains',
  'main courses',
  'main dishes',
  'desserts',
  'salads',
  'soups',
  'sides',
  'side dishes',
  'extras',
  'sauces',
  'drinks',
  'beverages',
  'soft drinks',
  'hot drinks',
  'cold drinks',
  'cocktails',
  'wines',
  'beers',
  'sandwiches',
  'burgers',
  'pizzas',
  'pastas',
  'specials',
  'snacks',
  'sweets',
  'kids',
  'kids menu',
];

/// Plural section names that are also a dish's whole name, each with the
/// singular its dishes are called by (#621): `סלטים` is a grill's salads
/// course as often as a heading, so [sectionNamesHe] leaves it out. An
/// unpriced line that is all of one of these heads a section only when
/// the next line is a dish of it, one whose words hold the singular
/// (`סלטים`, then `סלט יווני`). In the #602 pastes (269 menus) the line
/// after such a dish never does, and the line after such a heading does
/// in 474 of 606 cases (`סלטים`) and 42 of 222 (`רטבים`).
const Map<String, String> sectionNamesByDishHe = <String, String>{
  'סלטים': 'סלט',
  'רטבים': 'רוטב',
};

/// The marks a pasted or scanned heading is wrapped in (#621): `== דגים
/// ==`, `--- תוספות ---`, `*** שתייה ***`. A line that starts and ends
/// with a run of one of these, at least [headingWrapMinRun] long on each
/// side, is a heading and loses both runs.
const String headingWrapMarks = '=-–—*#_~';

/// The marks of [headingWrapMarks] one of which on each side is enough
/// (`= דגים =`, `~ קינוחים ~`): a lone dash or asterisk starts a list
/// item, and a lone `#` or `_` has rules of its own.
const String headingWrapSingleMarks = '=~';

/// How long a run of a [headingWrapMarks] mark must be on each side of a
/// wrapped heading, unless the mark is one of [headingWrapSingleMarks].
const int headingWrapMinRun = 2;

/// The words a menu's title starts or ends with (`תפריט פסח`, `Menu`,
/// `Kids menu`): an unpriced line of at most [pastedHeaderMaxWords] words
/// with no digit whose first or last word is one of these is a heading,
/// in a paste and on a scanned page (#612). It heads nothing when the
/// next heading follows it straight away, so a printed title is dropped.
const List<String> menuTitleWords = <String>['תפריט', 'menu'];

// ---------------------------------------------------------------------------
// Scanned menus (architecture.md D15; issues #82, #89)
// ---------------------------------------------------------------------------

/// The most pages one scan may hold, all sent in one request to the
/// server's scan route (D6).
///
/// The image picker's own `limit` is unreliable on Android, so the Scan
/// controller enforces this in Dart (issue #82). Komeet's backend
/// enforces the same bound as `SCAN_MAX_PAGES` (once `VISION_MAX_IMAGES`);
/// `backend/tests/test_scan_limits.py` pins the two equal, or a scan the
/// app accepts would be refused by the server.
const int maxScanPages = 6;

/// The most bytes one scanned page may hold when it is sent: 3 MiB
/// (architecture.md D35).
///
/// Chosen for hosting: six pages of 3 MiB, base64-encoded in one JSON
/// body, are 24 MiB, under the 32 MiB a Cloud Run request may carry; 4 MiB
/// would not be. A page is never refused for passing it: a photograph is
/// already about 300 KB once picked, and a PDF over it is shrunk on the
/// device (`ScanBudget`, `RewritingPdfShrinker`) before it is added. The
/// backend enforces the same bound as `SCAN_MAX_PAGE_BYTES` (once
/// `VISION_MAX_IMAGE_BYTES`), on the decoded bytes, answering 413 past it;
/// `backend/tests/test_scan_limits.py` pins the two equal.
const int maxScanPageBytes = 3 * 1024 * 1024;

/// The most pages of one PDF the server's reader reads (its
/// `MAX_PDF_PAGES`, D33): a shrunk PDF leaves the rest out.
const int scanPdfMaxPages = 30;

/// The most pages with no text layer the server's reader reads in one
/// request, with Tesseract (its `MAX_OCR_PAGES`, D33): a shrunk PDF sends
/// further such pages without their pictures.
const int scanMaxPicturePages = 6;

/// The letters a PDF page's text layer needs for the server's reader to
/// read the page from it rather than from its pixels (its
/// `MIN_TEXT_LETTERS`, D33). The shrinker counts glyphs against it.
const int scanTextPageMinLetters = 20;

/// The (long edge in pixels, JPEG quality) steps the PDF shrinker re-encodes
/// a picture page's pictures with, in order, until the PDF fits
/// [maxScanPageBytes] (D35). The first is about the 300 dpi the reader
/// renders an A5 page at; the last is still above the 1280 px a picked
/// photograph is sent at, which costs the reader nothing (D33).
const List<(int, int)> pdfPictureLadder = <(int, int)>[
  (2000, 75),
  (1600, 70),
  (1400, 60),
];

/// Pictures in a PDF smaller than this (48 KiB) are never re-encoded:
/// they cannot be what makes the file too large.
const int pdfPictureMinRecodeBytes = 48 * 1024;

/// The id of a scanned menu's category: the server's page reader (D33)
/// files the dishes before a page's first heading under it, and numbers
/// the rest `scanned-1`, `scanned-2`… It reads this, and the names and
/// prefix below, from the golden vocabulary (D25).
const String scannedCategoryId = 'scanned';

/// The name of [scannedCategoryId]'s category when the menu read is not
/// Hebrew. Like the waiter-script templates it is in the menu's
/// language, not the UI's (architecture.md §12): it heads the dishes as
/// the menu printed them, the way a platform's own category name does.
const String scannedCategoryNameEn = 'Scanned menu';

/// The name of [scannedCategoryId]'s category when any dish name read is
/// Hebrew; see [scannedCategoryNameEn].
const String scannedCategoryNameHe = 'תפריט סרוק';

/// The prefix of a scanned dish's id: the first dish read is `v1`, then
/// `v2`, …, in reading order, assigned by the server's page reader.
const String scannedDishIdPrefix = 'v';

/// The page filter value meaning "dishes whose page is unknown" on a
/// scanned menu (`MenuController.setPageFilter`; issue #300). Real pages
/// are 1-based (`Dish.page`), so 0 can never collide with one.
const int scanPageUnknown = 0;

/// The currency a scanned menu is stored with. A photograph's prices are
/// not kept (every scanned dish has price 0 and none is shown), and
/// Komeet only serves Israeli venues, so this is only ever stored.
const String scannedMenuCurrency = 'ILS';
