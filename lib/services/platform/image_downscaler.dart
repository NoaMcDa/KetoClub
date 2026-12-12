import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:ketoclub/models/scanned_menu.dart';

/// The target size, in bytes, [JpegImageDownscaler] shrinks a picked
/// photograph below. A larger image is decoded, resized and re-encoded as
/// JPEG; a smaller one is passed through untouched.
///
/// Set to 900 KiB when a hosted model read the pages (it answered 503 at
/// about 1.5 MB on the wire, before D32); kept because a photograph that
/// size is read no worse by the server's reader (D33) and uploads faster.
/// The hard cap is `maxScanPageBytes` (the backend's `SCAN_MAX_PAGE_BYTES`,
/// D35); this is the softer target the picker aims for.
const int inlineImageByteTarget = 900 * 1024;

/// The longest edge, in pixels, [JpegImageDownscaler] fits an oversize
/// image into. 1280 px keeps a printed menu's dish names legible to the
/// server's reader while reliably producing a JPEG under
/// [inlineImageByteTarget] at [downscaledJpegQuality].
const int downscaledImageMaxLongEdge = 1280;

/// The JPEG quality, 0 to 100, [JpegImageDownscaler] re-encodes a shrunk
/// image with. 75 is a visible notch above the lower bound JPEG
/// compression stays faithful to printed text.
const int downscaledJpegQuality = 75;

/// The (long edge in pixels, JPEG quality) steps
/// [JpegImageDownscaler.downscaleTo] tries in order, each smaller than the
/// last, until one fits its target (issue #298). The first rung is the
/// same 1280 px at quality 75 as [JpegImageDownscaler.downscale]; the
/// last, 640 px at 55, is about the floor at which printed dish names stay
/// legible to the server's reader.
const List<(int, int)> downscaleLadder = <(int, int)>[
  (1280, 75),
  (1024, 70),
  (900, 65),
  (768, 60),
  (640, 55),
];

/// Shrinks a picked photograph [ScannedPage] below a byte target, for a
/// quicker upload. PDFs and already-small images are returned untouched
/// (a PDF is shrunk by the PDF shrinker instead, D35).
///
/// Implementations never throw: an undecodable image is returned unchanged
/// so a picker never loses a page to a downscaler fault.
abstract interface class ImageDownscaler {
  /// Returns [page] with its bytes reduced below [inlineImageByteTarget]
  /// when the implementation can do so, otherwise [page] itself.
  Future<ScannedPage> downscale(ScannedPage page);

  /// Returns [page] re-encoded towards [targetBytes] (issue #298): the
  /// first attempt at or below it, otherwise the smallest attempt, and
  /// never anything larger than [page]. A PDF, an undecodable image and an
  /// implementation that cannot shrink answer [page] itself.
  Future<ScannedPage> downscaleTo(ScannedPage page, {required int targetBytes});
}

/// The [ImageDownscaler] that does nothing: every page comes back as it
/// went in. The default where no plugin or heavy decode is wanted (the
/// tests of callers that are not about downscaling).
final class NoImageDownscaler implements ImageDownscaler {
  /// Creates the no-op downscaler; it holds no state.
  const new();

  @override
  Future<ScannedPage> downscale(ScannedPage page) async => page;

  @override
  Future<ScannedPage> downscaleTo(
    ScannedPage page, {
    required int targetBytes,
  }) async => page;
}

/// The real [ImageDownscaler], over the pure-Dart `image` package.
///
/// A page whose mime type is a PDF is returned untouched (PDF pages are
/// not decoded here) and so is one whose bytes are already at or below
/// [targetBytes]. Otherwise the bytes are decoded, fitted inside
/// [maxLongEdge] by `copyResize` and re-encoded as JPEG at [jpegQuality];
/// a result that somehow turned out larger than the input is discarded in
/// favour of the input, and a decode failure returns the input too. The
/// output mime type of a shrunk page is always [ScannedPage.jpeg],
/// including for a PNG or a WebP source: the server's reader reads them
/// the same way and JPEG compresses a photograph best.
final class JpegImageDownscaler implements ImageDownscaler {
  /// Creates a downscaler with the shared [inlineImageByteTarget],
  /// [downscaledImageMaxLongEdge] and [downscaledJpegQuality] by default.
  const new({
    this.targetBytes = inlineImageByteTarget,
    this.maxLongEdge = downscaledImageMaxLongEdge,
    this.jpegQuality = downscaledJpegQuality,
  });

  /// Bytes above which [downscale] re-encodes the image.
  final int targetBytes;

  /// Pixels the longest edge of the re-encoded image is fitted into.
  final int maxLongEdge;

  /// JPEG quality (0–100) the re-encoded image is written with.
  final int jpegQuality;

  @override
  Future<ScannedPage> downscale(ScannedPage page) async {
    if (page.isPdf) return page;
    if (page.bytes.length <= targetBytes) return page;
    try {
      final decoded = img.decodeImage(page.bytes);
      if (decoded == null) return page;
      final resized = _fitInside(decoded, maxLongEdge);
      final encoded = Uint8List.fromList(
        img.encodeJpg(resized, quality: jpegQuality),
      );
      if (encoded.isEmpty || encoded.length >= page.bytes.length) return page;
      return ScannedPage(mimeType: ScannedPage.jpeg, bytes: encoded);
    } on Object {
      return page;
    }
  }

  /// Walks [downscaleLadder] from its first rung, decoding [page] once,
  /// and returns the first encoding at or below [targetBytes]; when none
  /// is, the smallest encoding produced, or [page] itself if that is no
  /// smaller. A page already at or below [targetBytes], a PDF and an
  /// undecodable image are returned untouched. Never throws.
  @override
  Future<ScannedPage> downscaleTo(
    ScannedPage page, {
    required int targetBytes,
  }) async {
    if (page.isPdf) return page;
    if (page.bytes.length <= targetBytes) return page;
    try {
      final decoded = img.decodeImage(page.bytes);
      if (decoded == null) return page;
      Uint8List? smallest;
      for (final (edge, quality) in downscaleLadder) {
        final encoded = Uint8List.fromList(
          img.encodeJpg(_fitInside(decoded, edge), quality: quality),
        );
        if (encoded.isEmpty) continue;
        if (smallest == null || encoded.length < smallest.length) {
          smallest = encoded;
        }
        if (encoded.length <= targetBytes) break;
      }
      if (smallest == null || smallest.length >= page.bytes.length) {
        return page;
      }
      return ScannedPage(mimeType: ScannedPage.jpeg, bytes: smallest);
    } on Object {
      return page;
    }
  }

  static img.Image _fitInside(img.Image src, int maxEdge) {
    if (src.width <= maxEdge && src.height <= maxEdge) return src;
    if (src.width >= src.height) {
      return img.copyResize(src, width: maxEdge);
    }
    return img.copyResize(src, height: maxEdge);
  }
}
