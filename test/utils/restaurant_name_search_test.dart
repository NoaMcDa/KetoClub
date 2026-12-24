import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/restaurant_name_search.dart';

/// The cases the server's search answers too (D101):
/// `backend/tests/test_map_search_route.py` reads the same file.
Map<String, Object?> _shared() =>
    jsonDecode(File('test/fixtures/map/name_search.json').readAsStringSync())
        as Map<String, Object?>;

void main() {
  group('NameQuery (D101)', () {
    final shared = _shared();
    final restaurants = (shared['restaurants']! as List<Object?>)
        .cast<Map<String, Object?>>();
    for (final entry
        in (shared['cases']! as List<Object?>).cast<Map<String, Object?>>()) {
      test('${entry['why']}', () {
        final query = NameQuery(entry['typed']! as String);

        final found = query.canSearchMap
            ? <String>[
                for (final restaurant in query.find(
                  restaurants,
                  nameOf: (item) => item['name']! as String,
                  idOf: (item) => item['id']! as String,
                ))
                  restaurant['id']! as String,
              ]
            : null;

        expect(found, entry['ids']);
      });
    }

    test('a blank text matches everything and searches nothing', () {
      final query = NameQuery('  ');

      expect(query.matches('Example grill'), isTrue);
      expect(query.canSearchMap, isFalse);
    });

    test('a text past the longest one is not searched', () {
      expect(NameQuery('x' * nameSearchMaxLength).canSearchMap, isTrue);
      expect(NameQuery('x' * (nameSearchMaxLength + 1)).canSearchMap, isFalse);
    });
  });
}
