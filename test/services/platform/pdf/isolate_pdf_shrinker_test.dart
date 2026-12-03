import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/platform/pdf/isolate_pdf_shrinker.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';

import 'pdf_builder.dart';

/// A shrinker no isolate can receive: it holds a receive port.
final class _Unsendable implements PdfShrinker {
  new(this.port);

  final RawReceivePort port;

  @override
  Future<PdfShrinkResult> shrink(
    Uint8List pdf, {
    required int targetBytes,
  }) async => PdfShrunk(pdf, const PdfShrinkReport(pageCount: 1, pagesSent: 1));
}

void main() {
  group('IsolatePdfShrinker', () {
    test('answers what the inner shrinker answers', () async {
      // Arrange: a text page drawing a picture the reader never reads.
      final pdf = pdfOf(<int, Object>{
        1: '<< /Type /Catalog /Pages 2 0 R >>',
        2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        3:
            '<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources '
            '<< /Font << /F1 5 0 R >> /XObject << /Im1 6 0 R >> >> >>',
        4: TestStream('', '${textContent(menuLine)} /Im1 Do'.codeUnits),
        5: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        6: TestStream(
          '/Type /XObject /Subtype /Image /Width 200 /Height 200 '
          '/ColorSpace /DeviceGray /BitsPerComponent 8',
          noise(40000),
        ),
      });
      const shrinker = IsolatePdfShrinker(RewritingPdfShrinker());

      // Act
      final result = await shrinker.shrink(pdf, targetBytes: 10000);

      // Assert
      final shrunk = result as PdfShrunk;
      expect(shrunk.bytes.length, lessThan(10000));
      expect(shrunk.report.lostNothing, isTrue);
    });

    test('answers PdfNotShrunk when the work cannot be sent', () async {
      // Arrange
      final port = RawReceivePort();
      addTearDown(port.close);
      final shrinker = IsolatePdfShrinker(_Unsendable(port));

      // Act
      final result = await shrinker.shrink(Uint8List(4), targetBytes: 1);

      // Assert
      expect((result as PdfNotShrunk).readable, isFalse);
    });
  });
}
