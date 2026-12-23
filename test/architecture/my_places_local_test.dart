// Pins issue #655's promise that My places never leaves the device: the
// liked restaurants, the dishes that worked or did not, the waiter lines
// and the usual orders are read and written only by the files listed
// here, and none of them can send anything.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The files that hold My places: the store and its two controllers.
const _holders = <String>{
  'services/storage/my_places_store.dart',
  'state/my_places_controller.dart',
  'state/place_memory_controller.dart',
};

/// Every file allowed to import one of [_holders]: the holders
/// themselves, the dependency set, the composition root, the Settings
/// controller (which clears it), the routes, the screens and widgets
/// that show it, and Premium's milestone recorder, which only counts the
/// liked restaurants on the device (D53).
const _allowedImporters = <String>{
  ..._holders,
  'state/app_dependencies.dart',
  'state/settings_controller.dart',
  'di.dart',
  'app.dart',
  'screens/menu_screen.dart',
  'screens/saved_screen.dart',
  'widgets/dish_feedback_sheet.dart',
  'widgets/my_places_lists.dart',
  'widgets/premium_prompts.dart',
};

/// What a file that touches My places must never import: an HTTP client,
/// or any service that talks to a server.
const _networkImports = <String>[
  'package:http/',
  'dart:io',
  'package:ketoclub/services/community/',
  'package:ketoclub/services/classifier/',
  'package:ketoclub/services/menu/',
  'package:ketoclub/services/place/',
  'package:ketoclub/services/venue/',
  'package:ketoclub/services/location/',
];

final RegExp _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

/// Every authored Dart file under lib/, by lib-relative path, with its
/// imports.
Map<String, List<String>> _libImports() {
  final out = <String, List<String>>{};
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    final path = file.path.replaceAll(r'\', '/').substring('lib/'.length);
    if (path.startsWith('l10n/generated/')) continue;
    out[path] = [
      for (final match in _directive.allMatches(file.readAsStringSync()))
        match.group(1)!,
    ];
  }
  return out;
}

void main() {
  group('My places stays on the device (issue #655)', () {
    final imports = _libImports();

    test('every holder exists', () {
      for (final holder in _holders) {
        expect(imports.containsKey(holder), isTrue, reason: holder);
      }
    });

    test('only the listed files import the store or its controllers', () {
      final importers = <String>{
        for (final entry in imports.entries)
          if (entry.value.any(
            (target) =>
                _holders.any((holder) => target == 'package:ketoclub/$holder'),
          ))
            entry.key,
      };
      expect(importers.difference(_allowedImporters), isEmpty);
    });

    test('the store and its controllers import nothing that sends', () {
      for (final holder in _holders) {
        for (final target in imports[holder]!) {
          expect(
            _networkImports.any(target.startsWith),
            isFalse,
            reason: '$holder imports $target',
          );
        }
      }
    });
  });
}
