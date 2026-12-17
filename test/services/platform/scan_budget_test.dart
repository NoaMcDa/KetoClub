import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/services/platform/scan_budget.dart';
import 'package:ketoclub/utils/constants.dart';

/// A downscaler that answers a JPEG of exactly the target it was asked
/// for (or [floorBytes], when that is larger), recording every call.
final class _SizingDownscaler implements ImageDownscaler {
  new({this.floorBytes = 0});

  /// The smallest page this fake can produce, to model an image that
  /// cannot shrink any further.
  final int floorBytes;

  /// Every page and target [downscaleTo] was asked for, in call order.
  final List<(ScannedPage, int)> calls = <(ScannedPage, int)>[];

  @override
  Future<ScannedPage> downscale(ScannedPage page) async => page;

  @override
  Future<ScannedPage> downscaleTo(
    ScannedPage page, {
    required int targetBytes,
  }) async {
    calls.add((page, targetBytes));
    final size = targetBytes > floorBytes ? targetBytes : floorBytes;
    if (size >= page.bytes.length) return page;
    return ScannedPage(mimeType: ScannedPage.jpeg, bytes: Uint8List(size));
  }
}

/// A shrinker answering [result] (or a PDF of half the target with
/// [report]), recording every call.
final class _FakePdfShrinker implements PdfShrinker {
  new({this.result, this.report = _nothingLost});

  static const PdfShrinkReport _nothingLost = PdfShrinkReport(
    pageCount: 2,
    pagesSent: 2,
  );

  final PdfShrinkResult? result;
  final PdfShrinkReport report;
  final List<(Uint8List, int)> calls = <(Uint8List, int)>[];

  @override
  Future<PdfShrinkResult> shrink(
    Uint8List pdf, {
    required int targetBytes,
  }) async {
    calls.add((pdf, targetBytes));
    return result ?? PdfShrunk(Uint8List(targetBytes ~/ 2), report);
  }
}

/// [bytes] bytes of varied content tagged [seed], so pages differ.
ScannedPage _page(int bytes, {int seed = 0, String mime = ScannedPage.jpeg}) =>
    ScannedPage(
      mimeType: mime,
      bytes: Uint8List.fromList(
        List<int>.generate(bytes, (i) => (i * 31 + seed * 7) & 0xff),
      ),
    );

void main() {
  group('ScanBudget limits (D35)', () {
    test('a page may carry maxScanPageBytes by default', () {
      // Arrange
      const budget = ScanBudget(downscaler: NoImageDownscaler());

      // Act & Assert
      expect(budget.pageBytes, maxScanPageBytes);
    });

    test('six pages at the cap fit a 32 MiB request once base64-encoded', () {
      // Arrange: what /v1/scan's JSON body carries at most.
      const base64Bytes = (maxScanPageBytes + 2) ~/ 3 * 4;

      // Act
      const body = maxScanPages * (base64Bytes + 256) + 64 * 1024;

      // Assert: Cloud Run refuses a request over 32 MiB.
      expect(body, lessThan(32 * 1024 * 1024));
    });
  });

  group('ScanBudget.fitPage', () {
    test('returns a page at the limit as it is', () async {
      // Arrange
      final downscaler = _SizingDownscaler();
      final shrinker = _FakePdfShrinker();
      final budget = ScanBudget(
        downscaler: downscaler,
        pdfShrinker: shrinker,
        pageBytes: 1000,
      );
      final pdf = _page(1000, mime: ScannedPage.pdf);

      // Act
      final fit = await budget.fitPage(pdf);

      // Assert
      expect(identical((fit as PageFitted).page, pdf), isTrue);
      expect(fit.report, isNull);
      expect(shrinker.calls, isEmpty);
      expect(downscaler.calls, isEmpty);
    });

    test('shrinks a PDF over the limit and keeps its report', () async {
      // Arrange
      const report = PdfShrinkReport(
        pageCount: 40,
        pagesSent: 30,
        pagesOverPageCap: 10,
      );
      final shrinker = _FakePdfShrinker(report: report);
      final budget = ScanBudget(
        downscaler: _SizingDownscaler(),
        pdfShrinker: shrinker,
        pageBytes: 1000,
      );
      final pdf = _page(5000, mime: ScannedPage.pdf);

      // Act
      final fit = await budget.fitPage(pdf);

      // Assert
      final fitted = fit as PageFitted;
      expect(fitted.page.mimeType, ScannedPage.pdf);
      expect(fitted.page.bytes.length, 500);
      expect(fitted.report, report);
      expect(shrinker.calls.single.$1, pdf.bytes);
      expect(shrinker.calls.single.$2, 1000);
    });

    test('a PDF the shrinker cannot bring under the limit is not fitted, '
        'saying whether it was readable', () async {
      // Arrange
      final unreadable = ScanBudget(
        downscaler: _SizingDownscaler(),
        pdfShrinker: _FakePdfShrinker(
          result: const PdfNotShrunk(readable: false),
        ),
        pageBytes: 1000,
      );
      final tooBig = ScanBudget(
        downscaler: _SizingDownscaler(),
        pdfShrinker: _FakePdfShrinker(
          result: const PdfNotShrunk(readable: true),
        ),
        pageBytes: 1000,
      );
      final pdf = _page(5000, mime: ScannedPage.pdf);

      // Act
      final first = await unreadable.fitPage(pdf);
      final second = await tooBig.fitPage(pdf);

      // Assert
      expect((first as PageNotFitted).isPdf, isTrue);
      expect(first.unreadablePdf, isTrue);
      expect((second as PageNotFitted).unreadablePdf, isFalse);
    });

    test('the default shrinker shrinks no PDF', () async {
      // Arrange
      const budget = ScanBudget(
        downscaler: NoImageDownscaler(),
        pageBytes: 1000,
      );

      // Act
      final fit = await budget.fitPage(_page(5000, mime: ScannedPage.pdf));

      // Assert
      expect(fit, isA<PageNotFitted>());
    });

    test('re-encodes an image over the limit to the limit', () async {
      // Arrange
      final downscaler = _SizingDownscaler();
      final budget = ScanBudget(downscaler: downscaler, pageBytes: 1000);
      final image = _page(5000);

      // Act
      final fit = await budget.fitPage(image);

      // Assert
      expect((fit as PageFitted).page.bytes.length, 1000);
      expect(fit.report, isNull);
      expect(downscaler.calls.single, (image, 1000));
    });

    test('an image that cannot shrink enough is not fitted', () async {
      // Arrange
      final budget = ScanBudget(
        downscaler: _SizingDownscaler(floorBytes: 2000),
        pageBytes: 1000,
      );

      // Act
      final fit = await budget.fitPage(_page(5000));

      // Assert
      expect((fit as PageNotFitted).isPdf, isFalse);
    });
  });

  group('ScanBudget.fit', () {
    test('returns the identical scan when every page fits', () async {
      // Arrange: six photographs of 900 KiB, which the budget before D35
      // would have shrunk to share 900 KiB between them.
      final downscaler = _SizingDownscaler();
      final budget = ScanBudget(downscaler: downscaler);
      final scan = ScannedMenu(
        pages: [for (var i = 0; i < 6; i++) _page(900 * 1024, seed: i)],
      );

      // Act
      final fit = await budget.fit(scan);

      // Assert
      expect(identical((fit as ScanFitted).scan, scan), isTrue);
      expect(downscaler.calls, isEmpty);
    });

    test('shrinks only the pages over the limit, in order', () async {
      // Arrange
      final downscaler = _SizingDownscaler();
      final shrinker = _FakePdfShrinker();
      final budget = ScanBudget(
        downscaler: downscaler,
        pdfShrinker: shrinker,
        pageBytes: 1000,
      );
      final small = _page(800);
      final big = _page(3000, seed: 1);
      final pdf = _page(4000, seed: 2, mime: ScannedPage.pdf);

      // Act
      final fit = await budget.fit(ScannedMenu(pages: [small, big, pdf]));

      // Assert
      final pages = (fit as ScanFitted).scan.pages;
      expect(identical(pages[0], small), isTrue);
      expect(pages[1].bytes.length, 1000);
      expect(pages[2].bytes.length, 500);
      expect(pages[2].isPdf, isTrue);
    });

    test(
      'answers ScanTooLarge naming the first page that cannot fit',
      () async {
        // Arrange
        final budget = ScanBudget(
          downscaler: _SizingDownscaler(floorBytes: 2000),
          pageBytes: 1000,
        );
        final pages = [_page(500), _page(5000, seed: 1), _page(5000, seed: 2)];

        // Act
        final fit = await budget.fit(ScannedMenu(pages: pages));

        // Assert
        expect((fit as ScanTooLarge).pageIndex, 1);
      },
    );
  });
}
