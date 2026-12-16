// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/state/place_memory_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/dish_feedback_sheet.dart';

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

/// Opens [sheet] the way the menu screen does, from a button, so Save and
/// Forget can close it.
Future<void> _open(
  WidgetTester tester,
  DishFeedbackSheet sheet, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showKetoClubSheet<void>(
              context: context,
              builder: (_) => sheet,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('DishFeedbackSheet (issue #655)', () {
    testWidgets('asks how the dish was, says the answer stays on the '
        'device, and cannot save before an answer is chosen', (tester) async {
      // Arrange
      DishFeedback? saved;
      await _open(
        tester,
        DishFeedbackSheet(
          dishName: 'Entrecote',
          onSave: (value) => saved = value,
        ),
      );

      // Assert
      expect(find.text(_en.myPlacesFeedbackTitle('Entrecote')), findsOne);
      expect(find.text(_en.myPlacesFeedbackPrivacy), findsOneWidget);
      expect(find.text(_en.myPlacesFeedbackClear), findsNothing);
      final save = find.widgetWithText(FilledButton, _en.myPlacesFeedbackSave);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      // The usual-order switch waits for "It worked".
      expect(
        tester
            .widget<SwitchListTile>(find.byKey(dishFeedbackUsualKey))
            .onChanged,
        isNull,
      );
      // No share switch and no wrong-verdict link: they need a backend.
      expect(find.textContaining('Share'), findsNothing);
      expect(find.textContaining('wrong'), findsNothing);
      expect(saved, isNull);
    });

    testWidgets('"It worked" with a line and the usual switch saves all '
        'three, trimmed, and closes', (tester) async {
      // Arrange
      DishFeedback? saved;
      await _open(
        tester,
        DishFeedbackSheet(
          dishName: 'Entrecote',
          initialWaiterLine: 'Replace the fries with salad.',
          onSave: (value) => saved = value,
        ),
      );

      // Act
      await tester.tap(find.byKey(dishFeedbackWorkedKey));
      await tester.pump();
      await tester.enterText(
        find.byKey(dishFeedbackWaiterFieldKey),
        '  Salad instead of fries, please.  ',
      );
      await tester.enterText(find.byKey(dishFeedbackNoteFieldKey), ' Good ');
      await tester.tap(find.byKey(dishFeedbackUsualKey));
      await tester.pump();
      await tester.ensureVisible(find.text(_en.myPlacesFeedbackSave));
      await tester.tap(find.text(_en.myPlacesFeedbackSave));
      await tester.pumpAndSettle();

      // Assert
      expect(saved, (
        worked: true,
        waiterLine: 'Salad instead of fries, please.',
        note: 'Good',
        asUsual: true,
      ));
      expect(find.byType(DishFeedbackSheet), findsNothing);
    });

    testWidgets('"It did not" turns the usual switch off and saves it off', (
      tester,
    ) async {
      // Arrange
      DishFeedback? saved;
      await _open(
        tester,
        DishFeedbackSheet(
          dishName: 'Kebab',
          initialWorked: true,
          initialUsual: true,
          onSave: (value) => saved = value,
          onClear: () {},
        ),
      );
      expect(
        tester.widget<SwitchListTile>(find.byKey(dishFeedbackUsualKey)).value,
        isTrue,
      );

      // Act
      await tester.tap(find.byKey(dishFeedbackDidNotWorkKey));
      await tester.pump();

      // Assert
      expect(
        tester.widget<SwitchListTile>(find.byKey(dishFeedbackUsualKey)).value,
        isFalse,
      );

      // Act
      await tester.ensureVisible(find.text(_en.myPlacesFeedbackSave));
      await tester.tap(find.text(_en.myPlacesFeedbackSave));
      await tester.pumpAndSettle();

      // Assert
      expect(saved!.worked, isFalse);
      expect(saved!.asUsual, isFalse);
    });

    testWidgets('an earlier answer is shown and can be forgotten', (
      tester,
    ) async {
      // Arrange
      var cleared = 0;
      await _open(
        tester,
        DishFeedbackSheet(
          dishName: 'Kebab',
          initialWorked: false,
          initialNote: 'Breadcrumbs.',
          onSave: (_) {},
          onClear: () => cleared++,
        ),
      );
      expect(find.text('Breadcrumbs.'), findsOneWidget);
      final choice = tester.getSemantics(find.byKey(dishFeedbackDidNotWorkKey));
      expect(choice.flagsCollection.isSelected.toBoolOrNull(), isTrue);

      // Act
      await tester.ensureVisible(find.text(_en.myPlacesFeedbackClear));
      await tester.tap(find.text(_en.myPlacesFeedbackClear));
      await tester.pumpAndSettle();

      // Assert
      expect(cleared, 1);
      expect(find.byType(DishFeedbackSheet), findsNothing);
    });

    testWidgets('in Hebrew the sheet reads right to left', (tester) async {
      // Act
      await _open(
        tester,
        DishFeedbackSheet(dishName: 'סטייק', onSave: (_) {}),
        locale: const Locale('he'),
      );

      // Assert
      expect(find.text(_he.myPlacesFeedbackWorked), findsOneWidget);
      final worked = tester.getCenter(find.byKey(dishFeedbackWorkedKey));
      final didNot = tester.getCenter(find.byKey(dishFeedbackDidNotWorkKey));
      // The first choice sits at the right in a right-to-left row.
      expect(worked.dx, greaterThan(didNot.dx));
    });
  });
}
