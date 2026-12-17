// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/widgets/engine_chip.dart';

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
  group('EngineChip', () {
    testWidgets('build shows "Keton" and " 0.4" from a ModelEngine stamp, '
        'with its own semantic label and no tooltip (issue #528)', (
      tester,
    ) async {
      // Arrange
      await _pump(
        tester,
        const EngineChip(
          engine: ModelEngine(model: 'keton', version: '0.4'),
        ),
      );

      // Act & Assert
      expect(find.text('Keton'), findsOneWidget);
      expect(find.text(' 0.4'), findsOneWidget);
      expect(find.byIcon(Icons.memory), findsOneWidget);
      expect(find.byType(Tooltip), findsNothing);
      expect(
        find.bySemanticsLabel('Keton classifier, version 0.4'),
        findsOneWidget,
      );
    });

    testWidgets('build reads the name and version from the stamp, so '
        'keton 0.5 reads "Keton 0.5" (issue #528)', (tester) async {
      // Arrange
      await _pump(
        tester,
        const EngineChip(
          engine: ModelEngine(model: 'keton', version: '0.5'),
        ),
      );

      // Act & Assert
      expect(find.text('Keton'), findsOneWidget);
      expect(find.text(' 0.5'), findsOneWidget);
      expect(find.text(' 0.4'), findsNothing);
      expect(
        find.bySemanticsLabel('Keton classifier, version 0.5'),
        findsOneWidget,
      );
    });

    testWidgets('build shows the Keton chip with its Hebrew semantic label '
        'in the he locale (issue #528)', (tester) async {
      // Arrange
      await _pump(
        tester,
        const EngineChip(
          engine: ModelEngine(model: 'keton', version: '0.4'),
        ),
        locale: const Locale('he'),
      );

      // Act & Assert: the name and version come from the stamp in either
      // language; only the screen-reader phrase is translated.
      expect(find.text('Keton'), findsOneWidget);
      expect(find.text(' 0.4'), findsOneWidget);
      expect(find.byType(Tooltip), findsNothing);
      expect(find.bySemanticsLabel('מסווג Keton, גרסה 0.4'), findsOneWidget);
    });

    testWidgets('in the he locale the chip reads "Keton 0.4" left to right, '
        'the icon at the right-hand start (issue #582)', (tester) async {
      // Arrange
      await _pump(
        tester,
        const Center(
          child: EngineChip(
            engine: ModelEngine(model: 'keton', version: '0.4'),
          ),
        ),
        locale: const Locale('he'),
      );

      // Act
      final name = tester.getRect(find.text('Keton'));
      final version = tester.getRect(find.text(' 0.4'));
      final icon = tester.getRect(find.byIcon(Icons.memory));

      // Assert: the name comes first, read left to right, and the icon
      // stays at the start of a right-to-left screen.
      expect(name.right, lessThanOrEqualTo(version.left));
      expect(icon.left, greaterThanOrEqualTo(version.right));
    });

    testWidgets('in the en locale the icon leads "Keton 0.4" from the left '
        '(issue #582)', (tester) async {
      // Arrange
      await _pump(
        tester,
        const Center(
          child: EngineChip(
            engine: ModelEngine(model: 'keton', version: '0.4'),
          ),
        ),
      );

      // Act
      final name = tester.getRect(find.text('Keton'));
      final version = tester.getRect(find.text(' 0.4'));
      final icon = tester.getRect(find.byIcon(Icons.memory));

      // Assert
      expect(icon.right, lessThanOrEqualTo(name.left));
      expect(name.right, lessThanOrEqualTo(version.left));
    });

    testWidgets('in the he locale the Rules label keeps the ambient '
        'right-to-left direction (issue #582)', (tester) async {
      // Arrange
      await _pump(
        tester,
        const Center(
          child: EngineChip(
            engine: RulesEngine(reason: MenuAnalysisFailureReason.offline),
          ),
        ),
        locale: const Locale('he'),
      );

      // Act
      final label = tester.getRect(find.text('כללים'));
      final icon = tester.getRect(find.byIcon(Icons.rule));

      // Assert
      expect(icon.left, greaterThanOrEqualTo(label.right));
      expect(
        Directionality.of(tester.element(find.text('כללים'))),
        TextDirection.rtl,
      );
    });

    testWidgets('the Keton chip takes its colour from ColorScheme.tertiary '
        '(issue #528)', (tester) async {
      // Arrange
      await _pump(
        tester,
        const EngineChip(
          engine: ModelEngine(model: 'keton', version: '0.4'),
        ),
      );
      final scheme = Theme.of(tester.element(find.byType(EngineChip)))
          .colorScheme;

      // Act
      final icon = tester.widget<Icon>(find.byIcon(Icons.memory));

      // Assert
      expect(icon.color, scheme.tertiary);
    });

    testWidgets(
      'build shows engineChipRules and the rulesNotVerifiedHint tooltip, '
      'no reason phrase (issue #169)',
      (tester) async {
        // Arrange
        await _pump(
          tester,
          const EngineChip(
            engine: RulesEngine(
              reason: MenuAnalysisFailureReason.notConfigured,
            ),
          ),
        );

        // Act
        final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));

        // Assert: the chip carries only "Rules" plus the tooltip. The
        // reason lives beside this chip in `RulesReasonBanner` now; the
        // chip and the banner used to say the same thing twice.
        expect(find.text('Rules'), findsOneWidget);
        expect(find.textContaining('not configured'), findsNothing);
        expect(find.byType(Icon), findsOneWidget);
        expect(tooltip.message, 'Rule-based result, not checked by Keton.');
        expect(
          find.bySemanticsLabel('Rule-based result, not checked by Keton.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'the chip carries no reason phrase regardless of the RulesEngine reason',
      (tester) async {
        for (final reason in MenuAnalysisFailureReason.values) {
          await _pump(tester, EngineChip(engine: RulesEngine(reason: reason)));

          // Assert: no `(reason)` phrase in either language on any reason
          // — the banner owns that copy now (issue #169).
          final withParens = tester
              .widgetList<Text>(find.byType(Text))
              .map((t) => t.data ?? '')
              .where((d) => d.startsWith(' ('));
          expect(
            withParens,
            isEmpty,
            reason:
                'RulesEngine reason $reason must not restate the reason '
                'on the chip',
          );
        }
      },
    );

    testWidgets('build shows the Hebrew "Rules" label in the he locale', (
      tester,
    ) async {
      // Arrange
      await _pump(
        tester,
        const EngineChip(
          engine: RulesEngine(reason: MenuAnalysisFailureReason.offline),
        ),
        locale: const Locale('he'),
      );

      // Act & Assert: no `(reason)` phrase; only the engine name.
      expect(find.text('כללים'), findsOneWidget);
      expect(find.textContaining(' ('), findsNothing);
    });
  });
}
