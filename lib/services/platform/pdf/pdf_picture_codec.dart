/// Re-encodes the pictures of a PDF that is over the scan upload limit
/// (architecture.md D35), over the pure-Dart `image` package.
///
/// Imports no Flutter, so `tool/pdf_shrink.dart` can run the shrinker from
/// the command line and compile it for a browser to time it there.
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';

/// The [PdfPictureCodec] over the pure-Dart `image` package: the pictures
/// on a PDF's picture pages, re-encoded smaller when the PDF is over the
/// scan upload limit (architecture.md D35).
///
/// A picture is decoded once, fitted inside the long edge asked for and
/// turned grey (the server's reader renders a page in grey before
/// Tesseract reads it, D33), then written as a JPEG at any size and
/// quality. The JPEG has three components, all grey, because the encoder
/// writes YCbCr only; 4:2:0 chroma keeps the two flat ones nearly free.
/// Never throws: a picture it cannot decode is null.
final class ImagePdfPictureCodec implements PdfPictureCodec {
  /// Creates the codec; it holds no state.
  const new();

  @override
  Future<PdfPicture?> decode(
    PdfPictureSource source, {
    required int maxLongEdge,
  }) async {
    try {
      final decoded = switch (source) {
        PdfJpegPicture(:final bytes) => img.decodeJpg(bytes),
        final PdfSamplePicture samples => _greyFromSamples(samples),
      };
      if (decoded == null) return null;
      final fitted = _fitInside(decoded, maxLongEdge);
      return _GreyPicture(
        fitted.numChannels == 1
            ? fitted.convert(numChannels: 3)
            : img.grayscale(fitted),
      );
    } on Object {
      return null;
    }
  }

  /// [source]'s samples as a one-channel grey image: luminance for RGB,
  /// and for CMYK the ink taken away from white.
  static img.Image? _greyFromSamples(PdfSamplePicture source) {
    final width = source.width;
    final height = source.height;
    final components = source.components;
    final samples = source.samples;
    final grey = Uint8List(width * height);
    for (var i = 0, s = 0; i < grey.length; i++, s += components) {
      switch (components) {
        case 1:
          grey[i] = samples[s];
        case 3:
          grey[i] =
              (samples[s] * 77 + samples[s + 1] * 150 + samples[s + 2] * 29) >>
              8;
        case 4:
          final ink =
              ((samples[s] * 77 + samples[s + 1] * 150 + samples[s + 2] * 29) >>
                  8) +
              samples[s + 3];
          grey[i] = ink >= 255 ? 0 : 255 - ink;
        default:
          return null;
      }
    }
    return img.Image.fromBytes(
      width: width,
      height: height,
      bytes: grey.buffer,
      numChannels: 1,
    );
  }
}

/// One picture decoded by [ImagePdfPictureCodec], grey on three channels.
final class _GreyPicture implements PdfPicture {
  const new(this._image);

  final img.Image _image;

  @override
  Future<(Uint8List, int, int)?> greyJpeg({
    required int maxLongEdge,
    required int quality,
  }) async {
    try {
      final fitted = _fitInside(_image, maxLongEdge);
      final jpeg = img.encodeJpg(
        fitted,
        quality: quality,
        chroma: img.JpegChroma.yuv420,
      );
      return (jpeg, fitted.width, fitted.height);
    } on Object {
      return null;
    }
  }
}

img.Image _fitInside(img.Image src, int maxEdge) {
  if (src.width <= maxEdge && src.height <= maxEdge) return src;
  if (src.width >= src.height) return img.copyResize(src, width: maxEdge);
  return img.copyResize(src, height: maxEdge);
}
