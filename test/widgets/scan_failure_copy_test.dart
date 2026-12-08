import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/widgets/scan_failure_copy.dart';

void main() {
  group('scanFailureMessage', () {
    final languages = <String, AppLocalizations>{
      'en': AppLocalizationsEn(),
      'he': AppLocalizationsHe(),
    };

    for (final MapEntry(key: language, value: l10n) in languages.entries) {
      for (final pageCount in [1, 2]) {
        test('every reason, and every read problem, has its own non-empty '
            'copy in $language for $pageCount page(s) (#588)', () {
          // Act
          final messages = [
            for (final reason in MenuAnalysisFailureReason.values)
              scanFailureMessage(reason, l10n, pageCount: pageCount),
            for (final problem in ScanReadProblem.values)
              scanFailureMessage(
                MenuAnalysisFailureReason.noDishesFound,
                l10n,
                problem: problem,
                pageCount: pageCount,
              ),
          ];

          // Assert
          expect(messages, everyElement(isNotEmpty));
          expect(messages.toSet(), hasLength(messages.length));
        });
      }

      test('one page is spoken of as one, several as several in $language '
          '(#587)', () {
        for (final reason in [
          MenuAnalysisFailureReason.tooLarge,
          MenuAnalysisFailureReason.noDishesFound,
        ]) {
          for (final problem in <ScanReadProblem?>[
            null,
            ...ScanReadProblem.values,
          ]) {
            if (problem != null &&
                reason != MenuAnalysisFailureReason.noDishesFound) {
              continue;
            }
            final one = scanFailureMessage(
              reason,
              l10n,
              problem: problem,
              pageCount: 1,
            );
            // No count speaks of several pages.
            final two = scanFailureMessage(reason, l10n, problem: problem);
            // The generic no-dish sentence has no count to differ by.
            expect(
              one == two,
              reason == MenuAnalysisFailureReason.noDishesFound &&
                  problem == null,
              reason: '$reason $problem',
            );
          }
        }
      });

      test('notConfigured says reading photographs is not available yet in '
          '$language (D32)', () {
        expect(
          scanFailureMessage(MenuAnalysisFailureReason.notConfigured, l10n),
          l10n.scanScreenPhotosNotAvailable,
        );
      });

      test('no scan message promises rule-based results in $language', () {
        // A photograph has no rules fallback (architecture.md D15).
        for (final reason in MenuAnalysisFailureReason.values) {
          expect(
            scanFailureMessage(reason, l10n),
            isNot(contains('rule-based')),
          );
        }
      });
    }
  });
}
