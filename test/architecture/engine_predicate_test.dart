// Architecture test: no type test on LlmEngine outside the model file
// (issue #518).
//
// Whether a result counts as an analysis or estimates net carbs is asked
// through AnalysisEngine's predicates, so a new engine kind is decided in
// one place. (The third, answersQuestions, went with the menu question,
// #557.) Written in the same style as theme_tokens_test.dart: walk lib/,
// apply a regex per file, and fail with every violation named in one
// `expect`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The one lib-relative file allowed to test for `LlmEngine` by type: it
/// declares the engines and their predicates.
const _exempt = 'models/analysis.dart';

/// Matches `is LlmEngine` and `is! LlmEngine`.
final _typeTest = RegExp(r'\bis!?\s+LlmEngine\b');

/// The `lib/`-relative, `/`-separated form of [path].
String _toLibRelative(String path) {
  final normalised = path.replaceAll(r'\', '/');
  final idx = normalised.indexOf('lib/');
  return normalised.substring(idx + 'lib/'.length);
}

void main() {
  test('the pattern catches both spellings of the type test', () {
    expect(_typeTest.hasMatch('if (e is LlmEngine) {}'), isTrue);
    expect(_typeTest.hasMatch('if (e is! LlmEngine) {}'), isTrue);
    expect(_typeTest.hasMatch('e.countsAsAnalysis'), isFalse);
    expect(_typeTest.hasMatch('/// an [LlmEngine] result'), isFalse);
  });

  test('no `is LlmEngine` appears under lib/ outside $_exempt', () {
    final files =
        Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    expect(files, isNotEmpty);

    final violations = <String>[];
    for (final file in files) {
      final relative = _toLibRelative(file.path);
      if (relative == _exempt) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (_typeTest.hasMatch(lines[i])) {
          violations.add(
            'lib/$relative:${i + 1}: ask countsAsAnalysis or '
            'estimatesNetCarbs instead',
          );
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
