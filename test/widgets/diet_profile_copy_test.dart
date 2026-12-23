import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

void main() {
  group('diet profile copy (D64)', () {
    test('every profile has its own name and line in both languages', () {
      for (final l10n in [_en, _he]) {
        final names = {
          for (final p in DietProfile.values) dietProfileName(l10n, p),
        };
        final hints = {
          for (final p in DietProfile.values) dietProfileHint(l10n, p),
        };
        expect(names, hasLength(DietProfile.values.length));
        expect(hints, hasLength(DietProfile.values.length));
      }
    });

    test('the two profiles added after the mockup read as the owner wrote '
        'them', () {
      expect(dietProfileName(_en, DietProfile.lactoseFree), 'Lactose-free');
      expect(
        dietProfileHint(_en, DietProfile.lactoseFree),
        'Butter and hard cheese are fine',
      );
      expect(dietProfileName(_he, DietProfile.lactoseFree), 'ללא לקטוז');
      expect(
        dietProfileHint(_he, DietProfile.lactoseFree),
        'חמאה וגבינה קשה זה בסדר',
      );
      expect(dietProfileName(_en, DietProfile.noShellfish), 'No shellfish');
      expect(
        dietProfileHint(_en, DietProfile.noShellfish),
        'No shrimp, squid or mussels',
      );
      expect(dietProfileName(_he, DietProfile.noShellfish), 'בלי פירות ים');
      expect(
        dietProfileHint(_he, DietProfile.noShellfish),
        'בלי שרימפס, קלמרי או מולים',
      );
    });

    test('the line under the list counts the choice', () {
      expect(_en.dietPreferencesPicked(0), 'Pick at least one.');
      expect(_en.dietPreferencesPicked(1), '1 picked.');
      expect(_en.dietPreferencesPicked(2), '2 picked. A dish has to fit both.');
      expect(
        _en.dietPreferencesPicked(3),
        '3 picked. A dish has to fit all of them.',
      );
      expect(_he.dietPreferencesPicked(2), 'נבחרו 2. מנה צריכה להתאים לשתיהן.');
      expect(
        _he.dietPreferencesPicked(13),
        'נבחרו 13. מנה צריכה להתאים לכולן.',
      );
    });
  });

  group('dietSafetyText (docs/DIET_PROFILES.md section 13)', () {
    const both = {DietProfile.dairyFree, DietProfile.glutenFree};

    test('is the approved Hebrew, word for word, for gluten-free with '
        'dairy-free', () {
      expect(
        dietSafetyText(_he, both),
        'האפליקציה קוראת תפריטים, לא מטבחים. ללא גלוטן וללא חלב הם כאן '
        'העדפות. אין להסתמך על האפליקציה במקרה של צליאק, אלרגיה או תזונה '
        'רפואית. היא לא רואה זיהום צולב, מטגנת משותפת או מרכיב שלא כתוב '
        'בתפריט. תמיד כדאי לשאול במסעדה.',
      );
    });

    test('is its English source for the same pair', () {
      expect(
        dietSafetyText(_en, both),
        'This app reads menus, not kitchens. Gluten-free and dairy-free here '
        'are preferences. Do not rely on this app if you have coeliac '
        'disease, an allergy or any medical diet. It cannot see '
        'cross-contamination, a shared fryer, or an ingredient the menu does '
        'not list. Always ask the restaurant.',
      );
    });

    test('names only the chosen ones of the four', () {
      expect(
        dietSafetyText(_en, {DietProfile.noShellfish, DietProfile.vegan}),
        contains('kitchens. “No shellfish” here is a preference. Do'),
      );
      expect(
        dietSafetyText(_he, {DietProfile.lactoseFree}),
        contains('מטבחים. ״ללא לקטוז״ היא כאן העדפה. אין'),
      );
      expect(
        dietSafetyText(_en, dietSafetyProfiles.toSet()),
        contains(
          'Gluten-free, dairy-free, lactose-free and “no shellfish” here are '
          'preferences.',
        ),
      );
      expect(
        dietSafetyText(_he, dietSafetyProfiles.toSet()),
        contains(
          'ללא גלוטן, ללא חלב, ״ללא לקטוז״ ו״בלי פירות ים״ הם כאן העדפות.',
        ),
      );
    });

    test('is absent when none of the four is chosen', () {
      final others = DietProfile.values.toSet()..removeAll(dietSafetyProfiles);
      expect(dietSafetyText(_en, others), isNull);
      expect(dietSafetyText(_en, const {}), isNull);
    });
  });
}
