// The bar shown after a Recent row is removed (issue #639). The Hebrew
// read "<name> הוסרה.", feminine for a menu (תפריט), and the English put
// the sentence's full stop after a name that already ends in an ellipsis
// ("…chicken…."); with a Hebrew name in the English line the "…." was
// drawn beside the name's first word. The name now follows a colon, in a
// direction isolate, with nothing after it.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/utils/direction_isolate.dart';

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

/// An invented Hebrew menu name, cut with an ellipsis as a long one is.
const String _hebrewName = 'סלט ירוק, דג בגריל…';

/// An invented Latin menu name, cut the same way.
const String _latinName = 'Green Salad, Grilled Fish…';

/// Where [part] is drawn inside the one-line text [whole] on screen.
Rect _drawnAt(WidgetTester tester, String whole, String part) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(whole));
  final start = whole.indexOf(part);
  expect(start, isNot(-1), reason: '"$part" is not in "$whole"');
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + part.length),
  );
  return boxes
      .map((box) => box.toRect())
      .reduce((a, b) => a.expandToInclude(b));
}

/// Draws [line] alone, on one line, in a line of [direction].
Future<void> _draw(WidgetTester tester, String line, TextDirection direction) {
  tester.view.physicalSize = const Size(2400, 200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    Directionality(
      textDirection: direction,
      child: Center(child: Text(line)),
    ),
  );
}

void main() {
  group('savedRemovedMessage (issue #639)', () {
    test('reads "Removed: <name>" and "התפריט הוסר: <name>", the name '
        'isolated and nothing after it', () {
      for (final name in [_hebrewName, _latinName]) {
        expect(
          _en.savedRemovedMessage(name),
          'Removed: ${directionIsolated(name)}',
        );
        expect(
          _he.savedRemovedMessage(name),
          'התפריט הוסר: ${directionIsolated(name)}',
        );
      }
    });

    testWidgets('in English a Hebrew name reads right to left after the '
        'label, its ellipsis at its far end', (tester) async {
      // Arrange
      final line = _en.savedRemovedMessage(_hebrewName);

      // Act
      await _draw(tester, line, TextDirection.ltr);

      // Assert: the label, then the name; inside the name its first word
      // is at the right and the ellipsis at the left, after the last word.
      final label = _drawnAt(tester, line, 'Removed:');
      final first = _drawnAt(tester, line, 'סלט');
      final last = _drawnAt(tester, line, 'בגריל');
      final dots = _drawnAt(tester, line, '…');
      expect(label.right, lessThanOrEqualTo(dots.left));
      expect(last.right, lessThanOrEqualTo(first.left));
      expect(dots.right, lessThanOrEqualTo(last.left));
    });

    testWidgets('in Hebrew a Latin name reads left to right after the '
        'label, its ellipsis at its far end', (tester) async {
      // Arrange
      final line = _he.savedRemovedMessage(_latinName);

      // Act
      await _draw(tester, line, TextDirection.rtl);

      // Assert: the label at the right, the name to its left, in its own
      // order.
      final label = _drawnAt(tester, line, 'התפריט הוסר:');
      final first = _drawnAt(tester, line, 'Green');
      final last = _drawnAt(tester, line, 'Fish');
      final dots = _drawnAt(tester, line, '…');
      expect(dots.right, lessThanOrEqualTo(label.left));
      expect(first.right, lessThanOrEqualTo(last.left));
      expect(last.right, lessThanOrEqualTo(dots.left));
    });

    testWidgets("a name in the line's own language follows the label", (
      tester,
    ) async {
      // English, a Latin name.
      final english = _en.savedRemovedMessage(_latinName);
      await _draw(tester, english, TextDirection.ltr);
      expect(
        _drawnAt(tester, english, 'Removed:').right,
        lessThanOrEqualTo(_drawnAt(tester, english, 'Green').left),
      );

      // Hebrew, a Hebrew name.
      final hebrew = _he.savedRemovedMessage(_hebrewName);
      await _draw(tester, hebrew, TextDirection.rtl);
      expect(
        _drawnAt(tester, hebrew, 'סלט').right,
        lessThanOrEqualTo(_drawnAt(tester, hebrew, 'התפריט הוסר:').left),
      );
    });
  });
}
