import 'package:flutter/foundation.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';

/// A [PdfShrinker] that runs [inner] off the UI thread with [compute]
/// (architecture.md D35): decoding a large picture takes seconds on a
/// phone, and the Scan tab's progress line must keep moving meanwhile. On
/// the web [compute] runs [inner] on the same thread, between frames only
/// where [inner] yields. Never throws: a failure to start the work is
/// [PdfNotShrunk].
final class IsolatePdfShrinker implements PdfShrinker {
  /// Creates a shrinker that runs [inner] through [compute].
  const new(this.inner);

  /// The shrinker that does the work; sent to the background isolate, so
  /// it must hold nothing an isolate cannot receive.
  final PdfShrinker inner;

  @override
  Future<PdfShrinkResult> shrink(
    Uint8List pdf, {
    required int targetBytes,
  }) async {
    try {
      return await compute(_shrink, (inner, pdf, targetBytes));
    } on Object {
      return const PdfNotShrunk(readable: false);
    }
  }

  static Future<PdfShrinkResult> _shrink((PdfShrinker, Uint8List, int) job) {
    final (shrinker, pdf, targetBytes) = job;
    return shrinker.shrink(pdf, targetBytes: targetBytes);
  }
}
