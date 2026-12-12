import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/widgets/content_direction.dart';

void main() {
  group('contentDirection', () {
    test('reads Hebrew text right to left in an LTR UI', () {
      // Arrange
      const text = 'סלט ירקות';

      // Act
      final direction = contentDirection(text, TextDirection.ltr);

      // Assert
      expect(direction, TextDirection.rtl);
    });

    test('reads English text left to right in an RTL UI', () {
      // Arrange
      const text = 'Aged 300g cut over charcoal, herb butter, grilled onion.';

      // Act
      final direction = contentDirection(text, TextDirection.rtl);

      // Assert
      expect(direction, TextDirection.ltr);
    });

    test('reads mixed text containing Hebrew right to left', () {
      // Arrange
      const text = 'סלט Caesar';

      // Act
      final direction = contentDirection(text, TextDirection.ltr);

      // Assert
      expect(direction, TextDirection.rtl);
    });

    test('reads Arabic text right to left in an LTR UI (R5 T17)', () {
      expect(
        contentDirection('سلطة يونانية', TextDirection.ltr),
        TextDirection.rtl,
      );
      expect(
        contentDirection('Salad سلطة', TextDirection.ltr),
        TextDirection.rtl,
      );
    });

    test('reads Russian and Greek text left to right in an RTL UI '
        '(R5 T17)', () {
      expect(contentDirection('Цезарь', TextDirection.rtl), TextDirection.ltr);
      expect(
        contentDirection('Χωριάτικη σαλάτα', TextDirection.rtl),
        TextDirection.ltr,
      );
      expect(
        isolateContent('Цезарь…', TextDirection.rtl),
        '\u2066Цезарь…\u2069',
      );
    });

    test('keeps the ambient direction for text with no letters', () {
      // Arrange
      const text = '300 · 42';

      // Act
      final rtl = contentDirection(text, TextDirection.rtl);
      final ltr = contentDirection(text, TextDirection.ltr);

      // Assert
      expect(rtl, TextDirection.rtl);
      expect(ltr, TextDirection.ltr);
    });
  });

  group('isolateContent (issue #636)', () {
    test('puts Hebrew text in a right-to-left isolate in an LTR UI', () {
      // Act
      final isolated = isolateContent('סלט ירקות…', TextDirection.ltr);

      // Assert
      expect(isolated, '\u2067סלט ירקות…\u2069');
    });

    test('puts English text in a left-to-right isolate in an RTL UI', () {
      // Act
      final isolated = isolateContent('Vitrina', TextDirection.rtl);

      // Assert
      expect(isolated, '\u2066Vitrina\u2069');
    });

    test('isolates text with no letters in the ambient direction', () {
      // Assert
      expect(isolateContent('42', TextDirection.rtl), '\u206742\u2069');
      expect(isolateContent('42', TextDirection.ltr), '\u206642\u2069');
    });
  });
}
