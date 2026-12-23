// Architecture test: nothing in the app, and one folder of the backend at
// most, exists for a language model (architecture.md D32, D34; issue #557).
//
// D32 took Gemini out of the request path; D34 removed what was left of
// it: the prompt and the reply parser, the `llm` engine kind, the carb
// budget and the net-carb estimate it filtered by. This test keeps them
// out.
//
// On 2026-12-22 the owner decided on a hybrid (D64, docs/DIET_APP_PLAN.md):
// a paid model, picked by measuring several providers', reads a menu's
// dishes into facts on the server, off by default. The backend half of this
// test is narrower by exactly the one folder that holds the providers'
// request shapes (_providerFolder); lib/ is guarded as before.
//
// Written in the same style as theme_tokens_test.dart: walk a tree,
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

/// The one backend folder that may name a model provider: the request shapes
/// and the price table `POST /v1/facts` and the bake-off tool share (D64, see
/// the top of this file). Nothing under lib/ is left out of anything.
const _providerFolder = 'backend/app/facts_model/';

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

/// Every source file under [root] (see [_backendSourceSuffixes]) but those in
/// [_providerFolder], as `/`-separated path to its text, sorted by path.
Map<String, String> _backendSources(String root) {
  final files =
      Directory(root).listSync(recursive: true).whereType<File>().where((f) {
        final path = f.path.replaceAll(r'\', '/');
        return !path.contains('/__pycache__/') &&
            !path.startsWith(_providerFolder) &&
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

  test('only the provider folder is left out of the backend walk', () {
    final app = _backendSources('backend/app').keys;
    final tools = _backendSources('backend/tools').keys;

    expect(Directory(_providerFolder).existsSync(), isTrue);
    expect(app.where((p) => p.startsWith(_providerFolder)), isEmpty);
    expect(
      app,
      containsAll(<String>[
        'backend/app/main.py',
        'backend/app/routers/facts.py',
        'backend/app/services/facts_extract.py',
        'backend/app/facts_bakeoff/run.py',
      ]),
    );
    expect(tools, contains('backend/tools/fact_bakeoff.py'));
  });

  test('the backend has no prompt or reply parser module', () {
    expect(File('backend/app/keto/prompt.py').existsSync(), isFalse);
    expect(File('backend/app/keto/parser.py').existsSync(), isFalse);
  });
}
