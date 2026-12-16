import 'dart:ui' show Tristate;

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/widgets/menu_search_field.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Pumps [child] inside a localised [MaterialApp] and a [Scaffold], the
/// shape every widget test in `test/widgets/` uses.
Future<void> _pump(WidgetTester tester, Widget child) {
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('MenuSearchField', () {
    testWidgets('shows the hint text and no clear button when empty', (
      tester,
    ) async {
      // Arrange & Act
      await _pump(tester, MenuSearchField(onChanged: (_) {}));

      // Assert
      expect(find.text(_en.menuSearchHint), findsOneWidget);
      expect(find.byIcon(Icons.clear), findsNothing);
    });

    testWidgets('typing reports every change through onChanged', (
      tester,
    ) async {
      // Arrange
      final reported = <String>[];
      await _pump(tester, MenuSearchField(onChanged: reported.add));

      // Act
      await tester.enterText(find.byType(TextField), 'fries');

      // Assert
      expect(reported, ['fries']);
    });

    testWidgets('a non-empty field shows a clear button that reports an empty '
        'string and empties the field', (tester) async {
      // Arrange
      final reported = <String>[];
      await _pump(tester, MenuSearchField(onChanged: reported.add));
      await tester.enterText(find.byType(TextField), 'fries');
      await tester.pump();
      expect(find.byIcon(Icons.clear), findsOneWidget);

      // Act
      await tester.tap(find.byIcon(Icons.clear));
      await tester.pump();

      // Assert
      expect(reported.last, '');
      expect(find.byIcon(Icons.clear), findsNothing);
      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.controller!.text, '');
    });

    testWidgets('starts from the query it is given, so a field built afresh '
        'shows the search still filtering (issue #286)', (tester) async {
      // Arrange & Act
      await _pump(tester, MenuSearchField(query: 'salmon', onChanged: (_) {}));

      // Assert
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'salmon',
      );
      expect(find.byIcon(Icons.clear), findsOneWidget);
    });

    testWidgets('follows a query changed from outside, and keeps the cursor '
        'while the user types (issue #286)', (tester) async {
      // Arrange: a field whose query mirrors what is typed, as the menu
      // screen's does through MenuController.setQuery.
      var query = '';
      late StateSetter rebuild;
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MenuSearchField(
              query: query,
              onChanged: (text) => setState(() => query = text),
            );
          },
        ),
      );
      await tester.enterText(find.byType(TextField), 'sal');
      await tester.pump();
      TextEditingController field() =>
          tester.widget<TextField>(find.byType(TextField)).controller!;
      expect(field().text, 'sal');
      expect(field().selection, const TextSelection.collapsed(offset: 3));

      // Act: the query is cleared elsewhere.
      rebuild(() => query = '');
      await tester.pump();

      // Assert
      expect(field().text, '');
    });

    testWidgets('is one enabled text field to a screen reader, named once '
        '(issues #642, #692)', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();
      await _pump(tester, MenuSearchField(onChanged: (_) {}));

      // Assert: one text-field node, enabled, labelled once, the hint
      // not read on top of the label.
      final fields = find.semantics.byPredicate(
        (node) => node.getSemanticsData().flagsCollection.isTextField,
      );
      expect(fields, findsOne);
      final data = fields.evaluate().single.getSemanticsData();
      expect(data.flagsCollection.isEnabled, Tristate.isTrue);
      expect(data.label, _en.menuSearchSemanticLabel);
      expect(find.text(_en.menuSearchHint), findsOneWidget);
      handle.dispose();
    });

    testWidgets('after a screen reader presses Clear, the field has the '
        'focus and takes typing (issue #642)', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();
      final reported = <String>[];
      await _pump(tester, MenuSearchField(onChanged: reported.add));
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump();

      // Act: the clear button, as a screen reader presses it.
      tester.semantics.tap(
        find.semantics.byPredicate(
          (node) => node.getSemanticsData().tooltip == _en.menuSearchClear,
        ),
      );
      await tester.pump();

      // Assert: the field has the focus and an open input connection.
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText),
      );
      expect(editable.widget.focusNode.hasPrimaryFocus, isTrue);
      expect(tester.testTextInput.hasAnyClients, isTrue);

      // Act: type, with no tap on the field first.
      tester.testTextInput.enterText('fish');
      await tester.pump();

      // Assert
      expect(reported.last, 'fish');
      expect(find.semantics.byAction(SemanticsAction.setText), findsOne);
      handle.dispose();
    });

    group("the web's second focus request after Clear (R5 T10)", () {
      /// Types `zzz`, presses Clear, and records every focus change of
      /// the field from then on.
      Future<List<bool>> clearAndWatch(
        WidgetTester tester, {
        bool? refocusAfterClear,
      }) async {
        await _pump(
          tester,
          MenuSearchField(
            onChanged: (_) {},
            refocusAfterClear: refocusAfterClear,
          ),
        );
        await tester.enterText(find.byType(TextField), 'zzz');
        await tester.pump();
        await tester.tap(find.byTooltip(_en.menuSearchClear));
        await tester.pump();
        final focus = tester
            .state<EditableTextState>(find.byType(EditableText))
            .widget
            .focusNode;
        expect(focus.hasPrimaryFocus, isTrue);
        final changes = <bool>[];
        focus.addListener(() => changes.add(focus.hasPrimaryFocus));
        return changes;
      }

      testWidgets('what is typed straight after Clear is kept, and the '
          'focus never leaves the field', (tester) async {
        // Arrange
        final changes = await clearAndWatch(tester, refocusAfterClear: true);

        // Act: typing starts 100 ms after Clear and goes on past the
        // moment the second request would have run.
        await tester.pump(const Duration(milliseconds: 100));
        tester.testTextInput.enterText('ס');
        await tester.pump(const Duration(milliseconds: 120));
        tester.testTextInput.enterText('סל');
        await tester.pump(const Duration(milliseconds: 60));
        tester.testTextInput.enterText('סלט');
        await tester.pump(const Duration(milliseconds: 300));

        // Assert
        expect(find.text('סלט'), findsOneWidget);
        expect(changes.where((focused) => !focused), isEmpty);
      });

      testWidgets('with nothing typed, the field gives the focus up and '
          'takes it back', (tester) async {
        // Arrange
        final changes = await clearAndWatch(tester, refocusAfterClear: true);

        // Act
        await tester.pump(const Duration(milliseconds: 210));
        await tester.pump(const Duration(milliseconds: 60));

        // Assert
        expect(changes, contains(false));
        expect(changes.last, isTrue);
      });

      testWidgets('is not made off the web or without a semantics tree', (
        tester,
      ) async {
        // Arrange
        final changes = await clearAndWatch(tester);

        // Act
        await tester.pump(const Duration(milliseconds: 400));

        // Assert
        expect(changes, isEmpty);
      });
    });

    testWidgets('keeps the text beside it out of its label, as the legend '
        'sits below it behind Filters (issue #692)', (tester) async {
      // Arrange: the field above a block of text, inside one parent that
      // forms no node of its own, the shape of the Filters row's child.
      const legend = 'Green: order as it is. Red: skip it.';
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        Column(
          children: [
            MenuSearchField(onChanged: (_) {}),
            const Text(legend),
          ],
        ),
      );

      // Assert: still one text field, and the legend is its own text.
      final fields = find.semantics.byPredicate(
        (node) => node.getSemanticsData().flagsCollection.isTextField,
      );
      expect(fields, findsOne);
      final label = fields.evaluate().single.getSemanticsData().label;
      expect(label, isNot(contains(legend)));
      expect(find.semantics.byLabel(legend), findsOne);
      handle.dispose();
    });
  });
}
