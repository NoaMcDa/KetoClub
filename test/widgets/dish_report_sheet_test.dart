// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/dish_report.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/dish_report_copy.dart';
import 'package:ketoclub/widgets/dish_report_sheet.dart';

final AppLocalizations _en = AppLocalizationsEn();

DishRow _row(DishVerdict? verdict) => DishRow(
  dish: const Dish(
    id: 'd1',
    name: 'Salad',
    description: '',
    price: 40,
    options: <DishOption>[],
  ),
  category: 'Starters',
  analysis: verdict == null
      ? null
      : AnalysedDish(
          dishId: 'd1',
          name: 'Salad',
          verdict: verdict,
          why: 'Why.',
          modification: verdict == DishVerdict.modifiable ? 'No bread.' : null,
        ),
);

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
}

void main() {
  group('Dish report sheet (issue #543)', () {
    test('offers only what can be wrong with the mark', () {
      const tail = [DishReportReason.misread, DishReportReason.other];

      expect(dishReportReasonsFor(DishVerdict.orderAsIs), [
        DishReportReason.unsuitable,
        ...tail,
      ]);
      expect(dishReportReasonsFor(DishVerdict.modifiable), [
        DishReportReason.unsuitable,
        DishReportReason.suitable,
        DishReportReason.waiterLine,
        ...tail,
      ]);
      expect(dishReportReasonsFor(DishVerdict.nonKeto), [
        DishReportReason.suitable,
        ...tail,
      ]);
      expect(dishReportReasonsFor(null), [
        DishReportReason.unsuitable,
        DishReportReason.suitable,
        ...tail,
      ]);
    });

    test('every reason and content has its own words, in both languages', () {
      for (final l10n in [_en, AppLocalizationsHe()]) {
        final reasons = {
          for (final reason in DishReportReason.values)
            dishReportReasonLabel(l10n, reason),
        };
        final contents = {
          for (final content in DishContent.values)
            dishContentLabel(l10n, content),
        };
        expect(reasons, hasLength(DishReportReason.values.length));
        expect(contents, hasLength(DishContent.values.length));
      }
    });

    testWidgets('sends the reason and what is in the dish', (tester) async {
      final sent = <(DishReportReason, Set<DishContent>)>[];
      await _pump(
        tester,
        DishReportSheet(
          row: _row(DishVerdict.orderAsIs),
          send: (reason, contains) async {
            sent.add((reason, contains));
            return const ReportFailed(ReportFailureReason.timeout);
          },
        ),
      );
      final send = find.byKey(dishReportSendKey);
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      expect(find.byType(FilterChip), findsNothing);

      await _tap(tester, find.text(_en.dishReportUnsuitable));
      await _tap(tester, find.text(_en.dishContentDairy));
      await _tap(tester, find.text(_en.dishContentEgg));
      await _tap(tester, find.text(_en.dishContentEgg));
      await _tap(tester, send);
      await tester.pumpAndSettle();

      expect(sent.single.$1, DishReportReason.unsuitable);
      expect(sent.single.$2, {DishContent.dairy});
      // A failure stays, and the diner may try again.
      expect(find.text(_en.reportFailureTimeout), findsOneWidget);

      // Another reason forgets what was said to be in it.
      await _tap(tester, find.text(_en.dishReportMisread));
      await _tap(tester, send);
      await tester.pumpAndSettle();
      expect(sent.last.$1, DishReportReason.misread);
      expect(sent.last.$2, isEmpty);
    });
  });

  group('DishCard flag (issue #543)', () {
    final flag = find.byTooltip(_en.dishReportAction);

    for (final verdict in [...DishVerdict.values, null]) {
      testWidgets('is on a dish shown as ${verdict?.name ?? 'not read'}', (
        tester,
      ) async {
        final opened = <DishRow>[];
        await _pump(
          tester,
          DishCard(
            row: _row(verdict),
            localeTag: 'en',
            onShowScript: (_) {},
            unclassified: verdict == null,
            onReport: opened.add,
          ),
        );

        await tester.tap(flag);

        expect(opened, [_row(verdict)]);
      });
    }

    testWidgets('is filled and does nothing once reported, and is absent '
        'where nothing can be sent or nothing was judged', (tester) async {
      DishCard card(
        DishVerdict? verdict, {
        ValueChanged<DishRow>? onReport,
        bool reported = false,
      }) => DishCard(
        row: _row(verdict),
        localeTag: 'en',
        onShowScript: (_) {},
        onReport: onReport,
        reported: reported,
      );
      await _pump(
        tester,
        card(
          DishVerdict.nonKeto,
          onReport: (_) => fail('already reported'),
          reported: true,
        ),
      );
      expect(find.byIcon(Icons.flag), findsOneWidget);
      expect(find.byTooltip(_en.dishReportDone), findsOneWidget);
      await tester.tap(find.byIcon(Icons.flag));

      await _pump(tester, card(DishVerdict.nonKeto));
      expect(find.byIcon(Icons.outlined_flag), findsNothing);

      await _pump(tester, card(null, onReport: (_) {}));
      expect(find.byIcon(Icons.outlined_flag), findsNothing);
    });
  });
}
