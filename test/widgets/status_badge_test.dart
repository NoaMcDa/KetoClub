// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/widgets/status_badge.dart';

/// Pumps [child] inside a localised [MaterialApp] and a [Scaffold], the
/// shape every widget test in `test/widgets/` uses.
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('en'),
}) {
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('StatusBadge', () {
    testWidgets('build renders an icon alongside the label for every verdict', (
      tester,
    ) async {
      for (final verdict in DishVerdict.values) {
        // Arrange
        await _pump(tester, StatusBadge(verdict: verdict));

        // Act
        final icons = find.byType(Icon);
        final texts = find.byType(Text);

        // Assert: the icon is never the only signal — a colour-blind user
        // must be able to read the same verdict from the text alone.
        expect(icons, findsOneWidget);
        expect(texts, findsOneWidget);
      }
    });

    testWidgets(
      'build shows the verdictOrderAsIs label, uppercased, for orderAsIs',
      (tester) async {
        // Arrange
        await _pump(tester, const StatusBadge(verdict: DishVerdict.orderAsIs));

        // Act & Assert: the pill is uppercase per the artboard's `.pill`
        // class, but the label text itself stays sentence-case in the
        // ARB file — only the display transforms it.
        expect(find.text('ORDER AS-IS'), findsOneWidget);
      },
    );

    testWidgets(
      'build shows the verdictModifiable label, uppercased, for modifiable',
      (tester) async {
        // Arrange
        await _pump(tester, const StatusBadge(verdict: DishVerdict.modifiable));

        // Act & Assert
        expect(find.text('WITH CHANGES'), findsOneWidget);
      },
    );

    testWidgets(
      'build shows the verdictNonKeto label, uppercased, for nonKeto',
      (tester) async {
        // Arrange
        await _pump(tester, const StatusBadge(verdict: DishVerdict.nonKeto));

        // Act & Assert
        expect(find.text('SKIP'), findsOneWidget);
      },
    );

    testWidgets('build shows the Hebrew label in the he locale', (
      tester,
    ) async {
      // Arrange
      await _pump(
        tester,
        const StatusBadge(verdict: DishVerdict.nonKeto),
        locale: const Locale('he'),
      );

      // Act & Assert: Hebrew has no letter case, so the ARB text is shown
      // verbatim.
      expect(find.text('לדלג'), findsOneWidget);
    });

    testWidgets('in Hebrew no pill lays its label out a second time at its '
        'own width, which in a browser broke "לא מתאים" in two (#800)', (
      tester,
    ) async {
      for (final badge in [
        for (final verdict in DishVerdict.values) ...[
          StatusBadge(verdict: verdict),
          StatusBadge.byPreferences(verdict: verdict),
        ],
        const HighProteinBadge(),
        const UnclassifiedBadge(),
        const ProvisionalBadge(),
      ]) {
        // Arrange and act
        await _pump(tester, badge, locale: const Locale('he'));

        // Assert: only a left-aligned text keeps the unbounded layout; a
        // test's own fonts do not round, so the break itself cannot be
        // seen here.
        final label = tester.widget<Text>(find.byType(Text));
        expect(label.textAlign, TextAlign.left, reason: label.data);
        expect(
          Directionality.of(tester.element(find.byType(Text))),
          TextDirection.rtl,
        );
      }
    });

    testWidgets('build carries a Semantics label naming the verdict for screen '
        'readers', (tester) async {
      // Arrange
      await _pump(tester, const StatusBadge(verdict: DishVerdict.modifiable));

      // Act & Assert
      expect(find.bySemanticsLabel('Verdict: With changes'), findsOneWidget);
    });

    testWidgets(
      'build does not overflow at a 2x text scale (architecture.md §8.3)',
      (tester) async {
        for (final verdict in DishVerdict.values) {
          // Arrange: a narrow, phone-width host so a doubled label has the
          // least room to grow into — the realistic worst case for the
          // large-text audit, not the wide default test surface.
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(2)),
                    child: SizedBox(
                      width: 160,
                      child: StatusBadge(verdict: verdict),
                    ),
                  ),
                ),
              ),
            ),
          );

          // Assert: no RenderFlex overflow exception was thrown.
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets('build paints the pill background from VerdictColors.pill, not '
        'VerdictColors.rail', (tester) async {
      // Arrange: green and amber render their pill on the loud base
      // colour; red renders its pill on its own tint instead — a
      // deliberate difference the artboard makes (VerdictTone's own doc
      // comment explains why).
      await _pump(tester, const StatusBadge(verdict: DishVerdict.nonKeto));

      // Act
      final decoration =
          tester.widget<DecoratedBox>(find.byType(DecoratedBox)).decoration
              as BoxDecoration;
      final tone = VerdictColors.light().red;

      // Assert
      expect(decoration.color, tone.pill);
      expect(decoration.color, isNot(tone.rail));
    });
  });

  group('UnclassifiedBadge', () {
    testWidgets('build shows an icon and the uppercased label', (tester) async {
      // Arrange & Act
      await _pump(tester, const UnclassifiedBadge());

      // Assert
      expect(find.byType(Icon), findsOneWidget);
      expect(find.text('NOT CLASSIFIED'), findsOneWidget);
    });

    testWidgets('build shows the Hebrew label under the he locale', (
      tester,
    ) async {
      // Arrange & Act
      await _pump(
        tester,
        const UnclassifiedBadge(),
        locale: const Locale('he'),
      );

      // Assert
      expect(find.text('לא סווג'), findsOneWidget);
    });
  });
}
