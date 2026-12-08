// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §6.2, §18.4; issue
// #84, D15, D32): the journey of choosing two photographed menu pages on the
// Scan tab, having KetoClub's server read them, and seeing the transcribed
// menu headed by the page each dish was read from (issue #296).
//
// The real scan path runs — `di.dart`'s `scannedClassifierFor`, the router
// and `BackendScannedMenuClassifier`; only `POST /v1/scan` at the far end is
// scripted (`FlowScanServer`), so the request the app sends is asserted, not
// assumed. The reply is the older transcription shape, parsed on the way
// back; `scan_keton_pages_flow_test.dart` answers with the server's own
// reader's body (D33, #506).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/engine_chip.dart';
import 'package:ketoclub/widgets/scanned_page_chips.dart';
import 'package:ketoclub/widgets/scanned_page_header.dart';
import 'package:ketoclub/widgets/scanned_pages_sheet.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Analyse-pages button on the Scan tab.
Finder get _analysePages =>
    find.widgetWithText(FilledButton, _en.scanScreenAnalysePages);

/// The chip labelled [label] in the menu's page chip row (issue #296).
Finder _pageChip(String label) => find.descendant(
  of: find.byType(ScannedPageChips),
  matching: find.text(label),
);

/// Gives the surface a phone-tall viewport, so a lazy `ListView` builds
/// every card (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Scan photo flow', () {
    testWidgets(
      'two chosen photos are read in one request and shown as a scanned menu',
      (tester) async {
        // Setup: the real scan path over a server that will answer with a
        // valid two-dish transcription, one dish per page.
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        final server = FlowScanServer()..enqueueRead(2, pages: [1, 2]);
        wireScanServer(fakes, server);
        fakes.pagePicker.images = [
          ScannedPage(mimeType: ScannedPage.png, bytes: whitePngBytes),
          ScannedPage(mimeType: ScannedPage.png, bytes: blackPngBytes),
        ];
        await pumpApp(tester, fakes);

        // Act: open the Scan tab and choose the photos.
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePages));
        expect(tester.widget<FilledButton>(_analysePages).onPressed, isNull);
        await tapAndSettle(tester, find.text(_en.scanScreenActionChoosePhotos));

        // Assert: both pages are listed and Analyse is now enabled.
        expect(fakes.pagePicker.calls, ['pickImages']);
        expect(find.text(_en.scanScreenPageCount(2, 6)), findsOneWidget);
        expect(find.text(_en.scanScreenPageLabel(1)), findsOneWidget);
        expect(find.text(_en.scanScreenPageLabel(2)), findsOneWidget);
        expect(tester.widget<FilledButton>(_analysePages).onPressed, isNotNull);

        // Act: tap the first thumbnail to preview it.
        await tapAndSettle(
          tester,
          find
              .descendant(
                of: find.byType(ReorderableListView),
                matching: find.byType(Image),
              )
              .first,
        );

        // Assert: the pages sheet opens at that page, full screen.
        expect(find.byType(ScannedPagesSheet), findsOneWidget);
        expect(
          tester
              .widget<ScannedPagesSheet>(find.byType(ScannedPagesSheet))
              .initialPage,
          0,
        );
        expect(find.byType(InteractiveViewer), findsOneWidget);

        // Act: close the full-screen view, then the sheet.
        await tapAndSettle(
          tester,
          find.descendant(
            of: find.byType(Dialog),
            matching: find.byTooltip(_en.scannedMenuPagesClose),
          ),
        );
        await tapAndSettle(tester, find.byTooltip(_en.scannedMenuPagesClose));
        expect(find.byType(ScannedPagesSheet), findsNothing);

        // Act: drag the first page below the second by its handle.
        await tester.drag(
          find.byTooltip(_en.scanScreenReorderPage(1)),
          const Offset(0, 200),
        );
        await tester.pumpAndSettle();

        // Act: the same reorder without dragging (#589): page 2 up, then
        // page 1 down, from each row's Move menu, ends where the drag did.
        await tapAndSettle(
          tester,
          find.byTooltip(_en.scanScreenMovePageMenu(2)),
        );
        await tapAndSettle(tester, find.text(_en.scanScreenMovePageUp));
        await tapAndSettle(
          tester,
          find.byTooltip(_en.scanScreenMovePageMenu(1)),
        );
        await tapAndSettle(tester, find.text(_en.scanScreenMovePageDown));

        // Act: analyse the pages.
        await tapAndSettle(tester, _analysePages);

        // Assert: exactly one request, to KetoClub's server, carrying both
        // pages in the order the user arranged (black first now).
        expect(server.requests, hasLength(1));
        final pages = server.requests.single.pages;
        expect(pages.map((page) => page.mimeType), [
          ScannedPage.png,
          ScannedPage.png,
        ]);
        expect(pages[0].bytes, orderedEquals(blackPngBytes));
        expect(pages[1].bytes, orderedEquals(whitePngBytes));

        // Assert: the menu screen shows the transcribed dishes, the
        // scanned source and the line saying it was read from the pages.
        expect(find.byType(VerdictCounterTiles), findsOneWidget);
        expect(find.byType(EngineChip), findsOneWidget);
        expect(find.byType(DishCard), findsNWidgets(2));
        expect(find.text(scannedReplyDishNames[0]), findsOneWidget);
        expect(find.text(scannedReplyDishNames[1]), findsOneWidget);
        expect(find.text(_en.scannedMenuReadFromPages), findsOneWidget);
        // Named by its first dishes, labelled a scan (issue #609).
        expect(
          find.text('${scannedReplyDishNames[0]}, ${scannedReplyDishNames[1]}'),
          findsOneWidget,
        );
        expect(find.textContaining('${_en.sourceScanned} · '), findsOneWidget);

        // Assert: a scan has no price, so no currency symbol anywhere.
        expect(find.textContaining('₪'), findsNothing);

        // Assert: each dish is headed by its page, of two (issue #296).
        expect(find.byType(ScannedPageHeader), findsNWidgets(2));
        expect(find.text(_en.scannedPageHeader(1, 2)), findsOneWidget);
        expect(find.text(_en.scannedPageHeader(2, 2)), findsOneWidget);

        // Act: keep page 2 only.
        await tapAndSettle(tester, _pageChip(_en.scannedMenuPageLabel(2)));

        // Assert
        expect(find.byType(DishCard), findsOneWidget);
        expect(find.text(scannedReplyDishNames[1]), findsOneWidget);
        expect(find.text(_en.scannedPageHeader(1, 2)), findsNothing);

        // Act: every page again, then open page 1 from its header.
        await tapAndSettle(tester, _pageChip(_en.scannedPageChipAll));
        expect(find.byType(DishCard), findsNWidgets(2));
        await tapAndSettle(
          tester,
          find.byKey(const ValueKey('scannedPageHeader-1')),
        );

        // Assert: the pages sheet opens at page 1.
        expect(find.byType(ScannedPagesSheet), findsOneWidget);
        expect(
          tester
              .widget<ScannedPagesSheet>(find.byType(ScannedPagesSheet))
              .initialPage,
          0,
        );

        // Act: close the full-screen view, then the sheet.
        await tapAndSettle(
          tester,
          find.descendant(
            of: find.byType(Dialog),
            matching: find.byTooltip(_en.scannedMenuPagesClose),
          ),
        );
        await tapAndSettle(tester, find.byTooltip(_en.scannedMenuPagesClose));
        expect(find.byType(ScannedPagesSheet), findsNothing);

        // Act: open the pages the menu was read from.
        await tapAndSettle(tester, find.text(_en.scannedMenuViewPages));

        // Assert: the sheet shows one thumbnail per page, in order.
        expect(find.byType(ScannedPagesSheet), findsOneWidget);
        expect(find.text(_en.scannedMenuPagesTitle), findsOneWidget);
        final thumbnails = find.descendant(
          of: find.byType(ScannedPagesSheet),
          matching: find.byType(Image),
        );
        expect(thumbnails, findsNWidgets(2));
        expect(
          find.bySemanticsLabel(_en.scannedMenuPageLabel(1)),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(_en.scannedMenuPageLabel(2)),
          findsOneWidget,
        );
        expect(find.text(_en.scannedMenuPdfPage), findsNothing);
        expect(find.textContaining('₪'), findsNothing);
      },
    );
  });
}
