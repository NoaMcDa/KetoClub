import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/widgets/word_wrap_label.dart';

/// Pumps [label] in a box [width] wide, at [textScale].
Future<void> _pump(
  WidgetTester tester,
  Widget label, {
  required double width,
  double textScale = 1,
}) {
  return tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: label),
          ),
        ),
      ),
    ),
  );
}

/// The text of each line the [WordWrapLabel]'s paragraph is drawn in,
/// without the invisible joiners.
List<String> _lines(WidgetTester tester) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(
      of: find.byType(WordWrapLabel),
      matching: find.byType(RichText),
    ),
  );
  final text = paragraph.text.toPlainText();
  final lines = <String>[];
  double? lineTop;
  for (var i = 0; i < text.length; i++) {
    final top = paragraph
        .getOffsetForCaret(TextPosition(offset: i), Rect.zero)
        .dy;
    if (top != lineTop) {
      lines.add('');
      lineTop = top;
    }
    lines.last += text[i];
  }
  for (var i = 0; i < lines.length; i++) {
    lines[i] = lines[i].replaceAll('\u2060', '').trim();
  }
  return lines;
}

void main() {
  // The test font draws every letter one square em wide: at 10px, a word
  // of n letters is 10n px wide.
  const style = TextStyle(fontSize: 10);

  group('WordWrapLabel (R5 T16)', () {
    testWidgets('wraps between words when each word fits', (tester) async {
      // Act: "Order" and "now" each fit 60px; together they do not.
      await _pump(
        tester,
        const WordWrapLabel('Order now', style: style),
        width: 60,
      );

      // Assert
      expect(_lines(tester), ['Order', 'now']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a word wider than the room is drawn smaller, never broken '
        'inside', (tester) async {
      // Act: "להזמין" is 60px at 1x, 120px at 2x, in a 70px box.
      await _pump(
        tester,
        const WordWrapLabel('להזמין כמו שהוא', style: style),
        width: 70,
        textScale: 2,
      );

      // Assert: every line is whole words, and the label fits its box.
      expect(_lines(tester), ['להזמין', 'כמו', 'שהוא']);
      expect(tester.getSize(find.byType(WordWrapLabel)).width, 70);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a hyphenated word stays on one line', (tester) async {
      // Act: "ORDER AS-" fits 95px; "ORDER AS-IS" does not.
      await _pump(
        tester,
        const WordWrapLabel('ORDER AS-IS', style: style),
        width: 95,
      );

      // Assert
      expect(_lines(tester), ['ORDER', 'AS-IS']);
    });

    testWidgets('reads as written to a screen reader', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();

      // Act
      await _pump(
        tester,
        const WordWrapLabel('ORDER AS-IS', style: style),
        width: 200,
      );

      // Assert
      expect(find.bySemanticsLabel('ORDER AS-IS'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a label with no hyphen that fits is its plain text', (
      tester,
    ) async {
      // Act
      await _pump(tester, const WordWrapLabel('All', style: style), width: 200);

      // Assert: the text as given, so finders and copy see it unchanged.
      expect(find.text('All'), findsOneWidget);
    });
  });
}
