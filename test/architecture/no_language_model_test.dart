// Architecture test: nothing in the app or the backend exists for a
// language model (architecture.md D32, D34; issue #557).
//
// D32 took Gemini out of the request path; D34 removed what was left of
// it: the prompt and the reply parser, the `llm` engine kind, the carb
// budget and the net-carb estimate it filtered by. This test keeps them
// out. Written in the same style as theme_tokens_test.dart: walk a tree,
// match per file, and fail with every violation named in one `expect`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Dart names that existed only for the language model, none of which may
/// come back under lib/.
const _retiredDartNames = <String>[
  'LlmEngine',
  'ClassifyingEngine.llm',
  'classifyingLlm',
  'MenuResponseParser',
  'menu_response_parser',
  'menu_prompt',
  'netCarbsEstimate',
  'net_carbs_estimate',
  'estimatesNetCarbs',
  'CarbBudgetController',
  'CarbBudgetField',
];

/// The file kinds the backend's source tree is read for. Compiled
/// `__pycache__` output is skipped: it may hold a stale copy of a deleted
/// module on a developer's machine, and it is never committed.
const _backendSourceSuffixes = <String>[
  '.py',
  '.json',
  '.txt',
  '.toml',
  '.yaml',
  '.yml',
  '.md',
];

/// Every `.dart` file under [root], as `/`-separated path to its lines,
/// sorted by path.
Map<String, List<String>> _dartFiles(String root) {
  final files =
      Directory(root)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return <String, List<String>>{
    for (final file in files)
      file.path.replaceAll(r'\', '/'): file.readAsLinesSync(),
  };
}

/// Every source file under [root] (see [_backendSourceSuffixes]), as
/// `/`-separated path to its text, sorted by path.
Map<String, String> _backendSources(String root) {
  final files =
      Directory(root).listSync(recursive: true).whereType<File>().where((f) {
        final path = f.path.replaceAll(r'\', '/');
        return !path.contains('/__pycache__/') &&
            _backendSourceSuffixes.any(path.endsWith);
      }).toList()..sort((a, b) => a.path.compareTo(b.path));
  return <String, String>{
    for (final file in files)
      file.path.replaceAll(r'\', '/'): file.readAsStringSync(),
  };
}

void main() {
  test('no name that existed only for the language model is under lib/', () {
    final files = _dartFiles('lib');
    expect(files, isNotEmpty);

    final violations = <String>[
      for (final MapEntry(key: path, value: lines) in files.entries)
        for (var i = 0; i < lines.length; i++)
          for (final name in _retiredDartNames)
            if (lines[i].contains(name)) '$path:${i + 1}: $name',
    ];
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  for (final root in const ['backend/app', 'backend/tools']) {
    test('no Gemini name is in any source file under $root/', () {
      final sources = _backendSources(root);
      expect(sources, isNotEmpty);

      final violations = <String>[
        for (final MapEntry(key: path, value: text) in sources.entries)
          if (text.toLowerCase().contains('gemini')) path,
      ];
      expect(violations, isEmpty, reason: violations.join('\n'));
    });
  }

  test('the backend has no prompt or reply parser module', () {
    expect(File('backend/app/keto/prompt.py').existsSync(), isFalse);
    expect(File('backend/app/keto/parser.py').existsSync(), isFalse);
  });
}
