import 'dart:convert';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/scanned_pages_sheet.dart';

/// The English strings the sheet renders.
final AppLocalizations _en = AppLocalizationsEn();

/// A 1×1 transparent PNG.
final Uint8List _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChw'
  'GA60e6kgAAAABJRU5ErkJggg==',
);

/// The Hebrew strings the sheet renders.
final AppLocalizations _he = AppLocalizationsHe();

/// Pumps a sheet over [scan] as the body of a localised app.
Future<void> _pump(
  WidgetTester tester,
  ScannedMenu scan, {
  int? initialPage,
  Locale locale = const Locale('en'),
}) => tester.pumpWidget(
  MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Scaffold(
      body: ScannedPagesSheet(scan: scan, initialPage: initialPage),
    ),
  ),
);

/// Pumps a button that opens a sheet over [scan] as a modal, the way the
/// menu screen's page header and "View pages" do, and taps it.
Future<void> _openModal(
  WidgetTester tester,
  ScannedMenu scan, {
  int? initialPage,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showKetoClubSheet<void>(
              context: context,
              builder: (_) =>
                  ScannedPagesSheet(scan: scan, initialPage: initialPage),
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

/// The preview's Close button.
Finder _previewClose() => find.descendant(
  of: find.byType(Dialog),
  matching: find.byTooltip(_en.scannedMenuPagesClose),
);

void main() {
  group('ScannedPagesSheet', () {
    testWidgets('labels each page with its number, in order', (tester) async {
      // Arrange
      final scan = ScannedMenu(
        pages: <ScannedPage>[
          ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
          ScannedPage(
            mimeType: ScannedPage.pdf,
            bytes: Uint8List.fromList(<int>[0x25, 0x50]),
          ),
        ],
      );

      // Act
      await _pump(tester, scan);
      await tester.pumpAndSettle();

      // Assert
      // The PDF tile's label merges with its own "PDF document" text.
      expect(find.bySemanticsLabel(RegExp('^Page 1')), findsWidgets);
      expect(find.bySemanticsLabel(RegExp('^Page 2')), findsWidgets);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text(_en.scannedMenuPdfPage), findsOneWidget);
      expect(find.text(_en.scannedMenuPagesNote), findsOneWidget);
    });

    testWidgets('shows each page number under its thumbnail, once to a '
        'screen reader (#589)', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();
      final scan = ScannedMenu(
        pages: <ScannedPage>[
          ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
          ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
        ],
      );

      // Act
      await _pump(tester, scan);
      await tester.pumpAndSettle();

      // Assert: a visible caption per page, below its thumbnail.
      for (final number in [1, 2]) {
        final caption = find.text(_en.scannedMenuPageLabel(number));
        expect(caption, findsOneWidget);
        expect(
          tester.getTopLeft(caption).dy,
          greaterThan(tester.getBottomLeft(find.byType(Image).at(0)).dy),
        );
      }
      // The caption repeats the thumbnail's label, so it is not read twice.
      expect(find.bySemanticsLabel('Page 1'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a tapped image page opens full screen and closes', (
      tester,
    ) async {
      // Arrange
      await _pump(
        tester,
        ScannedMenu(
          pages: <ScannedPage>[
            ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.byType(Image));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(InteractiveViewer), findsOneWidget);

      // Act: close the full-screen view.
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byTooltip(_en.scannedMenuPagesClose),
        ),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.byType(ScannedPagesSheet), findsOneWidget);
    });

    testWidgets('initialPage opens that image page full screen', (
      tester,
    ) async {
      // Arrange
      final scan = ScannedMenu(
        pages: <ScannedPage>[
          ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
          ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
        ],
      );

      // Act
      await _pump(tester, scan, initialPage: 1);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(InteractiveViewer), findsOneWidget);
    });

    testWidgets('opened at a page as a modal, one Close ends the preview '
        'and the sheet that carried it (issue #642)', (tester) async {
      // Arrange
      final scan = ScannedMenu(
        pages: <ScannedPage>[
          ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
          ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
        ],
      );
      await _openModal(tester, scan, initialPage: 1);
      expect(find.text(_en.scannedPageHeader(2, 2)), findsOneWidget);

      // Act
      await tester.tap(_previewClose());
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.byType(ScannedPagesSheet), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('opened with no page as a modal ("View pages"), closing a '
        'preview leaves the sheet open, as before (issue #642)', (
      tester,
    ) async {
      // Arrange
      final scan = ScannedMenu(
        pages: <ScannedPage>[
          ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
        ],
      );
      await _openModal(tester, scan);
      await tester.tap(find.byType(Image));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);

      // Act
      await tester.tap(_previewClose());
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.byType(ScannedPagesSheet), findsOneWidget);
    });

    testWidgets('initialPage on a PDF page opens no full-screen view', (
      tester,
    ) async {
      // Arrange
      final scan = ScannedMenu(
        pages: <ScannedPage>[
          ScannedPage(mimeType: ScannedPage.pdf, bytes: Uint8List(8)),
        ],
      );

      // Act
      await _pump(tester, scan, initialPage: 0);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.text(_en.scannedMenuPdfPage), findsOneWidget);
    });

    testWidgets('an out-of-range initialPage is ignored', (tester) async {
      // Arrange
      final scan = ScannedMenu(
        pages: <ScannedPage>[
          ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
        ],
      );

      // Act
      await _pump(tester, scan, initialPage: 5);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(InteractiveViewer), findsNothing);
    });

    testWidgets('a page whose bytes do not decode shows a broken-image '
        'icon instead of failing', (tester) async {
      // Arrange
      final scan = ScannedMenu(
        pages: <ScannedPage>[
          ScannedPage(
            mimeType: ScannedPage.jpeg,
            bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
          ),
        ],
      );

      // Act: decoding happens off the frame, so let it run for real.
      await _pump(tester, scan);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the full-screen page (issue #627)', () {
    /// Three image pages.
    ScannedMenu threePages() => ScannedMenu(
      pages: <ScannedPage>[
        for (var i = 0; i < 3; i++)
          ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
      ],
    );

    /// The Previous or Next button named [tooltip].
    IconButton button(WidgetTester tester, String tooltip) =>
        tester.widget<IconButton>(
          find.byWidgetPredicate(
            (w) => w is IconButton && w.tooltip == tooltip,
          ),
        );

    for (final (l10n, locale) in <(AppLocalizations, Locale)>[
      (_en, const Locale('en')),
      (_he, const Locale('he')),
    ]) {
      testWidgets('is titled "Page N of M" and steps with its Next and '
          'Previous buttons, in ${locale.languageCode}', (tester) async {
        // Arrange
        final handle = tester.ensureSemantics();

        // Act: opened at the second of three pages.
        await _pump(tester, threePages(), initialPage: 1, locale: locale);
        await tester.pumpAndSettle();

        // Assert: its number out of how many, as a heading read out when
        // it changes, and both buttons.
        final title = find.text(l10n.scannedPageHeader(2, 3));
        expect(title, findsOneWidget);
        expect(
          tester.getSemantics(title),
          isSemantics(isHeader: true, isLiveRegion: true),
        );
        expect(find.byType(InteractiveViewer), findsOneWidget);

        // Act
        await tester.tap(find.byTooltip(l10n.scannedMenuNextPage));
        await tester.pumpAndSettle();

        // Assert: the last page; nothing comes after it.
        expect(find.text(l10n.scannedPageHeader(3, 3)), findsOneWidget);
        expect(button(tester, l10n.scannedMenuNextPage).onPressed, isNull);

        // Act
        await tester.tap(find.byTooltip(l10n.scannedMenuPreviousPage));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(l10n.scannedMenuPreviousPage));
        await tester.pumpAndSettle();

        // Assert: the first page; nothing comes before it.
        expect(find.text(l10n.scannedPageHeader(1, 3)), findsOneWidget);
        expect(button(tester, l10n.scannedMenuPreviousPage).onPressed, isNull);
        handle.dispose();
      });
    }

    testWidgets('steps with the arrow keys, Page Down and Page Up, and '
        'stops at the ends', (tester) async {
      // Arrange
      await _pump(tester, threePages(), initialPage: 0);
      await tester.pumpAndSettle();

      // Act / Assert
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text(_en.scannedPageHeader(2, 3)), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      expect(find.text(_en.scannedPageHeader(3, 3)), findsOneWidget);

      // Nothing after the last page.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text(_en.scannedPageHeader(3, 3)), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text(_en.scannedPageHeader(2, 3)), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pumpAndSettle();
      expect(find.text(_en.scannedPageHeader(1, 3)), findsOneWidget);

      // Nothing before the first.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text(_en.scannedPageHeader(1, 3)), findsOneWidget);
    });

    testWidgets('in Hebrew the next page is to the left: the left arrow '
        'key goes on, and the Next button sits on the left', (tester) async {
      // Arrange
      await _pump(
        tester,
        threePages(),
        initialPage: 0,
        locale: const Locale('he'),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(
        tester.getCenter(find.byTooltip(_he.scannedMenuNextPage)).dx,
        lessThan(
          tester.getCenter(find.byTooltip(_he.scannedMenuPreviousPage)).dx,
        ),
      );

      // Act / Assert
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text(_he.scannedPageHeader(2, 3)), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text(_he.scannedPageHeader(1, 3)), findsOneWidget);
    });

    testWidgets('the keys still step once a button has the focus', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, threePages(), initialPage: 0);
      await tester.pumpAndSettle();

      // Act: Tab to a button of the view, then the arrow key.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scannedPageHeader(2, 3)), findsOneWidget);
    });

    testWidgets('Escape closes it', (tester) async {
      // Arrange
      await _pump(tester, threePages(), initialPage: 0);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.byType(ScannedPagesSheet), findsOneWidget);
    });

    testWidgets('a single page is "Page 1 of 1" with no Next or Previous', (
      tester,
    ) async {
      // Arrange
      await _pump(
        tester,
        ScannedMenu(
          pages: <ScannedPage>[
            ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
          ],
        ),
        initialPage: 0,
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.scannedPageHeader(1, 1)), findsOneWidget);
      expect(find.byTooltip(_en.scannedMenuNextPage), findsNothing);
      expect(find.byTooltip(_en.scannedMenuPreviousPage), findsNothing);
    });

    testWidgets('stepping onto a PDF page shows its labelled tile', (
      tester,
    ) async {
      // Arrange: an image page, then a PDF.
      await _pump(
        tester,
        ScannedMenu(
          pages: <ScannedPage>[
            ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
            ScannedPage(mimeType: ScannedPage.pdf, bytes: Uint8List(8)),
          ],
        ),
        initialPage: 0,
      );
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.byTooltip(_en.scannedMenuNextPage));
      await tester.pumpAndSettle();

      // Assert: no image to zoom, the PDF's name instead.
      expect(find.text(_en.scannedPageHeader(2, 2)), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text(_en.scannedMenuPdfPage),
        ),
        findsOneWidget,
      );
    });
  });
}
