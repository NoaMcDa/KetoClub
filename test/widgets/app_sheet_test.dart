// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/widgets/app_sheet.dart';

/// Key of the probe filling the sheet.
const Key _probeKey = Key('sheet-probe');

/// Pumps a button that opens [showKetoClubSheet] at [size], opens it, and
/// returns once the sheet has settled.
Future<void> _openSheet(
  WidgetTester tester,
  Size size, {
  bool showDragHandle = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showKetoClubSheet<void>(
              context: context,
              showDragHandle: showDragHandle,
              builder: (_) => const SizedBox(
                key: _probeKey,
                width: double.infinity,
                height: 200,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// The height of the sheet's own surface: the probe's height, plus the
/// drag handle's row when one is shown.
double _sheetHeight(WidgetTester tester) => tester
    .getSize(
      find
          .ancestor(of: find.byKey(_probeKey), matching: find.byType(Material))
          .first,
    )
    .height;

void main() {
  group('showKetoClubSheet', () {
    testWidgets('caps the sheet at the dialog width, centred, at 1200px', (
      tester,
    ) async {
      // Arrange + Act
      await _openSheet(tester, const Size(1200, 800));

      // Assert
      final rect = tester.getRect(find.byKey(_probeKey));
      expect(rect.width, lessThanOrEqualTo(kSheetMaxWidth));
      expect(rect.center.dx, closeTo(600, 0.5));
    });

    testWidgets('is full width at 390px, as before the cap', (tester) async {
      // Arrange + Act
      await _openSheet(tester, const Size(390, 800));

      // Assert
      expect(tester.getRect(find.byKey(_probeKey)).width, 390);
    });

    testWidgets('shows a drag handle only when asked to', (tester) async {
      // Arrange + Act
      await _openSheet(tester, const Size(390, 800), showDragHandle: true);

      // Assert
      expect(_sheetHeight(tester), 200 + kMinInteractiveDimension);
    });

    testWidgets('shows no drag handle by default', (tester) async {
      // Arrange + Act
      await _openSheet(tester, const Size(390, 800));

      // Assert
      expect(_sheetHeight(tester), 200);
    });
  });

  group('keyboard focus in a sheet (issue #643)', () {
    /// Pumps a page with a button that opens a sheet holding a text field
    /// and a Save button, and opens it with the keyboard.
    Future<void> openWithKeyboard(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextButton(onPressed: () {}, child: const Text('before')),
                  TextButton(
                    onPressed: () => showKetoClubSheet<void>(
                      context: context,
                      builder: (sheetContext) => Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const TextField(autofocus: true),
                          FilledButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      for (var press = 0; press < 2; press++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    /// The text of the button holding the keyboard focus, if any.
    String? focusedButton() {
      final context = FocusManager.instance.primaryFocus?.context;
      final button =
          context?.findAncestorWidgetOfExactType<TextButton>() ??
          context?.findAncestorWidgetOfExactType<FilledButton>();
      final child = button?.child;
      return child is Text ? child.data : null;
    }

    /// Whether the keyboard focus is in the sheet's text field.
    bool inField() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>() !=
        null;

    testWidgets('Tab and Shift+Tab go round the sheet and never leave it', (
      tester,
    ) async {
      // Arrange
      await openWithKeyboard(tester);
      expect(inField(), isTrue);

      // Act + Assert: forwards, round twice.
      for (var press = 0; press < 4; press++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          inField() || focusedButton() == 'Save',
          isTrue,
          reason: 'Tab $press',
        );
      }
      // Backwards.
      for (var press = 0; press < 4; press++) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(
          inField() || focusedButton() == 'Save',
          isTrue,
          reason: 'Shift+Tab $press',
        );
      }

      // Assert: the loop is the sheet's own, whatever the platform's
      // default for a route (the web's leaves the app).
      expect(
        FocusManager.instance.primaryFocus!.nearestScope!.traversalEdgeBehavior,
        kModalTraversalEdgeBehavior,
      );
    });

    testWidgets('Escape closes it from any stop, and the focus goes back '
        'to the button that opened it', (tester) async {
      // Arrange: on Save, after a full round.
      await openWithKeyboard(tester);
      for (var press = 0; press < 3; press++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focusedButton(), 'Save');

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Save'), findsNothing);
      expect(focusedButton(), 'open');
    });

    testWidgets('after Save the focus goes back to the button that opened '
        'it', (tester) async {
      // Arrange
      await openWithKeyboard(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Save'), findsNothing);
      expect(focusedButton(), 'open');
    });
  });
}
