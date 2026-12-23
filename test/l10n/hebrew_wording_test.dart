// One wording per thing in the Hebrew strings (issue #616): the Scan tab
// said "השרת של Komeet" in one notice and "Komeet" in the next, its Try
// again button read "נסה שוב" beside notices saying "נסו שוב", and a page's
// size read "KB 53" because the number and the Latin unit were laid out
// right to left. These tests hold the settled wording across every
// screen, not only the Scan tab.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/utils/constants.dart';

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
/// used beside the masculine ones ("Komeet לא מצאה" / "לא מצא").
final RegExp _feminineProduct = RegExp(
  'Komeet (?:לא |עדיין |עדיין לא )?'
  r'(?:יכולה|מצאה|קוראת|יודעת|קראה|הצליחה)(?!\p{L})',
  unicode: true,
);

/// A placeholder followed by a Latin unit, as in "{kb} KB".
final RegExp _numberAndUnit = RegExp(r'\{\w+\} ?(?:KB|MB|GB)');

/// A message that opens with an order to one man ("שמור", "בחר מיקום").
/// The words that also read as something else at the start of a sentence
/// ("אפשר לבחור", "דווח 3 פעמים", "סגור") are not here.
final RegExp _singularOrder = RegExp(
  '^(?:בחר|בטל|ערוך|השתמש|הוסף|הסר|הסתר|הפסק|הצג|העתק|מחק|נקה|פתח|רענן'
  r'|שלח|שמור|שתף|לחץ|הקש|נסה|חזור)(?!\p{L})',
  unicode: true,
);

/// Any spelling of the diet but "קיטו": "קטו", with or without a letter in
/// front ("לקטו"), and the adjectives "קטוגני" and "קיטוגנית". The product's
/// own name, "Komeet", and "לקטוז" are other words.
final RegExp _otherKetoSpelling = RegExp(
  r'קי?טוגני|(?<!\p{L})[ולבהמש]?קטו(?!\p{L})',
  unicode: true,
);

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

    test('no button gives an order to one man: a button is an action noun '
        '("שמירה") or speaks to everyone ("נסו שוב") (issue #796)', () {
      // The pattern finds the old forms, and passes the settled ones.
      expect('שמור'.contains(_singularOrder), isTrue);
      expect('בחר מיקום'.contains(_singularOrder), isTrue);
      expect('בחרו תמונות'.contains(_singularOrder), isFalse);

      expect(_offenders(hebrew, _singularOrder), isEmpty);
      expect(hebrew['actionReport'], 'דיווח על התקלה');
      expect(hebrew['settingsConsentAccept'], 'אישור ניתוח');
    });

    test('the diet is spelled "קיטו" wherever the app names it, in the '
        "strings and in the rules' and Keton's own lines (issue #797)", () {
      // The pattern finds the old forms, and passes the settled ones.
      for (final old in ['ציון קטוגני', 'מנה קיטוגנית', 'מתאים לקטו']) {
        expect(old.contains(_otherKetoSpelling), isTrue, reason: old);
      }
      for (final settled in ['מתאים לקיטו', 'Komeet', 'ללא לקטוז']) {
        expect(settled.contains(_otherKetoSpelling), isFalse, reason: settled);
      }

      expect(_offenders(hebrew, _otherKetoSpelling), isEmpty);
      expect(hebrew['menuKetoScoreLabel'], 'ציון קיטו');
      for (final line in [
        yellowWhyHe,
        redWhyHe,
        dietaryRuleWhyHe,
        ...ketonWaiterLinesHe.values,
        ...ketonWhyHe.values,
      ]) {
        expect(line.contains(_otherKetoSpelling), isFalse, reason: line);
      }
    });

    test('the product is "Komeet", in Latin letters, in every Hebrew string '
        '(issue #844)', () {
      expect(_offenders(hebrew, RegExp('קומיט|קטוקלאב|KetoClub')), isEmpty);
      expect(_offenders(hebrew, 'Komeet'), isNotEmpty);
    });

    test('the product takes masculine verbs, as most strings had it', () {
      // The pattern finds the old forms, and passes the settled ones.
      expect('Komeet לא מצאה'.contains(_feminineProduct), isTrue);
      expect('Komeet לא מצא מנות'.contains(_feminineProduct), isFalse);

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

    test('the host of a website is isolated left to right in every Hebrew '
        'sentence, with a word after it (issue #623)', () {
      // Arrange: the host and the isolates around it, then what follows.
      final host = RegExp(r'(.?)\{site\}(.?)( ?)(.?)');

      // Act
      final sentences = {
        for (final MapEntry(:key, :value) in hebrew.entries)
          if (value.contains('{site}')) key: value,
      };

      // Assert: the isolates keep the host's own letters, digits and dots
      // in order whatever stands beside it. A colon or a full stop right
      // after the host still belongs to the right-to-left line, which
      // draws it on the host's left (":www.hamosad.co.il"), so a word
      // follows the host instead.
      expect(sentences, isNotEmpty);
      for (final MapEntry(:key, :value) in sentences.entries) {
        for (final match in host.allMatches(value)) {
          expect(match.group(1), _lri, reason: key);
          expect(match.group(2), _pdi, reason: key);
          expect(match.group(3), ' ', reason: '$key: a space after the host');
          expect(
            match.group(4),
            matches(RegExp(r'^\p{L}$', unicode: true)),
            reason: '$key: a word after the host',
          );
        }
      }
      expect(
        AppLocalizationsHe().websiteUnreachable('www.hamosad.co.il'),
        contains('${_lri}www.hamosad.co.il$_pdi כרגע.'),
      );
    });

    test('a page of 53 KB reads "53 KB" whatever the line direction', () {
      final he = AppLocalizationsHe();

      expect(he.scanScreenPageSizeKb(53), '${_lri}53 KB$_pdi');
      expect(he.scanScreenPageTooLarge(10), contains('${_lri}10 MB$_pdi'));
    });
  });

  group('one name per verdict (issue #639)', () {
    test('the first verdict is "להזמין כמו שהוא" on the tile, the badge, '
        'the legend and the drinks guide', () {
      // Arrange
      final he = AppLocalizationsHe();
      final name = he.verdictOrderAsIs;

      // Assert
      expect(name, 'להזמין כמו שהוא');
      expect(he.tileGreenLabel, name);
      expect(he.drinksGuideSectionOrderAsIs, name);
      // The legend's sentence ends in the name itself, and names no
      // feminine dish (מנה) that the masculine "שהוא" would contradict.
      expect(he.legendKetonOrderAsIs, endsWith(' $name.'));
      expect(he.legendKetonOrderAsIs, isNot(contains('המנה')));
    });

    test('the last verdict is "לדלג" on the tile, the badge, the legend and '
        'the drinks guide', () {
      final he = AppLocalizationsHe();
      final name = he.verdictNonKeto;

      expect(he.tileRedLabel, name);
      expect(he.drinksGuideSectionSkip, name);
      expect(he.legendKetonNonKeto, endsWith(' $name.'));
    });

    test('no Hebrew string spells "order as it is" another way', () {
      // Arrange: "להזמין כמו ש" followed by anything but "הוא", or the
      // plural "הן" where a sentence counts dishes (מנות ... כמו שהן).
      final otherSpelling = RegExp(
        r'להזמין כמו ש(?!(?:הוא|הן)(?!\p{L}))',
        unicode: true,
      );

      // Assert: the pattern finds the old spellings, and passes the name.
      expect('להזמין כמו שהיא.'.contains(otherSpelling), isTrue);
      expect('להזמין כמו שזה'.contains(otherSpelling), isTrue);
      expect('להזמין כמו שהוא.'.contains(otherSpelling), isFalse);
      expect('מנות שאפשר להזמין כמו שהן'.contains(otherSpelling), isFalse);
      expect(_offenders(_hebrew(), otherSpelling), isEmpty);
    });

    test('the English drinks guide heads its sections with the verdict '
        'names', () {
      final en = AppLocalizationsEn();

      expect(en.tileGreenLabel, en.verdictOrderAsIs);
      expect(en.drinksGuideSectionOrderAsIs, en.verdictOrderAsIs.toUpperCase());
      expect(en.drinksGuideSectionSkip, en.verdictNonKeto.toUpperCase());
    });
  });
}
