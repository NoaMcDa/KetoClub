/// The inputs of the golden parity corpus (architecture.md D25; issue
/// #320).
///
/// Everything here is data: the hand-picked strings, menus, payloads and
/// analyses `golden_export.dart` runs through the real Dart code to write
/// `backend/tests/fixtures/golden/*.json`, which the Python port of the
/// menu logic replays byte for byte. The vocabulary in
/// `lib/utils/constants.dart` and the checked-in fixtures under
/// `test/fixtures/` are inputs too, but they are read where they live
/// rather than copied here.
///
/// Edge-case characters are written as `\u` escapes, never as literal
/// code points, so a bidi control or a combining mark can neither change
/// how this file renders nor be lost by an editor.
library;

// The website cases glue HTML tags together on purpose: a space between
// two tags is page text the reader would see.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

/// The one clock every golden is stamped with: `fetchedAt`, `analysedAt`
/// and a pasted menu's `now` alike. Fixed, so a regenerated file differs
/// from the committed one only when behaviour changed.
final DateTime goldenNow = DateTime.utc(2026);

/// The reference every Wolt payload is mapped under.
const VenueRef goldenWoltRef = VenueRef(
  source: MenuSource.wolt,
  platformId: 'inventa',
);

/// The reference every 10bis payload is mapped under.
const VenueRef goldenTenBisRef = VenueRef(
  source: MenuSource.tenbis,
  platformId: '9001',
);

// ---------------------------------------------------------------------------
// Normaliser
// ---------------------------------------------------------------------------

/// Hand-picked normaliser inputs beyond the vocabulary itself: every
/// pipeline step's edge, and the places a Python port is most likely to
/// differ from Dart (Unicode lowercasing, `\p{L}`/`\p{N}`, no NFD).
const List<String> normaliserEdgeCases = <String>[
  '',
  '   ',
  '!!! --- ???',
  '\t\nSteak\r\n\tsalmon\t',
  'Entrecôte with potato purée',
  'Crème brûlée',
  'Jalapeño poppers',
  '\u00C6BLESKIVER \u00C6ble \u00E6ble',
  '\u00DEorramatur \u00FE',
  'Stra\u00DFe Wei\u00DFwurst \u1E9E',
  'Sm\u00F8rrebr\u00F8d \u00D8 \u00F8',
  'Caf\u00E9 \u00FF \u0178',
  '\u0130stanbul kebab \u0131',
  '\u039F\u0394\u039F\u03A3 \u03C3\u03BF\u03C5\u03B2\u03BB\u03AC\u03BA\u03B9',
  '\u216B \u00BD \u00B2 \u0663 \u06F4 \u07C1',
  '\u01C5 \u01C4 \u01C8',
  '\u{1D401}\u{1D41E}\u{1D41E}\u{1D41F} burger',
  '\uFF21\uFF42\uFF43 fullwidth',
  '\uFB01sh and chips',
  '\u212A kelvin',
  'pure\u0301e',
  '\u05E9\u05B8\u05C1\u05DC\u05D5\u05B9\u05DD',
  '\u05D1\u05BC\u05B0\u05E8\u05B5\u05D0\u05E9\u05C1\u05B4\u0596\u05D9\u05EA',
  '\u05D0\u05C0\u05D1 \u05D2\u05C3 \u05D3\u05C6\u05D4 \u05D5\u05C7',
  '\u05D7\u05E8\u05D3\u05DC\u05BE\u05D3\u05D1\u05E9',
  'חרדל-דבש',
  "צ'יפס",
  'צ\u05F3יפס',
  'צ\u2019יפס',
  'צ\u02BCיפס',
  'צ`יפס',
  'צ\u2018יפס',
  'תפו"א',
  'תפו\u05F4א',
  'תפו\u201Dא',
  'תפו\u201Cא',
  'ךםןףץ',
  'לחם שמן עוף בצל ארץ',
  '\u200Eפסטה\u200F',
  '\u202Bלקוחות יקרים\u202C',
  '\u202A\u202D\u202Epasta\u2066\u2067\u2068\u2069',
  '\u061Cפיצה\u061C',
  'steak\u200Bsalmon',
  'family\u200Dmeal',
  'Beef Burger בלחמנייה 250g',
  'פיצה pizza 4 גבינות',
  "צ'יפסfries",
  'pastaפסטה',
  '3פסטה pasta3 B12',
  'ספיישל סמאשבורגר \u{1F31F}',
  '\u{1F354}+\u{1F35F}=\u2764\uFE0F',
  '\u{1F468}\u200D\u{1F469}\u200D\u{1F467} family meal',
  'Grilled\u00A0salmon',
  '\u202Fthin\u3000ideographic',
  '\uFEFFBOM steak',
  '\u05F0\u05F1\u05F2 \uFB2A\uFB4F',
  'sugar\u2010free \u2014 sugar_free',
  '1,5 \u0664\u0665 \u00BC',
  'شاورما دجاج',
  'a   ...   b ;;; c',
  '\u0000 nul \u0007 bel',
  'UPPER lower MiXeD',
  'א',
  '\u05C7',
  '\u0591',
];

/// The quote marks the normaliser deletes, and its neighbours that it
/// does not, one per entry, between two Hebrew letters.
const List<String> normaliserQuoteMarks = <String>[
  '\u05F3',
  '\u05F4',
  "'",
  '"',
  '`',
  '\u2019',
  '\u201D',
  '\u02BC',
  '\u2018',
  '\u201C',
  '\u00B4',
  '\u2032',
  '\u2033',
];

// ---------------------------------------------------------------------------
// Rules
// ---------------------------------------------------------------------------

/// The neutral English sentence a trigger is dropped into, mirroring
/// `classification_rules_test.dart`'s own wrapper. `{t}` is the trigger.
const String englishContext = 'Grilled salmon with {t} for dinner';

/// The neutral Hebrew sentence a trigger is dropped into. `{t}` is the
/// trigger.
const String hebrewContext = 'סלמון על הגריל עם {t} להיום';

/// Three filler words: a guard word this far from its trigger sits
/// outside the two-word window and rescues nothing.
const String guardFillerEn = 'big fat juicy';

/// [guardFillerEn] in Hebrew.
const String guardFillerHe = 'גדול שמן עסיסי';

/// Hand-written `ClassificationRules.match` inputs: every case lifted
/// from `classification_rules_test.dart` and the drinks test, plus the
/// script-boundary cases a Python `\b` would read differently.
const List<String> ruleTexts = <String>[
  // Lifted from the Dart tests.
  "צ'יזבורגר אינבנטה",
  "צ'יפס בטטה",
  '!!! --- ???',
  '',
  'A bowl of kale chips',
  'A pureed soup',
  'A side of mashed potatoes',
  'Antipasti platter to share',
  'Ask about the price first',
  'Beef Burger בלחמנייה',
  'Beef burger on a brioche bun',
  'המבורגר BBQ עם hash browns',
  'Beer',
  'Beetroot salad with feta',
  'Blueberry muffin',
  'Burger',
  'Cauliflower pizza with veggies',
  'Cheese sandwiched between',
  'Chicken with cauliflower rice',
  'Chipotle mayo on the side',
  'Coca-Cola Zero',
  'Coca-Cola',
  'Danish cheese',
  'Danish meatballs in gravy',
  'Diet Sprite',
  'Diet tonic',
  'Egg muffins with spinach',
  'Entrecôte with potato purée',
  'Fish and chips',
  'Fish & chips',
  'Gin and tonic water',
  'Grilled entrecote with potato puree',
  'Grilled salmon with butter',
  'Honeydew melon slices',
  'Iced coffee with oat milk',
  'Keto cheeseburger',
  'Keto muffin',
  'Keto toast with avocado',
  'Latte',
  'Lettuce burger with bacon',
  'Pennette with olive oil',
  'Roasted spaghetti squash bowl',
  'Roasted sweet potato',
  'Sacramento tomato salad',
  'Salad with baby corn',
  'Served with cornichons',
  'Spaghetti with fries on the side',
  'Steak with danish blue',
  'Toasted almonds on top',
  'Yogurt with date honey',
  'Zucchini noodles with pesto',
  'אי אפשר להפוך את זה',
  'בירה שחורה',
  'המבורגר בלחמניית מחמצת',
  'המבורגר עטוף בחסה',
  'המבורגר קטו',
  'המבורגר',
  'הפוך',
  'יוגורט עם דבש תמרים',
  'לחם ביתי ללא חומרים משמרים',
  'לחם ענן עם חמאה',
  'סלט עם אורז כרובית',
  'סלט עם שמרים תזונתיים',
  'עוגת שמרים',
  'פיצה כרובית עם גבינה',
  'פריגת תפוזים',
  'קוקה קולה זירו',
  'שמרים גבינה',
  'דניש קינמון',
  'מאפה גבינה',
  'רוגלך שוקולד',
  'Cinnamon danish',
  'Cheese pastry',
  'Plain scone',
  // The no-prefix Hebrew triggers, bare and prefixed.
  'חלה',
  'החלה',
  'בחלה',
  'לחלה',
  'שמרים',
  'השמרים',
  'משמרים',
  'ללא חומרים משמרים',
  'הפוך',
  'ההפוך',
  'בהפוך',
  'להפוך',
  'הפוך קר',
  'ההפוך קר',
  // Prefix depth: two particles are allowed, three are not.
  'פסטה',
  'הפסטה',
  'והפסטה',
  'שהפסטה',
  'ושהפסטה',
  'ולפסטה',
  'אפסטה',
  'פסטהה',
  'פסטות',
  // Hebrew finals and quotes in triggers.
  'לחם',
  'לחמנייה',
  'מחית תפו"א',
  'מחית תפו״א',
  'פירה תפו"א',
  'תפוחי-אדמה מטוגנים',
  'תפוחי\u05BEאדמה',
  'חרדל\u05BEדבש',
  'עוף בחרדל דבש',
  'ציפס',
  'צ׳יפס',
  // Mixed scripts, glued: Dart's ASCII \b sees a boundary between a
  // Hebrew letter (or any non-ASCII letter) and a Latin one.
  "צ'יפסfries",
  "friesצ'יפס",
  'pizzaפיצה',
  'פיצהpizza',
  '\u00DFpasta',
  '\u00E9fries',
  '\u00E9 fries',
  'pasta_salad',
  'pasta2',
  '2pasta',
  'pastaé',
  '\u0131pasta',
  'pizza\u{1D41A}',
  // Case and diacritics.
  'PASTA CARBONARA',
  'Purée de pommes',
  'CRÊPE SUZETTE',
  'Soufflé au fromage',
  // Earliest base wins; two bases.
  'Pizza and pasta',
  'Pasta and pizza',
  'פסטה ופיצה',
  'Salad, then pizza, then פסטה',
  // Suppression and dedupe.
  'Sweet potatoes and potatoes',
  'Mashed potato with potato mash',
  'Potato puree, potato puree',
  'Fries, fries and more fries',
  'בטטות ותפוחי אדמה',
  'פירה תפוחי אדמה ותפוח אדמה',
  'דבש תמרים ודבש',
  'Date honey and honey',
  'Rice, rice, and cauliflower rice',
  // Guard windows.
  'Cauliflower fried rice',
  'Cauliflower and broccoli rice',
  'Keto low carb pizza',
  'Low carb pizza',
  'Carb low pizza',
  'Pizza keto',
  'Spaghetti squash',
  'Spaghetti and squash',
  'Spaghetti with squash',
  'Sprite zero sugar',
  'Zero sugar sprite',
  'Cola light',
  'Unsweetened lemonade',
  'Sugar-free tonic',
  'sugar free tonic',
  'Orange juice zero',
  'זירו קוקה קולה',
  'קוקה קולה ללא סוכר',
  'מיץ תפוזים',
  'פיצה ללא גלוטן',
  'פיצה דלת פחמימות',
  'פיצה דלת',
  'אורז כרובית',
  'כרובית אורז',
  'כרובית גדול שמן עסיסי אורז',
  // Issue #273: false reds — juice as seasoning, crispy, the name-wide
  // substitute guard, pasta's guard, מחלבה, at night, cooked-in drinks,
  // corn-fed and rice vinegar — and the cases that must stay as they were.
  'Grilled salmon, olive oil, lemon juice',
  'Green salad with orange juice dressing',
  'Fresh orange juice',
  'דג עם מיץ לימון',
  'סלט ירוק ברוטב מיץ תפוזים',
  'סלמון עם עור קריספי',
  'בייקון קריספי',
  'עוף בציפוי קריספי',
  "קריספי צ'יקן בלחמנייה רכה",
  'Crispy chicken burger',
  'Crispy chicken skin',
  "המבורגר עם צ'יפס פרמזן",
  "סלט עם פרמזן צ'יפס",
  "עוף עם צ'יפס קישואים",
  'Pizza with cauliflower crust',
  'פיצה על בסיס כרובית',
  'Keto margherita, thin pizza',
  'Chicken with rice and roasted cauliflower',
  'Zucchini pasta',
  'Shirataki pasta',
  'Pasta with zucchini',
  'פסטת קישואים',
  'פסטת פומודורו',
  'גבינה מחלבה',
  'גבינות מהחלבה של הכפר',
  'פרפה חלבה',
  'גלידת וניל וחלבה',
  'מרק חם שמוגש בלילה',
  'דג בבלילה',
  'Beer-braised short rib',
  'Short rib braised in stout',
  'צלע בקר מבושלת בבירה',
  'Port wine reduction',
  'Glass of port wine',
  'חזה ברווז ברוטב יין פורט',
  'Corn-fed chicken',
  'Baby corn stir fry',
  'עוף מוזן תירס',
  'Cucumber salad with rice vinegar dressing',
  'סלט מלפפונים ברוטב חומץ אורז',
  // Issue #274: false greens — plurals, compounds, construct forms and
  // the new vocabulary.
  'Steamed dumplings',
  'New York cheesecake',
  'Vanilla cupcakes',
  'Fish tacos',
  'Cheese blintzes',
  'Cauliflower pizzas',
  'Zucchini noodles',
  'Pizzas',
  'Grilled tartare',
  'עוגת שוקולד',
  "עוגיית שוקולד צ'יפס",
  'שווארמה בפיתות',
  'עוף בטורטיות',
  'Lentil soup',
  'מרק עדשים',
  'Turkey with cranberry sauce',
  'הודו עם רוטב חמוציות',
  'Eggs with hash browns',
  'Steak with onion rings',
  'Butter chicken with naan',
  'Lamb on flatbread',
  'Loaded nachos',
  'Salmon sushi',
  'Salmon sashimi',
  'Sushi-grade tuna tartare',
  'טונה באיכות סושי',
  'Crème brûlée',
  'Korean fried chicken',
  'Pan-fried chicken breast',
  'French toast',
  "פרנץ' טוסט",
  "Fish 'n' Chips",
  "פיש נ' צ'יפס",
  // Issue #469: desserts and sweets, and chocolate's guards.
  'טבלת שוקולד חלב וקרמל מלוח',
  'בר שוקולד דובאי',
  'וולקנו שוקולד חם',
  'שוקולד מריר 85%',
  'שוקולד ללא סוכר',
  'סטייק ברוטב שוקולד',
  'Steak with chocolate sauce',
  'Dark chocolate bar',
  'Hot chocolate',
  "פאדג' שוקולד",
  'מארז סוכריות גומי',
  'מארז טראפלס',
  'ספיישל פחזניות טופי מיסו',
  'בוואריה שנות ה80',
  'קדאיף חלבי',
  'פנקוטה וניל, מוס מנגו',
  'מוס כבד עוף',
  'Chicken liver mousse',
  'Chocolate mousse',
  'מארז גביעים',
  'ביסקיט תרד',
  'זיווה גבינות',
  'מלוואח במילוי שוקולד',
  'חלת בצל',
  "בן אנד ג'ריס פיינט וניל",
  'Panna cotta',
  'Profiteroles',
  'Gummy candy',
  'Chocolate truffles',
  'Truffle fries',
  'Pralines',
  // Issue #470: sushi rolls are rice; sashimi and naruto rolls are not.
  'מאקי סלמון',
  'טמאקי סלמון אבוקדו',
  'קליפורניה רול',
  'אינסייד אאוט טונה',
  'גרין רול ללא גלוטן',
  'רול קינמון',
  'ספרינג רול ירקות',
  'נארוטו רול סלמון',
  'רול סלמון ללא אורז',
  'סשימי סלמון',
  'Salmon temaki',
  'Spicy tuna sushi roll',
  'Naruto sushi roll',
  'Vegetable spring rolls',
  'Lobster roll',
];

/// Hand-written `ClassificationRules.carbOnlyBase` inputs, lifted from
/// `classification_rules_test.dart` and extended.
const List<String> carbOnlyNames = <String>[
  'פיתה רגילה',
  'לחמניה ללא גלוטן',
  'לחמניית מחמצת',
  "מגש צ'יפס",
  "שקית צ'יפס",
  'מנת אורז',
  'לחם הבית',
  'הפיתה הרגילה',
  'ופיתה ורגילה',
  'פירה תפוחי אדמה',
  'אורז מלא',
  'Plain pita',
  'Sourdough bun',
  'Portion of fries',
  'French fries',
  'Steamed jasmine rice',
  'Large bag of chips',
  'Sweet potato fries',
  'Fries',
  'Burger bun',
  'Buns',
  'תפו"א',
  'תפודים',
  'שווארמה בפיתה',
  'סלט טונה עם לחם',
  'Chicken salad with pita on the side',
  'Burger with fries',
  'Burger',
  'המבורגר',
  'כריך',
  'Toast',
  'Grilled sea bream',
  'Carrots',
  'Honey',
  'Vinaigrette',
  'גזר',
  'דבש',
  'Large portion',
  '',
  '   ',
  'Cauliflower rice',
  'Kale chips',
  'Pita and hummus',
  'Fries 🍟',
  'הפיתה',
  'ההפיתה',
];

/// Hand-written mention inputs beyond the dietary vocabularies, lifted
/// from `classification_rules_test.dart`.
const List<String> mentionTexts = <String>[
  'Salmon with soy sauce',
  'Salad with sunflower seeds',
  'Grilled steak with olive oil',
  'סלמון ברוטב סויה',
  'סטייק צלוי בשמן זית',
  'Chicken curry in coconut cream',
  'Chia pudding with almond milk',
  'Celery with peanut butter',
  'Tomato salad with vegan cheese',
  'Beef carpaccio with balsamic cream',
  'עוף בחלב קוקוס',
  'סלרי עם חמאת בוטנים',
  'סלט עם גבינה טבעונית',
  'קרפצ׳יו עם קרם בלסמי',
  'שייק חלבון',
  'Ribeye steak with black pepper',
  'Scrambled eggs with butter',
  'אנטריקוט עם פלפל שחור',
  'חביתה מביצים',
  'Deep-fried calamari',
  'Pan fried sea bass',
  'Stir-fried beef',
  'Coconut cream and cream',
  'Cream of coconut',
  'Almond big fat milk',
  'Milk almond',
  'חלב שקדים',
  'שקדים חלב',
  'שמנת וחמאה',
  'Green salad',
  'סלט ירקות',
  'בצלים מקורמלים',
  '',
];

/// A dish for the `matchDish` section, by its parts.
Dish ruleDish(
  String name, {
  String description = '',
  List<DishOption> options = const <DishOption>[],
}) => Dish(
  id: 'd',
  name: name,
  description: description,
  price: 10,
  options: options,
);

/// Hand-written `ClassificationRules.matchDish` inputs: every dish in
/// `classification_rules_test.dart`'s `matchDish` group, plus option-only
/// bases, removal values and carb-only names with and without a filling.
final List<Dish> ruleDishes = <Dish>[
  ruleDish('פיתה רגילה'),
  ruleDish(
    'המבורגר',
    options: const <DishOption>[
      DishOption(
        name: 'שינויים אפשריים',
        values: <String>['ללא חסה', 'ללא אלף האיים', 'ללא מלפפון חמוץ'],
      ),
    ],
  ),
  ruleDish(
    'Caesar salad',
    options: const <DishOption>[
      DishOption(name: 'Changes', values: <String>['No croutons', 'No cheese']),
    ],
  ),
  ruleDish(
    'Grilled chicken',
    options: const <DishOption>[
      DishOption(
        name: 'Choice of side',
        values: <String>['Potato purée', 'Green salad'],
      ),
    ],
  ),
  ruleDish(
    'המבורגר',
    options: const <DishOption>[
      DishOption(name: 'ארוחת נאגטס', values: <String>['נאגטס - 6 יחידות']),
    ],
  ),
  ruleDish('לאפה', description: 'שווארמה, חומוס, סלט'),
  ruleDish(
    'Pita',
    options: const <DishOption>[
      DishOption(
        name: 'Choose your filling',
        values: <String>['Chicken', 'Beef'],
      ),
    ],
  ),
  ruleDish('לחמניית מחמצת', description: 'לחמנייה מקמח מלא, אפויה'),
  ruleDish(
    'Grilled chicken',
    options: const <DishOption>[
      DishOption(
        name: 'Choice of side',
        values: <String>['Pasta', 'Green salad'],
      ),
    ],
  ),
  ruleDish(
    'חזה עוף',
    options: const <DishOption>[
      DishOption(name: 'תוספת לבחירה', values: <String>['פסטה', 'סלט ירוק']),
    ],
  ),
  ruleDish('Special of the day', description: 'Spaghetti bolognese'),
  ruleDish('Entrecôte', description: 'with potato purée'),
  // Extensions.
  ruleDish('Fries', description: 'Crispy, salted'),
  ruleDish('Fries', description: 'With cheddar and bacon'),
  ruleDish(
    'Fries',
    options: const <DishOption>[
      DishOption(name: 'Toppings', values: <String>['No cheese']),
    ],
  ),
  ruleDish(
    'Fries',
    options: const <DishOption>[
      DishOption(name: 'Toppings', values: <String>['Cheese sauce']),
    ],
  ),
  ruleDish(
    'Steak',
    options: const <DishOption>[
      DishOption(
        name: 'Side',
        values: <String>['Pizza', 'Spaghetti', 'Sweet potato'],
      ),
    ],
  ),
  ruleDish(
    'Steak',
    options: const <DishOption>[
      DishOption(name: 'Pasta upgrade', values: <String>['Yes', 'No pasta']),
    ],
  ),
  ruleDish(
    'Steak',
    options: const <DishOption>[
      DishOption(
        name: 'Side',
        values: <String>['Without fries', 'Skip the rice', 'no bun'],
      ),
    ],
  ),
  ruleDish(
    'סטייק',
    options: const <DishOption>[
      DishOption(
        name: 'תוספת',
        values: <String>['בלי צ׳יפס', 'ללא אורז', 'צ׳יפס'],
      ),
    ],
  ),
  ruleDish(
    'Salad',
    options: const <DishOption>[
      DishOption(name: 'Dressing', values: <String>['', '   ', 'Vinaigrette']),
    ],
  ),
  ruleDish('Pasta', description: 'with zucchini noodles'),
  ruleDish('Zucchini noodles', description: 'pesto, parmesan'),
  ruleDish('Burger', description: 'on a brioche bun with fries'),
  ruleDish('Lettuce burger', description: 'no bun'),
  ruleDish('Pizza'),
  ruleDish(
    'Pizza',
    description: 'Cauliflower crust',
    options: const <DishOption>[
      DishOption(name: 'Base', values: <String>['Cauliflower']),
    ],
  ),
  ruleDish("מגש צ'יפס", description: 'עם גבינה צהובה'),
  ruleDish('פיתה', description: 'טחינה'),
  ruleDish('פיתה', description: 'חמאה'),
  ruleDish('Bread basket', description: 'Butter and olives'),
  ruleDish('Bread', description: 'Freshly baked'),
  ruleDish('Grilled sea bream', description: 'Lemon, herbs'),
  ruleDish('Grilled sea bream', description: 'Fried in canola oil'),
  ruleDish('מנה ראשונה', description: 'פסטה ברוטב עגבניות'),
  ruleDish(
    'Chicken wings',
    options: const <DishOption>[
      DishOption(
        name: 'Sauce',
        values: <String>['BBQ', 'Teriyaki', 'Buffalo', 'No honey'],
      ),
    ],
  ),
  // A pizzeria's dishes as Wolt lists them (a real Domino's menu): the
  // name is a topping mix, and only the choice of dough says "pizza".
  ruleDish(
    '\u202Bבקרנה MIX משפחתית',
    description: "פרוסות חזה בקר, כדורי בייבי מוצרלה, גבינת פרמז'ן",
    options: const <DishOption>[
      DishOption(
        name: '\u202Bבחרו סוג בצק - MIX',
        values: <String>['בצק קלאסי', 'בצק קלאסי דק', 'צ׳יזי קראסט מוצרלה'],
      ),
    ],
  ),
  ruleDish(
    '\u202Bגריק MIX אישית',
    description: 'קוביות עגבניות, בצל סגול, זיתי קלמטה וגבינה בולגרית',
    options: const <DishOption>[
      DishOption(name: 'בצק - אישית', values: <String>['בצק קלאסי']),
    ],
  ),
  ruleDish('משפחתית בהרכבה', description: 'בחרו סוג בצק ותוספות'),
  ruleDish(
    'משפחתית יוונית',
    options: const <DishOption>[
      DishOption(
        name: 'בחרו סוג בצק',
        values: <String>['בצק קלאסי', '\u202Bבצק ללא גלוטן  \u{1F33E}'],
      ),
    ],
  ),
  ruleDish(
    'משפחתית יוונית',
    options: const <DishOption>[
      DishOption(
        name: 'בחרו סוג בצק',
        values: <String>['בצק קלאסי', 'בצק כרובית'],
      ),
    ],
  ),
  ruleDish(
    'משפחתית יוונית',
    options: const <DishOption>[
      DishOption(name: 'בחרו סוג בצק', values: <String>['קלאסי', 'כרובית']),
    ],
  ),
  ruleDish(
    'משפחתית יוונית',
    options: const <DishOption>[
      DishOption(
        name: 'בחרו סוג בצק',
        values: <String>['קלאסי', 'דק', 'ללא גלוטן', 'קטו'],
      ),
    ],
  ),
  ruleDish(
    'משפחתית יוונית',
    options: const <DishOption>[
      DishOption(name: 'בחרו בצק קטו', values: <String>['דק', 'עבה']),
    ],
  ),
  ruleDish(
    'סלט יווני',
    options: const <DishOption>[
      DishOption(
        name: 'תרצו משהו נוסף?',
        values: <String>['מקלות בצק', 'לחם שום'],
      ),
    ],
  ),
  ruleDish(
    'Veggie mix',
    options: const <DishOption>[
      DishOption(name: 'Choose your dough', values: <String>['Classic']),
    ],
  ),
  ruleDish(
    'Veggie mix',
    options: const <DishOption>[
      DishOption(
        name: 'Choose your dough',
        values: <String>['Classic', 'Cauliflower dough'],
      ),
    ],
  ),
  ruleDish(
    'אצבעות מוצרלה',
    description: 'אצבעות בצק וגבינה 100% מוצרלה + דיפ עגבניות ושום',
  ),
  ruleDish('קיש ללא בצק', description: 'ברוקולי, גבינות ושמנת'),
  ruleDish('קיש ברוקולי', description: 'קיש מבצק פריך, גבינות ורויאל'),
  ruleDish('פונדנט שוקולד', description: 'עוגת שוקולד חמה'),
  ruleDish('פיינט וניל - 500 מ״ל', description: 'גלידת וניל משובחת'),
  ruleDish(
    'דומינו׳ס ווינגס',
    description: 'יחידות חצאי כנפיים מעולות ברוטב לבחירה',
    options: const <DishOption>[
      DishOption(
        name: 'בחרו רטבים לכנפיים',
        values: <String>['רוטב סוויט צ׳ילי אריזונה', 'ללא רוטב'],
      ),
    ],
  ),
  // Issue #273: the name-wide substitute guard reads the name, never the
  // description.
  ruleDish('Pizza with cauliflower crust', description: 'Tomato, basil'),
  ruleDish('Keto margherita', description: 'Thin pizza, basil'),
  ruleDish('מרגריטה קטו', description: 'פיצה דקה, בזיליקום'),
  ruleDish('Margherita', description: 'Classic pizza. Cauliflower crust'),
  ruleDish('מרגריטה', description: 'פיצה קלאסית. בסיס כרובית לפי בקשה'),
  ruleDish(
    'Keto bowl',
    options: const <DishOption>[
      DishOption(name: 'Base', values: <String>['Rice', 'Greens']),
    ],
  ),
  // Issue #273: toppings leave fries the whole dish; a real filling
  // still makes a bread a carrier.
  ruleDish(
    "צ'יפס פרמז'ן כמהין",
    description: "קריספי צ'יפס מוקפץ בשמן כמהין פלפל שחור ופרמז'ן",
  ),
  ruleDish(
    'Truffle parmesan fries',
    description: 'Crispy fries, truffle oil and parmesan',
  ),
  ruleDish('Pita', description: 'Grilled chicken, garlic, parmesan'),
  ruleDish('פיתה', description: 'פלפל קלוי ושום'),
  // Issue #274: carb-only names of the new sides and breads.
  ruleDish('Hash browns'),
  ruleDish('Onion rings'),
  ruleDish('Naan'),
  ruleDish('פיתות'),
  ruleDish('טורטיות'),
  ruleDish('עוגת שוקולד'),
  // Issue #473: a pasta listed by its sauce, with the pasta only in a
  // required choice; a rescued choice is a yellow; a side choice is not
  // a choice of base.
  ruleDish(
    'רוזה',
    description: 'עגבניות ושמנת',
    options: const <DishOption>[
      DishOption(name: 'בחרו סוג פסטה', values: <String>['פנה']),
    ],
  ),
  ruleDish(
    'בולונז',
    description: 'בקר טחון שבושל ביין אדום וירקות שורש, רוטב עגבניות',
    options: const <DishOption>[
      DishOption(
        name: 'בחר סוג פסטה',
        values: <String>['רדיאטורי', 'בומבטי', 'בומבטי סלק'],
      ),
    ],
  ),
  ruleDish(
    'Bolognese',
    options: const <DishOption>[
      DishOption(name: 'Choose your pasta', values: <String>['Penne']),
    ],
  ),
  ruleDish(
    'Bolognese',
    options: const <DishOption>[
      DishOption(
        name: 'Choose your noodles',
        values: <String>['Egg noodles', 'Zucchini noodles'],
      ),
    ],
  ),
  ruleDish(
    'רוזה',
    options: const <DishOption>[
      DishOption(name: 'בחרו סוג פסטה', values: <String>['פנה', 'קישואים']),
    ],
  ),
  ruleDish(
    'שניצל',
    options: const <DishOption>[
      DishOption(name: 'תוספת לבחירה', values: <String>['פסטה', 'סלט']),
    ],
  ),
  ruleDish(
    'Steak',
    options: const <DishOption>[
      DishOption(name: 'Add pasta', values: <String>['Penne']),
    ],
  ),
  // Issue #276: a starch named alone is the dish, whatever the
  // description says; a bread with a filling and a starch with a
  // protein stay yellow.
  ruleDish('Rice', description: 'Basmati rice with herbs'),
  ruleDish('פירה', description: 'פירה עם חמאה ושמנת'),
  ruleDish('Garlic bread'),
  ruleDish('Garlic bread', description: 'Baguette with butter and garlic'),
  ruleDish('Rice bowl', description: 'Grilled chicken, vegetables'),
  ruleDish('Steak with rice'),
  ruleDish('לאפה', description: 'שווארמה, חומוס וסלט'),
  ruleDish('פיתה', description: 'שמן זית וזעתר'),
  // Issue #475: an upsell or paid-extras group is not what the dish
  // comes with; a required choice of side still is.
  ruleDish(
    'שמנת קשיו',
    options: const <DishOption>[
      DishOption(
        name: 'תוספות בתשלום',
        values: <String>['קוקוט ויניגרט פסיפלורה', 'קוקוט רוטב סובה'],
      ),
    ],
  ),
  ruleDish(
    'משפחתית עבה',
    options: const <DishOption>[
      DishOption(name: 'תרצו להוסיף שתייה?', values: <String>['קוקה קולה']),
    ],
  ),
  ruleDish(
    'Tuna melt',
    options: const <DishOption>[
      DishOption(
        name: 'A small discount',
        values: <String>['Arnold Palmer | half iced tea half lemonade'],
      ),
    ],
  ),
  ruleDish(
    'סטייק',
    options: const <DishOption>[
      DishOption(name: 'בחרו תוספת', values: <String>["צ'יפס", 'סלט']),
    ],
  ),
];

// ---------------------------------------------------------------------------
// Hand-built menus
// ---------------------------------------------------------------------------

/// A dish of a hand-built menu.
Dish menuDish(
  String id,
  String name, {
  String description = '',
  double price = 40,
  List<DishOption> options = const <DishOption>[],
  int? page,
}) => Dish(
  id: id,
  name: name,
  description: description,
  price: price,
  options: options,
  page: page,
);

/// A hand-built English bistro menu: every verdict, the dietary rules,
/// options with removal values, drinks and extras.
final Menu goldenEnglishMenu = Menu(
  venueRef: const VenueRef(source: MenuSource.wolt, platformId: 'bistro'),
  currency: 'ILS',
  fetchedAt: goldenNow,
  venueName: 'Golden Bistro',
  categories: <MenuCategory>[
    MenuCategory(
      id: 'starters',
      name: 'Starters',
      dishes: <Dish>[
        menuDish('e1', 'Caesar salad', description: 'Romaine, croutons'),
        menuDish('e2', 'Halloumi', description: 'Grilled, with honey'),
        menuDish('e3', 'Calamari', description: 'Deep-fried, aioli'),
        menuDish('e4', 'Bread basket', price: 0),
      ],
    ),
    MenuCategory(
      id: 'mains',
      name: 'Mains',
      dishes: <Dish>[
        menuDish(
          'e5',
          'Entrecôte 300g',
          description: 'Served with butter-infused potato purée',
          price: 142,
          options: const <DishOption>[
            DishOption(
              name: 'Choice of side',
              values: <String>['Potato purée', 'Green salad', 'Pasta'],
            ),
            DishOption(name: 'Changes', values: <String>['No butter']),
          ],
        ),
        menuDish('e6', 'Grilled salmon', description: 'Lemon, dill'),
        menuDish('e7', 'Spaghetti carbonara', description: 'Cream, bacon'),
        menuDish(
          'e8',
          'Beef burger',
          description: 'Brioche bun, cheddar, fries',
          options: const <DishOption>[
            DishOption(
              name: 'Changes',
              values: <String>['No onions', 'Without the bun'],
            ),
          ],
        ),
        menuDish('e9', 'Chicken curry', description: 'Coconut cream'),
        menuDish('e10', 'Steak & eggs', description: 'Black pepper'),
      ],
    ),
    MenuCategory(
      id: 'sides-sauces',
      name: 'Sauces & Sides',
      dishes: <Dish>[
        menuDish('e11', 'French fries'),
        menuDish('e12', 'BBQ sauce', price: 3),
      ],
    ),
    MenuCategory(
      id: 'drinks',
      name: 'Drinks',
      dishes: <Dish>[
        menuDish('e13', 'Coca-Cola'),
        menuDish('e14', 'Coke Zero'),
        menuDish('e15', 'Latte', description: 'Whole milk'),
        menuDish('e16', 'Espresso'),
      ],
    ),
    MenuCategory(
      id: 'notices',
      name: 'Please note',
      dishes: <Dish>[menuDish('e17', 'We close at 22:00', price: 0)],
    ),
  ],
);

/// A hand-built Hebrew menu: nikud, the maqaf, geresh and gershayim,
/// final letters, a bidi control, and prefixes glued to triggers.
final Menu goldenHebrewMenu = Menu(
  venueRef: const VenueRef(source: MenuSource.tenbis, platformId: '4242'),
  currency: 'ILS',
  fetchedAt: goldenNow,
  venueName: 'אינבנטה הזהוב',
  categories: <MenuCategory>[
    MenuCategory(
      id: 'cat_ראשונות',
      name: '\u202Bראשונות',
      dishes: <Dish>[
        menuDish('h1', 'סָלָט יְרָקוֹת', description: 'עגבניה, מלפפון, בצל'),
        menuDish('h2', 'חומוס', description: 'עם פיתה'),
        menuDish('h3', 'פיתה רגילה', price: 5),
        menuDish('h4', 'סלק צלוי', description: 'בחרדל\u05BEדבש'),
      ],
    ),
    MenuCategory(
      id: 'cat_עיקריות',
      name: 'עיקריות',
      dishes: <Dish>[
        menuDish('h5', 'שניצל', description: 'בציפוי פירורי לחם, עם צ׳יפס'),
        menuDish(
          'h6',
          'אנטריקוט',
          description: 'עם פירה תפו"א',
          options: const <DishOption>[
            DishOption(
              name: 'תוספת לבחירה',
              values: <String>['פירה', 'סלט ירוק', 'אורז'],
            ),
            DishOption(name: 'שינויים', values: <String>['ללא בצל']),
          ],
        ),
        menuDish('h7', 'המבורגר', description: 'בלחמניית מחמצת, גבינה'),
        menuDish('h8', 'המבורגר עטוף בחסה'),
        menuDish('h9', 'פסטה ברוטב שמנת'),
        menuDish('h10', 'דג מטוגן', description: 'בשמן קנולה'),
        menuDish('h11', 'סלמון', description: 'עם חמאת שום'),
      ],
    ),
    MenuCategory(
      id: 'cat_שתייה',
      name: 'שתייה',
      dishes: <Dish>[
        menuDish('h12', 'קוקה קולה'),
        menuDish('h13', 'קוקה קולה זירו'),
        menuDish('h14', 'הפוך גדול', description: 'חלב שקדים'),
      ],
    ),
    MenuCategory(
      id: 'cat_רטבים',
      name: 'רטבים',
      dishes: <Dish>[
        menuDish('h15', 'טחינה', price: 3),
        menuDish('h16', 'קטשופ', price: 0),
      ],
    ),
  ],
);

/// A hand-built mixed-script menu: Hebrew and English in one dish, a dish
/// id repeated across categories, food-and-drink headings, a notice line
/// at price zero, scanned-style pages, and astral letters.
final Menu goldenMixedMenu = Menu(
  venueRef: const VenueRef(source: MenuSource.scan, platformId: 'mixed'),
  currency: 'ILS',
  fetchedAt: goldenNow,
  categories: <MenuCategory>[
    MenuCategory(
      id: 'm-notice',
      name: 'לקוחות יקרים',
      dishes: <Dish>[menuDish('x1', 'שימו לב: המטבח נסגר ב-22:00', price: 0)],
    ),
    MenuCategory(
      id: 'm-coffee',
      name: 'קפה ומאפה',
      dishes: <Dish>[
        menuDish('x2', 'קרואסון חמאה', page: 1),
        menuDish('x3', 'הפוך קר', page: 1),
        menuDish('x4', 'Iced latte', page: 1),
        menuDish('x5', 'Cinnamon danish', page: 2),
      ],
    ),
    MenuCategory(
      id: 'm-mains',
      name: 'Mains / עיקריות',
      dishes: <Dish>[
        menuDish(
          'x6',
          'Beef Burger בלחמנייה',
          description: 'עם צ׳יפס and coleslaw',
          page: 2,
        ),
        menuDish('x7', 'פיצה pizza 4 גבינות', page: 2),
        menuDish('x8', 'Cauliflower rice bowl', description: 'אורז כרובית'),
        menuDish('x9', 'Beer-battered fish', description: 'Tartare'),
        menuDish('x10', 'עוף ברוטב יין', description: 'Rosemary'),
        menuDish('x11', 'Dear customers', price: 0),
        menuDish('x12', '\u{1D401}\u{1D41E}\u{1D41E}\u{1D41F} steak'),
        menuDish('x2', 'קרואסון חמאה', description: 'listed twice'),
        // Issue #279: the dish's own text decides the script's language.
        menuDish(
          'x16',
          'Pasta Bolognese',
          options: const <DishOption>[
            DishOption(name: 'תוספות', values: <String>['פרמזן', 'צ׳יפס']),
          ],
        ),
        // Issue #279: an English trigger in a Hebrew dish gives the
        // Hebrew counterpart's sentence.
        menuDish('x17', 'המבורגר BBQ', description: 'עם hash browns'),
      ],
    ),
    MenuCategory(
      id: 'm-beer',
      name: 'Beers & Burgers',
      dishes: <Dish>[
        menuDish('x13', 'Goldstar'),
        menuDish('x14', 'Diet coke'),
        menuDish('x15', 'Cheeseburger'),
      ],
    ),
  ],
);

/// A menu of drinks under beer, juice and soft-drink headings (issue
/// #474), cutlery, candles and cards under food headings (issue #472),
/// and a dish with an upsell group (issue #475).
final Menu goldenDrinksMenu = Menu(
  venueRef: const VenueRef(source: MenuSource.wolt, platformId: 'drinks'),
  currency: 'ILS',
  fetchedAt: goldenNow,
  categories: <MenuCategory>[
    MenuCategory(
      id: 'd-beer',
      name: 'בירות ויין',
      dishes: <Dish>[
        menuDish('d1', 'היינקן בקבוק 330 מ"ל'),
        menuDish('d2', 'פאולנר'),
        menuDish('d3', 'הרצל- שש אחוז כפרה'),
        menuDish('d4', 'יין אדום יבש'),
        menuDish('d5', 'בירה זירו'),
      ],
    ),
    MenuCategory(
      id: 'd-juice',
      name: 'מיצים טבעיים',
      dishes: <Dish>[
        menuDish('d6', 'תפוז'),
        menuDish('d7', 'לימון נענע'),
        menuDish('d8', 'מים מינרלים'),
      ],
    ),
    MenuCategory(
      id: 'd-soft',
      name: 'שתייה קלה',
      dishes: <Dish>[
        menuDish('d9', 'פיוז טי אפרסק'),
        menuDish('d10', 'טרופית'),
        menuDish('d11', 'לימונדת הבית'),
        menuDish('d12', 'מים בטעם ענבים'),
        menuDish('d13', 'Diet coke'),
      ],
    ),
    MenuCategory(
      id: 'd-en',
      name: 'Beers',
      dishes: <Dish>[
        menuDish('d14', 'Blue Moon'),
        menuDish('d15', 'Hazy IPA'),
        menuDish('d16', 'Whisky'),
      ],
    ),
    MenuCategory(
      id: 'd-mains',
      name: 'עיקריות',
      dishes: <Dish>[
        menuDish('d17', 'סטייק אנטריקוט'),
        menuDish('d18', 'סכו"ם חד"פ', price: 0),
        menuDish('d19', 'נר מספר 5'),
        menuDish('d20', 'כרטיס ברכה'),
        menuDish('d21', 'Cutlery'),
        menuDish('d22', 'קציצות בטעם של ברכה'),
        menuDish(
          'd23',
          'שמנת קשיו',
          options: const <DishOption>[
            DishOption(
              name: 'תוספות בתשלום',
              values: <String>['קוקוט רוטב סובה', 'מנת לחם (4 פרוסות)'],
            ),
          ],
        ),
      ],
    ),
    MenuCategory(
      id: 'd-notice',
      name: '\u{1F497} לתשומת לבכם \u{1F497}',
      dishes: <Dish>[menuDish('d24', 'הערה חשובה! נשים בהיריון', price: 0)],
    ),
  ],
);

/// The hand-built menus, by name.
final Map<String, Menu> goldenHandBuiltMenus = <String, Menu>{
  'english': goldenEnglishMenu,
  'hebrew': goldenHebrewMenu,
  'mixed': goldenMixedMenu,
  'drinks': goldenDrinksMenu,
};

// ---------------------------------------------------------------------------
// Menu languages (D40, issue #579)
// ---------------------------------------------------------------------------

/// A pasted menu of [categories], each a heading and its dishes as
/// `(name, description, price)`; dish ids run `l1`, `l2`, … across the
/// menu unless a dish repeats an earlier name, which reuses its id.
Menu languageMenu(
  String id,
  List<(String, List<(String, String, double)>)> categories,
) {
  final ids = <String, String>{};
  return Menu(
    venueRef: VenueRef(source: MenuSource.scan, platformId: 'language-$id'),
    currency: 'ILS',
    fetchedAt: goldenNow,
    categories: <MenuCategory>[
      for (final (index, (heading, dishes)) in categories.indexed)
        MenuCategory(
          id: 'c${index + 1}',
          name: heading,
          dishes: <Dish>[
            for (final (name, description, price) in dishes)
              menuDish(
                ids.putIfAbsent(name, () => 'l${ids.length + 1}'),
                name,
                description: description,
                price: price,
              ),
          ],
        ),
    ],
  );
}

/// Menus for `menuLanguageOf` at and around its threshold, by name.
final Map<String, Menu> goldenLanguageMenus = <String, Menu>{
  'hebrew_menu_english_names': languageMenu('hen', [
    (
      'עיקריות',
      [
        ('Caesar salad', 'חסה, פרמזן וקרוטונים', 52),
        ('Burger', 'לחמנייה, צ׳יפס', 68),
        ('Pad thai', '', 58),
        ('Sashimi', '', 64),
        ('שניצל', 'עם פירה', 62),
      ],
    ),
  ]),
  'english_majority': languageMenu('enm', [
    (
      'Mains',
      [
        ('Grilled entrecote', 'with butter and steamed broccoli', 120),
        ('Spaghetti bolognese', '', 60),
        ('Chicken schnitzel', 'with fries', 62),
        ('שקשוקה', '', 48),
        ('סלט ירוק', '', 40),
      ],
    ),
  ]),
  'tie_stays_hebrew': languageMenu('tie', [
    (
      'Menu',
      [
        ('Steak', '', 110),
        ('Fish and chips', '', 70),
        ('קבב', '', 60),
        ('חומוס', '', 30),
      ],
    ),
  ]),
  'one_over_the_tie': languageMenu('one', [
    (
      'Menu',
      [
        ('Steak', '', 110),
        ('Fish and chips', '', 70),
        ('Omelette', '', 40),
        ('קבב', '', 60),
        ('חומוס', '', 30),
      ],
    ),
  ]),
  'hebrew_bar_english_drinks': languageMenu('bar', [
    (
      'קוקטיילים',
      [('Negroni', '', 52), ('Aperol spritz', '', 48), ('Mojito', '', 46)],
    ),
    ('בירות', [('Heineken', '', 32), ('Stella Artois', '', 34)]),
    ('אוכל', [('כנפיים', 'ברוטב חריף', 48), ('צ׳יפס', '', 28)]),
  ]),
  'english_drinks_only': languageMenu('drk', [
    ('Drinks', [('Cola', '', 12), ('Lemonade', '', 14), ('Espresso', '', 10)]),
  ]),
  'latin_notice_hebrew_food': languageMenu('ntc', [
    ('Dear customers', [('Dear customers, please note', '', 0)]),
    ('עיקריות', [('אנטריקוט', '', 120), ('Steak frites', '', 98)]),
  ]),
  'no_letters': languageMenu('nol', [
    ('Menu', [('1/2', '', 20), ('№ 5 — 300', '', 30)]),
  ]),
  'cyrillic': languageMenu('cyr', [
    ('Меню', [('Борщ', 'со сметаной', 30), ('Пельмени', '', 40)]),
  ]),
  'arabic': languageMenu('arb', [
    ('أطباق رئيسية', [('سلطة يونانية', '', 42), ('سلمون مشوي', '', 78)]),
  ]),
  'cyrillic_with_latin_names': languageMenu('cyl', [
    (
      'Меню',
      [('Шницель', '', 60), ('Борщ', 'со сметаной', 44), ('Pasta', '', 62)],
    ),
  ]),
  'hebrew_tie_with_cyrillic': languageMenu('hcy', [
    ('עיקריות', [('שניצל', '', 60), ('סלט יווני', '', 42), ('Борщ', '', 30)]),
    ('Супы', [('Пельмени', '', 40)]),
  ]),
  'accented_latin': languageMenu('acc', [
    (
      'Desserts',
      [
        ('Crème brûlée', '', 38),
        ('Jalapeño poppers', '', 34),
        ('עוגת גבינה', '', 36),
      ],
    ),
  ]),
  'hebrew_with_an_english_word': languageMenu('bbq', [
    (
      'Mains',
      [('המבורגר BBQ', '', 68), ('Ribs', 'צלעות בגריל', 98), ('Wings', '', 48)],
    ),
  ]),
  'drink_listed_first_counts_once': languageMenu('dup', [
    ('Drinks', [('Iced tea', '', 14)]),
    (
      'Mains',
      [('Iced tea', '', 14), ('Chicken wrap', '', 48), ('טוסט', '', 36)],
    ),
  ]),
  'empty': languageMenu('emp', const []),
  // #725: a menu printed in Hebrew and then in English is Hebrew by its
  // Hebrew part, and its English dishes, drinks too, are withheld.
  'bilingual_hebrew_then_english': languageMenu('bil', [
    (
      'ראשונות',
      [('סלט עגבניות', 'בצל סגול ושמן זית', 38), ('חציל קלוי', 'טחינה', 42)],
    ),
    (
      'עיקריות',
      [
        ('אנטריקוט', '300 גרם', 128),
        ('Caesar', 'חסה ופרמזן', 52),
        ('שניצל', 'עם צ׳יפס', 62),
      ],
    ),
    ('שתייה', [('לימונדה', '', 14)]),
    (
      'Starters',
      [
        ('Tomato salad', 'red onion, olive oil', 38),
        ('Roasted eggplant', 'tahini', 42),
      ],
    ),
    (
      'Mains',
      [
        ('Entrecote', '300 g', 128),
        ('Caesar salad', 'lettuce, parmesan', 52),
        ('Schnitzel', 'with fries', 62),
        ('Fish of the day', '', 98),
      ],
    ),
    ('Drinks', [('Lemonade', '', 14)]),
  ]),
  'hebrew_part_at_the_share': languageMenu('hps', [
    (
      'Menu',
      [
        ('סטייק', '', 110),
        ('שניצל', '', 62),
        ('סלמון', '', 88),
        ('חומוס', '', 30),
        ('Steak', '', 110),
        ('Schnitzel', '', 62),
        ('Salmon', '', 88),
        ('Hummus', '', 30),
        ('Burger', '', 68),
        ('Omelette', '', 40),
      ],
    ),
  ]),
  'hebrew_part_just_below': languageMenu('hpb', [
    (
      'Menu',
      [
        ('סטייק', '', 110),
        ('שניצל', '', 62),
        ('סלמון', '', 88),
        ('Steak', '', 110),
        ('Schnitzel', '', 62),
        ('Salmon', '', 88),
        ('Burger', '', 68),
        ('Omelette', '', 40),
      ],
    ),
  ]),
  'hebrew_part_beside_cyrillic': languageMenu('hpc', [
    ('עיקריות', [('שניצל', '', 60), ('סלט יווני', '', 42), ('מרק', '', 30)]),
    (
      'Горячее',
      [
        ('Шницель', '', 60),
        ('Салат', '', 42),
        ('Суп', '', 30),
        ('Борщ', '', 34),
      ],
    ),
  ]),
};

// ---------------------------------------------------------------------------
// Dish kinds
// ---------------------------------------------------------------------------

/// Category headings for `categoryKindOf`, lifted from
/// `dish_kind_test.dart` and extended.
const List<String> dishKindHeadings = <String>[
  'הודעות חשובות \u{1F49A}',
  '\u{1F497} לתשומת לבכם \u{1F497}',
  'מספר סועדים',
  'נרות יום הולדת',
  'ברכה להזמנה \u{1F48C}',
  'Notices',
  '\u202Bלקוחות יקרים',
  'ספיישל סמאשבורגר \u{1F31F}',
  '\u202Bהדילים של אינבנטה  \u{1F354} +  \u{1F35F} + \u{1F964}',
  '\u202Bהמבורגר שף \u{1F354}',
  'ארוחות של אינבנטה \u{1F354} + \u{1F35F}',
  'סנדוויצ׳ים',
  'נשנושים',
  'רטבים',
  'בירות',
  'שתייה',
  'Steaks',
  "Chef's Specials",
  'סלטים',
  'Coming Soon',
  'Drinks',
  'Hot Drinks',
  'Beers & Wines',
  'Cocktails',
  'Sauces',
  'Add-ons',
  'Cutlery',
  'Dear customers',
  'Mains',
  'Sides',
  'Desserts',
  '',
  'תוספות',
  'תוספות ורטבים',
  'Sauces & Sides',
  'סלטים ורטבים',
  'קפה ומאפה',
  'Coffee & Pastries',
  'Beers & Burgers',
  '\u202Bדיפים ורטבים \u{1F36F}',
  'דיפים',
  'נשנושים ודיפים',
  'משקאות קלים',
  'שתייה חמה וקרה',
  'רטבים ומטבלים',
  'ברים',
  'לקוחות יקרים - משלוח',
  'Please note: delivery',
  'סכו"ם',
  'דמי משלוח',
  'Gift cards',
  'BAR',
  'Wine bar',
  'Barbecue',
  'השתייה',
  'ושתייה',
];

/// Dish names read under a food heading by `dishKindOf`, lifted from
/// `dish_kind_test.dart` and extended. Each becomes one dish of the
/// dish-kind menu, at a price of 40.
const List<String> dishKindNames = <String>[
  'Coca-Cola Zero',
  'Espresso',
  'Iced Latte',
  'Fresh orange juice',
  'Sparkling water',
  'Beer',
  'מים מינרלים',
  'קולה',
  'הפוך',
  'תה קר',
  'יין אדום',
  'בירה מהחבית',
  'Entrecote steak',
  'Beer-battered fish',
  'Wine-braised short rib',
  'Coffee-rubbed brisket',
  'Rum glazed pineapple',
  'Chicken in cola sauce',
  'עוף ברוטב יין',
  'דג בבלילת בירה',
  'בשר מעושן בוויסקי',
  'Important burger',
  'Halloumi salad',
  'הקולה',
  'בקפה',
  'Goldstar',
  'Tiramisu',
  // Issue #472: non-edible lines named as such, and food that only
  // sounds like one.
  'סכו"ם חד"פ \u{1F374}',
  'סכו״ם | צ׳ופסטיקס',
  'מזלג חד"פ',
  "סט צ'ופסטיקס ומפית",
  'נר מספר 5',
  'נר HAPPY BIRTHDAY',
  'כרטיס ברכה Nola',
  'Cutlery',
  'Birthday candles',
  'Candlelight dinner for two',
  'קציצות בטעם של ברכה',
  'פיוז טי אפרסק',
];

/// Notice-like dish names read at a price of zero and of forty.
const List<String> dishKindNoticeNames = <String>[
  'Dear customers, we close at 22:00',
  'שימו לב: המטבח נסגר ב-22:00',
  'Coming soon',
  'חשוב',
  'Allergen information: ask your waiter',
  'מידע לאלרגנים! \u{1F499}',
  'הערה חשובה! נשים בהיריון',
  'Notices',
  'אלרגנים',
  // Issue #613: lines about the whole menu, and a guard the strict
  // prefix keeps a dish.
  'המחירים כוללים מע"מ',
  'כל המנות מוגשות עם סלט טרי ופיתה',
  'Prices include VAT',
  'All dishes are served with bread',
  'Service charge 10%',
  'ארוחה במחירים מיוחדים',
  // Issue #620: a service charge, booking, kashrut, allergies and a
  // marking legend, and the dishes the phrases must leave alone.
  'שירות 12% לא כלול',
  'יש להזמין מראש לקבוצות מעל 8 סועדים',
  'המסעדה אינה כשרה',
  'אין מנות ללא גלוטן',
  'מנות צמחוניות מסומנות בעלה ירוק',
  'מינימום הזמנה 350 ש"ח',
  'Tips not included',
  'Reservations for groups of eight or more',
  'Vegan dishes are marked with a leaf',
  'פיתות מיני (בהזמנה מראש)',
  'פסטה ללא גלוטן',
  'עוגת גבינה כשרה לפסח',
  'ארוחה עסקית (לא כולל שתייה)',
  // QA round 5: hours, an address and what may be asked of a dish, and
  // the dishes beside them.
  "פתוח א'-ה' 12:00-23:00",
  'רחוב הרצל 12, תל אביב',
  '12 Herzl Street',
  'Sun-Thu 12:00-23:00',
  'ניתן להחליף בטונה בתוספת',
  'כריך פתוח',
  'עסקית צהריים 12:00-17:00',
  'Sun-dried tomato salad',
];

// ---------------------------------------------------------------------------
// Pasted menus
// ---------------------------------------------------------------------------

/// Every price spelling `text_menu_source_test.dart` strips, one per line.
const String _pastedPrices =
    'Grilled salmon 45\nGrilled salmon 45 ₪\nGrilled salmon 45₪\n'
    'Grilled salmon ₪45\nGrilled salmon - 45\n'
    'Grilled salmon – 45.90 NIS\nGrilled salmon 45,50 ILS\n'
    'Grilled salmon 45 nis\nסלמון על הגריל 68 ₪';

/// A dish whose description wraps over three lines.
const String _pastedWrapped =
    'Grilled salmon\nwith lemon and herbs\n- served with greens\n'
    '(gluten free)\nCaesar salad';

/// Every price shape #282 lists, one per line.
const String _pastedPriceShapes =
    '45 Pasta\n₪38 Omelette\nNIS 64 Burger\nSteak (128)\nSoup 32.-\n'
    'Wings 48/56\nSalad small 38 / large 52\nGreek salad ........ 48\n'
    'Caesar salad | 52\nTuna 67 shkalim\nCod מחיר: 89';

/// Symbol, emoji and numbered bullets (#282).
const String _pastedBullets =
    '\u{1F538} סלט יווני 48\n▪\u{FE0F} Burger 64\n• Soup 30\n'
    '1. Caesar salad 48\n2) Pasta 52';

/// A Hebrew paste whose descriptions sit under priced dishes (#479).
const String _pastedDescriptions =
    'סלט יווני 48\nעגבניות, מלפפון, בצל ופטה\n\nהמבורגר 68\n'
    'לחמניית בריוש, צ׳יפס בצד\n\nפסטה ברוטב עגבניות 52\n'
    'פנה, רוטב עגבניות, בזיליקום';

/// WhatsApp bold and italic headings, and a bold dish name (#479).
const String _pastedEmphasis =
    '*סלטים*\nסלט יווני 48\nסלט קיסר 52\n_עיקריות_\nסטייק 120\n'
    '*Burger* 64';

/// Lines copied from a WhatsApp chat, iOS and Android (#479).
const String _pastedChat =
    '[12/11/2026, 14:02] Dana: Caesar salad 48\n'
    '[12/11/2026, 14:03:09 PM] Dana: Steak 98\n'
    '‎12.11.26, 14:04 - Dana Cohen: Soup 32';

/// Markdown bold and HTML tags in a paste (#600), with the case-folding
/// and line-separator edges of the script-and-style rule.
const String _pastedMarkup =
    '**Bold steak** with <b>fries</b> ₪68\n'
    '<script>alert(1)</script> chicken wings\n'
    '**סלטים**\nסלט יווני <i>48</i>\n__Mains__\nSteak<br/>98\n'
    '<SCRIPT type="x">a b</Script > Soup 28\n'
    '<ſcript>x</script> Tuna <5g carbs 40\n'
    '<span class="dish">Salmon</span>  &  <em>rice</em> 75';

/// `TextMenuSource.parse` inputs, lifted from `text_menu_source_test.dart`
/// and extended with the regex edges a Python port could read
/// differently (`\d`, `\s`, line breaks, `\p{Ll}`).
const List<String> pastedTexts = <String>[
  'Grilled salmon\nCaesar salad\nPasta carbonara',
  'A one\nB two\nC three',
  '  Steak \r\n  Salmon\r  Tuna  ',
  _pastedPrices,
  'Vitamin B12 shake\nPizza 4 formaggi\nSteak',
  'Steak\n45 ₪\nSalmon',
  'Steak 89\nwith fries 12 ₪\nSalmon 75 NIS',
  'Starters:\nHummus\nSoup\nMains:\nSteak',
  'Grilled salmon with lemon butter sauce\n\nSteak\nTuna',
  'Combo 2 for 1\n\nSteak\nTuna',
  'Starters\n\nHummus\nSoup\n\nMains\n\nSteak',
  'Steak\nSalmon\n\nDessert\n\n',
  'Steak\n\nSalmon\n\nTuna',
  'Empty:\nMains:\nSteak',
  'A:\nSteak\nB:\nSalmon',
  _pastedWrapped,
  'סלמון על הגריל\n- עם ירקות\nסלט קיסר',
  'Steak\nSalmon\n\nwith rice',
  'Mains:\nwith rice',
  'Steak\n(200g)\n\nSalmon\nTuna',
  '',
  '   ',
  '\n\n\n',
  '45 ₪\n12',
  ':\n:',
  'Starters:\nMains:',
  'Starters:\nHummus\nwith tahini\nMains:\nSteak',
  'ראשונות:\nחומוס 32 ₪\nמרק היום\n\nעיקריות:\nסטייק 120',
  // The shekel written with a typographic quote (#717).
  'חומוס 32 ש”ח\nסלט 28 ש“ח\nשניצל 30/24 ש”ח',
  // Regex edges.
  'Steak \u0664\u0665\nSalmon \u0663\u0662',
  'Steak\u00A045\nSalmon\u202F45',
  'Steak 45.905\nSalmon 45.9\nTuna 45,\nCod 45.',
  'Steak\u2028Salmon\nTuna\u0085Cod',
  'Steak\n\u00E9lan vital\n\u00C9clair\nζωή\nSalmon',
  'Steak\nקינוח\nSalmon',
  'Steak 45 NiS\nSalmon 45ils\nTuna ₪ 45 ₪',
  'Short head\n\nOne two three four five\n\nSteak\nSalmon',
  'Head one two three\n\nSteak\nSalmon\n\nHead two\n\nTuna',
  'Steak:  \nSalmon : \n : Tuna',
  '--- \n- Steak\nSalmon\n--- extra',
  '\uFEFFSteak\n\u200BSalmon',
  'Steak\t\t45\nSalmon\t-\t45',
  // Bullets and price shapes (#282).
  '- Caesar salad 48\n- Greek salad 42\n- Steak frites 98',
  'caesar salad\ngreek salad\nsteak',
  'סלט יווני 48 ש"ח\nסטייק 98 ש״ח\nשניצל 52 שח\nפסטה 44 שקלים',
  _pastedPriceShapes,
  _pastedBullets,
  '300 גרם אנטריקוט 120\n200 g steak\n2 eggs omelette',
  // Descriptions, headings and chat copies (#479).
  _pastedDescriptions,
  'Burger 64\nWith brioche bun and fries\nSteak 98\nSalad 42',
  'ראשונות\nחומוס 32\nמרק 28\n\nמנות עיקריות\nסטייק 120\nשניצל 68',
  'STARTERS\nHummus 32\nSoup 28\nMAINS\nSteak 120\nSchnitzel 68',
  _pastedEmphasis,
  _pastedChat,
  // Headings in every form (#612): a Markdown heading, section names and
  // a title with no prices, emoji and bidi marks before a heading, and
  // an emoji list whose unpriced item stays a dish.
  _pastedMarkdownHeadings,
  _pastedUnpricedEnglishSections,
  _pastedUnpricedHebrewSections,
  '🥗 סלטים\nסלט יווני 42\nסלט קיסר 48\n🍖 מהגריל\nאנטריקוט 120\nפרגית 78',
  _pastedSymbolList,
  _pastedEmojiDishes,
  'Hummus 32\nMarket fish\nSteak 120\nSoup 28',
  'Burger 64\n- Fries 12\n• Soup\n1. Salad 40\nDrinks\nCola 12',
  // Markup (#600).
  _pastedMarkup,
  // Headings between priced dishes (#576).
  'מנות ראשונות\nחומוס עם פיתה 32\nסלט ירוק 28\nעיקריות\nשניצל 58',
  _pastedTitleCaseHeadings,
  _pastedHebrewSections,
  _pastedHeadingAfterDescription,
  'חומוס 32\nעם פיתה\nסלט 28\nעגבניות ומלפפון\nשניצל 58\nעם צ׳יפס',
  _pastedNotHeadings,
  _pastedWrappedDescriptions,
  'Hummus 32\nSoup 28\nMains\n\nSteak 120\nmains\nFish 90\n*Salads*\nTuna 40',
  // A notice line wherever it stands (#620), headings wrapped in marks
  // and a plural section name before its dishes (#621).
  _pastedNoticeBetweenDishes,
  'מחירים כוללים מע"מ\nסלמון בגריל 78\nסלט יווני 42\nשניצל 60',
  'סלמון בגריל 78\nסלט יווני 42\n\nמחירים כוללים מע"מ\n\nשניצל 60',
  _pastedNoticeWordings,
  _pastedNoticesAndHeadings,
  'מחירים כוללים מע"מ',
  _pastedWrappedHeadings,
  _pastedWrappedNotHeadings,
  _pastedPluralSection,
  _pastedPluralDish,
  // A priced dish that carries a notice, and a serving sentence (#629).
  _pastedRound4Case1,
  'סלמון בגריל 78\nמוגש עם אורז וסלט. לא כלול בעסקית',
  'מינימום הזמנה 350 ש"ח\nסטייק 120\nקבב 68',
  // A priced dash line, two columns, direction marks, decorated headings
  // and nothing but notices (#630).
  '~~~ דגים ~~~\nסלמון בגריל 78\n- סלט ירוק 30\n* סלט קיסר 44',
  _pastedRound4Case2,
  'סלט יווני 42\u200E\n\u202Bשניצל 60\u202C\n\u2067קבב 68\u2069',
  _pastedRound4Case3,
  'מחירים כוללים מע"מ\nשירות לא כלול\nהמסעדה אינה כשרה',
  'cool melon 23\nmelon, pineapple\ncool lemon berry 23\n(lemon, mint) 5',
  // Phone, chef, greeting and social lines (#631).
  _pastedRound4Case4,
  // Hours and an address, a price in a line's middle, a dashed serving
  // line and what may be asked of a dish (QA round 5).
  _pastedRound5Venue,
  _pastedRound5Inline,
  _pastedRound5DashServing,
  _pastedRound5AskOfDish,
  // One word is not a menu (#580); a priced one, or two words, is.
  'hello',
  'https://example.com',
  '  www.cafe.co.il  \n\n',
  'שקשוקה',
  '- Steak',
  'Steak 89',
  'Grilled salmon',
  // A priced line is never a header (#696).
  'Omelette with salad 60\n\nShakshuka with bread\nGrilled entrecote 150',
  'חביתה עם סלט 60\n\nשקשוקה עם לחם\nאנטריקוט 150',
  // Symbols after a price (#697), and an emoji that follows none.
  _pastedTrailingSymbols,
  'Spicy wings \u{1F525}\nSalmon',
];

/// Two notice lines between priced dishes (#620; the QA round's paste):
/// neither joins the dish above, and the last dish stays in its section.
const String _pastedNoticeBetweenDishes =
    'סלמון בגריל 78\nסלט יווני 42\nמחירים כוללים מע"מ\n'
    'המסעדה אינה כשרה\nשניצל 60';

/// The notice wordings of #620 between priced dishes, with an asterisk
/// and a bold one, and a wrapped line that still joins the dish above the
/// notice's neighbour.
const String _pastedNoticeWordings =
    'סטייק 120\nשירות 12% לא כלול\n* מנות צמחוניות מסומנות בעלה ירוק\n'
    'יש להזמין מראש לקבוצות מעל 8 סועדים\nשניצל 60\nאין מנות ללא גלוטן\n'
    'דג 90\n(עם לימון)\n*המחירים כוללים מע"מ*\nמרק 30\n'
    'Soup 28\nTips not included\nSalad 30';

/// Notice lines beside headings (#620): a notice between a heading and
/// its first priced dish leaves the heading a heading, a notice ends a
/// section without starting one, and a line that ends in a colon still
/// heads what follows.
const String _pastedNoticesAndHeadings =
    'מהגריל\nכל המנות מוגשות עם צ׳יפס\nסטייק 120\nקבב 68\n'
    'מחירים כוללים מע"מ\nקינוחים\nעוגה 38\nשימו לב:\nהמטבח נסגר ב-22:00';

/// Headings wrapped in runs of one mark, and a Markdown heading with a
/// closing run (#621; the QA round's paste).
const String _pastedWrappedHeadings =
    '== דגים ==\nדג סלמון בתנור\nפילה דג מוסר\n--- תוספות ---\nאורז לבן\n'
    '*** שתייה ***\nמים מינרלים\n~ קינוחים ~\nמוס שוקולד\n'
    '### סלטים ###\nסלט ירוק\n# Mains #\nSteak\n__ Sides __\nFries\n'
    '—— Drinks ——\nCola\n= Soups =\nMinestrone';

/// Hours, an address and a serving time among dishes (QA round 5).
const String _pastedRound5Venue =
    "ברוכים הבאים למסעדת הגפן\nרחוב הרצל 12, תל אביב\nפתוח א'-ה' 12:00-23:00\n"
    'סטייק אנטריקוט על הגריל 130\nשקשוקה 52\nמוגשת עד השעה 12:00\n'
    "פתוח מ-12:00 עד 23:00\nרח' דיזנגוף 50\n"
    "א'-ה' 12:00-23:00, ו' 09:00-15:00\nשעות פתיחה: א'-ה' 12:00-23:00\n"
    'Sun-Thu 12:00-23:00\n12 Herzl Street\nעסקית צהריים 12:00-17:00 79';

/// Words after a price in a line's middle, and quantities that stay
/// (QA round 5).
const String _pastedRound5Inline =
    "סלט יווני 42  ש\"ח\nהמבורגר 68  כולל צ'יפס\n"
    'שניצל 60 ₪ - מוגש עם פירה\nקבב 58 (עם טחינה)\n'
    'אנטריקוט 300 גרם על הגריל\nויסקי 12 שנה\nפיצה 30 ס"מ משפחתית\n'
    'Burger 64 with fries\nDish number 999 x';

/// Serving lines bulleted like the dishes above them (QA round 5).
const String _pastedRound5DashServing =
    '- סלמון בגריל 78\n- מוגש עם אורז ולימון\n- סלט ירוק 30\n'
    '* סלט קיסר 44\n* מוגש עם קרוטונים';

/// What may be asked of a dish, under it and on its own (QA round 5).
const String _pastedRound5AskOfDish =
    'טוסט 48\nניתן להחליף בטונה בתוספת\nסלט 42\n'
    'ניתן להזמין את המנה כצמחונית';

/// A QA round 4 paste (#629, #630, #631).
const String _pastedRound4Case1 =
    'כתף טלה בתנור - יש להזמין מראש 320\n'
    'מגש פירות ים לזוג, בתיאום מראש 290\nסלמון בגריל 78\n'
    'עסקית צהריים 79\nכוללת מנה ראשונה ועיקרית, שתייה לא כלולה\n'
    'המבורגר 68\nתוספת צ׳יפס אינה כלולה במחיר\n'
    'עוגת יום הולדת (יש להזמין מראש) 180';

/// A QA round 4 paste (#629, #630, #631).
const String _pastedRound4Case2 =
    'סלמון בגריל 78    סלט יווני 42\nשניצל 60\tסטייק אנטרקוט 120\n'
    'פיצה 4 גבינות  58\nסטייק 300 גרם  120';

/// A QA round 4 paste (#629, #630, #631).
const String _pastedRound4Case3 =
    '★ בשרים ★\nאנטרקוט 130\n_סלטים_\nסלט יווני 42\n-= ילדים =-\n'
    'שניצלונים 45\nמרקים ==\nמרק עוף 34\nסלטים (טבעוני):\nסלט ירוק 30';

/// A QA round 4 paste (#629, #630, #631).
const String _pastedRound4Case4 =
    'סטייק אנטריקוט על הגריל 120\nברוכים הבאים למסעדת הגפן\n'
    'טלפון להזמנות 03-5551234\nשף המסעדה: דני כהן\n'
    'עקבו אחרינו באינסטגרם\n052-123-4567\nסלט השף 48\nWelcome drink 20';

/// Lines the wrapped-heading rule leaves alone (#621): list items, a
/// lone dash on each side, two bold words, a priced wrapped line, the
/// mark inside the name and a rule of marks.
const String _pastedWrappedNotHeadings =
    '- Steak\n* Salmon\n- Soup -\n**Hot** wings **new**\n== Burger 64 ==\n'
    '-- Fish - fresh --\n==========\n-- Tuna';

/// A bare plural section name before its dishes heads them, with prices
/// in the paste and without (#621; the QA round's paste).
const String _pastedPluralSection =
    'סלטים\nסלט יווני\nסלט קפרזה\nמנות ראשונות\nחומוס\nרטבים\n'
    'רוטב שום\nקינוחים\nעוגת שוקולד';

/// The same names as dishes (#621): among a grill's sides, with a price
/// of their own, and as the last line.
const String _pastedPluralDish =
    'תוספות\nצ׳יפס\nסלטים\nחומוס\nסלטים 25\nסלט יווני 42\nרטבים';

/// A title-case English paste whose second heading follows a priced dish
/// (#576; the QA round's paste).
const String _pastedTitleCaseHeadings =
    'Starters\nGreek salad - tomatoes, cucumber, feta, olives 38\n'
    'Hummus with pita 32\nMains\n'
    'Grilled entrecote with butter and steamed broccoli 98\n'
    'Spaghetti bolognese 62\nChicken schnitzel with fries 64\n'
    'Salmon fillet with mashed potatoes 89';

/// A Hebrew menu of four sections, listed bare (#576).
const String _pastedHebrewSections =
    'סלטים\nסלט יווני 48\nסלט קיסר 52\nעיקריות\nסטייק 120\nשניצל 68\n'
    'קינוחים\nעוגת שוקולד 38\nשתייה קלה\nקולה 12';

/// A heading on the line after a dish's description (#576).
const String _pastedHeadingAfterDescription =
    'סלטים\nסלט יווני 48\nעגבניות, מלפפון ופטה\nסלט קיסר 52\n'
    'חסה, פרמזן וקרוטונים\nעיקריות\nסטייק 120\nאנטריקוט 300 גרם';

/// Descriptions that each end on a short wrapped line right before the
/// next priced dish: the wrapped ends stay descriptions (#576).
const String _pastedWrappedDescriptions =
    'סלט ירוק 42\nעגבניות, מלפפון, בצל סגול\nושמן זית\n'
    'דג על הגריל 88\nלימון, עשבים שום קונפי\nופלפל\n'
    'מרק 30\nירקות העונה ולחם';

/// Markdown heading lines, one of each level, beside a priced one and a
/// hashtag, which stay dishes (#612).
const String _pastedMarkdownHeadings =
    '**סלמון בגריל** 78\n# ראשונות\n- פסטה קרבונרה 64\n## Mains\nSteak 98\n'
    '# Fries 20\n#1 Burger';

/// An English paste with no prices whose sections and title head their
/// dishes (#612).
const String _pastedUnpricedEnglishSections =
    'Starters\nGrilled salmon\nCaesar salad, no croutons\nMains\nSteak\n'
    'Lunch menu\nFries';

/// A Hebrew paste with no prices: a title, section names behind a bidi
/// mark and emoji, and section words inside a dish, in the singular and
/// in a list, which stay dishes (#612).
const String _pastedUnpricedHebrewSections =
    'תפריט פסח\nמנות ראשונות\nחומוס\n\u202Bשתייה קלה\nקולה\n'
    '🍰 קינוחים 🍰\nעוגת גבינה\nסלט מנות ראשונות\nקינוח\n- עיקריות';

/// A list bulleted with symbols and numbers: its unpriced item is a dish
/// (#612).
const String _pastedSymbolList =
    '🔸 סלט יווני 42\n🔸 חומוס\n🔸 סטייק 120\n• פרגית 78\n• Soup\n'
    '1. Caesar salad 48';

/// A paste whose dishes start with emoji: an unpriced one stays a dish,
/// and an asterisk note is never a heading (#612).
const String _pastedEmojiDishes =
    'סלט יווני 42\n🌱 סלט טבעוני 46\n🌱 מארז טבעוני\nסטייק 120\n'
    '🌶 כנפיים חריפות 58\n*מגיע מפורק\nפרגית 78';

/// Lines after a priced dish that stay its description: a comma, a
/// weight, and no priced dish after the line (#576).
const String _pastedNotHeadings =
    'Hummus 32\nSoup 28\nSalad 30\nTomato, cucumber\nSteak 120\n300 g\n'
    'Fish 90\nHouse special';

/// Prices followed by emoji and pictographs (#697).
const String _pastedTrailingSymbols =
    'Steak with butter 140 \u{1F525}\nSalad 48\u{2728}\u{1F525}\n'
    'Soup 32 ₪ \u{2B50}\u{FE0F}\nChef 90 \u{1F468}\u{200D}\u{1F373}\n'
    'סטייק בחמאה 140 ש"ח \u{1F60B}';

// ---------------------------------------------------------------------------
// Scanned menus
// ---------------------------------------------------------------------------

/// A dish of a scanned menu, as the server's page reader writes one (D33):
/// an id `v1`, `v2`…, no price, and the page it was read from.
Dish scannedDish(
  int index,
  String name, {
  String description = '',
  int? page,
}) => Dish(
  id: 'v$index',
  name: name,
  description: description,
  price: 0,
  options: const <DishOption>[],
  page: page,
);

/// A scanned menu of [categories], addressed as the server's page reader
/// and the app's paste reader address one (D23): `scan/<fingerprint hex>`
/// of the menu itself.
Menu scannedMenu(List<MenuCategory> categories) {
  final provisional = Menu(
    venueRef: const VenueRef(source: MenuSource.scan, platformId: 'pending'),
    currency: 'ILS',
    fetchedAt: goldenNow,
    categories: categories,
  );
  final fingerprint = TextNormaliser.menuFingerprint(provisional);
  return Menu(
    venueRef: VenueRef(
      source: MenuSource.scan,
      platformId: fingerprint.toRadixString(16).padLeft(8, '0'),
    ),
    currency: 'ILS',
    fetchedAt: goldenNow,
    categories: categories,
  );
}

/// Menus shaped as the server's page reader writes a scan (D33), by name.
///
/// `scanned_hebrew_pages` and `scanned_hebrew_no_pages` hold the same
/// dishes with and without their pages, so the fingerprint golden shows a
/// page never changes a scan's address (D23).
final Map<String, Menu> goldenScannedMenus = <String, Menu>{
  'scanned_hebrew_pages': scannedMenu(<MenuCategory>[
    MenuCategory(
      id: 'scanned',
      name: 'תפריט סרוק',
      dishes: <Dish>[
        scannedDish(1, 'סטייק אנטריקוט', description: 'עם צ׳יפס', page: 1),
        scannedDish(2, 'סלט יווני', page: 1),
      ],
    ),
    MenuCategory(
      id: 'scanned-1',
      name: 'עיקריות',
      dishes: <Dish>[
        scannedDish(3, 'פסטה ברוטב שמנת', page: 2),
        scannedDish(4, 'סלמון בגריל', description: 'ירקות מוקפצים', page: 2),
        scannedDish(5, 'קולה זירו', page: 2),
      ],
    ),
  ]),
  'scanned_hebrew_no_pages': scannedMenu(<MenuCategory>[
    MenuCategory(
      id: 'scanned',
      name: 'תפריט סרוק',
      dishes: <Dish>[
        scannedDish(1, 'סטייק אנטריקוט', description: 'עם צ׳יפס'),
        scannedDish(2, 'סלט יווני'),
      ],
    ),
    MenuCategory(
      id: 'scanned-1',
      name: 'עיקריות',
      dishes: <Dish>[
        scannedDish(3, 'פסטה ברוטב שמנת'),
        scannedDish(4, 'סלמון בגריל', description: 'ירקות מוקפצים'),
        scannedDish(5, 'קולה זירו'),
      ],
    ),
  ]),
  'scanned_english_one_page': scannedMenu(<MenuCategory>[
    MenuCategory(
      id: 'scanned',
      name: 'Scanned menu',
      dishes: <Dish>[
        scannedDish(1, 'Grilled Steak', page: 1),
        scannedDish(2, 'Fish and chips', page: 1),
        scannedDish(3, 'Caesar salad', description: 'croutons', page: 1),
      ],
    ),
  ]),
};

// ---------------------------------------------------------------------------
// Hand-built analyses
// ---------------------------------------------------------------------------

/// The stamp every hand-built analysis carries: Keton, as the server
/// writes it (D31).
const ModelEngine goldenKeton = ModelEngine(model: 'keton', version: '0.4');

/// A five-dish English and Hebrew menu the hand-built analyses judge.
final Menu goldenScoreMenu = Menu(
  venueRef: const VenueRef(source: MenuSource.wolt, platformId: 'score-menu'),
  currency: 'ILS',
  fetchedAt: goldenNow,
  categories: <MenuCategory>[
    MenuCategory(
      id: 'cat-1',
      name: 'Mains',
      dishes: <Dish>[
        menuDish('dish-steak', 'Grilled Steak'),
        menuDish('dish-salmon', 'Grilled Salmon'),
        menuDish('dish-bread', 'לחם הבית'),
        menuDish('dish-chips', "צ'יפס בטטה"),
        menuDish('dish-egg', 'An Egg'),
      ],
    ),
  ],
);

/// A green verdict on [dishId] named [name].
AnalysedDish greenDish(String dishId, String name) => AnalysedDish(
  dishId: dishId,
  name: name,
  verdict: DishVerdict.orderAsIs,
  why: 'Nothing in the dish text points to carbs.',
  ruleCode: 'G1',
  facts: const <String>['protein'],
  flags: const <String>[],
  confidence: 0.91,
  unsure: false,
);

/// A yellow verdict on [dishId] named [name], with [hiddenCarbs] when the
/// carbs are hidden ones.
AnalysedDish yellowDish(
  String dishId,
  String name, {
  List<HiddenCarb> hiddenCarbs = const <HiddenCarb>[],
}) => AnalysedDish(
  dishId: dishId,
  name: name,
  verdict: DishVerdict.modifiable,
  why: 'A carb component comes with it.',
  modification: hiddenCarbs.isEmpty
      ? 'Swap the side for a green salad.'
      : hiddenCarbs.first.waiterQuestion,
  hiddenCarbs: hiddenCarbs,
  ruleCode: 'Y2',
);

/// A red verdict on [dishId] named [name].
AnalysedDish redDish(String dishId, String name) => AnalysedDish(
  dishId: dishId,
  name: name,
  verdict: DishVerdict.nonKeto,
  why: 'Built on bread, which cannot be made keto.',
  ruleCode: 'R1',
);

/// A hidden-carb flag for a hand-built yellow.
const HiddenCarb goldenGlaze = HiddenCarb(
  source: 'glaze',
  certainty: HiddenCarbCertainty.likely,
  waiterQuestion: 'Is the glaze sugar-free?',
);

/// A Keton analysis of [dishes], with [unclassified] names.
MenuAnalysed ketonAnalysis(
  List<AnalysedDish> dishes, {
  List<String> unclassified = const <String>[],
}) => MenuAnalysed(
  dishes: dishes,
  unclassified: unclassified,
  engine: goldenKeton,
  analysedAt: goldenNow,
  options: const AnalysisOptionsSnapshot(netCarbLimitGrams: 6),
  schemaVersion: MenuAnalysed.currentSchemaVersion,
);

/// One hand-built analysis case: its `name`, the `menu` and the
/// `analysis` of it the score golden counts.
typedef AnalysisCase = ({String name, Menu menu, MenuAnalysed analysis});

/// Hand-built Keton analyses for the score golden: every verdict mix the
/// keto score weighs (hidden-carb yellows against other yellows), an
/// unplaced dish, nothing placed, and a scan with pages.
List<AnalysisCase> goldenHandAnalyses() {
  final menu = goldenScoreMenu;
  final steak = greenDish('dish-steak', 'Grilled Steak');
  final salmonHidden = yellowDish(
    'dish-salmon',
    'Grilled Salmon',
    hiddenCarbs: const <HiddenCarb>[goldenGlaze],
  );
  final salmonGreen = greenDish('dish-salmon', 'Grilled Salmon');
  final bread = redDish('dish-bread', 'לחם הבית');
  final chips = yellowDish('dish-chips', "צ'יפס בטטה");
  final egg = greenDish('dish-egg', 'An Egg');
  final scan = goldenScannedMenus['scanned_hebrew_pages']!;
  return <AnalysisCase>[
    (
      name: 'keton_every_verdict',
      menu: menu,
      analysis: ketonAnalysis(
        <AnalysedDish>[steak, salmonHidden, bread, chips],
        unclassified: const <String>['An Egg'],
      ),
    ),
    (
      name: 'keton_all_green',
      menu: menu,
      analysis: ketonAnalysis(<AnalysedDish>[steak, salmonGreen, egg]),
    ),
    (
      name: 'keton_hidden_carb_yellow_only',
      menu: menu,
      analysis: ketonAnalysis(<AnalysedDish>[salmonHidden]),
    ),
    (
      name: 'keton_other_yellow_only',
      menu: menu,
      analysis: ketonAnalysis(<AnalysedDish>[chips]),
    ),
    (
      name: 'keton_green_and_red',
      menu: menu,
      analysis: ketonAnalysis(<AnalysedDish>[steak, bread]),
    ),
    (
      name: 'keton_red_only',
      menu: menu,
      analysis: ketonAnalysis(<AnalysedDish>[bread]),
    ),
    (
      name: 'keton_both_yellows',
      menu: menu,
      analysis: ketonAnalysis(<AnalysedDish>[salmonHidden, chips, egg]),
    ),
    (
      name: 'keton_nothing_placed',
      menu: menu,
      analysis: ketonAnalysis(
        const <AnalysedDish>[],
        unclassified: const <String>['Grilled Steak', 'An Egg'],
      ),
    ),
    (
      name: 'keton_scanned_pages',
      menu: scan,
      analysis: ketonAnalysis(<AnalysedDish>[
        yellowDish('v1', 'סטייק אנטריקוט'),
        greenDish('v2', 'סלט יווני'),
        redDish('v3', 'פסטה ברוטב שמנת'),
        yellowDish(
          'v4',
          'סלמון בגריל',
          hiddenCarbs: const <HiddenCarb>[goldenGlaze],
        ),
        greenDish('v5', 'קולה זירו'),
      ]),
    ),
  ];
}

// ---------------------------------------------------------------------------
// Platform payloads
// ---------------------------------------------------------------------------

/// A Wolt assortment category for the synthetic payloads.
Map<String, Object?> woltCategory(
  String id,
  List<Object?> itemIds, {
  Object? subcategories,
}) => <String, Object?>{
  'id': id,
  'name': 'Category $id',
  'item_ids': itemIds,
  'subcategories': ?subcategories,
};

/// A Wolt assortment item for the synthetic payloads, with [extra]
/// merged over it.
Map<String, Object?> woltItem(
  String id, [
  Map<String, Object?> extra = const <String, Object?>{},
]) => <String, Object?>{
  'id': id,
  'name': 'Dish $id',
  'description': 'Description of $id',
  'price': 3000,
  'options': <Object?>[],
  'images': <Object?>[],
  ...extra,
};

/// Synthetic Wolt assortment payloads, lifted from
/// `wolt_menu_mapper_test.dart`: the leniencies (unknown option ids,
/// missing items, duplicates, subcategories) and the failures.
Map<String, Map<String, Object?>> woltSyntheticPayloads() {
  final groups = <Object?>[
    <String, Object?>{
      'id': 'g-side',
      'name': 'Choice of side',
      'values': <Object?>[
        <String, Object?>{'name': 'Potato purée'},
        <String, Object?>{'name': 'Green salad'},
      ],
    },
  ];
  return <String, Map<String, Object?>>{
    'synthetic_options_and_labels': <String, Object?>{
      'currency': 'EUR',
      'categories': <Object?>[
        woltCategory('c1', <Object?>['i1', 'i2', 'i3', 'missing']),
        woltCategory('c2', <Object?>['i1', 'i4']),
      ],
      'items': <Object?>[
        woltItem('i1', <String, Object?>{
          'options': <Object?>[
            <String, Object?>{'option_id': 'g-side'},
            <String, Object?>{'option_id': 'g-unknown', 'name': 'Ghost'},
          ],
          'images': <Object?>[
            <String, Object?>{'url': 'https://example.invalid/i1.jpg'},
          ],
        }),
        woltItem('i2', <String, Object?>{
          'options': <Object?>[
            <String, Object?>{'option_id': 'g-side', 'name': 'Your side'},
            <String, Object?>{'option_id': 'g-side', 'name': ''},
            <String, Object?>{'option_id': 'g-side', 'name': 'Choice of side'},
          ],
          'images': <Object?>[42],
          'price': 0,
        }),
        woltItem('i3', <String, Object?>{
          'description': null,
          'images': <Object?>[
            <String, Object?>{'url': ''},
          ],
          'price': 1999,
        }),
        woltItem('i4', <String, Object?>{'price': 1, 'images': 'bad'})
          ..remove('options'),
      ],
      'options': groups,
    },
    'synthetic_subcategories': <String, Object?>{
      'categories': <Object?>[
        woltCategory(
          'c1',
          <Object?>['i1'],
          subcategories: <Object?>[
            <String, Object?>{
              'item_ids': <Object?>['i2', 'i1'],
              'subcategories': <Object?>[
                <String, Object?>{
                  'item_ids': <Object?>['i3'],
                },
              ],
            },
            'not a map',
            <String, Object?>{'item_ids': 'not a list'},
            <String, Object?>{
              'item_ids': <Object?>['i4', 7],
            },
          ],
        ),
        woltCategory('c2', <Object?>['i3', 'i4']),
      ],
      'items': <Object?>[
        woltItem('i1'),
        woltItem('i2'),
        woltItem('i3'),
        woltItem('i4'),
      ],
    },
    'synthetic_empty_categories': <String, Object?>{
      'currency': '',
      'categories': <Object?>[],
      'items': <Object?>[],
    },
    'synthetic_fail_categories_not_list': <String, Object?>{
      'categories': 'nope',
      'items': <Object?>[],
    },
    'synthetic_fail_items_missing': <String, Object?>{
      'categories': <Object?>[],
    },
    'synthetic_fail_options_not_list': <String, Object?>{
      'categories': <Object?>[],
      'items': <Object?>[],
      'options': <String, Object?>{},
    },
    'synthetic_fail_negative_price': <String, Object?>{
      'categories': <Object?>[],
      'items': <Object?>[
        woltItem('i1', <String, Object?>{'price': -1}),
      ],
    },
    'synthetic_fail_option_value_unnamed': <String, Object?>{
      'categories': <Object?>[],
      'items': <Object?>[],
      'options': <Object?>[
        <String, Object?>{
          'id': 'g',
          'name': 'G',
          'values': <Object?>[
            <String, Object?>{'name': ''},
          ],
        },
      ],
    },
    'synthetic_fail_item_option_bare_id': <String, Object?>{
      'categories': <Object?>[],
      'items': <Object?>[
        woltItem('i1', <String, Object?>{
          'options': <Object?>['g-side'],
        }),
      ],
      'options': groups,
    },
    // A shop's assortment (issue #476): products load per category, so
    // `items` is empty. Not a menu, whatever its categories say.
    'synthetic_shop_partial': <String, Object?>{
      'loading_strategy': 'partial',
      'categories': <Object?>[woltCategory('c1', <Object?>[])],
      'items': <Object?>[],
    },
    'synthetic_full_strategy': <String, Object?>{
      'loading_strategy': 'full',
      'categories': <Object?>[
        woltCategory('c1', <Object?>['i1']),
      ],
      'items': <Object?>[woltItem('i1')],
    },
    'synthetic_fail_item_id_not_string': <String, Object?>{
      'categories': <Object?>[
        woltCategory('c1', <Object?>[1]),
      ],
      'items': <Object?>[],
    },
    'synthetic_required_and_paid': woltRequiredAndPaidPayload(),
  };
}

/// A Wolt reference from a dish to option group [optionId] whose
/// `multi_choice_config.total_range.min` is [min].
Map<String, Object?> woltMinRef(String optionId, Object? min) =>
    <String, Object?>{
      'option_id': optionId,
      'multi_choice_config': <String, Object?>{
        'total_range': <String, Object?>{'min': min, 'max': 3},
      },
    };

/// The synthetic payload of issue #516: every way a dish's reference can
/// say whether a group is required (min 0, min 1, a fractional min, no
/// `multi_choice_config`, a non-numeric or boolean min, a malformed
/// config or range) and every way a value can say it is paid (all
/// priced, priced mixed with free, a string or null price, no price at
/// all), plus one group referenced by two dishes with two minimums.
Map<String, Object?> woltRequiredAndPaidPayload() => <String, Object?>{
  'categories': <Object?>[
    woltCategory('c1', <Object?>['i1', 'i2', 'i3', 'i4', 'i5', 'i6', 'i7']),
  ],
  'items': <Object?>[
    woltItem('i1', <String, Object?>{
      'options': <Object?>[woltMinRef('g-priced', 0)],
    }),
    woltItem('i2', <String, Object?>{
      'options': <Object?>[woltMinRef('g-mixed', 1)],
    }),
    woltItem('i3', <String, Object?>{
      'options': <Object?>[
        <String, Object?>{'option_id': 'g-unpriced'},
      ],
    }),
    woltItem('i4', <String, Object?>{
      'options': <Object?>[
        woltMinRef('g-priced', 'one'),
        woltMinRef('g-mixed', true),
        woltMinRef('g-unpriced', 0.5),
      ],
    }),
    woltItem('i5', <String, Object?>{
      'options': <Object?>[
        <String, Object?>{'option_id': 'g-mixed', 'multi_choice_config': 'bad'},
        <String, Object?>{
          'option_id': 'g-priced',
          'multi_choice_config': <String, Object?>{'total_range': 7},
        },
        <String, Object?>{
          'option_id': 'g-unpriced',
          'multi_choice_config': <String, Object?>{
            'total_range': <String, Object?>{'max': 1},
          },
        },
      ],
    }),
    woltItem('i6', <String, Object?>{
      'options': <Object?>[woltMinRef('g-shared', 0)],
    }),
    woltItem('i7', <String, Object?>{
      'options': <Object?>[woltMinRef('g-shared', 2)],
    }),
  ],
  'options': <Object?>[
    <String, Object?>{
      'id': 'g-priced',
      'name': 'Extras',
      'values': <Object?>[
        <String, Object?>{'name': 'Egg', 'price': 500},
        <String, Object?>{'name': 'Bacon', 'price': 1200},
      ],
    },
    <String, Object?>{
      'id': 'g-mixed',
      'name': 'Side',
      'values': <Object?>[
        <String, Object?>{'name': 'Salad', 'price': 0},
        <String, Object?>{'name': 'Fries', 'price': 300},
        <String, Object?>{'name': 'Rice', 'price': '300'},
        <String, Object?>{'name': 'Greens', 'price': null},
      ],
    },
    <String, Object?>{
      'id': 'g-unpriced',
      'name': 'Doneness',
      'values': <Object?>[
        <String, Object?>{'name': 'Rare'},
        <String, Object?>{'name': 'Medium'},
      ],
    },
    <String, Object?>{
      'id': 'g-shared',
      'name': 'Sauce',
      'values': <Object?>[
        <String, Object?>{'name': 'Chimichurri', 'price': 0},
      ],
    },
  ],
};

/// A 10bis dish for the synthetic payloads, with [extra] merged over it.
Map<String, Object?> tenBisDish(
  Object? id, [
  Map<String, Object?> extra = const <String, Object?>{},
]) => <String, Object?>{
  'dishId': id,
  'dishName': 'Dish $id',
  'dishDescription': 'Description of $id',
  'dishPrice': 42.5,
  ...extra,
};

/// [categories] in the `NextApi/GetRestaurantMenu` envelope (#468).
Map<String, Object?> tenBisEnvelope(Object? categories) => <String, Object?>{
  'Errors': null,
  'Success': true,
  'Data': <String, Object?>{'resId': 9001, 'categoriesList': categories},
};

/// Synthetic 10bis payloads: numeric and string ids, category ids and
/// slugs, duplicates, the two not-found answers and failures.
Map<String, Map<String, Object?>> tenBisSyntheticPayloads() =>
    <String, Map<String, Object?>>{
      'synthetic_ids_and_slugs': tenBisEnvelope(<Object?>[
        <String, Object?>{
          'categoryName': 'Hot Drinks!',
          'dishList': <Object?>[
            tenBisDish(7),
            tenBisDish(12.0),
            tenBisDish(12.5),
            tenBisDish('a-1', <String, Object?>{
              'dishDescription': null,
              'dishImageUrl': '',
              'dishPrice': 0,
            }),
          ],
        },
        <String, Object?>{
          'categoryID': 12.0,
          'categoryName': 'שתייה קרה',
          'dishList': <Object?>[
            tenBisDish(7),
            tenBisDish('b-2', <String, Object?>{
              'choices': <Object?>[
                <String, Object?>{
                  'textBeforeChoosing': 'Size',
                  'subs': <Object?>[
                    <String, Object?>{'name': 'Large', 'price': 3},
                  ],
                },
              ],
              'dishImageUrl': 'https://example.invalid/b2.jpg',
            }),
          ],
        },
        <String, Object?>{
          'categoryID': 77,
          'categoryName': '--Ünïcode Café--',
          'dishList': <Object?>[],
        },
        <String, Object?>{
          'categoryID': '78',
          'categoryName': 'ספיישל \u{1F31F} Special',
          'dishList': <Object?>[],
        },
      ]),
      'synthetic_not_found_success_false': <String, Object?>{
        'Errors': <Object?>[
          <String, Object?>{
            'ErrorCode': 'InvalidParameters',
            'ErrorDesc': 'restaurantId',
          },
        ],
        'Success': false,
        'Data': null,
      },
      'synthetic_not_found_null_categories': tenBisEnvelope(null),
      'synthetic_fail_pre_468_shape': <String, Object?>{
        'categoriesList': <Object?>[],
      },
      'synthetic_fail_dish_id_empty': tenBisEnvelope(<Object?>[
        <String, Object?>{
          'categoryName': 'Mains',
          'dishList': <Object?>[tenBisDish('')],
        },
      ]),
      'synthetic_fail_category_unnamed': tenBisEnvelope(<Object?>[
        <String, Object?>{'categoryName': '', 'dishList': <Object?>[]},
      ]),
      'synthetic_fail_choices_not_list': tenBisEnvelope(<Object?>[
        <String, Object?>{
          'categoryName': 'Mains',
          'dishList': <Object?>[
            tenBisDish(1, <String, Object?>{'choices': 'x'}),
          ],
        },
      ]),
    };

/// One inline website case: its `name`, `html` and the page's `baseUrl`.
typedef WebsiteCase = ({String name, String html, String baseUrl});

/// The base URL the website fixtures are located against, as
/// `website_menu_locator_test.dart` reads them.
const String websiteHome = 'https://cafe-noir.example/';

/// The checked-in website fixtures and the URL each is read from.
const Map<String, String> websiteFixtureBases = <String, String>{
  'hebrew_menu_link.html': 'https://www.cafe-noir.example/',
  'jsonld_menu.html': websiteHome,
  'legacy_encoded_menu_link.html': websiteHome,
  'menu_link.html': websiteHome,
  'menu_page_inline_prices.html': websiteHome,
  'menu_page_separate_prices.html': websiteHome,
  'menu_text_link_first.html': 'https://www.cafe.example/',
  'name_price_description_menu.html': websiteHome,
  'price_label_menu.html': websiteHome,
  'no_menu.html': websiteHome,
  'not_a_menu_events_calendar.html': websiteHome,
  'not_a_menu_news_headlines.html': websiteHome,
  'not_a_menu_reviews.html': websiteHome,
  'not_a_menu_table_of_contents.html': websiteHome,
  'pdf_link.html': websiteHome,
  // A Hebrew page's links to its English copy (#716).
  'language_switcher_menu_page.html': 'https://grill.example/menu/',
  'language_switcher_before_hebrew_tab.html': 'https://grill.example/menu/',
  'english_menu_label.html':
      'https://fish.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98-2/',
  'english_menu_in_path.html':
      'https://bistro.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98/',
  'english_menu_twin.html': 'https://bistro.example/',
  'english_page_language_links.html': 'https://bistro.example/en/',
  // A price after a double slash, "name // 28 ₪" (#718).
  'menu_page_double_slash_prices.html':
      'https://cafe-noir.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98/',
  // A column of names then their prices, beside an accessibility
  // statement PDF that is never the menu (#717).
  'dish_column_with_accessibility_pdf.html': 'https://grill-house.example/',
  // Descriptions wrapped onto a second line, a real heading after one,
  // and a dish priced per weight, "// 62 ₪ ל100 ג'" (#735).
  'menu_page_wrapped_descriptions.html':
      'https://bistro.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98/',
};

/// Inline website cases lifted from `website_menu_locator_test.dart` and
/// `website_html_test.dart`, plus the AI opt-out and JavaScript signals.
const List<WebsiteCase> websiteInlineCases = <WebsiteCase>[
  (
    name: 'inline_currency_words',
    html:
        '<p>Salad 42 shekels</p><p>Soup 30 shkalim</p><p>Steak 98 NIS</p>'
        '<p>Cola price: 12</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_addresses_are_not_dishes',
    html:
        '<p>Tel Aviv, Dizengoff 99</p><p>Salad 42</p><p>Soup 30</p>'
        '<p>Steak 98</p><p>Herzl St 12</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_screen_reader_text',
    html:
        '<p>Salad</p><p>Greens</p><p>42<span class="sr-only">NIS</span></p>'
        '<p>Soup</p><p>Lentils</p><p>30<span class=visually-hidden>'
        'shekels</span></p><p>Steak</p><p>Aged</p><p>98</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_any_pdf',
    html: '<a href="/docs/today.pdf">Today</a>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_jsonld_has_menu_first',
    html:
        '<script type="application/ld+json">{"@type": "Restaurant", '
        '"hasMenu": "/our-food"}</script><a href="/menu">Menu</a>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_jsonld_has_menu_object_and_menu_url',
    html:
        '<script type="application/ld+json">[{"hasMenu": {"url": '
        '"https://x.example/m"}}, {"@type": "Menu", "url": "/food"}]'
        '</script>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_jsonld_bad_has_menu',
    html:
        '<script type="application/ld+json">[{"hasMenu": "mailto:a@b.c"}, '
        '{"hasMenu": "http://[bad"}, {"hasMenu": 7}]</script>'
        '<script type="application/ld+json">{not json}</script>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_jsonld_items_on_menu',
    html:
        '<script type="application/ld+json">{"@type": ["Menu", '
        '"CreativeWork"], "hasMenuItem": [{"@type": "MenuItem", "name": '
        '" Soup "}, "not an item", {"name": "  "}]}</script>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_jsonld_nested_sections_graph',
    html:
        '<script type="application/ld+json">{"@graph": [{"@type": '
        '"Menu", "name": "Dinner", "hasMenuSection": [{"@type": '
        '"MenuSection", "hasMenuItem": {"name": "Steak", "description": '
        '"Aged"}, "hasMenuSection": [{"name": "Fish", "hasMenuItem": '
        '[{"name": "Bream"}]}]}]}]}</script>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_malformed_escapes',
    html: '<a href="/about%FF.html">About</a><a href="/menu%FF">Food</a>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_link_back_to_self',
    html: '<a href="/menu/">Menu</a><a href="/menu?x=1">Menu again</a>',
    baseUrl: 'https://cafe-noir.example/menu',
  ),
  // #603: a link to a delivery or reservation platform (Wolt, 10bis,
  // Tabit, Ontopo, or a subdomain of one) is skipped as if absent, in the
  // JSON-LD and on the page; a lookalike host is an ordinary website.
  (
    name: 'inline_platform_has_menu_is_skipped',
    html:
        '<script type="application/ld+json">{"@type": "Restaurant", '
        '"hasMenu": ["https://wolt.com/he/isr/tel-aviv/restaurant/cafe-noir", '
        '{"url": "https://www.10bis.co.il/next/restaurants/menu/delivery/42"}, '
        '"/our-food"]}</script><a href="/menu">Menu</a>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_platform_links_are_skipped',
    html:
        '<a href="https://WOLT.com./files/menu.pdf">Menu</a>'
        '<a href="https://w%6Flt.com/menu.pdf">Menu</a>'
        '<a href="https://cdn.wolt.com/cafe-noir/menu.pdf">Menu</a>'
        '<a href="https://wolt.app.link/cafe-noir.pdf">Menu</a>'
        '<a href="https://www.10bis.co.il/menus/menu.pdf">תפריט</a>'
        '<a href="https://pay.tabit.cloud/menu.pdf">Menu</a>'
        '<a href="https://tabitisrael.co.il/tabit-order/menu.pdf">Menu</a>'
        '<a href="https://www.tabitorder.co.il/menu.pdf">Menu</a>'
        '<a href="https://tabit.us/menu.pdf">Menu</a>'
        '<a href="https://ontopo.com/menu.pdf">Menu</a>'
        '<a href="https://ontopo.co.il/en/cafe-noir/menu.pdf">Menu</a>'
        '<a href="/docs/today.pdf">Today</a>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_platform_only_links_find_nothing',
    html:
        '<script type="application/ld+json">{"hasMenu": '
        '"https://tabitisrael.co.il/tabit-order?siteName=cafe-noir"}'
        '</script><a href="https://ontopo.co.il/en/cafe-noir/menu">Menu</a>'
        '<a href="https://wolt.com/menu.pdf">Menu</a>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_page_on_a_platform_links_nowhere',
    html:
        '<script type="application/ld+json">{"hasMenu": "menu"}</script>'
        '<a href="/en/cafe-noir/menu">Menu</a><a href="menu.pdf">תפריט</a>',
    baseUrl: 'https://ontopo.co.il/en/cafe-noir/',
  ),
  (
    name: 'inline_platform_lookalike_pdf_is_a_website',
    html:
        '<a href="https://notwolt.com/menu.pdf">Menu</a>'
        '<a href="/docs/today.pdf">Today</a>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_platform_lookalike_has_menu_is_a_website',
    html:
        '<script type="application/ld+json">{"hasMenu": '
        '"https://wolt.com.example/menu"}</script>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_links_resolution',
    html:
        '<a href="menu">Menu</a><a href="/files/m.pdf#page=2">PDF</a>'
        '<a href="https://other.example/x?a=1&amp;b=2">Other</a>'
        '<a href="#top">Top</a><a href="javascript:void(0)">JS</a>'
        '<a href="mailto:a@b.c">Mail</a><a href=" ">Blank</a>'
        "<a class='x' href='../up/MENU.PDF'>Up</a>"
        '<a href=//www.cafe.example/menu>Proto-relative</a>'
        '<a>No href</a>',
    baseUrl: 'https://cafe.example/he/',
  ),
  (
    name: 'inline_too_few_prices',
    html: '<p>Salad 40</p><p>Soup 30</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_prices_inline_gaps',
    html:
        '<p>Kebab 50</p><p>With tahini, salad</p><p>Grill</p>'
        '<p>Steak 90</p><p>Aged 30 days</p><p>From the farm</p>'
        '<p>Desserts</p><p>Tiramisu 40</p><p>Classic</p>',
    baseUrl: websiteHome,
  ),
  // #735: the last of several lines between dishes is a heading only when
  // shaped like one, does not end a sentence and follows no open comma.
  (
    name: 'inline_prices_wrapped_descriptions',
    html:
        '<p>Steak 90</p><p>Aged thirty days on the bone</p>'
        '<p>served with chimichurri and fries</p>'
        '<p>Salad 40</p><p>Lettuce, radish, walnuts,</p><p>and feta</p>'
        '<p>Burger 60</p><p>House sauce.</p>'
        '<p>Soup 30</p><p>Roasted tomato and basil</p><p>with cream.</p>'
        '<p>Fish 80</p><p>Sea bass, lemon,</p><p>capers and herbs</p>'
        '<p>Desserts</p><p>Tiramisu 40</p>',
    baseUrl: websiteHome,
  ),
  // #735: a price for a weight ends a dish line; a bare weight, a price
  // for a glass and one for two people do not.
  (
    name: 'inline_prices_per_weight',
    html:
        "<p>פריים ריב // 65 ₪ ל100 ג'</p><p>אסאדו 58 ₪ ל-100 גרם</p>"
        '<p>נקניקיות 120 לק"ג</p><p>Prime rib 65 NIS per 100g</p>'
        '<p>Brisket 60 / 100 g.</p><p>Sausages 110 per kg</p>'
        '<p>Steak 300 גרם</p><p>Wine 35 per glass</p><p>Platter 90 ל2</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_prices_separate_single_lines',
    html:
        '<p>Olives</p><p>12</p><p>12</p><p>Bread</p><p>- warm</p>'
        '<p>15</p><p>:</p><p>9</p><p>Soup</p><p>30</p>',
    baseUrl: websiteHome,
  ),
  // #577: each case is one evidence dish short of a menu, so dropping any
  // one rule on either side reads it as one.
  (
    name: 'inline_evidence_years_ratings_and_counts',
    html:
        '<p>Opening night 2026</p><p>Rated 4.8</p><p>Step seven 7</p>'
        '<p>Step eight 8</p><p>Gala dinner 2027</p><p>Steak 90</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_evidence_names_and_descriptions',
    html:
        '<p>Book your table now! 50</p><p>Hungry? 60</p>'
        '<p>A new opening in the old port brings the whole family a long '
        'night of music 70</p><p>Steak 90</p><p>Aged on the bone for '
        'thirty days, then grilled over oak and served with roasted '
        'shallots, a green peppercorn sauce, hand-cut chips, a salad of '
        'bitter leaves dressed with lemon and olive oil, and a little pot '
        'of smoked butter, which our kitchen churns every morning from '
        'the cream of a small dairy two valleys away</p><p>Salmon 80</p>'
        '<p>Burger 60</p><p>Burger 65</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_evidence_marked_prices_always_count',
    html:
        '<p>Espresso ₪4</p><p>Vintage port 1977 NIS</p><p>Soup ₪30</p>'
        '<p>Salad price: 31</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_prices_hebrew_and_entities',
    html:
        '<table><tr><td>סלט&nbsp;יווני</td><td>48 ש"ח</td></tr>'
        '<tr><td>שקשוקה</td><td>&#8362;52</td></tr>'
        '<tr><td>steak &amp; eggs</td><td>89&nbsp;₪</td></tr>'
        '<tr><td>Tel 03-5551234</td></tr>'
        '<tr><td>Sunday&ndash;Thursday 12–23</td></tr></table>'
        '<p>&unknown; &#0; &#x110000; &#xD83D; &lt;b&gt;</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_reserves_ai_robots',
    html: '<meta name="robots" content="index, NoAI"><p>Hi</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_reserves_ai_tdm',
    html: "<meta content='1' name='tdm-reservation'>",
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_reserves_ai_not',
    html: '<meta name="robots" content="noaix"><meta name=other content=1>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_js_only_script',
    html: '<html><body><div id="root"></div><script src="a.js"></script>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_js_only_noscript',
    html:
        '<noscript>You need to enable JavaScript to run this app.</noscript>'
        '<p>A short welcome line that is long enough to pass fifty chars.</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_jsonld_is_not_a_script',
    html:
        '<script type="application/ld+json">{"@type": "Restaurant"}'
        '</script><p>Hello</p>',
    baseUrl: websiteHome,
  ),
  (
    name: 'inline_hidden_regions',
    html:
        '<head><title>Cafe</title></head><nav>Menu 1 2 3</nav>'
        '<!-- Steak 90 --><style>p{}</style><svg><text>Fries 12</text>'
        '</svg><template>Soup 30</template><footer>Tel 03 1234567</footer>'
        '<main><h1>Our menu</h1><ul><li>Steak 90</li><li>Salmon 80</li>'
        '<li>Burger 60</li></ul></main>',
    baseUrl: websiteHome,
  ),
  (
    // A cart's 0 above the menu, and a separator after each name (#634).
    name: 'inline_counter_and_separators',
    html:
        '<p>סניפים</p><p>שירות לקוחות</p><p>0</p><p>חיפוש</p><p>₪0.00</p>'
        '<p>ארוחות</p><p>ארוחה ראשונה |</p><p>89</p>'
        '<p>ביצים לבחירה, סלט טרי ולחם הבית.</p><p>| ארוחה שנייה</p>'
        '<p>75</p><p>שקשוקה חריפה, טחינה, סלט ולחם הבית.</p>'
        '<p>ארוחה קלה ·</p><p>65</p><p>טוסט עם גבינה, סלט קטן וקפה.</p>',
    baseUrl: websiteHome,
  ),
  (
    // A ?lang=en menu link on a Hebrew page, and the Hebrew page it copies
    // under a label that names no menu (#716).
    name: 'inline_language_query_twin',
    html:
        '<p>ברוכים הבאים לביסטרו</p><a href="/food?lang=en">Menu</a>'
        '<a href="/food">אוכל</a>',
    baseUrl: websiteHome,
  ),
  (
    // A menu PDF on an en. file host, the Hebrew one after it, and an old
    // `iw` hreflang (#716).
    name: 'inline_language_subdomain_and_iw',
    html:
        '<p>ברוכים הבאים</p>'
        '<a href="https://en.files.example/menu.pdf">Menu</a>'
        '<a hreflang="iw" href="https://files.example/menu.pdf">תפריט</a>'
        '<a href="/RU/menu/">Меню</a><a href="/menu_he.jpg">תפריט</a>',
    baseUrl: websiteHome,
  ),
  (
    // A menu page (its path names the menu) reads its own text before
    // its tab to another menu; the JSON-LD hasMenu likewise (#726).
    name: 'inline_menu_page_reads_itself_first',
    html:
        '<nav><a href="/menu/lunch/">תפריט צהריים</a></nav>'
        '<p>אנטריקוט 128</p><p>פילה דניס 112</p><p>סלט עגבניות 42</p>',
    baseUrl: 'https://cafe-noir.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98/',
  ),
  (
    name: 'inline_menu_page_json_ld_has_menu',
    html:
        '<script type="application/ld+json">{"@type": "Restaurant", '
        '"hasMenu": "/our-food"}</script><p>ברוכים הבאים</p>',
    baseUrl: 'https://cafe-noir.example/menu/',
  ),
];
