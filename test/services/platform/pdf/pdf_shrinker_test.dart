import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/platform/pdf/pdf_file.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/services/platform/pdf/pdf_syntax.dart';

import 'pdf_builder.dart';

/// An image XObject of [width] x [height] grey noise, stored raw.
TestStream _greyImage(int width, int height, {int seed = 1}) => TestStream(
  '/Type /XObject /Subtype /Image /Width $width /Height $height '
  '/ColorSpace /DeviceGray /BitsPerComponent 8',
  noise(width * height, seed: seed),
);

/// A PDF whose pages are described by [pages]: true for a text page that
/// also draws a picture, false for a page that is only a picture. Each
/// page's picture is [pictureSide] pixels square of noise, distinct per
/// page. Objects: catalog 1, page tree 2, font 3, then per page i its
/// page (10 + 3i), content (11 + 3i) and picture (12 + 3i).
Uint8List _menu(List<bool> pages, {int pictureSide = 100}) {
  final kids = [for (var i = 0; i < pages.length; i++) '${10 + 3 * i} 0 R']
      .join(' ');
  final objects = <int, Object>{
    1: '<< /Type /Catalog /Pages 2 0 R /Outlines 9 0 R >>',
    2:
        '<< /Type /Pages /Count ${pages.length} /Kids [$kids] '
        '/Resources << /Font << /F1 3 0 R >> >> >>',
    3: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    9: '<< /Type /Outlines /Count 0 >>',
  };
  for (final (i, text) in pages.indexed) {
    final page = 10 + 3 * i;
    objects[page] =
        '<< /Type /Page /Parent 2 0 R /Contents ${page + 1} 0 R '
        '/Resources << /Font << /F1 3 0 R >> '
        '/XObject << /Im1 ${page + 2} 0 R >> >> >>';
    objects[page + 1] = TestStream(
      '',
      latin1.encode(
        '${text ? textContent(menuLine) : ''} '
        'q 100 0 0 100 0 0 cm /Im1 Do Q',
      ),
    );
    objects[page + 2] = _greyImage(pictureSide, pictureSide, seed: i + 1);
  }
  return pdfOf(objects);
}

/// The pages of [file], in order, each with its resources' pictures.
List<(PdfDict, List<PdfStream>)> _pagesOf(PdfFile file) {
  final pages = <(PdfDict, List<PdfStream>)>[];
  final tree = file.resolve(file.catalog!['Pages'])! as PdfDict;
  for (final kid in (file.resolve(tree['Kids'])! as PdfArray).items) {
    final page = file.resolve(kid)! as PdfDict;
    final resources = file.resolve(page['Resources'])! as PdfDict;
    final xObjects = file.resolve(resources['XObject']) as PdfDict?;
    pages.add((
      page,
      <PdfStream>[
        for (final value in xObjects?.entries.values ?? const <PdfObject>[])
          file.resolve(value)! as PdfStream,
      ],
    ));
  }
  return pages;
}

bool _isEmptyPicture(PdfStream picture) =>
    picture.dict['ImageMask'] is PdfBool && picture.data.length == 1;

/// A codec that answers a fixed small JPEG for every picture, recording
/// the sizes asked for.
final class _FakeCodec implements PdfPictureCodec {
  final List<(int, int)> asked = <(int, int)>[];
  int decoded = 0;

  @override
  Future<PdfPicture?> decode(
    PdfPictureSource source, {
    required int maxLongEdge,
  }) async {
    decoded++;
    return _FakePicture(this);
  }
}

final class _FakePicture implements PdfPicture {
  const new(this._codec);

  final _FakeCodec _codec;

  @override
  Future<(Uint8List, int, int)?> greyJpeg({
    required int maxLongEdge,
    required int quality,
  }) async {
    _codec.asked.add((maxLongEdge, quality));
    return (Uint8List.fromList(List<int>.filled(100, 7)), 10, 10);
  }
}

void main() {
  group('RewritingPdfShrinker, lossless for the reader', () {
    test('empties the pictures of a text page and keeps its text', () async {
      // Arrange: one text page drawing a 300x300 noise picture.
      final pdf = _menu(<bool>[true], pictureSide: 300);

      // Act
      final result = await const RewritingPdfShrinker().shrink(
        pdf,
        targetBytes: pdf.length - 1,
      );

      // Assert
      final shrunk = result as PdfShrunk;
      expect(shrunk.bytes.length, lessThan(5000));
      expect(shrunk.report.lostNothing, isTrue);
      expect(shrunk.report.pagesSent, 1);
      final file = PdfFile.open(shrunk.bytes)!;
      final [(page, pictures)] = _pagesOf(file);
      expect(_isEmptyPicture(pictures.single), isTrue);
      final content = file.resolve(page['Contents'])! as PdfStream;
      expect(
        latin1.decode(file.decodeStream(content)!),
        contains('($menuLine) Tj'),
      );
      expect(file.catalog!['Outlines'], isNull);
    });

    test('keeps a picture page picture byte for byte', () async {
      // Arrange: a text page, then a page that is only a picture.
      final pdf = _menu(<bool>[true, false], pictureSide: 200);
      final original = PdfFile.open(pdf)!.object(15)! as PdfStream;

      // Act
      final result = await const RewritingPdfShrinker().shrink(
        pdf,
        targetBytes: pdf.length - 1,
      );

      // Assert
      final file = PdfFile.open((result as PdfShrunk).bytes)!;
      final pages = _pagesOf(file);
      expect(pages, hasLength(2));
      expect(_isEmptyPicture(pages[0].$2.single), isTrue);
      expect(pages[1].$2.single.data, original.data);
      expect(result.report.lostNothing, isTrue);
    });

    test('writes inherited resources on the page itself', () async {
      // Arrange: the page has no /Resources; its parent has.
      final pdf = pdfOf(<int, Object>{
        1: '<< /Type /Catalog /Pages 2 0 R >>',
        2:
            '<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 420 595] '
            '/Resources << /Font << /F1 5 0 R >> >> >>',
        3: '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
        4: TestStream('', latin1.encode(textContent(menuLine))),
        5: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      });

      // Act
      final result = await const RewritingPdfShrinker().shrink(
        pdf,
        targetBytes: pdf.length,
      );

      // Assert
      final file = PdfFile.open((result as PdfShrunk).bytes)!;
      final page = _pagesOf(file).single.$1;
      expect(page['MediaBox'], isA<PdfArray>());
      final resources = file.resolve(page['Resources'])! as PdfDict;
      expect(resources['Font'], isNotNull);
    });

    test('leaves out objects nothing uses and writes duplicates once', () {
      // Arrange: two fonts embedding the same program (6 and 7), and a
      // large stream (8) that nothing references.
      final program = deflate(noise(4000, seed: 9));
      final pdf = pdfOf(<int, Object>{
        1: '<< /Type /Catalog /Pages 2 0 R >>',
        2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        3:
            '<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources '
            '<< /Font << /F1 5 0 R /F2 10 0 R >> >> >>',
        4: TestStream('', latin1.encode(textContent(menuLine))),
        5: '<< /Type /Font /Subtype /TrueType /FontDescriptor 11 0 R >>',
        10: '<< /Type /Font /Subtype /TrueType /FontDescriptor 12 0 R >>',
        11: '<< /Type /FontDescriptor /FontFile2 6 0 R >>',
        12: '<< /Type /FontDescriptor /FontFile2 7 0 R >>',
        6: TestStream('/Filter /FlateDecode', program),
        7: TestStream('/Filter /FlateDecode', program),
        8: TestStream('', noise(50000, seed: 3)),
      });

      // Act & Assert
      return const RewritingPdfShrinker()
          .shrink(pdf, targetBytes: pdf.length - 1)
          .then((result) {
            final bytes = (result as PdfShrunk).bytes;
            expect(bytes.length, lessThan(program.length * 2));
            final file = PdfFile.open(bytes)!;
            final programs = [
              for (final n in file.objectNumbers)
                if (file.object(n) case final PdfStream s
                    when s.data.length == program.length)
                  n,
            ];
            expect(programs, hasLength(1));
          });
    });

    test('a text page shown through a form XObject is a text page', () async {
      // Arrange: the page draws form 6, which shows the text, beside a
      // picture (7) the reader never looks at.
      final pdf = pdfOf(<int, Object>{
        1: '<< /Type /Catalog /Pages 2 0 R >>',
        2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        3:
            '<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources '
            '<< /XObject << /Fm1 6 0 R /Im1 7 0 R >> >> >>',
        4: TestStream('', latin1.encode('/Fm1 Do /Im1 Do')),
        5: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        6: TestStream(
          '/Type /XObject /Subtype /Form /BBox [0 0 100 100] '
          '/Resources << /Font << /F1 5 0 R >> >>',
          latin1.encode(textContent(menuLine)),
        ),
        7: _greyImage(120, 120),
      });

      // Act
      final result = await const RewritingPdfShrinker().shrink(
        pdf,
        targetBytes: pdf.length - 1,
      );

      // Assert
      final file = PdfFile.open((result as PdfShrunk).bytes)!;
      final pictures = _pagesOf(file).single.$2;
      expect(pictures.where(_isEmptyPicture), hasLength(1));
      expect(
        pictures.where((p) => p.dict.name('Subtype') == 'Form'),
        hasLength(1),
      );
    });
  });

  group('RewritingPdfShrinker, the reader caps', () {
    test('leaves out pages past the page cap and says so', () async {
      // Arrange
      final pdf = _menu(<bool>[true, true, true]);

      // Act
      final result = await const RewritingPdfShrinker(maxPages: 2)
          .shrink(pdf, targetBytes: pdf.length);

      // Assert
      final shrunk = result as PdfShrunk;
      expect(_pagesOf(PdfFile.open(shrunk.bytes)!), hasLength(2));
      expect(shrunk.report.pageCount, 3);
      expect(shrunk.report.pagesSent, 2);
      expect(shrunk.report.pagesOverPageCap, 1);
      expect(shrunk.report.lostNothing, isFalse);
    });

    test('sends picture pages past the picture cap without pictures', () {
      // Arrange
      final pdf = _menu(<bool>[false, false, false]);

      // Act & Assert
      return const RewritingPdfShrinker(maxPicturePages: 2)
          .shrink(pdf, targetBytes: pdf.length)
          .then((result) {
            final shrunk = result as PdfShrunk;
            final pages = _pagesOf(PdfFile.open(shrunk.bytes)!);
            expect(pages, hasLength(3));
            expect(_isEmptyPicture(pages[0].$2.single), isFalse);
            expect(_isEmptyPicture(pages[1].$2.single), isFalse);
            expect(_isEmptyPicture(pages[2].$2.single), isTrue);
            expect(shrunk.report.picturePagesOverCap, 1);
          });
    });
  });

  group('RewritingPdfShrinker, when still too large', () {
    test('re-encodes the pictures of picture pages down the ladder', () async {
      // Arrange: a 300x300 noise picture is 90 000 bytes; the target
      // leaves room only for a re-encoding.
      final pdf = _menu(<bool>[false], pictureSide: 300);
      final codec = _FakeCodec();

      // Act
      final result = await RewritingPdfShrinker(codec: codec)
          .shrink(pdf, targetBytes: 5000);

      // Assert
      final shrunk = result as PdfShrunk;
      expect(shrunk.bytes.length, lessThanOrEqualTo(5000));
      expect(shrunk.report.lostNothing, isTrue);
      expect(codec.decoded, 1);
      expect(codec.asked.first, (2000, 75));
      final picture = _pagesOf(PdfFile.open(shrunk.bytes)!).single.$2.single;
      expect(picture.dict.name('Filter'), 'DCTDecode');
      expect(picture.data, hasLength(100));
    });

    test('leaves out pages from the end until the file fits', () async {
      // Arrange: three picture pages of 40 000 bytes each, no codec.
      final pdf = _menu(<bool>[false, false, false], pictureSide: 200);

      // Act
      final result = await const RewritingPdfShrinker().shrink(
        pdf,
        targetBytes: 85000,
      );

      // Assert
      final shrunk = result as PdfShrunk;
      expect(shrunk.bytes.length, lessThanOrEqualTo(85000));
      expect(shrunk.report.pagesSent, 2);
      expect(shrunk.report.pagesLeftOutForSize, 1);
      expect(_pagesOf(PdfFile.open(shrunk.bytes)!), hasLength(2));
    });

    test('answers PdfNotShrunk when even the first page is too large', () {
      // Arrange
      final pdf = _menu(<bool>[false, false], pictureSide: 200);

      // Act & Assert
      return const RewritingPdfShrinker().shrink(pdf, targetBytes: 1000).then((
        result,
      ) {
        expect((result as PdfNotShrunk).readable, isTrue);
      });
    });

    test('answers PdfNotShrunk, unreadable, for bytes that are not a PDF', () {
      // Act & Assert
      return const RewritingPdfShrinker()
          .shrink(noise(1000), targetBytes: 10)
          .then((result) {
            expect((result as PdfNotShrunk).readable, isFalse);
          });
    });
  });

  group('NoPdfShrinker and PdfShrinkReport', () {
    test('NoPdfShrinker shrinks nothing', () async {
      // Act
      final result = await const NoPdfShrinker().shrink(
        _menu(<bool>[true]),
        targetBytes: 10,
      );

      // Assert
      expect((result as PdfNotShrunk).readable, isFalse);
    });

    test('a report names every loss', () {
      // Arrange
      const report = PdfShrinkReport(
        pageCount: 40,
        pagesSent: 28,
        pagesOverPageCap: 10,
        picturePagesOverCap: 1,
        pagesLeftOutForSize: 2,
      );

      // Act & Assert
      expect(report.lostNothing, isFalse);
      expect(report.toString(), contains('pages 28/40'));
      expect(
        const PdfShrinkReport(pageCount: 2, pagesSent: 2).lostNothing,
        isTrue,
      );
    });
  });
}
