import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/screens/scan_screen.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/page_picker.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/services/platform/qr_scanner.dart';
import 'package:ketoclub/services/platform/scan_budget.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/scan_controller.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/scan_failure_copy.dart';
import 'package:ketoclub/widgets/scanned_pages_sheet.dart';
import 'package:ketoclub/widgets/word_wrap_label.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_page_picker.dart';
import '../fakes/fake_qr_scanner.dart';
import '../fakes/fake_scanned_menu_classifier.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/focus_ring_probe.dart';

/// The English strings a test can read expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings for the RTL test.
final AppLocalizations _he = AppLocalizationsHe();

/// Pumps the screen over [controller]. Every route other than `/` is
/// recorded into [pushed] and answered with a marker widget.
///
/// [backendConfigured] defaults to true: only a build with a backend can
/// read pages (D32), so the page tests need one. The no-backend state has
/// its own tests.
Future<void> _pump(
  WidgetTester tester,
  ScanController controller, {
  Locale locale = const Locale('en'),
  List<String>? pushed,
  PagePicker? picker,
  bool backendConfigured = true,
  String? photosProvider,
}) async {
  // Tall enough that the whole screen is built: a ListView builds lazily,
  // so anything below the fold would be absent from the tree.
  tester.view
    ..physicalSize = const Size(800, 3200)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) {
          if (settings.name == '/') {
            return ChangeNotifierProvider<ScanController>.value(
              value: controller,
              child: ScanScreen(
                pagePicker: picker ?? FakePagePicker(),
                backendConfigured: backendConfigured,
                photosProvider: photosProvider,
              ),
            );
          }
          pushed?.add(settings.name!);
          return Text('pushed:${settings.name}');
        },
      ),
    ),
  );
}

ScanController _controller(
  FakeMenuRepository repository, {
  FakeScannedMenuClassifier? classifier,
  FakeSettingsStore? settings,
}) => ScanController(
  classifier: classifier ?? FakeScannedMenuClassifier(),
  repository: repository,
  clock: FakeClock(DateTime.utc(2026, 9, 29)),
  settingsStore: settings ?? FakeSettingsStore(),
);

/// A distinct JPEG page, so several in one scan do not compare equal.
ScannedPage _jpeg(int seed, {int bytes = 3}) => ScannedPage(
  mimeType: ScannedPage.jpeg,
  bytes: Uint8List.fromList([seed, ...List<int>.filled(bytes - 1, 1)]),
);

/// A PDF page of [bytes] bytes.
ScannedPage _pdf({int bytes = 2048}) =>
    ScannedPage(mimeType: ScannedPage.pdf, bytes: Uint8List(bytes));

/// A controller whose budget shrinks PDFs with [shrinker] (D35).
ScanController _controllerWith(PdfShrinker shrinker) => ScanController(
  classifier: FakeScannedMenuClassifier(),
  repository: FakeMenuRepository(),
  clock: FakeClock(DateTime.utc(2026, 9, 29)),
  settingsStore: FakeSettingsStore(),
  scanBudget: ScanBudget(
    downscaler: const NoImageDownscaler(),
    pdfShrinker: shrinker,
  ),
);

/// A PDF shrinker that holds until [release], then answers a 1 KiB PDF
/// carrying [report].
final class _HeldPdfShrinker implements PdfShrinker {
  new(this.report);

  final PdfShrinkReport report;
  final Completer<void> _gate = Completer<void>();

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<PdfShrinkResult> shrink(
    Uint8List pdf, {
    required int targetBytes,
  }) async {
    await _gate.future;
    return PdfShrunk(Uint8List(1024), report);
  }
}

/// The button that analyses the collected pages.
Finder _analysePages(AppLocalizations l10n) =>
    find.widgetWithText(FilledButton, l10n.scanScreenAnalysePages);

/// The primary button when sending the same pages again can help (#587).
Finder get _retry => find.widgetWithText(FilledButton, _en.actionRetry);

/// The [AppNotice] saying [message] (issue #587).
Finder _notice(String message) => find.widgetWithText(AppNotice, message);

/// An action button, found by its label.
///
/// `OutlinedButton.icon` builds a private subclass, which `byType` would
/// not match, hence `bySubtype`.
Finder _action(String label) => find.ancestor(
  of: find.text(label),
  matching: find.bySubtype<OutlinedButton>(),
);

/// Whether [finder]'s button is enabled.
bool _enabled(WidgetTester tester, Finder finder) =>
    tester.widget<ButtonStyleButton>(finder).onPressed != null;

/// The Analyse button, found by its label.
Finder _analyse(AppLocalizations l10n) =>
    find.widgetWithText(FilledButton, l10n.scanAnalyse);

/// The "Scan QR code" button, the QR mode's one primary action.
///
/// `FilledButton.icon` builds a private subclass, hence `bySubtype`.
Finder _scanQr(AppLocalizations l10n) => find.ancestor(
  of: find.text(l10n.scanQrAction),
  matching: find.bySubtype<FilledButton>(),
);

/// Every primary (filled) button on screen.
Finder get _filled => find.bySubtype<FilledButton>();

/// The page row's Move button named [tooltip] (issue #615).
IconButton _moveButton(WidgetTester tester, String tooltip) =>
    tester.widget<IconButton>(
      find.byWidgetPredicate((w) => w is IconButton && w.tooltip == tooltip),
    );

/// The [IconButton] holding the keyboard focus, or null.
IconButton? _focusedIconButton() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<IconButton>();

/// How many semantics nodes carry [text] in their label, value, hint or
/// tooltip: what a screen reader reads out (issue #616).
int _semanticsMentions(WidgetTester tester, String text) {
  var count = 0;
  bool visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if ([
      data.label,
      data.value,
      data.hint,
      data.tooltip,
    ].any((part) => part.contains(text))) {
      count++;
    }
    node.visitChildren(visit);
    return true;
  }

  final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
  visit(owner.rootSemanticsNode!);
  return count;
}

/// Selects the mode segment labelled [label] (issue #247).
Future<void> _selectMode(WidgetTester tester, String label) async {
  await tester.tap(find.text(hyphensJoined(label)));
  await tester.pumpAndSettle();
}

void main() {
  group('ScanScreen', () {
    late FakeMenuRepository repository;
    late ScanController controller;

    setUp(() {
      repository = FakeMenuRepository();
      controller = _controller(repository);
    });

    tearDown(() => controller.dispose());

    testWidgets('shows the localized title, intro and paste field', (
      tester,
    ) async {
      // Act
      await _pump(tester, controller);
      await _selectMode(tester, _en.scanScreenModePaste);

      // Assert
      expect(find.text(_en.scanTitle), findsOneWidget);
      expect(find.text(_en.scanPasteIntro), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(_analyse(_en), findsOneWidget);
    });

    testWidgets(
      'build under Locale(he) renders the Hebrew copy, right to left',
      (tester) async {
        // Act
        await _pump(tester, controller, locale: const Locale('he'));
        await _selectMode(tester, _he.scanScreenModePaste);

        // Assert
        expect(find.text(_he.scanTitle), findsOneWidget);
        expect(find.text(_he.scanPasteIntro), findsOneWidget);
        expect(_analyse(_he), findsOneWidget);
        expect(
          Directionality.of(tester.element(find.byType(TextField))),
          TextDirection.rtl,
        );
      },
    );

    testWidgets('Analyse is disabled while the field is empty', (tester) async {
      // Act
      await _pump(tester, controller);
      await _selectMode(tester, _en.scanScreenModePaste);

      // Assert
      expect(tester.widget<FilledButton>(_analyse(_en)).onPressed, isNull);
    });

    testWidgets('typing enables Analyse', (tester) async {
      // Arrange
      await _pump(tester, controller);
      await _selectMode(tester, _en.scanScreenModePaste);

      // Act
      await tester.enterText(find.byType(TextField), 'Grilled salmon');
      await tester.pump();

      // Assert
      expect(tester.widget<FilledButton>(_analyse(_en)).onPressed, isNotNull);
    });

    testWidgets('Analyse stores the menu and opens /venue/scan/{id}', (
      tester,
    ) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModePaste);
      await tester.enterText(
        find.byType(TextField),
        'Grilled salmon 68 ₪\nCaesar salad',
      );
      await tester.pump();

      // Act
      await tester.tap(_analyse(_en));
      await tester.pumpAndSettle();

      // Assert
      final stored = repository.storedMenus.single;
      expect(pushed, ['/venue/scan/${stored.venueRef.platformId}']);
      expect(stored.allDishes.map((d) => d.name), [
        'Grilled salmon',
        'Caesar salad',
      ]);
      expect(stored.categories.single.name, _en.sourcePasted);
    });

    testWidgets('a paste with no dish shows the empty-paste copy and stays', (
      tester,
    ) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModePaste);
      await tester.enterText(find.byType(TextField), '45 ₪');
      await tester.pump();

      // Act
      await tester.tap(_analyse(_en));
      await tester.pumpAndSettle();

      // Assert: one notice, not bare red text (#587).
      expect(_notice(_en.scanEmptyPaste), findsOneWidget);
      expect(pushed, isEmpty);
      expect(repository.storedMenus, isEmpty);
    });

    testWidgets('editing after the empty-paste copy clears it', (tester) async {
      // Arrange
      await _pump(tester, controller);
      await _selectMode(tester, _en.scanScreenModePaste);
      await tester.enterText(find.byType(TextField), '45 ₪');
      await tester.pump();
      await tester.tap(_analyse(_en));
      await tester.pumpAndSettle();
      expect(find.text(_en.scanEmptyPaste), findsOneWidget);

      // Act
      await tester.enterText(find.byType(TextField), 'Steak');
      await tester.pump();

      // Assert
      expect(find.text(_en.scanEmptyPaste), findsNothing);
    });

    testWidgets('one word is no menu: the empty-paste copy, nothing stored '
        '(#580)', (tester) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModePaste);
      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pump();

      // Act
      await tester.tap(_analyse(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanEmptyPaste), findsOneWidget);
      expect(pushed, isEmpty);
      expect(repository.storedMenus, isEmpty);
    });

    testWidgets('a pasted website address says it is a link and opens the '
        "site's menu instead of analysing it (#580)", (tester) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModePaste);

      // Act
      await tester.enterText(find.byType(TextField), 'https://cafe.co.il/menu');
      await tester.pump();

      // Assert: one primary button, and it opens the site.
      expect(find.text(_en.scanPasteLinkNotice), findsOneWidget);
      expect(_analyse(_en), findsNothing);
      expect(_filled, findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, _en.scanPasteOpenSite),
      );
      await tester.pumpAndSettle();
      expect(pushed, [
        '/venue/website/${Uri.encodeComponent('https://cafe.co.il/menu')}',
      ]);
      expect(repository.storedMenus, isEmpty);
    });

    testWidgets('a pasted Wolt link offers to open it (#580)', (tester) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModePaste);
      await tester.enterText(
        find.byType(TextField),
        'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum',
      );
      await tester.pump();

      // Act
      await tester.tap(
        find.widgetWithText(FilledButton, _en.venueSearchOpenLink),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, ['/venue/wolt/vitrina-lilinblum']);
    });

    testWidgets('a link with a menu under it is text again, for Analyse '
        '(#580)', (tester) async {
      // Arrange
      await _pump(tester, controller);
      await _selectMode(tester, _en.scanScreenModePaste);
      await tester.enterText(find.byType(TextField), 'https://cafe.co.il');
      await tester.pump();
      expect(find.text(_en.scanPasteLinkNotice), findsOneWidget);

      // Act
      await tester.enterText(
        find.byType(TextField),
        'https://cafe.co.il\nHummus 32\nSoup 28',
      );
      await tester.pump();

      // Assert
      expect(find.text(_en.scanPasteLinkNotice), findsNothing);
      expect(tester.widget<FilledButton>(_analyse(_en)).onPressed, isNotNull);
    });

    testWidgets('Hebrew renders the link notice and the button', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, controller, locale: const Locale('he'));
      await _selectMode(tester, _he.scanScreenModePaste);

      // Act
      await tester.enterText(find.byType(TextField), 'www.cafe.co.il');
      await tester.pump();

      // Assert
      expect(find.text(_he.scanPasteLinkNotice), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, _he.scanPasteOpenSite),
        findsOneWidget,
      );
    });
  });

  group('ScanScreen pages', () {
    late FakeMenuRepository repository;
    late FakeScannedMenuClassifier classifier;
    late FakePagePicker picker;
    late ScanController controller;

    setUp(() {
      repository = FakeMenuRepository();
      classifier = FakeScannedMenuClassifier();
      picker = FakePagePicker();
      controller = _controller(repository, classifier: classifier);
    });

    tearDown(() => controller.dispose());

    testWidgets('shows the three actions and no page list at first', (
      tester,
    ) async {
      // Act
      await _pump(tester, controller, picker: picker);

      // Assert
      expect(find.text(_en.scanScreenIntro), findsOneWidget);
      expect(_action(_en.scanScreenActionTakePhoto), findsOneWidget);
      expect(_action(_en.scanScreenActionChoosePhotos), findsOneWidget);
      expect(_action(_en.scanScreenActionChoosePdf), findsOneWidget);
      expect(find.text(_en.scanScreenPagesHeading), findsNothing);
    });

    testWidgets('where the camera cannot be opened, the introduction names '
        'only the two pickers that are there (#803)', (tester) async {
      // Act
      await _pump(
        tester,
        controller,
        picker: FakePagePicker(canTakePhoto: false),
      );

      // Assert
      expect(find.text(_en.scanScreenActionTakePhoto), findsNothing);
      expect(_action(_en.scanScreenActionChoosePhotos), findsOneWidget);
      expect(_action(_en.scanScreenActionChoosePdf), findsOneWidget);
      expect(find.text(_en.scanScreenIntroNoCamera), findsOneWidget);
      expect(find.text(_en.scanScreenIntro), findsNothing);
    });

    testWidgets('each action calls its picker method and lists the pages', (
      tester,
    ) async {
      // Arrange
      picker
        ..queueTakePhoto([_jpeg(1)])
        ..queuePickImages([_jpeg(2), _jpeg(3)])
        ..queuePickPdf([_pdf()]);
      await _pump(tester, controller, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();
      await tester.tap(_action(_en.scanScreenActionChoosePdf));
      await tester.pumpAndSettle();

      // Assert
      expect(picker.calls, [
        PagePickerCall.takePhoto,
        PagePickerCall.pickImages,
        PagePickerCall.pickPdf,
      ]);
      expect(controller.pages, hasLength(4));
      expect(
        find.text(_en.scanScreenPageCount(4, maxScanPages)),
        findsOneWidget,
      );
      expect(find.text(_en.scanScreenPageLabel(1)), findsOneWidget);
      expect(find.text(_en.scanScreenPageLabel(3)), findsOneWidget);
      expect(find.text(_en.scanScreenPdfLabel), findsOneWidget);
      expect(find.byIcon(Icons.picture_as_pdf_outlined), findsWidgets);
      expect(find.byType(Image), findsNWidgets(3));
    });

    testWidgets('a PDF row shows its size in KB', (tester) async {
      // Arrange
      picker.queuePickPdf([_pdf()]);
      await _pump(tester, controller, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionChoosePdf));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanScreenPageSizeKb(2)), findsOneWidget);
    });

    testWidgets('a picker that throws leaves the actions enabled', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, controller, picker: _ThrowingPagePicker());

      final errors = <Object>[];

      // Act: the tap's unawaited pick fails in this zone, not the test's.
      await runZonedGuarded(
        () => tester.tap(_action(_en.scanScreenActionTakePhoto)),
        (error, _) => errors.add(error),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(errors.single, isA<StateError>());
      expect(_enabled(tester, _action(_en.scanScreenActionTakePhoto)), isTrue);
      expect(controller.pages, isEmpty);
    });

    testWidgets('a cancelled picker adds nothing', (tester) async {
      // Arrange
      await _pump(tester, controller, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();

      // Assert
      expect(picker.calls, [PagePickerCall.takePhoto]);
      expect(controller.pages, isEmpty);
      expect(find.text(_en.scanScreenPagesHeading), findsNothing);
    });

    testWidgets('a refused camera says so, unlike a cancel (#284)', (
      tester,
    ) async {
      // Arrange
      picker.queueFailure(
        PagePickerCall.takePhoto,
        PagePickFailureReason.cameraDenied,
      );
      await _pump(tester, controller, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();

      // Assert
      expect(_notice(_en.scanPickCameraDenied), findsOneWidget);
      expect(controller.pages, isEmpty);
      expect(_enabled(tester, _action(_en.scanScreenActionTakePhoto)), isTrue);

      // Act: a later cancelled pick clears the notice.
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanPickCameraDenied), findsNothing);
    });

    testWidgets('dragging a row handle reorders the pages', (tester) async {
      // Arrange
      picker.queuePickImages([_jpeg(1), _jpeg(2), _jpeg(3)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();

      // Act: drag the first row's handle below the third row.
      await tester.drag(
        find.byTooltip(_en.scanScreenReorderPage(1)),
        const Offset(0, 200),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(controller.pages, [_jpeg(2), _jpeg(3), _jpeg(1)]);
      expect(find.text(_en.scanScreenPageLabel(3)), findsOneWidget);
    });

    testWidgets('a single page has no drag handle', (tester) async {
      picker.queuePickImages([_jpeg(1)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.drag_handle), findsNothing);
    });

    testWidgets('tapping a thumbnail opens that page alone, and one Close '
        'ends it (issue #642)', (tester) async {
      // Arrange
      picker.queuePickImages([_jpeg(1), _jpeg(2)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.byType(Image).at(1));
      await tester.pumpAndSettle();

      // Assert: the page full screen, with no "Your pages" sheet, whose
      // line about checking dish names means nothing before a read.
      expect(find.text(_en.scannedPageHeader(2, 2)), findsOneWidget);
      expect(find.byType(ScannedPagesSheet), findsNothing);
      expect(find.text(_en.scannedMenuPagesNote), findsNothing);

      // Act: one Close.
      await tester.tap(find.byTooltip(_en.scannedMenuPagesClose));
      await tester.pumpAndSettle();

      // Assert: back on the Scan tab.
      expect(find.text(_en.scannedPageHeader(2, 2)), findsNothing);
      expect(find.byTooltip(_en.scannedMenuPagesClose), findsNothing);
      expect(find.byType(Image), findsNWidgets(2));
    });

    testWidgets('a thumbnail shows the focus ring, is the focused node, and '
        'gets the focus back when its preview closes (issue #642)', (
      tester,
    ) async {
      // Arrange
      final handle = tester.ensureSemantics();
      picker.queuePickImages([_jpeg(1), _jpeg(2)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();
      final label = _en.scanScreenPreviewPage(2);
      final thumbnail = find.byWidgetPredicate(
        (w) => w is ControlSemantics && w.label == label,
      );

      /// Whether the thumbnail's node says it has the focus.
      bool nodeFocused() =>
          find.semantics
              .byLabel(label)
              .evaluate()
              .single
              .getSemanticsData()
              .flagsCollection
              .isFocused
              .toBoolOrNull() ??
          false;

      // Act: Tab until the keyboard focus is in the second thumbnail.
      var reached = false;
      for (var press = 0; press < 40 && !reached; press++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        reached =
            FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<ControlSemantics>()
                ?.label ==
            label;
      }
      expect(reached, isTrue);

      // Assert: the ring shows, and the node says it is focused.
      expect(focusRingShown(tester, thumbnail), isTrue);
      expect(nodeFocused(), isTrue);

      // Act: open the preview, then Escape.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text(_en.scannedPageHeader(2, 2)), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Assert: the preview is gone and the focus is on the thumbnail.
      expect(find.text(_en.scannedPageHeader(2, 2)), findsNothing);
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<ControlSemantics>()
            ?.label,
        label,
      );
      expect(focusRingShown(tester, thumbnail), isTrue);
      expect(nodeFocused(), isTrue);
      handle.dispose();
    });

    testWidgets('a screen reader can open a page preview: the thumbnail '
        'node carries the tap (issue #285)', (tester) async {
      // Arrange
      final semantics = tester.ensureSemantics();
      picker.queuePickImages([_jpeg(1), _jpeg(2)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();
      final preview = find.semantics.byLabel(_en.scanScreenPreviewPage(2));
      expect(
        preview.evaluate().single.getSemanticsData().hasAction(
          SemanticsAction.tap,
        ),
        isTrue,
      );

      // Act: a screen reader's double-tap.
      tester.semantics.tap(preview);
      await tester.pumpAndSettle();

      // Assert: that page, full screen (issue #642).
      expect(find.text(_en.scannedPageHeader(2, 2)), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('the remove button drops that page', (tester) async {
      // Arrange
      picker.queuePickImages([_jpeg(1), _jpeg(2)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.byTooltip(_en.scanScreenRemovePage(1)));
      await tester.pumpAndSettle();

      // Assert
      expect(controller.pages, [_jpeg(2)]);
      expect(
        find.text(_en.scanScreenPageCount(1, maxScanPages)),
        findsOneWidget,
      );
    });

    testWidgets('at the cap the add actions are disabled and the cap copy '
        'shows; removing a page frees them', (tester) async {
      // Arrange
      picker.queuePickImages([for (var i = 0; i < maxScanPages; i++) _jpeg(i)]);
      await _pump(tester, controller, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(_en.scanScreenPageCount(maxScanPages, maxScanPages)),
        findsOneWidget,
      );
      expect(find.text(_en.scanScreenCapReached), findsOneWidget);
      for (final label in [
        _en.scanScreenActionTakePhoto,
        _en.scanScreenActionChoosePhotos,
        _en.scanScreenActionChoosePdf,
      ]) {
        expect(_enabled(tester, _action(label)), isFalse, reason: label);
      }

      // Act: remove one.
      await tester.tap(find.byTooltip(_en.scanScreenRemovePage(1)));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanScreenCapReached), findsNothing);
      expect(_enabled(tester, _action(_en.scanScreenActionTakePhoto)), isTrue);
    });

    testWidgets('more pages than fit report the too-many copy', (tester) async {
      // Arrange
      picker.queuePickImages([
        for (var i = 0; i < maxScanPages + 2; i++) _jpeg(i),
      ]);
      await _pump(tester, controller, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(_en.scanScreenTooManyPages(maxScanPages)),
        findsOneWidget,
      );
      expect(controller.pages, hasLength(maxScanPages));
    });

    testWidgets('an oversize photo that cannot be shrunk reports its own '
        'copy and is not added', (tester) async {
      // Arrange: the default budget re-encodes nothing.
      picker.queueTakePhoto([_jpeg(1, bytes: maxScanPageBytes + 1)]);
      await _pump(tester, controller, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanScreenPageTooLarge(3)), findsOneWidget);
      expect(controller.pages, isEmpty);
    });

    testWidgets('a PDF over the limit is shrunk with a progress line, then '
        'added with nothing said when nothing was lost (D35)', (tester) async {
      // Arrange
      final shrinker = _HeldPdfShrinker(
        const PdfShrinkReport(pageCount: 4, pagesSent: 4),
      );
      final shrinking = _controllerWith(shrinker);
      addTearDown(shrinking.dispose);
      picker.queuePickPdf([_pdf(bytes: maxScanPageBytes + 1)]);
      await _pump(tester, shrinking, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionChoosePdf));
      await tester.pump();
      await tester.pump();

      // Assert: the line shows while the shrink runs, and the actions wait.
      expect(find.text(_en.scanScreenShrinkingPdf), findsOneWidget);
      expect(_enabled(tester, _action(_en.scanScreenActionChoosePdf)), isFalse);
      shrinker.release();
      await tester.pumpAndSettle();
      expect(find.text(_en.scanScreenShrinkingPdf), findsNothing);
      expect(shrinking.pages.single.bytes.length, 1024);
      expect(find.text(_en.scanScreenPdfNotShrunk), findsNothing);
      expect(
        find.textContaining(
          _en.scanScreenPdfPagesLeftOut(1, 2).substring(0, 8),
        ),
        findsNothing,
      );
    });

    testWidgets('a shrink that left pages out says so until the PDF is '
        'removed (D35)', (tester) async {
      // Arrange: 45 pages, of which the reader reads 30; and 2 picture
      // pages past its cap.
      const report = PdfShrinkReport(
        pageCount: 45,
        pagesSent: 30,
        pagesOverPageCap: 15,
        picturePagesOverCap: 2,
      );
      final shrinker = _HeldPdfShrinker(report)..release();
      final shrinking = _controllerWith(shrinker);
      addTearDown(shrinking.dispose);
      picker.queuePickPdf([_pdf(bytes: maxScanPageBytes + 1)]);
      await _pump(tester, shrinking, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionChoosePdf));
      await tester.pumpAndSettle();

      // Assert
      final message =
          '${_en.scanScreenPdfPagesLeftOut(30, 45)} '
          '${_en.scanScreenPdfPicturesNotRead(2, scanMaxPicturePages)}';
      expect(shrinkLossMessage(report, _en), message);
      expect(find.text(message), findsOneWidget);
      await tester.tap(find.byTooltip(_en.scanScreenRemovePage(1)));
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
    });

    testWidgets('an oversize PDF that cannot be shrunk reports its own copy '
        'and is not added', (tester) async {
      // Arrange
      picker.queuePickPdf([_pdf(bytes: maxScanPageBytes + 1)]);
      await _pump(tester, controller, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionChoosePdf));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanScreenPdfNotShrunk), findsOneWidget);
      expect(find.text(_en.scanScreenTooManyPages(maxScanPages)), findsNothing);
      expect(controller.pages, isEmpty);
    });

    testWidgets('the next pick clears the rejection copy', (tester) async {
      // Arrange
      picker
        ..queuePickPdf([_pdf(bytes: maxScanPageBytes + 1)])
        ..queueTakePhoto([_jpeg(1)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionChoosePdf));
      await tester.pumpAndSettle();
      expect(find.text(_en.scanScreenPdfNotShrunk), findsOneWidget);

      // Act
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanScreenPdfNotShrunk), findsNothing);
    });

    testWidgets('removing a page clears the rejection copy', (tester) async {
      // Arrange
      picker.queuePickImages([_jpeg(1), _jpeg(2)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();
      picker.queuePickPdf([_pdf(bytes: maxScanPageBytes + 1)]);
      await tester.tap(_action(_en.scanScreenActionChoosePdf));
      await tester.pumpAndSettle();
      expect(find.text(_en.scanScreenPdfNotShrunk), findsOneWidget);

      // Act
      await tester.tap(find.byTooltip(_en.scanScreenRemovePage(1)));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanScreenPdfNotShrunk), findsNothing);
    });

    testWidgets('Analyse pages is disabled with no pages, enabled with one', (
      tester,
    ) async {
      // Arrange
      picker.queueTakePhoto([_jpeg(1)]);
      await _pump(tester, controller, picker: picker);
      expect(_enabled(tester, _analysePages(_en)), isFalse);

      // Act
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();

      // Assert
      expect(_enabled(tester, _analysePages(_en)), isTrue);
    });

    testWidgets('Analyse pages hands every page to the classifier in one '
        'call and opens the stored scan', (tester) async {
      // Arrange
      final pushed = <String>[];
      picker
        ..queuePickImages([_jpeg(1), _jpeg(2)])
        ..queuePickPdf([_pdf()]);
      await _pump(tester, controller, picker: picker, pushed: pushed);
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();
      await tester.tap(_action(_en.scanScreenActionChoosePdf));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(classifier.calls, hasLength(1));
      expect(classifier.calls.single.$1.pages, hasLength(3));
      final stored = repository.storedMenus.single;
      expect(pushed, ['/venue/scan/${stored.venueRef.platformId}']);
      expect(repository.savedAnalyses, hasLength(1));
    });

    testWidgets('shows the progress row while the classifier is reading', (
      tester,
    ) async {
      // Arrange
      final gate = Completer<void>();
      classifier.gate = gate.future;
      picker.queueTakePhoto([_jpeg(1)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_en));
      await tester.pump();

      // Assert: the row is up and nothing can change under the request.
      expect(find.text(_en.menuProgressAnalysing), findsOneWidget);
      expect(_enabled(tester, _analysePages(_en)), isFalse);
      expect(_enabled(tester, _action(_en.scanScreenActionTakePhoto)), isFalse);
      expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close))
            .onPressed,
        isNull,
      );

      // Act: it finishes.
      gate.complete();
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.menuProgressAnalysing), findsNothing);
    });

    testWidgets('a failure a retry can fix shows one notice, keeps the '
        'pages and makes the one primary button Try again', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.timeout),
      );
      final pushed = <String>[];
      picker.queueTakePhoto([_jpeg(1)]);
      await _pump(tester, controller, picker: picker, pushed: pushed);
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Assert: an AppNotice, one filled button, and no second Retry.
      expect(_notice(_en.scanScreenFailureTimeout), findsOneWidget);
      expect(find.text(_en.scanScreenPageLabel(1)), findsOneWidget);
      expect(pushed, isEmpty);
      expect(repository.storedMenus, isEmpty);
      expect(_filled, findsOneWidget);
      expect(_retry, findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, _en.actionRetry),
        findsNothing,
      );
      expect(_analysePages(_en), findsNothing);

      // Act: retry; the classifier now fails for another reason.
      classifier.respondWith(
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.offline),
      );
      await tester.tap(_retry);
      await tester.pumpAndSettle();

      // Assert: called again with the same pages, copy replaced.
      expect(classifier.calls, hasLength(2));
      expect(classifier.calls.last.$1, classifier.calls.first.$1);
      expect(find.text(_en.scanScreenFailureTimeout), findsNothing);
      expect(_notice(_en.scanScreenFailureOffline), findsOneWidget);
    });

    testWidgets('Try again that succeeds opens the scan', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.offline),
      );
      final pushed = <String>[];
      picker.queueTakePhoto([_jpeg(1)]);
      await _pump(tester, controller, picker: picker, pushed: pushed);
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();
      final working = FakeScannedMenuClassifier();
      final read = await working.classify(
        ScannedMenu(pages: [_jpeg(1)]),
        options: const ClassificationOptions(),
      );
      classifier.respondWith(read);

      // Act
      await tester.tap(_retry);
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, hasLength(1));
      expect(find.text(_en.scanScreenFailureOffline), findsNothing);
    });

    testWidgets('every failure reason shows its own notice, with one primary '
        'button that retries only when a retry can help (#587)', (
      tester,
    ) async {
      for (final reason in MenuAnalysisFailureReason.values) {
        // Arrange: a fresh screen over a fresh scan of one page, failing
        // for [reason]. The empty pump drops the last screen's route.
        await tester.pumpWidget(const SizedBox());
        final controller = _controller(
          FakeMenuRepository(),
          classifier: classifier,
        );
        addTearDown(controller.dispose);
        classifier.respondWith(ScannedMenuFailed(reason: reason));
        await _pump(tester, controller, picker: picker);
        controller.addPages([_jpeg(1)]);
        await tester.pumpAndSettle();

        // Act
        await tester.tap(_analysePages(_en));
        await tester.pumpAndSettle();

        // Assert
        final message = scanFailureMessage(reason, _en, pageCount: 1);
        expect(_notice(message), findsOneWidget, reason: '$reason');
        expect(_filled, findsOneWidget, reason: '$reason');
        final retries = switch (reason) {
          MenuAnalysisFailureReason.offline ||
          MenuAnalysisFailureReason.timeout ||
          MenuAnalysisFailureReason.rateLimited ||
          MenuAnalysisFailureReason.badResponse ||
          MenuAnalysisFailureReason.unavailable ||
          MenuAnalysisFailureReason.backendUnreachable => true,
          MenuAnalysisFailureReason.notConfigured ||
          MenuAnalysisFailureReason.noDishesFound ||
          MenuAnalysisFailureReason.consentWithheld ||
          MenuAnalysisFailureReason.tooLarge ||
          MenuAnalysisFailureReason.unsupportedLanguage ||
          MenuAnalysisFailureReason.otherLanguage => false,
        };
        if (retries) {
          expect(_enabled(tester, _retry), isTrue, reason: '$reason');
        } else {
          expect(find.text(_en.actionRetry), findsNothing, reason: '$reason');
          expect(
            _enabled(tester, _analysePages(_en)),
            isFalse,
            reason: '$reason',
          );
        }
      }
    });

    testWidgets('consent withheld offers Settings, and coming back lets the '
        'pages be sent again', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.consentWithheld,
        ),
      );
      final pushed = <String>[];
      await _pump(tester, controller, picker: picker, pushed: pushed);
      controller.addPages([_jpeg(1)]);
      await tester.pumpAndSettle();
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.widgetWithText(TextButton, _en.actionOpenSettings));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, ['/settings']);

      // Act: back from Settings.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      // Assert: the notice is gone and Analyse pages works again.
      expect(find.text(_en.scanScreenFailureConsentWithheld), findsNothing);
      expect(_enabled(tester, _analysePages(_en)), isTrue);
    });

    testWidgets('a server with no reader offers Paste text, which opens the '
        'paste mode', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.notConfigured,
        ),
      );
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1)]);
      await tester.pumpAndSettle();
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Act
      // The notice's action, not the mode segment of the same name.
      await tester.tap(
        find.descendant(
          of: find.byType(AppNotice),
          matching: find.widgetWithText(TextButton, _en.scanScreenModePaste),
        ),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(TextField), findsOneWidget);
      expect(_analyse(_en), findsOneWidget);
    });

    testWidgets('no dish on the pages holds Analyse pages until a page '
        'changes', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
        ),
      );
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1), _jpeg(2)]);
      await tester.pumpAndSettle();
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();
      expect(_enabled(tester, _analysePages(_en)), isFalse);

      // Act: a page is removed.
      await tester.tap(find.byTooltip(_en.scanScreenRemovePage(2)));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanScreenFailureNoDishesFound), findsNothing);
      expect(_enabled(tester, _analysePages(_en)), isTrue);
    });

    testWidgets('a lone photo too small to read says so once: the notice, '
        'and no line under the row (#588, #627)', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.tooSmall,
          tooSmallPages: [1],
        ),
      );
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1)]);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Assert: the page is marked, and the notice alone says so.
      expect(_notice(_en.scanScreenFailureTooSmall(1)), findsOneWidget);
      expect(find.text(_en.scanScreenFailureNoDishesFound), findsNothing);
      expect(controller.markOf(0), ScanPageMark.tooSmall);
      expect(find.text(_en.scanScreenPageMarkTooSmall), findsNothing);
      expect(find.text(_en.scanScreenPageMarkTooSmallShort), findsNothing);
      expect(find.textContaining('Take it again'), findsOneWidget);
    });

    testWidgets('Hebrew says a lone too-small photo once too (#627)', (
      tester,
    ) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.tooSmall,
          tooSmallPages: [1],
        ),
      );
      await _pump(
        tester,
        controller,
        picker: picker,
        locale: const Locale('he'),
      );
      controller.addPages([_jpeg(1)]);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_he));
      await tester.pumpAndSettle();

      // Assert
      expect(_notice(_he.scanScreenFailureTooSmall(1)), findsOneWidget);
      expect(find.text(_he.scanScreenPageMarkTooSmall), findsNothing);
      expect(find.text(_he.scanScreenPageMarkTooSmallShort), findsNothing);
      expect(find.textContaining('שוב, קרוב יותר לתפריט'), findsOneWidget);
    });

    testWidgets('a page marked too small with no notice under the list '
        'keeps its advice (#627)', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.tooSmall,
          tooSmallPages: [1],
        ),
      );
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1)]);
      await tester.pumpAndSettle();
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Act: the notice goes, the mark stays, as it does for a page the
      // menu screen's "Take again" comes back to.
      controller.clearFailure();
      await tester.pumpAndSettle();

      // Assert: nothing else says it, so the row says all of it.
      expect(find.text(_en.scanScreenFailureTooSmall(1)), findsNothing);
      expect(find.text(_en.scanScreenPageMarkTooSmall), findsOneWidget);
    });

    testWidgets('a scan with too small and unread pages marks each, and the '
        'mark follows its page when it moves', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.tooSmall,
          tooSmallPages: [3],
          unreadPages: [1],
        ),
      );
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1), _jpeg(2), _jpeg(3)]);
      await tester.pumpAndSettle();
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(_notice(_en.scanScreenFailureTooSmall(3)), findsOneWidget);
      expect(controller.markOf(0), ScanPageMark.unread);
      expect(controller.markOf(1), isNull);
      expect(controller.markOf(2), ScanPageMark.tooSmall);
      expect(find.text(_en.scanScreenPageMarkUnread), findsOneWidget);
      // The notice gives the advice; the row only says which page (#627).
      expect(find.text(_en.scanScreenPageMarkTooSmallShort), findsOneWidget);
      expect(find.text(_en.scanScreenPageMarkTooSmall), findsNothing);

      // Act: page 3 moves up one place.
      await tester.tap(find.byTooltip(_en.scanScreenMovePageUp(3)));
      await tester.pumpAndSettle();

      // Assert: the failure is gone; the marks stay with their pages, and
      // the row now carries the advice the notice gave.
      expect(find.text(_en.scanScreenFailureTooSmall(3)), findsNothing);
      expect(controller.markOf(1), ScanPageMark.tooSmall);
      expect(controller.markOf(2), isNull);
      expect(find.text(_en.scanScreenPageMarkTooSmall), findsOneWidget);
      expect(find.text(_en.scanScreenPageMarkTooSmallShort), findsNothing);
    });

    testWidgets('a blank page says no writing could be read', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.noText,
        ),
      );
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1)]);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(_notice(_en.scanScreenFailureNoText(1)), findsOneWidget);
    });

    testWidgets('pages too large to send show their own notice and no Retry', (
      tester,
    ) async {
      // Arrange: one 1 MiB page, added under maxScanPageBytes but over the
      // limit this budget checks when sending, which it cannot shrink it
      // to (the safety net of D35).
      final controller = ScanController(
        classifier: classifier,
        repository: FakeMenuRepository(),
        clock: FakeClock(DateTime.utc(2026, 9, 29)),
        settingsStore: FakeSettingsStore(),
        scanBudget: const ScanBudget(
          downscaler: NoImageDownscaler(),
          pageBytes: 512 * 1024,
        ),
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1, bytes: 1024 * 1024)]);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(_notice(_en.scanScreenFailurePagesTooLarge(1)), findsOneWidget);
      expect(find.text(_en.actionRetry), findsNothing);
      expect(_enabled(tester, _analysePages(_en)), isFalse);
      expect(classifier.calls, isEmpty);
      expect(find.text(_en.scanScreenPageLabel(1)), findsOneWidget);

      // Act: removing the page clears the copy.
      controller.removePageAt(0);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanScreenFailurePagesTooLarge(1)), findsNothing);
    });

    test('the too-large copy differs from every failure copy', () {
      for (final l10n in [_en, _he]) {
        for (final count in [1, 2]) {
          for (final reason in MenuAnalysisFailureReason.values) {
            expect(
              scanFailureMessage(reason, l10n, pageCount: count),
              isNot(l10n.scanScreenFailurePagesTooLarge(count)),
              reason: '${l10n.localeName} $reason $count',
            );
          }
        }
      }
    });

    testWidgets('a server that answers notConfigured says reading '
        'photographs is not available yet, keeps the pages and offers no '
        'Retry (D32)', (tester) async {
      // Arrange: the server's 503 until it has a reader (#506, #507).
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.notConfigured,
        ),
      );
      picker.queueTakePhoto([_jpeg(1)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(_notice(_en.scanScreenPhotosNotAvailable), findsOneWidget);
      expect(find.text(_en.actionRetry), findsNothing);
      expect(find.text(_en.scanScreenPageLabel(1)), findsOneWidget);
    });

    testWidgets('files that are not photos are named, beside the pages that '
        'were added (#588)', (tester) async {
      // Arrange
      picker
        ..queuePickImages([_jpeg(1)], skipped: 2)
        ..queueFailure(PagePickerCall.pickPdf, PagePickFailureReason.notAPdf);
      await _pump(tester, controller, picker: picker);

      // Act
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();

      // Assert
      expect(_notice(_en.scanPickSkipped(2)), findsOneWidget);
      expect(controller.pages, hasLength(1));

      // Act: a "PDF" that is not one.
      await tester.tap(_action(_en.scanScreenActionChoosePdf));
      await tester.pumpAndSettle();

      // Assert: the earlier line is gone, the new one shown.
      expect(find.text(_en.scanPickSkipped(2)), findsNothing);
      expect(_notice(_en.scanPickNotAPdf), findsOneWidget);
    });

    testWidgets('every row has a visible Move up and Move down button, the '
        'impossible one disabled, and they reorder the pages (#589, #615)', (
      tester,
    ) async {
      // Arrange
      final first = _jpeg(1);
      final second = _jpeg(2);
      final third = _jpeg(3);
      await _pump(tester, controller, picker: picker);
      controller.addPages([first, second, third]);
      await tester.pumpAndSettle();

      // Assert: a named button each way on every row; Up is disabled on
      // the first page and Down on the last.
      for (final number in [1, 2, 3]) {
        expect(
          _moveButton(tester, _en.scanScreenMovePageUp(number)).onPressed,
          number == 1 ? isNull : isNotNull,
          reason: 'Move page $number up',
        );
        expect(
          _moveButton(tester, _en.scanScreenMovePageDown(number)).onPressed,
          number == 3 ? isNull : isNotNull,
          reason: 'Move page $number down',
        );
      }

      // Act
      await tester.tap(find.byTooltip(_en.scanScreenMovePageDown(1)));
      await tester.pumpAndSettle();

      // Assert
      expect(controller.pages, [second, first, third]);

      // Act: the last page moves up one place.
      await tester.tap(find.byTooltip(_en.scanScreenMovePageUp(3)));
      await tester.pumpAndSettle();

      // Assert
      expect(controller.pages, [second, third, first]);
    });

    testWidgets('the Move buttons are reached with Tab and pressed with '
        'Enter (#615)', (tester) async {
      // Arrange
      final first = _jpeg(1);
      final second = _jpeg(2);
      await _pump(tester, controller, picker: picker);
      controller.addPages([first, second]);
      await tester.pumpAndSettle();

      // Act: Tab until page 1's Move down button has the focus.
      final label = _en.scanScreenMovePageDown(1);
      var reached = false;
      for (var press = 0; press < 30 && !reached; press++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        reached = _focusedIconButton()?.tooltip == label;
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Assert
      expect(reached, isTrue);
      expect(controller.pages, [second, first]);
    });

    for (final (l10n, locale) in [
      (_en, const Locale('en')),
      (_he, const Locale('he')),
    ]) {
      testWidgets('after Enter on Move down the focus is on the moved '
          "page's Move down button and its new place is announced, in "
          '${locale.languageCode} (#627)', (tester) async {
        // Arrange
        final first = _jpeg(1);
        final second = _jpeg(2);
        final third = _jpeg(3);
        await _pump(tester, controller, picker: picker, locale: locale);
        controller.addPages([first, second, third]);
        await tester.pumpAndSettle();
        final label = l10n.scanScreenMovePageDown(1);
        var reached = false;
        for (var press = 0; press < 40 && !reached; press++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          reached = _focusedIconButton()?.tooltip == label;
        }
        expect(reached, isTrue);
        tester.takeAnnouncements();

        // Act
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        // Assert: page 1 is now page 2, and its Move down button, now
        // named for page 2, holds the focus.
        expect(controller.pages, [second, first, third]);
        expect(_focusedIconButton()?.tooltip, l10n.scanScreenMovePageDown(2));
        expect(
          tester.takeAnnouncements(),
          contains(
            isAccessibilityAnnouncement(l10n.scanScreenPageMoved(1, 2, 3)),
          ),
        );

        // Act: Enter again moves the same page on, to the last place.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        // Assert: Move down is disabled on the last page, so the page's
        // Move up button holds the focus instead of nothing.
        expect(controller.pages, [second, third, first]);
        expect(_focusedIconButton()?.tooltip, l10n.scanScreenMovePageUp(3));
        expect(
          tester.takeAnnouncements(),
          contains(
            isAccessibilityAnnouncement(l10n.scanScreenPageMoved(2, 3, 3)),
          ),
        );
      });
    }

    testWidgets('the same Move button pressed twice running keeps the focus '
        'on the moved page both times (#627)', (tester) async {
      // Arrange: four pages, so page 1 can go down twice before the end.
      final pages = [_jpeg(1), _jpeg(2), _jpeg(3), _jpeg(4)];
      await _pump(tester, controller, picker: picker);
      controller.addPages(pages);
      await tester.pumpAndSettle();
      var reached = false;
      for (var press = 0; press < 40 && !reached; press++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        reached =
            _focusedIconButton()?.tooltip == _en.scanScreenMovePageDown(1);
      }
      expect(reached, isTrue);

      // Act / Assert: down, down, then up, up, the same button each pair.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_focusedIconButton()?.tooltip, _en.scanScreenMovePageDown(2));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(controller.pages, [pages[1], pages[2], pages[0], pages[3]]);
      expect(_focusedIconButton()?.tooltip, _en.scanScreenMovePageDown(3));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_focusedIconButton()?.tooltip, _en.scanScreenMovePageUp(4));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_focusedIconButton()?.tooltip, _en.scanScreenMovePageUp(3));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(controller.pages, [pages[1], pages[0], pages[2], pages[3]]);
      expect(_focusedIconButton()?.tooltip, _en.scanScreenMovePageUp(2));
    });

    testWidgets('the focus is given up for the frame that moves the rows, '
        'then taken by the moved button: a browser focuses an element '
        'again only when its node goes from unfocused to focused (#627)', (
      tester,
    ) async {
      // Arrange
      final handle = tester.ensureSemantics();
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1), _jpeg(2), _jpeg(3)]);
      await tester.pumpAndSettle();
      var reached = false;
      for (var press = 0; press < 40 && !reached; press++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        reached =
            _focusedIconButton()?.tooltip == _en.scanScreenMovePageDown(1);
      }
      expect(reached, isTrue);

      /// Whether the semantics tree holds a focused Move button.
      bool aMoveButtonIsFocused() => find
          .byWidgetPredicate(
            (w) =>
                w is IconButton &&
                (w.tooltip?.startsWith('Move page') ?? false),
          )
          .evaluate()
          .any(
            (e) =>
                tester
                    .getSemantics(find.byWidget(e.widget))
                    .flagsCollection
                    .isFocused
                    .toBoolOrNull() ??
                false,
          );
      expect(aMoveButtonIsFocused(), isTrue);

      // Act: the press, and the one frame that moves the rows.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      // Assert: no Move button is focused in that frame's semantics.
      expect(aMoveButtonIsFocused(), isFalse);

      // Act: the next frame.
      await tester.pumpAndSettle();

      // Assert: the moved page's button is.
      expect(_focusedIconButton()?.tooltip, _en.scanScreenMovePageDown(2));
      expect(aMoveButtonIsFocused(), isTrue);
      handle.dispose();
    });

    testWidgets('after Move up the focus is on the moved page, and on its '
        'Move down button once it is first (#627)', (tester) async {
      // Arrange
      final first = _jpeg(1);
      final second = _jpeg(2);
      final third = _jpeg(3);
      await _pump(tester, controller, picker: picker);
      controller.addPages([first, second, third]);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.byTooltip(_en.scanScreenMovePageUp(3)));
      await tester.pumpAndSettle();

      // Assert
      expect(controller.pages, [first, third, second]);
      expect(_focusedIconButton()?.tooltip, _en.scanScreenMovePageUp(2));

      // Act: up again, to the first place.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Assert
      expect(controller.pages, [third, first, second]);
      expect(_focusedIconButton()?.tooltip, _en.scanScreenMovePageDown(1));
      expect(
        tester.takeAnnouncements(),
        contains(isAccessibilityAnnouncement(_en.scanScreenPageMoved(2, 1, 3))),
      );
    });

    testWidgets('a row built after a move does not take the focus (#627)', (
      tester,
    ) async {
      // Arrange: a page moved, then the focus put elsewhere.
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1), _jpeg(2), _jpeg(3)]);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(_en.scanScreenMovePageDown(1)));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      // Act: a page is removed, which builds the rows after it anew.
      await tester.tap(find.byTooltip(_en.scanScreenRemovePage(1)));
      await tester.pumpAndSettle();

      // Assert
      expect(controller.pages, hasLength(2));
      expect(_focusedIconButton(), isNull);
    });

    testWidgets('a page mark sits under its row, beside no button', (
      tester,
    ) async {
      // Arrange: the mark spans the row's width, not a squeezed column
      // between the text and the four buttons.
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.tooSmall,
          tooSmallPages: [1],
        ),
      );
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1), _jpeg(2)]);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Assert
      final mark = tester.getRect(
        find.text(_en.scanScreenPageMarkTooSmallShort),
      );
      final remove = tester.getRect(
        find.byTooltip(_en.scanScreenRemovePage(1)),
      );
      expect(mark.top, greaterThanOrEqualTo(remove.bottom));
    });

    testWidgets('a PDF with no dish read says nothing about sharp photos '
        '(#934)', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
        ),
      );
      await _pump(tester, controller, picker: picker);
      controller.addPages([_pdf()]);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(_notice(_en.scanScreenFailureNoDishesInPdf(1)), findsOneWidget);
      expect(find.text(_en.scanScreenFailureNoDishesFound), findsNothing);
    });

    for (final (name, problem, message) in <(String, ScanReadProblem?, String)>[
      ('too small', ScanReadProblem.tooSmall, _en.scanScreenFailureTooSmall(1)),
      ('blank', ScanReadProblem.noText, _en.scanScreenFailureNoText(1)),
      ('wrong', ScanReadProblem.notAMenu, _en.scanScreenFailureNotAMenu(1)),
      ('no dish', null, _en.scanScreenFailureNoDishesFound),
    ]) {
      testWidgets('a $name page offers Choose photos again and Paste text '
          'instead (#614)', (tester) async {
        // Arrange
        classifier.respondWith(
          ScannedMenuFailed(
            reason: MenuAnalysisFailureReason.noDishesFound,
            problem: problem,
            tooSmallPages: problem == ScanReadProblem.tooSmall
                ? const [1]
                : const [],
          ),
        );
        await _pump(tester, controller, picker: picker);
        controller.addPages([_jpeg(1)]);
        await tester.pumpAndSettle();

        // Act
        await tester.tap(_analysePages(_en));
        await tester.pumpAndSettle();

        // Assert
        final notice = _notice(message);
        expect(notice, findsOneWidget);
        for (final label in [
          _en.scanScreenActionChooseAgain,
          _en.scanScreenActionPasteInstead,
        ]) {
          expect(
            find.descendant(
              of: notice,
              matching: find.widgetWithText(TextButton, label),
            ),
            findsOneWidget,
            reason: label,
          );
        }
        expect(_enabled(tester, _analysePages(_en)), isFalse);
      });
    }

    testWidgets('Choose photos again puts the photos picked in place of the '
        'pages, and a cancelled pick keeps them (#614)', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.tooSmall,
          tooSmallPages: [1, 2],
        ),
      );
      final retaken = _jpeg(9);
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1), _jpeg(2)]);
      await tester.pumpAndSettle();
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();
      final chooseAgain = find.widgetWithText(
        TextButton,
        _en.scanScreenActionChooseAgain,
      );

      // Act: the picker is closed with nothing picked.
      await tester.tap(chooseAgain);
      await tester.pumpAndSettle();

      // Assert: nothing changed.
      expect(picker.calls, [PagePickerCall.pickImages]);
      expect(controller.pages, hasLength(2));
      expect(_notice(_en.scanScreenFailureTooSmall(2)), findsOneWidget);

      // Act: a photo is picked this time.
      picker.queuePickImages([retaken]);
      await tester.tap(chooseAgain);
      await tester.pumpAndSettle();

      // Assert
      expect(controller.pages, [retaken]);
      expect(controller.markOf(0), isNull);
      expect(find.text(_en.scanScreenFailureTooSmall(2)), findsNothing);
      expect(_enabled(tester, _analysePages(_en)), isTrue);
    });

    testWidgets('Paste text instead opens Paste text (#614)', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.noText,
        ),
      );
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1)]);
      await tester.pumpAndSettle();
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(
        find.widgetWithText(TextButton, _en.scanScreenActionPasteInstead),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(TextField), findsOneWidget);
      expect(_analyse(_en), findsOneWidget);
      expect(controller.pages, hasLength(1));
    });

    testWidgets('Hebrew names both actions of a too-small notice (#614)', (
      tester,
    ) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.tooSmall,
          tooSmallPages: [1],
        ),
      );
      await _pump(
        tester,
        controller,
        picker: picker,
        locale: const Locale('he'),
      );
      controller.addPages([_jpeg(1)]);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_he));
      await tester.pumpAndSettle();

      // Assert
      expect(_notice(_he.scanScreenFailureTooSmall(1)), findsOneWidget);
      expect(
        find.widgetWithText(TextButton, _he.scanScreenActionChooseAgain),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(TextButton, _he.scanScreenActionPasteInstead),
        findsOneWidget,
      );
    });

    testWidgets('pages whose menu is in English say so, keep the pages and '
        'offer no Retry (D40)', (tester) async {
      // Arrange: the server's 422 unsupportedLanguage (#579).
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.unsupportedLanguage,
        ),
      );
      picker.queueTakePhoto([_jpeg(1)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(_en.scanScreenFailureUnsupportedLanguage),
        findsOneWidget,
      );
      expect(find.text(_en.actionRetry), findsNothing);
      expect(find.text(_en.scanScreenPageLabel(1)), findsOneWidget);
    });

    for (final (l10n, locale) in [
      (_en, const Locale('en')),
      (_he, const Locale('he')),
    ]) {
      testWidgets('an English menu offers Choose photos again and Paste text '
          'instead, in ${locale.languageCode} (#627)', (tester) async {
        // Arrange
        classifier.respondWith(
          const ScannedMenuFailed(
            reason: MenuAnalysisFailureReason.unsupportedLanguage,
          ),
        );
        final retaken = _jpeg(9);
        await _pump(tester, controller, picker: picker, locale: locale);
        controller.addPages([_jpeg(1)]);
        await tester.pumpAndSettle();

        // Act
        await tester.tap(_analysePages(l10n));
        await tester.pumpAndSettle();

        // Assert: both actions on the notice, which stays as it was.
        final notice = _notice(l10n.scanScreenFailureUnsupportedLanguage);
        expect(notice, findsOneWidget);
        final chooseAgain = find.descendant(
          of: notice,
          matching: find.widgetWithText(
            TextButton,
            l10n.scanScreenActionChooseAgain,
          ),
        );
        final pasteInstead = find.descendant(
          of: notice,
          matching: find.widgetWithText(
            TextButton,
            l10n.scanScreenActionPasteInstead,
          ),
        );
        expect(chooseAgain, findsOneWidget);
        expect(pasteInstead, findsOneWidget);
        expect(_enabled(tester, _analysePages(l10n)), isFalse);

        // Act: other photos are chosen.
        picker.queuePickImages([retaken]);
        await tester.tap(chooseAgain);
        await tester.pumpAndSettle();

        // Assert: they replace the page, and can be analysed.
        expect(controller.pages, [retaken]);
        expect(
          find.text(l10n.scanScreenFailureUnsupportedLanguage),
          findsNothing,
        );
        expect(_enabled(tester, _analysePages(l10n)), isTrue);
      });
    }

    testWidgets("an English menu's Paste text instead opens Paste text "
        '(#627)', (tester) async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.unsupportedLanguage,
        ),
      );
      await _pump(tester, controller, picker: picker);
      controller.addPages([_jpeg(1)]);
      await tester.pumpAndSettle();
      await tester.tap(_analysePages(_en));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(
        find.widgetWithText(TextButton, _en.scanScreenActionPasteInstead),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(TextField), findsOneWidget);
      expect(_analyse(_en), findsOneWidget);
      expect(controller.pages, hasLength(1));
    });

    testWidgets('with no backend Photos & PDF says reading photographs is '
        'not available yet and offers no picker (D32)', (tester) async {
      // Act
      await _pump(tester, controller, picker: picker, backendConfigured: false);

      // Assert
      expect(find.text(_en.scanScreenPhotosNotAvailable), findsOneWidget);
      expect(find.text(_en.scanScreenActionTakePhoto), findsNothing);
      expect(find.text(_en.scanScreenActionChoosePhotos), findsNothing);
      expect(_analysePages(_en), findsNothing);
      expect(find.text(_en.scanScreenDisclosure), findsNothing);

      // Act: pasting the text still works, one segment away.
      await _selectMode(tester, _en.scanScreenModePaste);

      // Assert
      expect(find.byType(TextField), findsOneWidget);
      expect(_analyse(_en), findsOneWidget);
    });

    testWidgets("the disclosure line says the pages go to Komeet's "
        'server, and names no model provider (D32)', (tester) async {
      // Act
      await _pump(tester, controller, picker: picker);

      // Assert
      expect(find.text(_en.scanScreenDisclosure), findsOneWidget);
      for (final l10n in [_en, _he]) {
        expect(
          l10n.scanScreenDisclosure.toLowerCase(),
          isNot(contains('google')),
        );
        expect(
          l10n.scanScreenDisclosure.toLowerCase(),
          isNot(contains('gemini')),
        );
      }
      expect(_en.scanScreenDisclosure, contains("Komeet's server"));
    });

    group('the question about photographs (D107)', () {
      const company = 'Example AI';
      late FakeSettingsStore settings;
      late ScanController asking;

      ScanController build(AppSettings initial) {
        settings = FakeSettingsStore(initial: initial);
        final built = _controller(
          repository,
          classifier: classifier,
          settings: settings,
        );
        addTearDown(built.dispose);
        return asking = built;
      }

      Future<void> photograph(
        WidgetTester tester,
        List<ScannedPage> pages, {
        AppLocalizations? l10n,
        String? photosProvider = company,
      }) async {
        final copy = l10n ?? _en;
        picker.queueTakePhoto(pages);
        classifier.respondWith(
          const ScannedMenuFailed(reason: MenuAnalysisFailureReason.offline),
        );
        await _pump(
          tester,
          asking,
          picker: picker,
          locale: Locale(copy.localeName),
          photosProvider: photosProvider,
        );
        await tester.tap(_action(copy.scanScreenActionTakePhoto));
        await tester.pumpAndSettle();
        await tester.tap(_analysePages(copy));
        await tester.pumpAndSettle();
      }

      const agreed = AppSettings();

      for (final (l10n, allowed) in [(_en, true), (_he, false)]) {
        testWidgets('is asked once, names the company, and is remembered: '
            '${l10n.localeName}, $allowed', (tester) async {
          build(agreed);

          await photograph(tester, [_jpeg(1)], l10n: l10n);

          expect(find.text(l10n.photosQuestionTitle(company)), findsOneWidget);
          expect(find.text(l10n.photosQuestionBody(company)), findsOneWidget);
          expect(classifier.calls, isEmpty);

          await tester.tap(
            find.text(
              allowed
                  ? l10n.photosQuestionAllow
                  : l10n.photosQuestionServerOnly,
            ),
          );
          await tester.pumpAndSettle();

          expect(classifier.calls, hasLength(1));
          expect((await settings.read()).photosAnswerFor(company), allowed);

          // The scan failed, so the same button now says "Try again".
          await tester.tap(find.text(l10n.actionRetry));
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsNothing);
          expect(classifier.calls, hasLength(2));
        });
      }

      testWidgets('leaving it sends nothing, keeps the pages and asks again', (
        tester,
      ) async {
        build(agreed);
        await photograph(tester, [_jpeg(1)]);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(classifier.calls, isEmpty);
        expect(asking.pages, hasLength(1));
        expect((await settings.read()).photosAnswerFor(company), isNull);

        await tester.tap(_analysePages(_en));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
      });

      testWidgets('an answer about another company is no answer', (
        tester,
      ) async {
        build(
          agreed.copyWith(photosAskedAbout: 'Other AI', photosMayLeave: true),
        );
        await photograph(tester, [_jpeg(1)]);
        expect(find.text(_en.photosQuestionTitle(company)), findsOneWidget);
      });

      testWidgets('is not asked in a build that names no company', (
        tester,
      ) async {
        build(agreed);
        await photograph(tester, [_jpeg(1)], photosProvider: null);
        expect(find.byType(AlertDialog), findsNothing);
        expect(classifier.calls, hasLength(1));
      });

      testWidgets('is not asked while analysis is off', (tester) async {
        build(const AppSettings(estimationConsentGiven: false));
        await photograph(tester, [_jpeg(1)]);
        expect(find.byType(AlertDialog), findsNothing);
      });

      testWidgets('is not asked for a PDF alone, and is beside a photo', (
        tester,
      ) async {
        build(agreed);
        await photograph(tester, [_pdf()]);
        expect(find.byType(AlertDialog), findsNothing);

        await asking.addPickedPages([_jpeg(1)]);
        await tester.pumpAndSettle();
        await tester.tap(_analysePages(_en));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
      });
    });

    testWidgets('the Settings link opens /settings', (tester) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, controller, picker: picker, pushed: pushed);

      // Act
      await tester.tap(
        find.widgetWithText(TextButton, _en.scanScreenSettingsLink),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, ['/settings']);
    });

    testWidgets('Hebrew renders the page copy right to left', (tester) async {
      // Arrange
      picker.queueTakePhoto([_jpeg(1)]);
      classifier.respondWith(
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.offline),
      );
      await _pump(
        tester,
        controller,
        picker: picker,
        locale: const Locale('he'),
      );

      // Act
      await tester.tap(_action(_he.scanScreenActionTakePhoto));
      await tester.pumpAndSettle();
      await tester.tap(_analysePages(_he));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_he.scanScreenIntro), findsOneWidget);
      expect(
        find.text(_he.scanScreenPageCount(1, maxScanPages)),
        findsOneWidget,
      );
      expect(find.text(_he.scanScreenDisclosure), findsOneWidget);
      expect(find.text(_he.scanScreenFailureOffline), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.text(_he.scanScreenIntro))),
        TextDirection.rtl,
      );
    });
  });

  group('ScanScreen modes (issue #247)', () {
    late FakePagePicker picker;
    late ScanController controller;

    setUp(() {
      picker = FakePagePicker();
      controller = ScanController(
        classifier: FakeScannedMenuClassifier(),
        repository: FakeMenuRepository(),
        clock: FakeClock(DateTime.utc(2026, 9, 29)),
        settingsStore: FakeSettingsStore(),
        qrScanner: FakeQrScanner(),
      );
    });

    tearDown(() => controller.dispose());

    testWidgets('opens on Photos & PDF with Analyse pages as the one '
        'primary button', (tester) async {
      // Act
      await _pump(tester, controller, picker: picker);

      // Assert
      expect(find.text(_en.scanScreenModePages), findsOneWidget);
      expect(find.text(_en.scanScreenModePaste), findsOneWidget);
      expect(find.text(_en.scanScreenModeQr), findsOneWidget);
      expect(_action(_en.scanScreenActionTakePhoto), findsOneWidget);
      expect(_filled, findsOneWidget);
      expect(_analysePages(_en), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text(_en.scanQrAction), findsNothing);
    });

    testWidgets('each mode shows its own inputs and exactly one '
        'FilledButton', (tester) async {
      // Arrange
      await _pump(tester, controller, picker: picker);

      // Act & Assert: Paste text.
      await _selectMode(tester, _en.scanScreenModePaste);
      expect(_filled, findsOneWidget);
      expect(_analyse(_en), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text(_en.scanScreenActionTakePhoto), findsNothing);
      expect(find.text(_en.scanQrAction), findsNothing);

      // Act & Assert: QR code.
      await _selectMode(tester, _en.scanScreenModeQr);
      expect(_filled, findsOneWidget);
      expect(_scanQr(_en), findsOneWidget);
      expect(find.text(_en.scanScreenQrIntro), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text(_en.scanScreenActionTakePhoto), findsNothing);

      // Act & Assert: back to Photos & PDF.
      await _selectMode(tester, _en.scanScreenModePages);
      expect(_filled, findsOneWidget);
      expect(_analysePages(_en), findsOneWidget);
      expect(find.text(_en.scanQrAction), findsNothing);
    });

    testWidgets('the pages collected are kept when switching modes', (
      tester,
    ) async {
      // Arrange
      picker.queuePickImages([_jpeg(1), _jpeg(2)]);
      await _pump(tester, controller, picker: picker);
      await tester.tap(_action(_en.scanScreenActionChoosePhotos));
      await tester.pumpAndSettle();

      // Act
      await _selectMode(tester, _en.scanScreenModePaste);
      expect(find.text(_en.scanScreenPageLabel(1)), findsNothing);
      await _selectMode(tester, _en.scanScreenModeQr);
      await _selectMode(tester, _en.scanScreenModePages);

      // Assert
      expect(controller.pages, [_jpeg(1), _jpeg(2)]);
      expect(find.text(_en.scanScreenPageLabel(1)), findsOneWidget);
      expect(find.text(_en.scanScreenPageLabel(2)), findsOneWidget);
      expect(_enabled(tester, _analysePages(_en)), isTrue);
    });

    testWidgets('the pasted text is kept when switching modes', (tester) async {
      // Arrange
      await _pump(tester, controller, picker: picker);
      await _selectMode(tester, _en.scanScreenModePaste);
      await tester.enterText(find.byType(TextField), 'Grilled salmon');
      await tester.pump();

      // Act
      await _selectMode(tester, _en.scanScreenModePages);
      await _selectMode(tester, _en.scanScreenModePaste);

      // Assert
      expect(find.text('Grilled salmon'), findsOneWidget);
      expect(controller.text, 'Grilled salmon');
      expect(_enabled(tester, _analyse(_en)), isTrue);
    });

    testWidgets('the disclosure and its Settings link sit below Analyse '
        'pages, in small type', (tester) async {
      // Act
      await _pump(tester, controller, picker: picker);

      // Assert
      final button = tester.getBottomLeft(_analysePages(_en)).dy;
      final disclosure = find.text(_en.scanScreenDisclosure);
      final link = find.widgetWithText(TextButton, _en.scanScreenSettingsLink);
      expect(tester.getTopLeft(disclosure).dy, greaterThan(button));
      expect(
        tester.getTopLeft(link).dy,
        greaterThan(tester.getTopLeft(disclosure).dy),
      );
      final context = tester.element(disclosure);
      final small = Theme.of(context).textTheme.bodySmall!.fontSize;
      expect(tester.widget<Text>(disclosure).style?.fontSize, small);
    });

    testWidgets('the pages disclosure is about pages: Paste text says where '
        'the text goes instead, and QR code says nothing', (tester) async {
      // Arrange
      await _pump(tester, controller, picker: picker);

      // Act
      await _selectMode(tester, _en.scanScreenModePaste);

      // Assert
      expect(find.text(_en.scanScreenDisclosure), findsNothing);
      expect(find.text(_en.scanPasteDisclosure), findsOneWidget);
      expect(find.text(_en.scanScreenSettingsLink), findsOneWidget);

      // Act
      await _selectMode(tester, _en.scanScreenModeQr);

      // Assert
      expect(find.text(_en.scanScreenDisclosure), findsNothing);
      expect(find.text(_en.scanPasteDisclosure), findsNothing);
      expect(find.text(_en.scanScreenSettingsLink), findsNothing);
    });

    testWidgets("Paste text says the text goes to Komeet's server, below "
        'Analyse in small type, with a Settings link that opens /settings '
        '(issue #600)', (tester) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, controller, picker: picker, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModePaste);

      // Assert
      final disclosure = find.text(_en.scanPasteDisclosure);
      expect(
        tester.getTopLeft(disclosure).dy,
        greaterThan(tester.getBottomLeft(_analyse(_en)).dy),
      );
      final small = Theme.of(tester.element(disclosure))
          .textTheme
          .bodySmall!
          .fontSize;
      expect(tester.widget<Text>(disclosure).style?.fontSize, small);
      for (final l10n in [_en, _he]) {
        for (final word in ['google', 'gemini', ' ai ']) {
          expect(l10n.scanPasteDisclosure.toLowerCase(), isNot(contains(word)));
        }
      }
      expect(_en.scanPasteDisclosure, contains("Komeet's server"));

      // Act
      await tester.tap(
        find.widgetWithText(TextButton, _en.scanScreenSettingsLink),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, ['/settings']);
    });

    testWidgets('with no backend Paste text sends nothing, so it says '
        'nothing about a server (issue #600)', (tester) async {
      // Arrange
      await _pump(tester, controller, picker: picker, backendConfigured: false);

      // Act
      await _selectMode(tester, _en.scanScreenModePaste);

      // Assert
      expect(find.text(_en.scanPasteDisclosure), findsNothing);
      expect(find.text(_en.scanScreenSettingsLink), findsNothing);
    });

    testWidgets('the mode switch fits a 360px phone in both languages', (
      tester,
    ) async {
      for (final locale in const [Locale('en'), Locale('he')]) {
        // Arrange
        await _pump(tester, controller, picker: picker, locale: locale);

        // Act
        tester.view.physicalSize = const Size(360, 800);
        await tester.pumpAndSettle();

        // Assert: no overflow was reported.
        expect(tester.takeException(), isNull, reason: '$locale');
      }
    });

    testWidgets('Hebrew renders the mode labels right to left', (tester) async {
      // Act
      await _pump(tester, controller, locale: const Locale('he'));
      await _selectMode(tester, _he.scanScreenModeQr);

      // Assert
      expect(find.text(hyphensJoined(_he.scanScreenModePages)), findsOneWidget);
      expect(find.text(_he.scanScreenModePaste), findsOneWidget);
      expect(find.text(_he.scanScreenQrIntro), findsOneWidget);
      expect(_scanQr(_he), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.text(_he.scanScreenModeQr))),
        TextDirection.rtl,
      );
    });
  });

  group('ScanScreen website mode (issue #598)', () {
    late ScanController controller;
    late List<String> pushed;

    setUp(() {
      controller = _controller(FakeMenuRepository());
      pushed = <String>[];
    });

    tearDown(() => controller.dispose());

    /// The "Open the menu" button.
    Finder openMenu(AppLocalizations l10n) =>
        find.widgetWithText(FilledButton, l10n.scanWebsiteOpen);

    testWidgets('is a mode of its own, with backend or none, whose one '
        'primary action is "Open the menu"', (tester) async {
      for (final backendConfigured in [true, false]) {
        // Arrange
        await _pump(tester, controller, backendConfigured: backendConfigured);

        // Act
        await _selectMode(tester, _en.scanScreenModeWebsite);

        // Assert
        expect(find.text(_en.scanWebsiteIntro), findsOneWidget);
        expect(find.text(_en.scanWebsiteLabel), findsOneWidget);
        expect(_filled, findsOneWidget, reason: '$backendConfigured');
        expect(openMenu(_en), findsOneWidget);
        expect(find.text(_en.scanScreenDisclosure), findsNothing);
      }
    });

    testWidgets('the address field reads left to right in the Hebrew '
        'interface, and the paste box keeps the page direction '
        '(issue #636)', (tester) async {
      // Arrange
      await _pump(tester, controller, locale: const Locale('he'));

      // Act
      await _selectMode(tester, _he.scanScreenModeWebsite);
      final field = tester.widget<TextField>(find.byType(TextField));

      // Assert: the caret and the hint start at the left.
      expect(field.textDirection, TextDirection.ltr);
      expect(field.decoration!.hintTextDirection, TextDirection.ltr);
      final editable = tester.widget<EditableText>(find.byType(EditableText));
      expect(editable.textDirection, TextDirection.ltr);

      // Act: the paste box, which holds Hebrew menus.
      await _selectMode(tester, _he.scanScreenModePaste);

      // Assert
      expect(
        tester.widget<TextField>(find.byType(TextField)).textDirection,
        isNull,
      );
    });

    testWidgets("a restaurant's address opens its website menu", (
      tester,
    ) async {
      // Arrange
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModeWebsite);

      // Act
      await tester.enterText(
        find.byType(TextField),
        'https://www.mezcal.co.il/menu',
      );
      await tester.tap(openMenu(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, [
        '/venue/website/${Uri.encodeComponent('https://www.mezcal.co.il/menu')}',
      ]);
    });

    testWidgets('is a field of its own, not the paste box with another '
        'label', (tester) async {
      // Arrange
      await _pump(tester, controller);
      await _selectMode(tester, _en.scanScreenModePaste);
      final paste = tester.state(find.byType(TextField));

      // Act
      await _selectMode(tester, _en.scanScreenModeWebsite);

      // Assert: a browser would keep its many-line box for the address.
      expect(tester.state(find.byType(TextField)), isNot(same(paste)));
    });

    testWidgets('a bare domain opens from the keyboard too', (tester) async {
      // Arrange
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModeWebsite);

      // Act
      await tester.enterText(find.byType(TextField), 'mezcal.co.il');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, [
        '/venue/website/${Uri.encodeComponent('https://mezcal.co.il')}',
      ]);
    });

    testWidgets('anything that is not a link says so and opens nothing, '
        'until it is edited', (tester) async {
      // Arrange
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModeWebsite);

      for (final text in ['', 'pizza place', 'vitrina-lilinblum']) {
        // Act
        await tester.enterText(find.byType(TextField), text);
        await tester.tap(openMenu(_en));
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.scanWebsiteInvalid), findsOneWidget);
        expect(pushed, isEmpty, reason: text);
      }

      // Act
      await tester.enterText(find.byType(TextField), 'mezcal');
      await tester.pump();

      // Assert
      expect(find.text(_en.scanWebsiteInvalid), findsNothing);
    });

    for (final (locale, l10n) in [
      (const Locale('en'), _en),
      (const Locale('he'), _he),
    ]) {
      testWidgets('the not-an-address error is read once by a screen reader, '
          'and the field shows it as an error (#616, $locale)', (tester) async {
        // Arrange
        final semantics = tester.ensureSemantics();
        await _pump(tester, controller, locale: locale);
        await _selectMode(tester, l10n.scanScreenModeWebsite);

        // Act
        await tester.enterText(find.byType(TextField), 'pizza place');
        await tester.tap(openMenu(l10n));
        await tester.pumpAndSettle();

        // Assert
        expect(_semanticsMentions(tester, l10n.scanWebsiteInvalid), 1);
        final decorator = tester.widget<InputDecorator>(
          find.byType(InputDecorator),
        );
        expect(decorator.decoration.error, isNotNull);
        semantics.dispose();
      });
    }

    testWidgets('a Wolt link opens its venue, as a paste on Explore does', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModeWebsite);

      // Act
      await tester.enterText(
        find.byType(TextField),
        'https://wolt.com/he/isr/tel-aviv/restaurant/some-venue',
      );
      await tester.tap(openMenu(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, ['/venue/wolt/some-venue']);
    });

    for (final (typed, page) in const [
      ('wolt.com/he/isr/tel-aviv', '/venue/wolt/-'),
      ('10bis.co.il', '/venue/tenbis/-'),
    ]) {
      testWidgets('$typed, typed with no https, opens the not-read page and is '
          'not called a wrong address (#934)', (tester) async {
        // Arrange
        await _pump(tester, controller, pushed: pushed);
        await _selectMode(tester, _en.scanScreenModeWebsite);

        // Act
        await tester.enterText(find.byType(TextField), typed);
        await tester.tap(openMenu(_en));
        await tester.pumpAndSettle();

        // Assert
        expect(pushed, [page]);
        expect(find.text(_en.scanWebsiteInvalid), findsNothing);
      });
    }

    testWidgets('the address is kept when switching modes', (tester) async {
      // Arrange
      await _pump(tester, controller);
      await _selectMode(tester, _en.scanScreenModeWebsite);
      await tester.enterText(find.byType(TextField), 'www.mezcal.co.il');

      // Act
      await _selectMode(tester, _en.scanScreenModePaste);
      await _selectMode(tester, _en.scanScreenModeWebsite);

      // Assert
      expect(find.text('www.mezcal.co.il'), findsOneWidget);
    });

    testWidgets('Hebrew renders the mode right to left', (tester) async {
      // Act
      await _pump(tester, controller, locale: const Locale('he'));
      await _selectMode(tester, _he.scanScreenModeWebsite);

      // Assert
      expect(find.text(_he.scanWebsiteIntro), findsOneWidget);
      expect(openMenu(_he), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.text(_he.scanWebsiteIntro))),
        TextDirection.rtl,
      );
    });
  });

  group('ScanScreen QR action (issue #182)', () {
    late FakeQrScanner scanner;
    late ScanController controller;

    ScanController build(QrScanner qrScanner) => ScanController(
      classifier: FakeScannedMenuClassifier(),
      repository: FakeMenuRepository(),
      clock: FakeClock(DateTime.utc(2026, 9, 29)),
      settingsStore: FakeSettingsStore(),
      qrScanner: qrScanner,
    );

    setUp(() {
      scanner = FakeQrScanner();
      controller = build(scanner);
    });

    tearDown(() => controller.dispose());

    testWidgets('shows the action when the build can scan', (tester) async {
      // Arrange & Act
      await _pump(tester, controller);
      await _selectMode(tester, _en.scanScreenModeQr);

      // Assert
      expect(_scanQr(_en), findsOneWidget);
      expect(_enabled(tester, _scanQr(_en)), isTrue);
    });

    testWidgets('hides the action when the build cannot scan (web)', (
      tester,
    ) async {
      // Arrange
      final web = build(FakeQrScanner(available: false));
      addTearDown(web.dispose);

      // Act
      await _pump(tester, web, picker: FakePagePicker(canTakePhoto: false));

      // Assert: no QR segment to choose, and no QR action anywhere. A
      // browser has no camera either (issue #249), so no photo action,
      // but the library and PDF actions stay.
      expect(find.text(_en.scanScreenModeQr), findsNothing);
      expect(find.text(_en.scanQrAction), findsNothing);
      expect(find.text(_en.scanScreenActionTakePhoto), findsNothing);
      expect(_action(_en.scanScreenActionChoosePhotos), findsOneWidget);
      expect(_action(_en.scanScreenActionChoosePdf), findsOneWidget);
    });

    testWidgets('a Wolt code opens that venue exactly as a paste does', (
      tester,
    ) async {
      // Arrange
      scanner.queuePayload(
        'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum',
      );
      final pushed = <String>[];
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModeQr);

      // Act
      await tester.tap(_scanQr(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, ['/venue/wolt/vitrina-lilinblum']);
    });

    testWidgets('a website code opens the website venue', (tester) async {
      // Arrange
      scanner.queuePayload('https://cafe.co.il/menu');
      final pushed = <String>[];
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModeQr);

      // Act
      await tester.tap(_scanQr(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, [
        '/venue/website/${Uri.encodeComponent('https://cafe.co.il/menu')}',
      ]);
    });

    testWidgets('a cancelled scan opens nothing and says nothing', (
      tester,
    ) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModeQr);

      // Act
      await tester.tap(_scanQr(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, isEmpty);
      expect(find.text(_en.scanQrPhotographInstead), findsNothing);
      expect(find.text(_en.scanQrUnsupportedSource('Tabit')), findsNothing);
      expect(_enabled(tester, _scanQr(_en)), isTrue);
    });

    testWidgets('a Tabit code says Tabit is not supported yet', (tester) async {
      // Arrange
      scanner.queuePayload('https://tabitisrael.co.il/tabit-order?siteName=x');
      final pushed = <String>[];
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModeQr);

      // Act
      await tester.tap(_scanQr(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanQrUnsupportedSource('Tabit')), findsOneWidget);
      expect(pushed, isEmpty);
    });

    testWidgets('an Instagram code suggests photographing the menu', (
      tester,
    ) async {
      // Arrange
      scanner.queuePayload('https://www.instagram.com/cafe.noa');
      final pushed = <String>[];
      await _pump(tester, controller, pushed: pushed);
      await _selectMode(tester, _en.scanScreenModeQr);

      // Act
      await tester.tap(_scanQr(_en));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scanQrPhotographInstead), findsOneWidget);
      expect(pushed, isEmpty);
    });

    testWidgets('the action is disabled while the camera is open', (
      tester,
    ) async {
      // Arrange
      final gate = Completer<String?>();
      final slow = build(_GatedScanner(gate.future));
      addTearDown(slow.dispose);
      await _pump(tester, slow);
      await _selectMode(tester, _en.scanScreenModeQr);

      // Act
      await tester.tap(_scanQr(_en));
      await tester.pump();

      // Assert
      expect(_enabled(tester, _scanQr(_en)), isFalse);

      gate.complete(null);
      await tester.pumpAndSettle();
      expect(_enabled(tester, _scanQr(_en)), isTrue);
    });

    testWidgets('Hebrew renders the action and each notice, right to left', (
      tester,
    ) async {
      // Arrange
      scanner
        ..queuePayload('https://tabitisrael.co.il/tabit-order?siteName=x')
        ..queuePayload('https://www.instagram.com/cafe.noa');
      await _pump(tester, controller, locale: const Locale('he'));
      await _selectMode(tester, _he.scanScreenModeQr);

      // Act & Assert
      expect(find.text(_he.scanQrAction), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.text(_he.scanQrAction))),
        TextDirection.rtl,
      );

      await tester.tap(_scanQr(_he));
      await tester.pumpAndSettle();
      expect(find.text(_he.scanQrUnsupportedSource('Tabit')), findsOneWidget);

      await tester.tap(_scanQr(_he));
      await tester.pumpAndSettle();
      expect(find.text(_he.scanQrPhotographInstead), findsOneWidget);
      expect(find.text(_he.scanQrUnsupportedSource('Tabit')), findsNothing);
    });
  });
}

/// A [QrScanner] that answers when its [gate] completes.
final class _GatedScanner implements QrScanner {
  new(this.gate);

  final Future<String?> gate;

  @override
  bool get isAvailable => true;

  @override
  Future<String?> scan() => gate;
}

/// A [PagePicker] whose every method throws an `Error`, which the real
/// picker's contract forbids: the screen must still not stay wedged.
final class _ThrowingPagePicker implements PagePicker {
  @override
  bool get canTakePhoto => true;

  @override
  Future<PagePickResult> takePhoto() async => throw StateError('camera');

  @override
  Future<PagePickResult> pickImages() async => throw StateError('images');

  @override
  Future<PagePickResult> pickPdf() async => throw StateError('pdf');
}
