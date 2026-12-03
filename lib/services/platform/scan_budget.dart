import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/utils/constants.dart';

/// The outcome of [ScanBudget.fitPage].
sealed class PageFit {
  const new();
}

/// The page fits: [page] is what to send.
final class PageFitted extends PageFit {
  /// Creates the outcome carrying the [page] to send and, for a PDF that
  /// was shrunk, the [report] of what the shrink left out.
  const new(this.page, {this.report});

  /// The page to send: the input itself when it already fitted.
  final ScannedPage page;

  /// What shrinking the PDF left out, or null when the page was not a
  /// shrunk PDF.
  final PdfShrinkReport? report;
}

/// The page could not be brought under the per-page limit.
final class PageNotFitted extends PageFit {
  /// Creates the outcome; [unreadablePdf] is true for a PDF the shrinker
  /// could not read at all.
  const new({required this.isPdf, this.unreadablePdf = false});

  /// Whether the page was a PDF.
  final bool isPdf;

  /// Whether the page was a PDF that could not be read as one.
  final bool unreadablePdf;
}

/// The outcome of [ScanBudget.fit].
sealed class ScanFit {
  const new();
}

/// Every page fits: [scan] is what to send.
final class ScanFitted extends ScanFit {
  /// Creates the outcome carrying the [scan] to send.
  const new(this.scan);

  /// The scan to send: the input itself when it already fitted, otherwise
  /// a rebuilt scan of shrunk pages in the same order.
  final ScannedMenu scan;
}

/// A page could not be brought under [ScanBudget.pageBytes].
final class ScanTooLarge extends ScanFit {
  /// Creates the outcome naming the page that did not fit.
  const new({required this.pageIndex});

  /// The index, in the scan, of the first page that did not fit.
  final int pageIndex;
}

/// Keeps every page of a scan under the per-page upload limit
/// (architecture.md D35), so that the server's scan route never refuses one
/// for its
/// size: at most `maxScanPages` pages of at most `maxScanPageBytes`, about
/// 24 MiB of JSON, under a Cloud Run request's 32 MiB.
///
/// A page under the limit is sent as it is: the server reads a PDF's text
/// layer and Tesseract a photograph (D33), and neither reads better from
/// a smaller file, so nothing is shrunk for the sake of a total. An image
/// over it is re-encoded with [downscaler]; a PDF over it is rewritten by
/// [pdfShrinker], which keeps what the server's reader reads (D35). Pure
/// apart from those two; never throws, because neither does.
///
/// Before D35 this fitted the images of a scan into one hosted-model
/// request's 900 KiB, shrinking every photograph of a multi-page scan
/// (issue #298); the server's reader has no such limit.
final class ScanBudget {
  /// Creates a budget of [pageBytes] a page.
  const new({
    required this.downscaler,
    this.pdfShrinker = const NoPdfShrinker(),
    this.pageBytes = maxScanPageBytes,
  });

  /// Shrinks an image page over [pageBytes].
  final ImageDownscaler downscaler;

  /// Shrinks a PDF page over [pageBytes].
  final PdfShrinker pdfShrinker;

  /// The most bytes a page may carry.
  final int pageBytes;

  /// [page] as it should be sent: itself when it is at most [pageBytes],
  /// otherwise shrunk under it, or [PageNotFitted] when it cannot be.
  Future<PageFit> fitPage(ScannedPage page) async {
    if (page.bytes.length <= pageBytes) return PageFitted(page);
    if (page.isPdf) {
      switch (await pdfShrinker.shrink(page.bytes, targetBytes: pageBytes)) {
        case PdfShrunk(:final bytes, :final report):
          return PageFitted(
            ScannedPage(mimeType: page.mimeType, bytes: bytes),
            report: report,
          );
        case PdfNotShrunk(:final readable):
          return PageNotFitted(isPdf: true, unreadablePdf: !readable);
      }
    }
    final shrunk = await downscaler.downscaleTo(page, targetBytes: pageBytes);
    if (shrunk.bytes.length <= pageBytes) return PageFitted(shrunk);
    return const PageNotFitted(isPdf: false);
  }

  /// [scan] with every page fitted by [fitPage]: [ScanFitted] with [scan]
  /// itself when every page already fits, a rebuilt scan when one was
  /// shrunk, or [ScanTooLarge] naming the first page that cannot be.
  Future<ScanFit> fit(ScannedMenu scan) async {
    if (scan.pages.every((page) => page.bytes.length <= pageBytes)) {
      return ScanFitted(scan);
    }
    final fitted = <ScannedPage>[];
    for (final (index, page) in scan.pages.indexed) {
      switch (await fitPage(page)) {
        case PageFitted(:final page):
          fitted.add(page);
        case PageNotFitted():
          return ScanTooLarge(pageIndex: index);
      }
    }
    return ScanFitted(ScannedMenu(pages: fitted));
  }
}
