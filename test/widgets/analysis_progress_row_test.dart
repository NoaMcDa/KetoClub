// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/widgets/analysis_progress_row.dart';
import 'package:ketoclub/widgets/comet_landing.dart';
import 'package:ketoclub/widgets/keto_loader.dart';

/// The English strings a test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings for the Locale('he') test.
final AppLocalizations _he = AppLocalizationsHe();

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
  group('AnalysisProgressRow', () {
    // Settling: the answer is on screen, so the wait is over (issue #626).
    for (final phase in [
      LoadPhase.idle,
      LoadPhase.fetching,
      LoadPhase.settling,
    ]) {
      testWidgets('build renders nothing for ${phase.name}', (tester) async {
        // Arrange
        await _pump(tester, AnalysisProgressRow(phase: phase));

        // Assert
        expect(find.byType(CometLanding), findsNothing);
        expect(find.byType(Text), findsNothing);
      });
    }

    testWidgets('a row that was waiting leaves nothing behind once the '
        'answer is in: no loader, no status and no semantics label (issue '
        '#626)', (tester) async {
      // Arrange: the rules are running. A loader never settles, so single
      // frames are pumped while it shows.
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        const AnalysisProgressRow(phase: LoadPhase.classifyingRules),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.bySemanticsLabel(_en.menuProgressApplyingRules),
        findsOneWidget,
      );

      // Act: the answer arrives.
      await _pump(tester, const AnalysisProgressRow(phase: LoadPhase.settling));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(KetoLoaderStrip), findsNothing);
      expect(find.byType(CometLanding), findsNothing);
      expect(find.text(_en.menuProgressApplyingRules), findsNothing);
      expect(
        find.bySemanticsLabel(_en.menuProgressApplyingRules),
        findsNothing,
      );
      handle.dispose();
    });

    final expectedCopy = <LoadPhase, String>{
      LoadPhase.classifying: _en.menuProgressAnalysing,
      LoadPhase.classifyingRules: _en.menuProgressApplyingRules,
    };
    for (final entry in expectedCopy.entries) {
      testWidgets('build shows the loader and "${entry.value}" for '
          '${entry.key.name}, announced once, with kitchen talk under it '
          '(issue #451)', (tester) async {
        // Arrange
        await _pump(tester, AnalysisProgressRow(phase: entry.key));

        // Assert
        expect(find.byType(CometLanding), findsOneWidget);
        expect(find.byType(KitchenTalk), findsOneWidget);
        expect(find.text(entry.value), findsOneWidget);
        expect(find.bySemanticsLabel(entry.value), findsOneWidget);
      });
    }

    test('the two classifying labels are distinct in both languages', () {
      // Arrange
      final english = {
        _en.menuProgressAnalysing,
        _en.menuProgressApplyingRules,
      };
      final hebrew = {_he.menuProgressAnalysing, _he.menuProgressApplyingRules};

      // Assert
      expect(english, hasLength(2));
      expect(hebrew, hasLength(2));
    });

    testWidgets('build shows Hebrew copy under the he locale', (tester) async {
      // Arrange
      await _pump(
        tester,
        const AnalysisProgressRow(phase: LoadPhase.classifyingRules),
        locale: const Locale('he'),
      );

      // Assert
      expect(find.text(_he.menuProgressApplyingRules), findsOneWidget);
    });
  });
}
