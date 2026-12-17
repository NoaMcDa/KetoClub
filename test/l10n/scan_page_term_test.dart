// One Hebrew word for a scanned page (issue #597): the Scan tab said "דף"
// and the menu screen "עמוד" for the same page. Every scan string, and the
// consent text that names the pages, says "עמוד" now; a web page ("הדף
// הזה" on the location card) is another thing and keeps its word.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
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

/// Whether [key] is a message about a scan's pages: the Scan tab's, the
/// scanned menu's, Settings' consent text and the terms page's menus
/// section (issue #604), which say pages are sent.
bool _aboutScannedPages(String key) =>
    key.startsWith('scan') ||
    key == 'settingsConsentBody' ||
    key.startsWith('termsMenus');

/// "דף" and its plural and construct forms as a word of their own, with
/// any one-letter prefixes (ה, ו, ל, מ, ב, ש). "מדפסת" is not one.
final RegExp _daf = RegExp(
  r'(?<!\p{L})[הולמבש]{0,3}(?:דף|דפים|דפי)(?!\p{L})',
  unicode: true,
);

void main() {
  group('Hebrew page term (issue #597)', () {
    late Map<String, String> hebrew;

    setUp(() => hebrew = _hebrew());

    test('the pattern finds every form of the word, and only it', () {
      for (final text in ['דף 1', 'הדפים נשמרו', 'צלמו את דפי התפריט']) {
        expect(_daf.hasMatch(text), isTrue, reason: text);
      }
      for (final text in ['עמוד 1', 'מדפסת', 'עדיף']) {
        expect(_daf.hasMatch(text), isFalse, reason: text);
      }
    });

    test('no scan string says "דף"', () {
      // Act
      final offenders = [
        for (final MapEntry(:key, :value) in hebrew.entries)
          if (_aboutScannedPages(key) && _daf.hasMatch(value)) key,
      ];

      // Assert
      expect(hebrew.keys.where(_aboutScannedPages), isNotEmpty);
      expect(offenders, isEmpty);
    });

    test('the Scan tab and the menu screen name a page alike', () {
      // Arrange
      final he = AppLocalizationsHe();

      // Assert
      expect(he.scanScreenPageLabel(2), he.scannedMenuPageLabel(2));
      expect(he.scanScreenPagesHeading, contains('עמודים'));
    });

    test('the page counter reads "1 page (up to 6)" (issue #587)', () {
      final en = AppLocalizationsEn();
      final he = AppLocalizationsHe();
      expect(en.scanScreenPageCount(1, 6), '1 page (up to 6)');
      expect(en.scanScreenPageCount(3, 6), '3 pages (up to 6)');
      expect(he.scanScreenPageCount(1, 6), 'עמוד אחד (עד 6)');
      expect(he.scanScreenPageCount(3, 6), '3 עמודים (עד 6)');
    });
  });
}
