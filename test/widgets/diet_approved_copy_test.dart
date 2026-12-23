import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/diet_rules.dart';
import 'package:ketoclub/widgets/diet_menu_copy.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';

import '../fakes/fake_menu_facts_service.dart';

/// One approved text, English and Hebrew.
typedef _Copy = (String en, String he);

/// Every text below was approved by the owner on 2026-12-23 (issue #841;
/// #843 for [_laterNotes]; #872 for the questions of a menu that makes no
/// changes, the English on bread and [_safetyMixes]).
/// Do not change one to make a test pass: a new wording is hers to give.

/// What leaves out an ingredient the menu gave no words for.
const Map<FactGroup, _Copy> _withoutGroup = {
  FactGroup.dairy: ('Without dairy', 'בלי מוצרי חלב'),
  FactGroup.gluten: ('Without gluten', 'בלי גלוטן'),
  FactGroup.grains: ('Without grains', 'בלי דגנים'),
  FactGroup.refinedGrain: (
    'Without white flour or white rice',
    'בלי קמח לבן או אורז לבן',
  ),
  FactGroup.legumes: ('Without legumes', 'בלי קטניות'),
  FactGroup.meat: ('Without meat', 'בלי בשר'),
  FactGroup.fishSeafood: ('Without fish or seafood', 'בלי דגים או פירות ים'),
  FactGroup.shellfish: ('Without shellfish', 'בלי פירות ים'),
  FactGroup.egg: ('Without egg', 'בלי ביצה'),
  FactGroup.honey: ('Without honey', 'בלי דבש'),
  FactGroup.addedSugar: ('Without sugar', 'בלי סוכר'),
  FactGroup.deepFried: ('Without the fried part', 'בלי החלק המטוגן'),
  FactGroup.processedMeat: (
    'Without sausage or cured meat',
    'בלי נקניק או בשר מעובד',
  ),
  FactGroup.gelatin: ('Without gelatin', "בלי ג'לטין"),
};

/// The question that finds out whether a dish holds an ingredient.
const Map<FactGroup, _Copy> _askGroup = {
  FactGroup.dairy: (
    'Does it contain dairy: milk, butter, cream or cheese?',
    'יש במנה מוצרי חלב: חלב, חמאה, שמנת או גבינה?',
  ),
  FactGroup.gluten: (
    'Does it contain wheat flour, breadcrumbs or soy sauce?',
    'יש במנה קמח חיטה, פירורי לחם או רוטב סויה?',
  ),
  FactGroup.grains: (
    'Does it contain flour, breadcrumbs, rice or corn?',
    'יש במנה קמח, פירורי לחם, אורז או תירס?',
  ),
  FactGroup.refinedGrain: (
    'Does it contain white flour or breadcrumbs?',
    'יש במנה קמח לבן או פירורי לחם?',
  ),
  FactGroup.legumes: (
    'Does it contain legumes, soy or peanuts?',
    'יש במנה קטניות, סויה או בוטנים?',
  ),
  FactGroup.meat: (
    'Is it made with meat, chicken, or a meat or chicken stock?',
    'יש במנה בשר, עוף, או ציר של בשר או עוף?',
  ),
  FactGroup.fishSeafood: (
    'Does it contain fish, anchovy or fish sauce?',
    'יש במנה דג, אנשובי או רוטב דגים?',
  ),
  FactGroup.shellfish: (
    'Does it contain shrimp, oyster sauce or other shellfish?',
    'יש במנה שרימפס, רוטב צדפות או פירות ים אחרים?',
  ),
  FactGroup.egg: (
    'Does it contain egg or mayonnaise?',
    'יש במנה ביצה או מיונז?',
  ),
  FactGroup.honey: ('Does it contain honey?', 'יש במנה דבש?'),
  FactGroup.addedSugar: (
    'Is sugar, honey, date syrup or a sweet sauce added?',
    'מוסיפים למנה סוכר, דבש, סילאן או רוטב מתוק?',
  ),
  FactGroup.deepFried: ('Is it deep-fried?', 'המנה מטוגנת בשמן עמוק?'),
  FactGroup.processedMeat: (
    'Does it contain sausage or cured meat?',
    'יש במנה נקניק או בשר מעובד?',
  ),
  FactGroup.gelatin: ('Is there gelatin in it?', "יש בזה ג'לטין?"),
};

/// The reason chip of an ingredient the menu does not write.
const Map<FactGroup, _Copy> _notWritten = {
  FactGroup.dairy: (
    'Dairy: not written, worth asking',
    'מוצרי חלב: לא כתוב, כדאי לשאול',
  ),
  FactGroup.gluten: (
    'Gluten: not written, worth asking',
    'גלוטן: לא כתוב, כדאי לשאול',
  ),
  FactGroup.grains: (
    'Grains: not written, worth asking',
    'דגנים: לא כתוב, כדאי לשאול',
  ),
  FactGroup.refinedGrain: (
    'White flour or rice: not written, worth asking',
    'קמח לבן או אורז לבן: לא כתוב, כדאי לשאול',
  ),
  FactGroup.legumes: (
    'Legumes: not written, worth asking',
    'קטניות: לא כתוב, כדאי לשאול',
  ),
  FactGroup.meat: (
    'Meat: not written, worth asking',
    'בשר: לא כתוב, כדאי לשאול',
  ),
  FactGroup.fishSeafood: (
    'Fish or seafood: not written, worth asking',
    'דגים או פירות ים: לא כתוב, כדאי לשאול',
  ),
  FactGroup.shellfish: (
    'Shellfish: not written, worth asking',
    'פירות ים: לא כתוב, כדאי לשאול',
  ),
  FactGroup.egg: (
    'Egg: not written, worth asking',
    'ביצה: לא כתוב, כדאי לשאול',
  ),
  FactGroup.honey: (
    'Honey: not written, worth asking',
    'דבש: לא כתוב, כדאי לשאול',
  ),
  FactGroup.addedSugar: (
    'Sugar: not written, worth asking',
    'סוכר: לא כתוב, כדאי לשאול',
  ),
  FactGroup.deepFried: (
    'Deep-fried: not written, worth asking',
    'טיגון עמוק: לא כתוב, כדאי לשאול',
  ),
  FactGroup.processedMeat: (
    'Processed meat: not written, worth asking',
    'בשר מעובד: לא כתוב, כדאי לשאול',
  ),
  FactGroup.gelatin: (
    'Gelatin: not written, worth asking',
    "ג'לטין: לא כתוב, כדאי לשאול",
  ),
};

/// The remarks that do not change a verdict.
const Map<DietNote, _Copy> _notes = {
  DietNote.lowCarbLegumes: (
    'Legumes: on low carb, some people eat them and some avoid them.',
    'קטניות: בתזונה דלת פחמימות יש מי שאוכלים אותן ויש מי שנמנעים.',
  ),
  DietNote.dairyCookingFat: (
    'A little butter or ghee, which is dairy. Worth asking if it can be '
        'made with oil.',
    'מעט חמאה או גהי, שהם מוצרי חלב. כדאי לשאול אם אפשר להכין בשמן.',
  ),
  DietNote.paleoButter: (
    'Butter: it depends on your version of paleo.',
    'חמאה: תלוי בגרסת הפליאו שלך.',
  ),
  DietNote.paleoHoney: (
    'Honey: it depends on your version of paleo.',
    'דבש: תלוי בגרסת הפליאו שלך.',
  ),
  DietNote.paleoSyrup: (
    'Date syrup or maple: it depends on your version of paleo.',
    'סילאן או מייפל: תלוי בגרסת הפליאו שלך.',
  ),
  DietNote.paleoProcessedMeat: (
    'Sausage or cured meat: it depends on your version of paleo.',
    'נקניק או בשר מעובד: תלוי בגרסת הפליאו שלך.',
  ),
};

/// The two remarks approved with the owner's answers on the rules (issue
/// #843). The second names the menu's own cheese.
const Map<DietNote, _Copy> _laterNotes = {
  DietNote.paleoPotato: (
    'Potato: it depends on your version of paleo.',
    'תפוח אדמה: תלוי בגרסת הפליאו שלך.',
  ),
  DietNote.lowLactose: ('Mozzarella: a little lactose', 'מוצרלה: מעט לקטוז'),
};

/// The short reasons.
final Map<DietReason, _Copy> _reasons = {
  const IngredientReason(FactGroup.dairy, evidence: 'X'): (
    'Dairy: X',
    'מוצרי חלב: X',
  ),
  const CarbsReason(): ('Carbs', 'פחמימות'),
  const ProteinReason(ProteinLevel.low): ('Little protein', 'מעט חלבון'),
  const ProteinReason(ProteinLevel.medium): (
    'Some protein, but not a lot',
    'יש חלבון, אבל לא הרבה',
  ),
  const UnknownContentsReason(): (
    'The menu says too little',
    'אין מספיק פרטים בתפריט',
  ),
};

/// The safety text of the three choices approved with these lines.
final Map<Set<DietProfile>, _Copy> _safety = {
  {DietProfile.lactoseFree}: (
    'This app reads menus, not kitchens. Lactose-free here is a preference. '
        'Do not rely on this app if you have a lactose intolerance, coeliac '
        'disease, an allergy or any medical diet. It cannot see '
        'cross-contamination, a shared fryer, or an ingredient the menu does '
        'not list. Always ask the restaurant.',
    'האפליקציה קוראת תפריטים, לא מטבחים. ״ללא לקטוז״ היא כאן העדפה. אין '
        'להסתמך על האפליקציה במקרה של אי-סבילות ללקטוז, צליאק, אלרגיה או '
        'תזונה רפואית. היא לא רואה זיהום צולב, מטגנת משותפת או מרכיב שלא '
        'כתוב בתפריט. תמיד כדאי לשאול במסעדה.',
  ),
  {DietProfile.noShellfish}: (
    'This app reads menus, not kitchens. “No shellfish” here is a '
        'preference. Do not rely on this app if you have coeliac disease, an '
        'allergy or any medical diet. It cannot see cross-contamination, a '
        'shared fryer, or an ingredient the menu does not list. Always ask '
        'the restaurant.',
    'האפליקציה קוראת תפריטים, לא מטבחים. ״בלי פירות ים״ היא כאן העדפה. אין '
        'להסתמך על האפליקציה במקרה של צליאק, אלרגיה או תזונה רפואית. היא לא '
        'רואה זיהום צולב, מטגנת משותפת או מרכיב שלא כתוב בתפריט. תמיד כדאי '
        'לשאול במסעדה.',
  ),
  {DietProfile.lactoseFree, DietProfile.noShellfish}: (
    'This app reads menus, not kitchens. Lactose-free and “no shellfish” '
        'here are preferences. Do not rely on this app if you have a lactose '
        'intolerance, coeliac disease, an allergy or any medical diet. It '
        'cannot see cross-contamination, a shared fryer, or an ingredient '
        'the menu does not list. Always ask the restaurant.',
    'האפליקציה קוראת תפריטים, לא מטבחים. ״ללא לקטוז״ ו״בלי פירות ים״ הן כאן '
        'העדפות. אין להסתמך על האפליקציה במקרה של אי-סבילות ללקטוז, צליאק, '
        'אלרגיה או תזונה רפואית. היא לא רואה זיהום צולב, מטגנת משותפת או '
        'מרכיב שלא כתוב בתפריט. תמיד כדאי לשאול במסעדה.',
  ),
};

const DietProfile _gluten = DietProfile.glutenFree;
const DietProfile _dairy = DietProfile.dairyFree;
const DietProfile _lactose = DietProfile.lactoseFree;
const DietProfile _shellfish = DietProfile.noShellfish;

/// The second sentence of the safety text for every other choice among the
/// four. What stands around it is in [_safetyAround].
final Map<Set<DietProfile>, _Copy> _safetyMixes = {
  {_gluten}: ('Gluten-free here is a preference.', 'ללא גלוטן היא כאן העדפה.'),
  {_dairy}: ('Dairy-free here is a preference.', 'ללא חלב היא כאן העדפה.'),
  {_gluten, _dairy}: (
    'Gluten-free and dairy-free here are preferences.',
    'ללא גלוטן וללא חלב הם כאן העדפות.',
  ),
  {_gluten, _lactose}: (
    'Gluten-free and lactose-free here are preferences.',
    'ללא גלוטן ו״ללא לקטוז״ הם כאן העדפות.',
  ),
  {_gluten, _shellfish}: (
    'Gluten-free and “no shellfish” here are preferences.',
    'ללא גלוטן ו״בלי פירות ים״ הם כאן העדפות.',
  ),
  {_dairy, _lactose}: (
    'Dairy-free and lactose-free here are preferences.',
    'ללא חלב ו״ללא לקטוז״ הם כאן העדפות.',
  ),
  {_dairy, _shellfish}: (
    'Dairy-free and “no shellfish” here are preferences.',
    'ללא חלב ו״בלי פירות ים״ הם כאן העדפות.',
  ),
  {_gluten, _dairy, _lactose}: (
    'Gluten-free, dairy-free and lactose-free here are preferences.',
    'ללא גלוטן, ללא חלב ו״ללא לקטוז״ הם כאן העדפות.',
  ),
  {_gluten, _dairy, _shellfish}: (
    'Gluten-free, dairy-free and “no shellfish” here are preferences.',
    'ללא גלוטן, ללא חלב ו״בלי פירות ים״ הם כאן העדפות.',
  ),
  {_gluten, _lactose, _shellfish}: (
    'Gluten-free, lactose-free and “no shellfish” here are preferences.',
    'ללא גלוטן, ״ללא לקטוז״ ו״בלי פירות ים״ הם כאן העדפות.',
  ),
  {_dairy, _lactose, _shellfish}: (
    'Dairy-free, lactose-free and “no shellfish” here are preferences.',
    'ללא חלב, ״ללא לקטוז״ ו״בלי פירות ים״ הם כאן העדפות.',
  ),
  {_gluten, _dairy, _lactose, _shellfish}: (
    'Gluten-free, dairy-free, lactose-free and “no shellfish” here are '
        'preferences.',
    'ללא גלוטן, ללא חלב, ״ללא לקטוז״ ו״בלי פירות ים״ הם כאן העדפות.',
  ),
};

/// The whole safety text around [sentence], naming the intolerance when
/// lactose-free is among the choice.
_Copy _safetyAround(_Copy sentence, {required bool lactose}) => (
  'This app reads menus, not kitchens. ${sentence.$1} Do not rely on this '
      'app if you have ${lactose ? 'a lactose intolerance, ' : ''}coeliac '
      'disease, an allergy or any medical diet. It cannot see '
      'cross-contamination, a shared fryer, or an ingredient the menu does '
      'not list. Always ask the restaurant.',
  'האפליקציה קוראת תפריטים, לא מטבחים. ${sentence.$2} אין להסתמך על '
      'האפליקציה במקרה של ${lactose ? 'אי-סבילות ללקטוז, ' : ''}צליאק, '
      'אלרגיה או תזונה רפואית. היא לא רואה זיהום צולב, מטגנת משותפת או '
      'מרכיב שלא כתוב בתפריט. תמיד כדאי לשאול במסעדה.',
);

/// What the app asks on a menu that says it makes no changes, for a dish
/// with one thing in the way.
const Map<CarbFact, _Copy> _noChanges = {
  CarbFact.inBread: (
    'Could I have it on a plate, without the bread?',
    'אפשר לקבל את המנה בצלחת, בלי הלחם?',
  ),
  CarbFact.fixedCarbSide: (
    'Could I have a salad or vegetables instead of the side?',
    'אפשר לקבל סלט או ירקות במקום התוספת?',
  ),
  CarbFact.carbBaseOrTopping: (
    'Could I have it without the starchy part, such as mash, rice or '
        'croutons?',
    'אפשר לקבל את המנה בלי הפחמימה שבה, כמו פירה, אורז או קרוטונים?',
  ),
  CarbFact.sweetSauceSeparable: (
    'Could I have it without the sweet sauce, or with the sauce on the side?',
    'אפשר לקבל את המנה בלי הרוטב המתוק, או עם הרוטב בצד?',
  ),
  CarbFact.adjustableDrink: (
    'Could I have it with cream or unsweetened almond milk, and no sugar?',
    'אפשר לקבל את המשקה עם שמנת או חלב שקדים לא ממותק, בלי סוכר?',
  ),
};

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

/// A preference that avoids [group].
DietProfile _avoiding(FactGroup group) => switch (group) {
  FactGroup.dairy => DietProfile.dairyFree,
  FactGroup.gluten => DietProfile.glutenFree,
  FactGroup.grains || FactGroup.legumes => DietProfile.paleo,
  FactGroup.meat ||
  FactGroup.fishSeafood ||
  FactGroup.gelatin => DietProfile.vegetarian,
  FactGroup.shellfish => DietProfile.noShellfish,
  FactGroup.egg || FactGroup.honey => DietProfile.vegan,
  FactGroup.addedSugar => DietProfile.noAddedSugar,
  FactGroup.refinedGrain ||
  FactGroup.deepFried ||
  FactGroup.processedMeat => DietProfile.wholeFood,
};

/// What the app says to the waiter about a dish of [facts], on an English
/// menu and on a Hebrew one. With [noChanges] the menu says that it makes
/// none.
_Copy _said(
  DishFacts facts,
  Set<DietProfile> profiles, {
  bool noChanges = false,
}) {
  String on(String name) => judgeByPreferences(
    Menu(
      venueRef: const VenueRef(source: MenuSource.scan, platformId: 'x'),
      currency: 'ILS',
      fetchedAt: DateTime.utc(2026, 12, 23),
      categories: <MenuCategory>[
        MenuCategory(
          id: 'c',
          name: '',
          dishes: <Dish>[
            if (noChanges)
              const Dish(
                id: 'n',
                name: 'לא ניתן לבצע שינויים במנות',
                description: '',
                price: 0,
                options: <DishOption>[],
              ),
            Dish(
              id: 'd',
              name: name,
              description: '',
              price: 0,
              options: const <DishOption>[],
            ),
          ],
        ),
      ],
    ),
    menuFacts({'d': facts}),
    profiles,
  ).analysis.dishes.singleWhere((dish) => dish.dishId == 'd').modification!;
  return (on('Chicken salad'), on('סלט עוף'));
}

void main() {
  test("the owner's words on bread (D80)", () {
    expect(dietAskForPlateHe, 'יש את זה בצלחת?');
    expect(dietAskForPlateEn, 'Do you have this on a plate?');
    expect(
      _he.dietBreadIsTheDish,
      'הלחם הוא חלק מהמנה. אפשר לחפש בתפריט סלט או צלחת דומים.',
    );
    expect(
      _en.dietBreadIsTheDish,
      'The bread is part of the dish. Look for a similar salad or plate on '
      'the menu.',
    );
  });

  group('the wording the owner approved on 2026-12-23 (issue #841)', () {
    for (final group in FactGroup.values) {
      test('for ${group.wire}: leaving it out, asking, and the reason', () {
        final profiles = {_avoiding(group)};

        expect(
          _said(dishFacts(groups: {group: FactRole.removable}), profiles),
          _withoutGroup[group],
        );
        expect(
          _said(dishFacts(groups: {group: FactRole.possible}), profiles),
          _askGroup[group],
        );
        final reason = IngredientReason(group, possible: true);
        expect((
          dietReasonText(_en, reason),
          dietReasonText(_he, reason),
        ), _notWritten[group]);
      });
    }

    test("the menu's own words, whatever they are", () {
      for (final word in ['milk', 'גבינת פטה', r'a$b']) {
        DishFacts holding({Set<FactGroup> optionExists = const {}}) =>
            dishFacts(
              groups: {FactGroup.dairy: FactRole.removable},
              evidence: {FactGroup.dairy: word},
              optionExists: optionExists,
            );

        expect(_said(holding(), {DietProfile.dairyFree}), (
          'Without $word',
          'בלי $word',
        ));
        expect(
          _said(holding(optionExists: {FactGroup.dairy}), {
            DietProfile.dairyFree,
          }),
          ('The option without $word, please', 'את האפשרות בלי $word, בבקשה'),
        );
      }
    });

    test('a dish that comes in bread, with a plate version and without', () {
      expect(
        _said(
          dishFacts(
            groups: {FactGroup.gluten: FactRole.removable},
            optionExists: {FactGroup.gluten},
            carbFacts: {CarbFact.ketoCore, CarbFact.inBread},
            carbLoad: CarbLoad.moderate,
          ),
          {DietProfile.glutenFree},
        ),
        ('The plate version, please', 'את המנה בצלחת, בבקשה'),
      );
      expect(
        _said(
          dishFacts(
            carbFacts: {CarbFact.ketoCore, CarbFact.inBread},
            carbLoad: CarbLoad.moderate,
          ),
          {DietProfile.lowCarb},
        ),
        ('Without the bread, on a plate', 'בלי הלחם, בצלחת'),
      );
    });

    test('low carb: a starch beside the dish, and over or under it', () {
      _Copy lowCarb(CarbFact fact) => _said(
        dishFacts(
          carbFacts: {CarbFact.ketoCore, fact},
          carbLoad: CarbLoad.moderate,
        ),
        {DietProfile.lowCarb},
      );

      expect(lowCarb(CarbFact.fixedCarbSide), (
        'Swap the side for a salad or vegetables, or have half of it',
        'להחליף את התוספת בסלט או בירקות, או לקבל חצי ממנה',
      ));
      expect(lowCarb(CarbFact.carbBaseOrTopping), (
        'Without the starchy part, such as mash, rice or croutons',
        'בלי הפחמימה שבמנה, כמו פירה, אורז או קרוטונים',
      ));
    });

    test('high protein: too little of it', () {
      expect(
        _said(dishFacts(proteinLevel: ProteinLevel.medium), {
          DietProfile.highProtein,
        }),
        (
          'Can I add a protein, or have more of the one in the dish?',
          'אפשר להוסיף חלבון, או להגדיל את כמות החלבון במנה?',
        ),
      );
    });

    test('a dish the menu says too little of is asked about once, with '
        "keto among the choice too, and Keton's own line stays", () {
      final facts = dishFacts(carbFacts: {CarbFact.missingInfo});

      for (final profiles in [
        {DietProfile.vegan},
        {DietProfile.lowCarb},
        {DietProfile.keto, DietProfile.vegan},
      ]) {
        expect(_said(facts, profiles), (
          'What is in this dish?',
          'מה יש במנה הזאת?',
        ), reason: '$profiles');
      }
      expect(ketonWaiterLinesEn['missing_info'], 'Ask what the dish contains');
      expect(ketonWaiterLinesHe['missing_info'], 'לברר מה המנה מכילה');
    });

    test('the remarks', () {
      for (final MapEntry(key: note, value: copy) in _notes.entries) {
        expect((dietNoteText(_en, note), dietNoteText(_he, note)), copy);
      }
    });

    test('the remarks approved with the rules (issue #843)', () {
      for (final MapEntry(key: note, value: copy) in _laterNotes.entries) {
        expect((
          dietNoteText(_en, note, dairy: 'mozzarella'),
          dietNoteText(_he, note, dairy: 'מוצרלה'),
        ), copy);
      }
    });

    test('every remark is approved', () {
      expect({..._notes.keys, ..._laterNotes.keys}, DietNote.values.toSet());
    });

    test('the short reasons', () {
      for (final MapEntry(key: reason, value: copy) in _reasons.entries) {
        expect((
          dietReasonText(_en, reason),
          dietReasonText(_he, reason),
        ), copy);
      }
    });

    test('the safety text of lactose-free, no shellfish, and both', () {
      for (final MapEntry(key: chosen, value: copy) in _safety.entries) {
        expect((
          dietSafetyText(_en, chosen),
          dietSafetyText(_he, chosen),
        ), copy);
      }
    });
  });

  group('the wording the owner approved on 2026-12-23 (issue #872)', () {
    test('a menu that makes no changes: the question for each change', () {
      for (final MapEntry(key: fact, value: copy) in _noChanges.entries) {
        final drink = fact == CarbFact.adjustableDrink;
        final sauce = fact == CarbFact.sweetSauceSeparable;
        final facts = dishFacts(
          itemType: drink ? DishItemType.drink : DishItemType.dish,
          groups: {if (sauce) FactGroup.addedSugar: FactRole.removable},
          carbFacts: {if (!drink) CarbFact.ketoCore, fact},
          carbLoad: CarbLoad.moderate,
        );
        expect(
          _said(facts, {DietProfile.keto, DietProfile.vegan}, noChanges: true),
          copy,
          reason: fact.wire,
        );
      }
    });

    test('a menu that makes no changes: leaving out an ingredient', () {
      expect(
        _said(
          dishFacts(
            groups: {FactGroup.dairy: FactRole.removable},
            evidence: {FactGroup.dairy: 'פטה'},
          ),
          {DietProfile.dairyFree},
          noChanges: true,
        ),
        ('Could I have it without פטה?', 'אפשר לקבל את המנה בלי פטה?'),
      );
    });

    test('the safety text of every choice among the four', () {
      expect({..._safety.keys, ..._safetyMixes.keys}, hasLength(15));
      for (final MapEntry(key: chosen, value: copy) in _safetyMixes.entries) {
        expect(
          (dietSafetyText(_en, chosen), dietSafetyText(_he, chosen)),
          _safetyAround(copy, lactose: chosen.contains(_lactose)),
          reason: '$chosen',
        );
      }
    });
  });
}
