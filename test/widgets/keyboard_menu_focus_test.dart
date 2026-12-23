// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/widgets/keyboard_menu_focus.dart';

/// Pumps a popup menu button with two items, its first one marked
/// through [KeyboardMenuFocus].
Future<void> _pump(WidgetTester tester) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: KeyboardMenuFocus(
            builder: (context, focusFirst) => PopupMenuButton<int>(
              tooltip: 'More',
              itemBuilder: (_) => [
                PopupMenuItem(value: 1, child: focusFirst(const Text('One'))),
                const PopupMenuItem(value: 2, child: Text('Two')),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Whether the keyboard focus is on the menu item that shows [text].
bool _focusedOn(WidgetTester tester, String text) {
  final node = FocusManager.instance.primaryFocus;
  // The menu's own scope holds every item; only an item's node counts.
  if (node == null || node is FocusScopeNode) return false;
  final focused = node.context!;
  return find
      .descendant(of: find.byWidget(focused.widget), matching: find.text(text))
      .evaluate()
      .isNotEmpty;
}

void main() {
  group('KeyboardMenuFocus', () {
    testWidgets('a menu opened from the keyboard focuses its first item, '
        'and the arrow keys move on (R5 T13)', (tester) async {
      // Arrange
      await _pump(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('One'), findsOneWidget);
      expect(_focusedOn(tester, 'One'), isTrue);

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      // Assert
      expect(_focusedOn(tester, 'Two'), isTrue);
    });

    testWidgets('a menu opened by a tap focuses no item', (tester) async {
      // Arrange
      await _pump(tester);

      // Act
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('One'), findsOneWidget);
      expect(_focusedOn(tester, 'One'), isFalse);
      expect(_focusedOn(tester, 'Two'), isFalse);
    });
  });
}
