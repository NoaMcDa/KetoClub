import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/diet_rules.dart';
import 'package:ketoclub/widgets/diet_menu_copy.dart';

void main() {
  // The app's localizations load the names of the months; a plain test must.
  setUpAll(initializeDateFormatting);

  for (final l10n in <AppLocalizations>[
    AppLocalizationsEn(),
    AppLocalizationsHe(),
  ]) {
    group('Preference copy in ${l10n.localeName}', () {
      void expectDistinct(Iterable<String> texts) {
        expect(texts, everyElement(isNotEmpty));
        expect(texts.toSet(), hasLength(texts.length));
      }

      test('no two reasons for a menu without verdicts share copy', () {
        expectDistinct([
          for (final reason in MenuFactsFailureReason.values)
            menuFactsFailureMessage(l10n, reason),
        ]);
      });

      test('a spent pass names the day more menus come (D103)', () {
        final text = menuFactsFailureMessage(
          l10n,
          MenuFactsFailureReason.passSpent,
          againOn: DateTime(2027, 1, 23),
        );

        expect(text, contains('23'));
        expect(
          text,
          isNot(
            menuFactsFailureMessage(l10n, MenuFactsFailureReason.passSpent),
          ),
        );
      });

      test('every group of ingredients has a name of its own', () {
        expectDistinct([
          for (final group in FactGroup.values) factGroupName(l10n, group),
        ]);
      });

      test('every note has a sentence of its own', () {
        expectDistinct([
          for (final note in DietNote.values) dietNoteText(l10n, note),
        ]);
      });

      test('a little lactose is said of the cheese the menu names', () {
        final little = l10n.dietNoteLowLactose('');

        expect(
          dietNoteText(l10n, DietNote.lowLactose, dairy: 'מוצרלה'),
          'מוצרלה$little',
        );
        expect(
          dietNoteText(l10n, DietNote.lowLactose, dairy: 'mozzarella'),
          'Mozzarella$little',
        );
        expect(
          dietNoteText(l10n, DietNote.lowLactose),
          '${l10n.dietNoteLowLactoseCheese}$little',
        );
      });

      test("an ingredient names the menu's own words when it has them", () {
        final dairy = l10n.dietGroupDairy;

        expect(
          dietReasonText(
            l10n,
            const IngredientReason(FactGroup.dairy, evidence: 'פרמזן'),
          ),
          '$dairy: פרמזן',
        );
        expect(
          dietReasonText(l10n, const IngredientReason(FactGroup.dairy)),
          dairy,
        );
        expect(
          dietReasonText(
            l10n,
            const IngredientReason(FactGroup.dairy, possible: true),
          ),
          l10n.dietReasonPossible(dairy),
        );
      });

      test('a keto reason nobody wrote a line for still says carbs', () {
        expect(
          dietReasonText(l10n, const KetoReason('no such code')),
          l10n.dietReasonKeto(l10n.dietReasonCarbs),
        );
      });

      test('protein says how much, or that the menu does not say', () {
        String of(ProteinLevel level) =>
            dietReasonText(l10n, ProteinReason(level));

        expect(of(ProteinLevel.low), l10n.dietReasonProteinLow);
        expect(of(ProteinLevel.medium), l10n.dietReasonProteinMedium);
        expect(of(ProteinLevel.unknown), l10n.dietReasonUnknown);
        expect(
          dietReasonText(l10n, const UnknownContentsReason()),
          l10n.dietReasonUnknown,
        );
        expect(dietReasonText(l10n, const CarbsReason()), l10n.dietReasonCarbs);
      });
    });
  }
}
