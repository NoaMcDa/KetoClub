/// Tests for `tool/perf_menu.dart`, the issue #65 performance harness.
///
/// The harness has to run under `flutter test` (see its own doc comment
/// for why `dart run` cannot load it), and issue #65 asks for exactly
/// that: it runs here over the checked-in fixtures, and one test prints
/// the table so `flutter test test/tool/perf_menu_test.dart` doubles as
/// the host-side way to read it. No test asserts a duration: host JIT
/// timings say nothing about a phone, and a timing assertion would only
/// make CI flaky. The device numbers are recorded by hand in
/// `docs/RELEASE.md`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';

import '../../tool/perf_menu.dart' as perf;
import '../fakes/fake_clock.dart';

/// Reads the checked-in fixture [fileName] from `test/fixtures/`.
String _fixture(String fileName) =>
    File('test/fixtures/$fileName').readAsStringSync();

/// The two checked-in menus, as the harness takes them.
List<perf.PerfFixture> _fixtures() => <perf.PerfFixture>[
  for (final name in <String>[
    'inventa_with_options.json',
    'inventa_hebrew_sections.json',
  ])
    perf.PerfFixture(name: name, json: _fixture('menus/$name')),
];

void main() {
  group('perf_menu synthetic menu', () {
    test('syntheticMenuJson decodes to the default 60 dishes', () {
      // Act
      final menu = perf.decodeMenu(jsonEncode(perf.syntheticMenuJson()));

      // Assert
      expect(perf.defaultDishCount, 60);
      expect(menu.allDishes, hasLength(60));
      expect(
        menu.allDishes.where((dish) => dish.options.isNotEmpty),
        hasLength(20),
      );
    });

    test('a smaller dishCount is honoured', () {
      // Act
      final menu = perf.decodeMenu(
        jsonEncode(perf.syntheticMenuJson(dishCount: 4)),
      );

      // Assert
      expect(menu.allDishes, hasLength(4));
    });

    test('the synthetic menu gives the rules engine all three verdicts, so '
        'the harness times real vocabulary work', () async {
      // Arrange
      final menu = perf.decodeMenu(jsonEncode(perf.syntheticMenuJson()));
      final classifier = HeuristicMenuClassifier(
        clock: FakeClock(DateTime.utc(2026)),
      );

      // Act
      final result = await classifier.classify(menu);

      // Assert
      final analysed = result as MenuAnalysed;
      expect(analysed.dishes, hasLength(60));
      expect(
        analysed.dishes.map((dish) => dish.verdict).toSet(),
        containsAll(DishVerdict.values),
      );
    });
  });

  group('perf_menu decodeMenu', () {
    test('throws StateError when the payload is not a menu', () {
      // Act & Assert
      expect(() => perf.decodeMenu('[]'), throwsStateError);
      expect(() => perf.decodeMenu('{}'), throwsStateError);
    });
  });

  group('perf_menu runMenuPerf', () {
    test('times every step over the checked-in fixtures and prints the '
        'table', () async {
      // Act
      final results = await perf.runMenuPerf(
        fixtures: _fixtures(),
        runs: 3,
        warmup: 1,
      );

      // Assert
      expect(results.map((r) => r.label), [
        'decode (synthetic)',
        'decode (inventa_with_options.json)',
        'decode (inventa_hebrew_sections.json)',
        'fingerprint',
        'rules engine',
      ]);
      for (final result in results) {
        expect(result.runs, 3);
        expect(result.dishCount, greaterThan(0));
        expect(result.medianMs, greaterThanOrEqualTo(0));
        expect(result.maxMs, greaterThanOrEqualTo(result.medianMs));
      }
      expect(results.first.dishCount, 60);
      expect(results.last.dishCount, 60);
      // Only the JSON steps carry the issue's 16 ms budget.
      expect(
        results.where((r) => r.budgetMs != null).map((r) => r.label),
        isNot(contains('fingerprint')),
      );
      expect(results.first.budgetMs, perf.mappingBudgetMs);
      expect(results.last.budgetMs, isNull);

      // The host-side way to read the table (see this file's doc comment).
      // ignore: avoid_print, printing the table is this test's other job.
      print(perf.formatPerfTable(results));
    });

    test('rejects a non-positive run count', () async {
      // Act & Assert
      await expectLater(perf.runMenuPerf(runs: 0), throwsArgumentError);
    });
  });

  group('perf_menu formatPerfTable', () {
    test('prints a header, one line per result, a dash for no budget and '
        'OVER for a median past its budget', () {
      // Arrange
      const results = <perf.PerfResult>[
        perf.PerfResult(
          label: 'within',
          dishCount: 60,
          runs: 5,
          medianMs: 1.5,
          maxMs: 2,
          budgetMs: 16,
        ),
        perf.PerfResult(
          label: 'over',
          dishCount: 60,
          runs: 5,
          medianMs: 20,
          maxMs: 25,
          budgetMs: 16,
        ),
        perf.PerfResult(
          label: 'unbudgeted',
          dishCount: 60,
          runs: 5,
          medianMs: 30,
          maxMs: 31,
        ),
      ];

      // Act
      final lines = perf.formatPerfTable(results).trimRight().split('\n');

      // Assert
      expect(lines, hasLength(4));
      expect(lines.first, contains('median ms'));
      expect(lines[1], allOf(contains('1.50'), isNot(contains('OVER'))));
      expect(lines[2], endsWith('OVER'));
      expect(lines[3], allOf(contains('-'), isNot(contains('OVER'))));
      expect(results[1].overBudget, isTrue);
      expect(results[2].overBudget, isFalse);
    });
  });

  group('perf_menu main', () {
    test('prints the table and a budget verdict line', () async {
      // Arrange
      final printed = <String>[];

      // Act
      await runZoned(
        perf.main,
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => printed.add(line),
        ),
      );

      // Assert
      final output = printed.join('\n');
      expect(output, contains('decode (synthetic)'));
      expect(output, contains('rules engine'));
      expect(output, contains('perf_menu: '));
    });
  });
}
