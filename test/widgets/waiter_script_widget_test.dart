// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/widgets/waiter_script_widget.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Pumps [child] inside a localised [MaterialApp] and a [Scaffold], the
/// shape every widget test in `test/widgets/` uses.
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
  // handler that answers immediately stands in for it, recording every call
  // so a test can assert on exactly what was copied.
  late List<MethodCall> platformCalls;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    platformCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          platformCalls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  group('WaiterScriptWidget', () {
    testWidgets('build shows a single-line script as one numbered line', (
      tester,
    ) async {
      // Arrange
      const script = 'Replace the fries with a green salad.';

      // Act
      await _pump(tester, const WaiterScriptWidget(script: script));

      // Assert: no newline in the script still yields exactly one
      // numbered line, not zero and not the raw string left unsplit.
      expect(find.text(script), findsOneWidget);
      expect(find.byType(SelectableText), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsNothing);
    });

    testWidgets('build splits a multi-line script into numbered lines', (
      tester,
    ) async {
      // Arrange
      const script =
          'Replace the fries with a green salad.\n'
          'Ask for the sauce on the side.';

      // Act
      await _pump(tester, const WaiterScriptWidget(script: script));

      // Assert: each line is its own selectable line, numbered in order.
      expect(
        find.text('Replace the fries with a green salad.'),
        findsOneWidget,
      );
      expect(find.text('Ask for the sauce on the side.'), findsOneWidget);
      expect(find.byType(SelectableText), findsNWidgets(2));
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('build drops a stray trailing blank line from the count', (
      tester,
    ) async {
      // Arrange
      const script = 'Replace the fries with a green salad.\n';

      // Act
      await _pump(tester, const WaiterScriptWidget(script: script));

      // Assert: the trailing empty piece is not numbered "2".
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsNothing);
    });

    testWidgets('build shows trailingAction beside the copy button', (
      tester,
    ) async {
      // Arrange / Act
      await _pump(
        tester,
        const WaiterScriptWidget(
          script: 'Ask for a salad.',
          trailingAction: Text('extra action'),
        ),
      );

      // Assert
      expect(find.text('extra action'), findsOneWidget);
      expect(find.text(_en.waiterCardCopyButton), findsOneWidget);
    });

    testWidgets('tapping copy invokes onCopied', (tester) async {
      // Arrange
      const script = 'Ask for steamed vegetables instead of rice.';
      var copiedCount = 0;
      await _pump(
        tester,
        WaiterScriptWidget(script: script, onCopied: () => copiedCount++),
      );

      // Act
      await tester.tap(find.text(_en.waiterCardCopyButton));
      await tester.pumpAndSettle();

      // Assert
      expect(copiedCount, 1);
    });

    testWidgets('tapping copy flips the button to the copied label for two '
        'seconds, with no snack bar', (tester) async {
      // Arrange
      const script = 'Ask for steamed vegetables instead of rice.';
      await _pump(tester, const WaiterScriptWidget(script: script));

      // Act
      await tester.tap(find.text(_en.waiterCardCopyButton));
      await tester.pump();

      // Assert: copied state shown inline, nothing on the messenger, and
      // one check mark, the icon's, not a second one in the text (#600).
      expect(find.text(_en.waiterCardCopied), findsOneWidget);
      expect(find.text(_en.waiterCardCopyButton), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(find.textContaining('✓'), findsNothing);

      // Act: just short of two seconds, then past it.
      await tester.pump(const Duration(milliseconds: 1900));
      expect(find.text(_en.waiterCardCopied), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));

      // Assert: back to the plain label.
      expect(find.text(_en.waiterCardCopyButton), findsOneWidget);
      expect(find.text(_en.waiterCardCopied), findsNothing);
    });

    testWidgets('in Hebrew too the copied button shows one check mark, the '
        "icon's (issue #600)", (tester) async {
      // Arrange
      await _pump(
        tester,
        const WaiterScriptWidget(script: 'בלי הלחם, בצלחת'),
        locale: const Locale('he'),
      );

      // Act
      await tester.tap(find.byIcon(Icons.copy));
      await tester.pump();

      // Assert
      expect(find.text('הועתק'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(find.textContaining('✓'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('disposing while the copied state is showing leaves no '
        'pending timer', (tester) async {
      // Arrange
      const script = 'Ask for steamed vegetables instead of rice.';
      await _pump(tester, const WaiterScriptWidget(script: script));
      await tester.tap(find.text(_en.waiterCardCopyButton));
      await tester.pump();

      // Act: remove the widget mid-confirmation.
      await _pump(tester, const SizedBox.shrink());

      // Assert: the framework's pending-timer check would fail the test.
      expect(tester.takeException(), isNull);
    });

    group('a clipboard that refuses (issue #625)', () {
      const script = 'Replace the fries with a green salad.';

      /// Makes every clipboard write fail the way a browser without the
      /// permission fails it: the engine answers with an error envelope.
      void refuseClipboard() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              platformCalls.add(call);
              if (call.method == 'Clipboard.setData') {
                throw PlatformException(
                  code: 'copy_fail',
                  message: 'Clipboard.setData failed.',
                );
              }
              return null;
            });
      }

      testWidgets('says the text could not be copied, throws nothing, and '
          'does not call onCopied or read "Copied"', (tester) async {
        // Arrange
        refuseClipboard();
        var copiedCalls = 0;
        await _pump(
          tester,
          WaiterScriptWidget(script: script, onCopied: () => copiedCalls++),
        );
        expect(find.text(_en.waiterCardCopyFailed), findsNothing);

        // Act
        await tester.tap(find.text(_en.waiterCardCopyButton));
        await tester.pump();

        // Assert
        expect(tester.takeException(), isNull);
        expect(
          platformCalls.where((call) => call.method == 'Clipboard.setData'),
          hasLength(1),
        );
        expect(find.text(_en.waiterCardCopyFailed), findsOneWidget);
        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(find.text(_en.waiterCardCopied), findsNothing);
        expect(find.byIcon(Icons.check), findsNothing);
        // The button can be tried again.
        expect(find.text(_en.waiterCardCopyButton), findsOneWidget);
        expect(copiedCalls, 0);
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('the line is a live region, so a screen reader hears it', (
        tester,
      ) async {
        // Arrange
        refuseClipboard();
        final handle = tester.ensureSemantics();
        await _pump(tester, const WaiterScriptWidget(script: script));

        // Act
        await tester.tap(find.text(_en.waiterCardCopyButton));
        await tester.pump();

        // Assert
        final node = tester.getSemantics(
          find.bySemanticsLabel(_en.waiterCardCopyFailed),
        );
        expect(node.flagsCollection.isLiveRegion, isTrue);
        await tester.pump(const Duration(seconds: 5));
        handle.dispose();
      });

      testWidgets('the line goes after four seconds, and a copy that then '
          'succeeds reads "Copied" with no line', (tester) async {
        // Arrange
        refuseClipboard();
        await _pump(tester, const WaiterScriptWidget(script: script));
        await tester.tap(find.text(_en.waiterCardCopyButton));
        await tester.pump();

        // Act: still there after three seconds, gone after four.
        await tester.pump(const Duration(seconds: 3));
        expect(find.text(_en.waiterCardCopyFailed), findsOneWidget);
        await tester.pump(const Duration(seconds: 1, milliseconds: 100));

        // Assert
        expect(find.text(_en.waiterCardCopyFailed), findsNothing);

        // Act: the clipboard allows the next one.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              platformCalls.add(call);
              return null;
            });
        await tester.tap(find.text(_en.waiterCardCopyButton));
        await tester.pump();

        // Assert
        expect(find.text(_en.waiterCardCopied), findsOneWidget);
        expect(find.text(_en.waiterCardCopyFailed), findsNothing);
        await tester.pump(const Duration(seconds: 3));
      });

      testWidgets('in Hebrew the line reads in Hebrew', (tester) async {
        // Arrange
        refuseClipboard();
        await _pump(
          tester,
          const WaiterScriptWidget(script: 'בלי הצ׳יפס, עם סלט ירוק.'),
          locale: const Locale('he'),
        );

        // Act
        await tester.tap(find.text('העתקת הטקסט'));
        await tester.pump();

        // Assert
        expect(find.text('לא ניתן היה להעתיק את הטקסט כאן.'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('disposing while the line is showing leaves no pending '
          'timer', (tester) async {
        // Arrange
        refuseClipboard();
        await _pump(tester, const WaiterScriptWidget(script: script));
        await tester.tap(find.text(_en.waiterCardCopyButton));
        await tester.pump();

        // Act
        await _pump(tester, const SizedBox.shrink());

        // Assert
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('tapping copy puts the plain script on the clipboard, not the '
        'numbering this widget draws around it', (tester) async {
      // Arrange
      const script =
          'Replace the fries with a green salad.\n'
          'Ask for the sauce on the side.';
      await _pump(tester, const WaiterScriptWidget(script: script));

      // Act
      await tester.tap(find.text(_en.waiterCardCopyButton));
      await tester.pumpAndSettle();

      // Assert: the clipboard call carries the script verbatim — with
      // its newline, and with no "1." / "2." numbering prepended.
      final setData = platformCalls.singleWhere(
        (call) => call.method == 'Clipboard.setData',
      );
      final arguments = setData.arguments as Map<Object?, Object?>;
      expect(arguments['text'], script);
    });

    testWidgets(
      'build announces the whole script as one block, not one node per '
      'numbered line (architecture.md §8.3)',
      (tester) async {
        // Arrange
        final handle = tester.ensureSemantics();
        const script =
            'Replace the fries with a green salad.\n'
            'Ask for the sauce on the side.';

        // Act
        await _pump(tester, const WaiterScriptWidget(script: script));

        // Assert: one merged label for both lines together, read from the
        // dish name's own ancestor upward — the numbered circles and
        // selectable text underneath carry no semantics of their own.
        final label = tester
            .getSemantics(find.text('Replace the fries with a green salad.'))
            .getSemanticsData()
            .label;
        expect(
          label,
          'Replace the fries with a green salad. '
          'Ask for the sauce on the side.',
        );
        handle.dispose();
      },
    );

    testWidgets(
      'build does not overflow at a 2x text scale on a narrow phone width '
      '(architecture.md §8.3)',
      (tester) async {
        // Arrange
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const script =
            'Replace the mashed potatoes with a green salad or steamed '
            'vegetables.\n'
            'Ask for the sauce to be served on the side, not poured over '
            'the dish.';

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
                  child: const SingleChildScrollView(
                    child: WaiterScriptWidget(script: script),
                  ),
                ),
              ),
            ),
          ),
        );

        // Assert
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('build renders correctly in the he locale', (tester) async {
      // Arrange
      const script = 'החליפו את הצ׳יפס בסלט ירוק.';

      // Act
      await _pump(
        tester,
        const WaiterScriptWidget(script: script),
        locale: const Locale('he'),
      );

      // Assert
      expect(find.text(script), findsOneWidget);
    });
  });
}
