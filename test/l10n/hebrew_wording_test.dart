// One wording per thing in the Hebrew strings (issue #616): the Scan tab
// said "השרת של KetoClub" in one notice and "קטוקלאב" in the next, its Try
// again button read "נסה שוב" beside notices saying "נסו שוב", and a page's
// size read "KB 53" because the number and the Latin unit were laid out
// right to left. These tests hold the settled wording across every
// screen, not only the Scan tab.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';

/// The Hebrew messages, by key.
Map<String, String> _hebrew() {
  final decoded = jsonDecode(File('lib/l10n/app_he.arb').readAsStringSync());
  return <String, String>{
    for (final entry in (decoded as Map<String, Object?>).entries)
      if (!entry.key.startsWith('@') && entry.value is String)
        entry.key: entry.value! as String,
  };
}

/// The keys of [hebrew] whose message matches [pattern].
List<String> _offenders(Map<String, String> hebrew, Pattern pattern) => [
  for (final MapEntry(:key, :value) in hebrew.entries)
    if (value.contains(pattern)) key,
];

/// The product's name after one of the feminine verbs the strings once
/// used beside the masculine ones ("קטוקלאב לא מצאה" / "לא מצא").
final RegExp _feminineProduct = RegExp(
  'קטוקלאב (?:לא |עדיין |עדיין לא )?'
  r'(?:יכולה|מצאה|קוראת|יודעת|קראה|הצליחה)(?!\p{L})',
  unicode: true,
);

/// A placeholder followed by a Latin unit, as in "{kb} KB".
final RegExp _numberAndUnit = RegExp(r'\{\w+\} ?(?:KB|MB|GB)');

/// U+2066 LEFT-TO-RIGHT ISOLATE, written by its code so no invisible
/// direction mark sits in this file.
final String _lri = String.fromCharCode(0x2066);

/// U+2069 POP DIRECTIONAL ISOLATE.
final String _pdi = String.fromCharCode(0x2069);

void main() {
  group('Hebrew wording (issue #616)', () {
    late Map<String, String> hebrew;

    setUp(() => hebrew = _hebrew());

    test('no Hebrew string says "נסה שוב": every retry is "נסו שוב"', () {
      expect(_offenders(hebrew, 'נסה שוב'), isEmpty);
      expect(hebrew['actionRetry'], 'נסו שוב');
    });

    test('the product is "קטוקלאב" in every Hebrew string, never Latin', () {
      expect(_offenders(hebrew, 'KetoClub'), isEmpty);
      expect(_offenders(hebrew, 'קטוקלאב'), isNotEmpty);
    });

    test('the product takes masculine verbs, as most strings had it', () {
      // The pattern finds the old forms, and passes the settled ones.
      expect('קטוקלאב לא מצאה'.contains(_feminineProduct), isTrue);
      expect('קטוקלאב לא מצא מנות'.contains(_feminineProduct), isFalse);

      expect(_offenders(hebrew, _feminineProduct), isEmpty);
    });

    test('a number and its Latin unit are isolated left to right', () {
      // Act
      final unisolated = [
        for (final MapEntry(:key, :value) in hebrew.entries)
          for (final match in _numberAndUnit.allMatches(value))
            if (!value.substring(0, match.start).endsWith(_lri) ||
                !value.substring(match.end).startsWith(_pdi))
              key,
      ];

      // Assert
      expect(_offenders(hebrew, _numberAndUnit), isNotEmpty);
      expect(unisolated, isEmpty);
    });

    test('a page of 53 KB reads "53 KB" whatever the line direction', () {
      final he = AppLocalizationsHe();

      expect(he.scanScreenPageSizeKb(53), '${_lri}53 KB$_pdi');
      expect(he.scanScreenPageTooLarge(10), contains('${_lri}10 MB$_pdi'));
    });
  });
}
