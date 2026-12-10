import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/screens/waiter_card_sheet.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/waiter_script_widget.dart';

import '../fakes/fake_screen_brightness.dart';

/// A minimal, valid [Dish] named [name].
Dish _dish(String name) => Dish(
  id: name,
  name: name,
  description: '',
  price: 10,
  options: const <DishOption>[],
);

/// A [DishRow] for a dish named [name], with [modification] carried by a
/// [DishVerdict.modifiable] analysis when [modification] is given, or no
/// analysis at all otherwise.
DishRow _row(String name, {String? modification}) {
  return DishRow(
    dish: _dish(name),
    category: 'Mains',
    analysis: modification == null
        ? null
        : AnalysedDish(
            dishId: name,
            name: name,
            verdict: DishVerdict.modifiable,
            why: 'why',
            modification: modification,
          ),
  );
}

/// Pumps [child] inside a localised [MaterialApp] and a [Scaffold], the
/// shape every widget test in `test/widgets/` and `test/screens/` uses.
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('en'),
}) {
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  // The widget test host has no real platform behind `SystemChannels.platform`,
  // so `Clipboard.setData`'s call would otherwise never resolve; a mock
  // handler that answers immediately stands in for it (mirrors
  // test/widgets/waiter_script_widget_test.dart).
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  group('WaiterCardSheet.new (single-row convenience)', () {
    testWidgets('Done pops the sheet and the close button stays', (
      tester,
    ) async {
      // Arrange: a route that pushes the sheet.
      final row = _row('Grilled Salmon', modification: 'Ask for a swap.');
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(body: WaiterCardSheet(row: row)),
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

      // Assert: both controls are present.
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Done'), findsOneWidget);

      // Act
      await tester.tap(find.widgetWithText(FilledButton, 'Done'));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(WaiterCardSheet), findsNothing);
    });

    testWidgets('opening the card puts the keyboard focus on its Close '
        'button (R5 T13)', (tester) async {
      // Arrange
      final row = _row('Grilled Salmon', modification: 'Ask for a swap.');
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showKetoClubSheet<void>(
                  context: context,
                  showDragHandle: true,
                  builder: (_) => WaiterCardSheet(row: row),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      // Act
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Assert: the focus is inside the card, on its first control, so a
      // screen reader announces it and Tab goes on from there.
      final close = find.widgetWithIcon(IconButton, Icons.close);
      final focused = FocusManager.instance.primaryFocus!.context!;
      expect(
        find.ancestor(of: find.byWidget(focused.widget), matching: close),
        findsOneWidget,
      );
    });

    testWidgets('Done stays on screen when the content is taller than the '
        'viewport', (tester) async {
      // Arrange
      tester.view.physicalSize = const Size(400, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final row = _row(
        'Grilled Salmon',
        modification: List.generate(12, (i) => 'Step number $i').join('\n'),
      );

      // Act
      await _pump(tester, WaiterCardSheet(row: row));

      // Assert: pinned, so visible without scrolling.
      final done = tester.getRect(find.widgetWithText(FilledButton, 'Done'));
      expect(done.bottom, lessThanOrEqualTo(500));
    });

    testWidgets('build shows waiterCardTitle, the dish name and the script', (
      tester,
    ) async {
      // Arrange
      const script = 'Replace the fries with a green salad.';
      final row = _row('Grilled Salmon', modification: script);

      // Act
      await _pump(tester, WaiterCardSheet(row: row));

      // Assert
      expect(find.text('Say this to the waiter'), findsOneWidget);
      expect(find.text('Grilled Salmon'), findsOneWidget);
      expect(find.byType(WaiterScriptWidget), findsOneWidget);
      expect(find.text(script), findsOneWidget);
    });

    for (final entry in const {
      'en': ('Copy text', 'The text could not be copied here.'),
      'he': ('העתק טקסט', 'לא ניתן היה להעתיק את הטקסט כאן.'),
    }.entries) {
      testWidgets('a clipboard that refuses is said inside the card, where '
          'a snack bar would sit under it, and throws nothing '
          '(${entry.key}, issue #625)', (tester) async {
        // Arrange: the browser denies the clipboard.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                throw PlatformException(code: 'copy_fail');
              }
              return null;
            });
        final (copy, failed) = entry.value;
        await _pump(
          tester,
          WaiterCardSheet(
            row: _row('Grilled Salmon', modification: 'No fries.'),
          ),
          locale: Locale(entry.key),
        );
        expect(find.text(failed), findsNothing);

        // Act
        await tester.tap(find.text(copy));
        await tester.pump();

        // Assert
        expect(tester.takeException(), isNull);
        expect(
          find.descendant(
            of: find.byType(WaiterCardSheet),
            matching: find.text(failed),
          ),
          findsOneWidget,
        );
        expect(find.byType(SnackBar), findsNothing);
        await tester.pump(const Duration(seconds: 5));
        expect(find.text(failed), findsNothing);
      });
    }

    testWidgets('build shows no script section when the row has none', (
      tester,
    ) async {
      // Arrange
      final row = _row('Mystery bowl');

      // Act
      await _pump(tester, WaiterCardSheet(row: row));

      // Assert
      expect(find.text('Mystery bowl'), findsOneWidget);
      expect(find.byType(WaiterScriptWidget), findsNothing);
    });

    testWidgets('build shows no tabs for a single row', (tester) async {
      // Arrange
      final row = _row('Grilled Salmon', modification: 'Ask for a swap.');

      // Act
      await _pump(tester, WaiterCardSheet(row: row));

      // Assert
      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets('build renders the dish name verbatim in the he locale', (
      tester,
    ) async {
      // Arrange
      const script = 'החליפו את הצ׳יפס בסלט ירוק.';
      final row = _row('Grilled Salmon', modification: script);

      // Act
      await _pump(
        tester,
        WaiterCardSheet(row: row),
        locale: const Locale('he'),
      );

      // Assert
      expect(find.text('זה מה שאומרים למלצר'), findsOneWidget);
      expect(find.text('Grilled Salmon'), findsOneWidget);
      expect(find.text(script), findsOneWidget);

      // Assert: this screen actually renders under RTL directionality for
      // the he locale, not merely with Hebrew strings under an LTR frame —
      // the layout-mirroring claim the acceptance criteria asks for.
      final context = tester.element(find.text('Grilled Salmon'));
      expect(Directionality.of(context), TextDirection.rtl);
    });

    testWidgets(
      'build does not overflow at a 2x text scale on a narrow phone width '
      '(architecture.md §8.3)',
      (tester) async {
        // Arrange: a long dish name and a multi-line script together —
        // the busiest shape this sheet renders — on a 320-wide surface, a
        // small phone, at 2x text scale.
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final row = _row(
          'Grilled Sea Bass with Roasted Root Vegetable Medley',
          modification:
              'Replace the mashed potatoes with a green salad or steamed '
              'vegetables.\n'
              'Ask for the sauce to be served on the side.',
        );

        // Act
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: WaiterCardSheet(row: row),
                ),
              ),
            ),
          ),
        );

        // Assert
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('raises the brightness on open and restores it on close', (
      tester,
    ) async {
      // Arrange
      final brightness = FakeScreenBrightness();
      final row = _row('Grilled Salmon', modification: 'Ask for a swap.');

      // Act: open.
      await _pump(
        tester,
        WaiterCardSheet(row: row, screenBrightness: brightness),
      );

      // Assert: raised exactly once, not yet restored.
      expect(brightness.raiseCount, 1);
      expect(brightness.restoreCount, 0);

      // Act: close, by pumping a tree that no longer holds the sheet.
      await _pump(tester, const SizedBox.shrink());

      // Assert
      expect(brightness.restoreCount, 1);
    });
  });

  // ---------------------------------------------------------------------------
  // Hidden-carbs panel (issue #213)
  // ---------------------------------------------------------------------------

  group('_HiddenCarbsPanel', () {
    DishRow rowWithFlags(List<HiddenCarb> flags) => DishRow(
      dish: _dish('Grilled Salmon'),
      category: 'Mains',
      analysis: AnalysedDish(
        dishId: 'Grilled Salmon',
        name: 'Grilled Salmon',
        verdict: DishVerdict.modifiable,
        why: 'Suspicious glaze',
        modification: 'Ask for the glaze on the side',
        hiddenCarbs: flags,
      ),
    );

    testWidgets('panel is visible when the dish has hidden-carb flags', (
      tester,
    ) async {
      // Arrange
      const flag = HiddenCarb(
        source: 'house glaze',
        certainty: HiddenCarbCertainty.likely,
        waiterQuestion: 'Is the glaze sugar-free?',
      );
      final row = rowWithFlags([flag]);

      // Act
      await _pump(tester, WaiterCardSheet(row: row));

      // Assert
      expect(find.text('Possible hidden carbs'), findsOneWidget);
      expect(find.text('house glaze'), findsOneWidget);
      expect(find.text('Is the glaze sugar-free?'), findsOneWidget);
    });

    testWidgets('panel is not shown when the dish has no flags', (
      tester,
    ) async {
      // Arrange — yellow dish with no hidden-carb flags
      final row = _row('Grilled Salmon', modification: 'No fries please.');

      // Act
      await _pump(tester, WaiterCardSheet(row: row));

      // Assert
      expect(find.text('Possible hidden carbs'), findsNothing);
    });
  });

  // ---------------------------------------------------------------------------
  // A Keton result (issue #529)
  // ---------------------------------------------------------------------------

  group('a Keton yellow dish (issue #529)', () {
    const script = 'בלי הלחם, בצלחת';
    const flags = [
      HiddenCarb(
        source: 'חומר מקשר בבשר',
        certainty: HiddenCarbCertainty.suspected,
        waiterQuestion: 'לשאול אם יש פירורי לחם או עמילן בבשר',
      ),
      HiddenCarb(
        source: 'סוכר, עמילן או תפוח אדמה',
        certainty: HiddenCarbCertainty.suspected,
        waiterQuestion: 'לשאול אם יש סוכר, עמילן או תפוח אדמה',
      ),
    ];

    /// A Hebrew dish as Keton sends it: a script, two kitchen questions,
    /// no net-carb estimate.
    final row = DishRow(
      dish: _dish('המבורגר בלחמנייה'),
      category: 'עיקריות',
      analysis: const AnalysedDish(
        dishId: 'המבורגר בלחמנייה',
        name: 'המבורגר בלחמנייה',
        verdict: DishVerdict.modifiable,
        why: 'מוגשת בתוך לחם',
        modification: script,
        hiddenCarbs: flags,
        ruleCode: 'Y2',
      ),
    );

    for (final locale in const [Locale('he'), Locale('en')]) {
      testWidgets('shows its script and both kitchen questions right to '
          'left in the ${locale.languageCode} UI', (tester) async {
        // Act
        await _pump(tester, WaiterCardSheet(row: row), locale: locale);

        // Assert: the script, in the menu's direction.
        expect(find.text(script), findsOneWidget);
        expect(
          Directionality.of(tester.element(find.text(script))),
          TextDirection.rtl,
        );

        // Assert: every kitchen question and its source, right to left.
        expect(
          find.text(
            locale.languageCode == 'he'
                ? 'פחמימות נסתרות אפשריות'
                : 'Possible hidden carbs',
          ),
          findsOneWidget,
        );
        for (final flag in flags) {
          for (final text in [flag.source, flag.waiterQuestion]) {
            expect(find.text(text), findsOneWidget);
            expect(
              tester.widget<Text>(find.text(text)).textDirection,
              TextDirection.rtl,
              reason: text,
            );
          }
        }

        // Assert: no net-carb figure is shown.
        expect(find.textContaining('net carbs'), findsNothing);
      });
    }
  });

  // ---------------------------------------------------------------------------
  // The script and its hidden carbs (issue #584)
  // ---------------------------------------------------------------------------

  group('the script and its hidden carbs (issue #584)', () {
    const sugar = HiddenCarb(
      source: 'Sugar, starch or potato',
      certainty: HiddenCarbCertainty.suspected,
      waiterQuestion: 'Ask whether it has sugar, starch or potato',
    );
    const binder = HiddenCarb(
      source: 'Binder in the meat',
      certainty: HiddenCarbCertainty.suspected,
      waiterQuestion: 'Ask whether the meat has breadcrumbs or starch',
    );

    /// A Keton yellow whose script is [script], with [flags].
    DishRow ketonRow(String script, List<HiddenCarb> flags) => DishRow(
      dish: _dish('Caesar salad'),
      category: 'Starters',
      analysis: AnalysedDish(
        dishId: 'Caesar salad',
        name: 'Caesar salad',
        verdict: DishVerdict.modifiable,
        why: 'One detail to check with the kitchen',
        modification: script,
        hiddenCarbs: flags,
        ruleCode: 'Y6',
      ),
    );

    testWidgets("a script that is the only hidden carb's question shows it "
        'once, with no hidden-carbs panel', (tester) async {
      // Arrange: Keton's composer makes the question the whole script.
      final row = ketonRow(sugar.waiterQuestion, const [sugar]);

      // Act
      await _pump(tester, WaiterCardSheet(row: row));

      // Assert
      expect(find.text(sugar.waiterQuestion), findsOneWidget);
      expect(find.text('Possible hidden carbs'), findsNothing);
      expect(find.text(sugar.source), findsNothing);
    });

    testWidgets('the panel lists only the flags the script does not ask', (
      tester,
    ) async {
      // Arrange
      final row = ketonRow(binder.waiterQuestion, const [binder, sugar]);

      // Act
      await _pump(tester, WaiterCardSheet(row: row));

      // Assert: each sentence once; the second flag stays in the panel.
      expect(find.text(binder.waiterQuestion), findsOneWidget);
      expect(find.text(binder.source), findsNothing);
      expect(find.text('Possible hidden carbs'), findsOneWidget);
      expect(find.text(sugar.source), findsOneWidget);
      expect(find.text(sugar.waiterQuestion), findsOneWidget);
    });
  });
}
