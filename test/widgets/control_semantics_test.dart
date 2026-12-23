// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/category_chips.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/menu_filters_row.dart';
import 'package:ketoclub/widgets/restaurant_notices_row.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';

import '../fakes/focus_ring_probe.dart';

/// The English strings the labels are read from.
final AppLocalizations _en = AppLocalizationsEn();

/// Pumps [child] in a localised, scrollable app.
Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

/// The semantics data of the one node labelled [label].
SemanticsData _node(String label) =>
    find.semantics.byLabel(label).evaluate().single.getSemanticsData();

/// Whether the node labelled [label] can take the focus: its focus flag
/// is set either way, not absent.
bool _focusable(String label) =>
    _node(label).flagsCollection.isFocused.toBoolOrNull() != null;

/// Whether the node labelled [label] says it has the focus.
bool _focused(String label) =>
    _node(label).flagsCollection.isFocused.toBoolOrNull() ?? false;

/// An invented dish with a swap, a note and a description.
DishRow _row() => const DishRow(
  dish: Dish(
    id: 'd1',
    name: 'Invented Fish',
    description: 'with a side',
    price: 50,
    options: <DishOption>[],
  ),
  category: 'Mains',
  analysis: AnalysedDish(
    dishId: 'd1',
    name: 'Invented Fish',
    verdict: DishVerdict.modifiable,
    why: 'A side to swap.',
    modification: 'Ask for a salad instead of the side.',
  ),
);

void main() {
  group('ControlSemantics (issue #642)', () {
    testWidgets('the node is focusable, and focused while the control '
        'inside has the keyboard focus', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        Column(
          children: [
            TextButton(onPressed: () {}, child: const Text('before')),
            ControlSemantics(
              label: 'The control',
              onTap: () {},
              child: FocusRing(
                borderRadius: BorderRadius.circular(8),
                child: InkWell(onTap: () {}, child: const Text('drawn')),
              ),
            ),
          ],
        ),
      );
      expect(_focusable('The control'), isTrue);
      expect(_focused('The control'), isFalse);

      // Act: Tab to "before", then to the control.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_focused('The control'), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      // Assert
      expect(_focused('The control'), isTrue);
      expect(find.semantics.byLabel('drawn'), findsNothing);
      handle.dispose();
    });

    testWidgets("a screen reader's focus moves the keyboard focus into the "
        'control', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await _pump(
        tester,
        ControlSemantics(
          label: 'The control',
          onTap: () {},
          child: InkWell(
            focusNode: focus,
            onTap: () {},
            child: const Text('drawn'),
          ),
        ),
      );
      final node = find.semantics.byLabel('The control').evaluate().single;
      expect(node.getSemanticsData().hasAction(SemanticsAction.focus), isTrue);

      // Act
      node.owner!.performAction(node.id, SemanticsAction.focus);
      await tester.pump();

      // Assert
      expect(focus.hasPrimaryFocus, isTrue);
      expect(_focused('The control'), isTrue);
      handle.dispose();
    });

    testWidgets('a control with no tap is not focusable', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        const ControlSemantics(
          label: 'Disabled',
          enabled: false,
          child: InkWell(child: Text('drawn')),
        ),
      );

      // Assert
      expect(_focusable('Disabled'), isFalse);
      expect(_node('Disabled').hasAction(SemanticsAction.focus), isFalse);
      handle.dispose();
    });
  });

  group('every ringed menu control is the focused node while it has the '
      'ring (issue #642)', () {
    testWidgets('the tiles, Filters, a section chip, the notes row, "Ask '
        'your waiter" and the note', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        Column(
          children: [
            VerdictCounterTiles(
              greenCount: 1,
              yellowCount: 2,
              redCount: 3,
              filter: MenuFilter.all,
              onFilterChanged: (_) {},
            ),
            MenuFiltersRow(
              expanded: false,
              onToggle: () {},
              child: const SizedBox.shrink(),
            ),
            CategoryChips(
              categories: const <String>['Mains', 'Sides'],
              onSelected: (_) {},
            ),
            RestaurantNoticesRow(
              notices: const <Dish>[
                Dish(
                  id: 'n1',
                  name: 'Invented notice',
                  description: '',
                  price: 0,
                  options: <DishOption>[],
                ),
              ],
              expanded: false,
              onToggle: () {},
            ),
            DishCard(
              row: _row(),
              localeTag: 'en',
              onShowScript: (_) {},
              note: 'An invented note',
              onEditNote: (_) {},
            ),
          ],
        ),
      );
      // The controls drawn with a focus ring, and the note, which has
      // only the InkWell's own tint.
      final ringed = <String>[
        _en.tileSemanticLabel(_en.tileGreenLabel, 1),
        _en.tileSemanticLabel(_en.tileYellowLabel, 2),
        _en.tileSemanticLabel(_en.tileRedLabel, 3),
        _en.menuFilters,
        _en.categoryChipSemanticLabel('Mains'),
        _en.categoryChipSemanticLabel('Sides'),
        _en.menuRestaurantNotices(1),
        _en.dishCardAskWaiterSemanticLabel('Invented Fish'),
      ];
      final note = _en.dishCardEditNoteOfDishSemanticLabel(
        'Invented Fish',
        'An invented note',
      );
      final targets = [...ringed, note];

      /// The [ControlSemantics] labelled [label].
      Finder control(String label) => find.byWidgetPredicate(
        (w) => w is ControlSemantics && w.label == label,
      );
      for (final label in targets) {
        expect(control(label), findsOneWidget, reason: label);
      }

      /// The label of the control the keyboard focus is in, if any.
      String? keyboardFocus() => FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<ControlSemantics>()
          ?.label;

      // Act: Tab through everything, once round.
      final reached = <String>{};
      for (var press = 0; press < 30; press++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();

        // Assert: at every stop, a control's node says it is focused
        // exactly when the keyboard focus is in it, and a ringed control
        // shows its ring then too.
        final focus = keyboardFocus();
        for (final label in targets) {
          final here = focus == label;
          expect(_focused(label), here, reason: '$label, press $press');
          if (ringed.contains(label)) {
            // A chip's ring is the theme's own (issue #790).
            final chip = find.descendant(
              of: control(label),
              matching: find.byType(RawChip),
            );
            expect(
              chip.evaluate().isEmpty
                  ? focusRingShown(tester, control(label))
                  : chipRingShown(tester, control(label)),
              here,
              reason: '$label ring, press $press',
            );
          }
          if (here) reached.add(label);
        }
      }

      // Assert: every one of them was reached.
      expect(reached, targets.toSet());
      handle.dispose();
    });
  });
}
