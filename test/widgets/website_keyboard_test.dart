import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/widgets/website_keyboard.dart';

void main() {
  group('websiteKeyboardType (R5 T15)', () {
    test('a browser gets a text field, which keeps typed spaces', () {
      expect(websiteKeyboardType(runsInBrowser: true), TextInputType.text);
    });

    test('a phone keeps the URL keyboard', () {
      expect(websiteKeyboardType(runsInBrowser: false), TextInputType.url);
      expect(websiteKeyboardType(), TextInputType.url);
    });
  });
}
