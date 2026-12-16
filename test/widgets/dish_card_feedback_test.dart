import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/dish_card.dart';

final AppLocalizations _en = AppLocalizationsEn();

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

DishRow _row(DishVerdict? verdict) => DishRow(
  dish: const Dish(
    id: 'd1',
    name: 'Entrecote',
    description: '',
    price: 98,
    options: <DishOption>[],
  ),
  category: 'Grill',
  analysis: verdict == null
      ? null
      : AnalysedDish(
          dishId: 'd1',
          name: 'Entrecote',
          verdict: verdict,
          why: 'Comes with fries.',
          modification: verdict == DishVerdict.modifiable
              ? 'Salad instead of fries.'
              : null,
        ),
);

/// The card's "How did it go?" icon.
final Finder _action = find.bySemanticsLabel(
  _en.myPlacesFeedbackSemanticLabel('Entrecote'),
);

void main() {
  group('DishCard feedback (issue #655)', () {
    for (final verdict in [DishVerdict.orderAsIs, DishVerdict.modifiable]) {
      testWidgets('a ${verdict.name} dish offers "How did it go?" and the '
          'tap hands over the row', (tester) async {
        // Arrange
        final opened = <DishRow>[];
        final row = _row(verdict);
        await _pump(
          tester,
          DishCard(
            row: row,
            localeTag: 'en',
            onShowScript: (_) {},
            onFeedback: opened.add,
          ),
        );

        // Act
        await tester.tap(_action);

        // Assert
        expect(opened, [row]);
      });
    }

    testWidgets('a red dish and an unjudged dish offer no feedback action', (
      tester,
    ) async {
      for (final verdict in [DishVerdict.nonKeto, null]) {
        await _pump(
          tester,
          DishCard(
            row: _row(verdict),
            localeTag: 'en',
            onShowScript: (_) {},
            onFeedback: (_) {},
          ),
        );
        expect(_action, findsNothing, reason: '$verdict');
      }
    });

    testWidgets('with no onFeedback the card is as it was', (tester) async {
      await _pump(
        tester,
        DishCard(
          row: _row(DishVerdict.orderAsIs),
          localeTag: 'en',
          onShowScript: (_) {},
          worked: true,
        ),
      );
      expect(_action, findsNothing);
      expect(find.text(_en.myPlacesDishWorked), findsNothing);
    });

    testWidgets('a marked dish shows what was said in place of the action, '
        'and the row opens the sheet again', (tester) async {
      // Arrange
      final opened = <DishRow>[];
      Future<void> pumpWith({required bool worked, bool usual = false}) =>
          _pump(
            tester,
            DishCard(
              row: _row(DishVerdict.modifiable),
              localeTag: 'en',
              onShowScript: (_) {},
              worked: worked,
              isUsual: usual,
              onFeedback: opened.add,
            ),
          );

      // Act & Assert: worked.
      await pumpWith(worked: true);
      expect(find.text(_en.myPlacesDishWorked), findsOneWidget);
      expect(_action, findsNothing);
      await tester.tap(find.text(_en.myPlacesDishWorked));
      expect(opened, hasLength(1));

      // The usual order says so.
      await pumpWith(worked: true, usual: true);
      expect(find.text(_en.myPlacesDishUsual), findsOneWidget);

      // Did not work.
      await pumpWith(worked: false);
      expect(find.text(_en.myPlacesDishDidNotWork), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          _en.myPlacesOutcomeSemanticLabel(
            _en.myPlacesDishDidNotWork,
            'Entrecote',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the feedback action sits beside the note icon', (
      tester,
    ) async {
      await _pump(
        tester,
        DishCard(
          row: _row(DishVerdict.orderAsIs),
          localeTag: 'en',
          onShowScript: (_) {},
          onEditNote: (_) {},
          onFeedback: (_) {},
        ),
      );
      expect(_action, findsOneWidget);
      expect(find.byIcon(Icons.note_add_outlined), findsOneWidget);
    });
  });

  group('DishCard confirmations (issue #656)', () {
    testWidgets('shows how many diners shared that the dish worked', (
      tester,
    ) async {
      // Act
      await _pump(
        tester,
        DishCard(
          row: _row(DishVerdict.orderAsIs),
          localeTag: 'en',
          onShowScript: (_) {},
          confirmations: 3,
        ),
      );

      // Assert
      expect(find.byKey(const ValueKey('dishCardConfirmations')), findsOne);
      expect(find.text(_en.dishConfirmedCount(3)), findsOneWidget);
    });

    testWidgets('shows nothing at 0, as before', (tester) async {
      // Act
      await _pump(
        tester,
        DishCard(
          row: _row(DishVerdict.modifiable),
          localeTag: 'en',
          onShowScript: (_) {},
        ),
      );

      // Assert
      expect(find.byKey(const ValueKey('dishCardConfirmations')), findsNothing);
    });
  });
}
