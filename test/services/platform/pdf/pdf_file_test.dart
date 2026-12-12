import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/platform/pdf/pdf_file.dart';
import 'package:ketoclub/services/platform/pdf/pdf_syntax.dart';

import 'pdf_builder.dart';

PdfObject? _read(String text) => PdfLexer(latin1.encode(text)).readObject();

String _written(PdfObject object) {
  final writer = PdfWriter()..object(object, (ref) => ref);
  return latin1.decode(writer.out.takeBytes());
}

Map<int, Object> _onePage({String content = 'BT ET'}) => <int, Object>{
  1: '<< /Type /Catalog /Pages 2 0 R >>',
  2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
  3: '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
  4: TestStream('', latin1.encode(content)),
};

void main() {
  group('PdfLexer', () {
    test('reads the basic objects', () {
      // Act & Assert
      expect((_read('42')! as PdfInt).value, 42);
      expect((_read('-.5')! as PdfReal).value, -0.5);
      expect((_read('true')! as PdfBool).value, isTrue);
      expect(_read('null'), isA<PdfNull>());
      expect((_read('/A#20B')! as PdfName).name, 'A B');
      final ref = (_read('[12 0 R]')! as PdfArray).items.single as PdfRef;
      expect((ref.number, ref.generation), (12, 0));
    });

    test('reads literal strings with escapes and nested brackets', () {
      // Act
      final string = _read(r'(a\(b\) (c) \101\n)')! as PdfString;

      // Assert
      expect(latin1.decode(string.bytes), 'a(b) (c) A\n');
    });

    test('reads hex strings, padding an odd last digit', () {
      // Act
      final string = _read('<48 69 7>')! as PdfString;

      // Assert
      expect(string.bytes, <int>[0x48, 0x69, 0x70]);
      expect(string.hex, isTrue);
    });

    test('reads arrays and dictionaries', () {
      // Act
      final dict = _read('<< /K [1 2 0 R /N] /D << /X 1 >> >>')! as PdfDict;

      // Assert
      final kids = (dict['K']! as PdfArray).items;
      expect(kids, hasLength(3));
      expect(kids[1], isA<PdfRef>());
      expect((dict['D']! as PdfDict)['X'], isA<PdfInt>());
    });

    test('reads an operator as a keyword and skips comments', () {
      // Arrange
      final lexer = PdfLexer(latin1.encode('% note\nBT 1 Tf'));

      // Act & Assert
      expect((lexer.readObject()! as PdfKeyword).word, 'BT');
      expect((lexer.readObject()! as PdfInt).value, 1);
      expect((lexer.readObject()! as PdfKeyword).word, 'Tf');
      expect(lexer.readObject(), isNull);
    });

    test('a nesting too deep reads as null rather than recursing', () {
      // Act
      final value = _read('${'[' * 500}1${']' * 500}');

      // Assert
      expect(value, isNotNull);
    });
  });

  group('PdfWriter', () {
    test('writes what the lexer reads back', () {
      // Arrange
      final source = _read(
        r'<< /A (x\)y) /B <00ff> /C [1 -2.5 /N#23 true null] /D 3 0 R >>',
      )!;

      // Act
      final again = _read(_written(source))! as PdfDict;

      // Assert
      expect(latin1.decode((again['A']! as PdfString).bytes), 'x)y');
      expect((again['B']! as PdfString).bytes, <int>[0, 255]);
      final items = (again['C']! as PdfArray).items;
      expect((items[2] as PdfName).name, 'N#');
      expect((items[1] as PdfReal).value, -2.5);
      expect((again['D']! as PdfRef).number, 3);
    });

    test('writes a stream with its true length', () {
      // Arrange
      final stream = PdfStream(
        const PdfDict(<String, PdfObject>{'Length': PdfInt(99)}),
        Uint8List.fromList(<int>[1, 2, 3]),
      );

      // Act
      final text = _written(stream);

      // Assert
      expect(text, startsWith('<</Length 3>>\nstream\n'));
      expect(text, endsWith('\nendstream'));
    });
  });

  group('PdfFile.open', () {
    test('answers null for bytes that are not a PDF', () {
      // Act & Assert
      expect(PdfFile.open(Uint8List.fromList(utf8.encode('hello'))), isNull);
      expect(PdfFile.open(Uint8List(0)), isNull);
    });

    test('reads a classic cross-reference table', () {
      // Arrange
      final file = PdfFile.open(pdfOf(_onePage(content: 'BT (hi) Tj ET')))!;

      // Act
      final page = file.object(3)! as PdfDict;
      final content = file.resolve(page['Contents'])! as PdfStream;

      // Assert
      expect(file.catalog!.name('Type'), 'Catalog');
      expect(latin1.decode(file.decodeStream(content)!), 'BT (hi) Tj ET');
      expect(file.objectNumbers, containsAll(<int>[1, 2, 3, 4]));
      expect(file.maxObjectNumber, 4);
      expect(file.encrypted, isFalse);
    });

    test('an incremental update replaces the objects it rewrites', () {
      // Arrange
      final base = pdfOf(_onePage(content: 'old'));
      final updated = appendRevision(base, <int, Object>{
        4: TestStream('', latin1.encode('new')),
        5: '(added)',
      });

      // Act
      final file = PdfFile.open(updated)!;

      // Assert
      final stream = file.object(4)! as PdfStream;
      expect(latin1.decode(file.decodeStream(stream)!), 'new');
      expect(file.object(5), isA<PdfString>());
      expect(file.object(1), isA<PdfDict>());
    });

    test('a file whose cross-reference is broken is read by scanning', () {
      // Arrange: the startxref offset points at nothing.
      final good = latin1.decode(pdfOf(_onePage()));
      final at = good.lastIndexOf('startxref');
      final broken = latin1.encode(
        '${good.substring(0, at)}startxref\n999999\n%%EOF\n',
      );

      // Act
      final file = PdfFile.open(broken)!;

      // Assert
      expect(file.catalog, isNotNull);
      expect(file.object(3), isA<PdfDict>());
    });

    test('reads objects from an object stream through an xref stream', () {
      // Arrange: objects 2 and 3 live in object stream 5, which the xref
      // stream (6) lists as type 2 entries.
      const inner =
          '<< /Type /Pages /Kids [3 0 R] /Count 1 >> '
          '<< /Type /Page /Parent 2 0 R >>';
      const header = '2 0 3 42 ';
      final objects = <int, Object>{
        1: '<< /Type /Catalog /Pages 2 0 R >>',
        5: TestStream(
          '/Type /ObjStm /N 2 /First ${header.length}',
          latin1.encode('$header$inner'),
        ),
      };
      final out = BytesBuilder()..add(latin1.encode('%PDF-1.7\n'));
      final offsets = <int, int>{};
      for (final MapEntry(key: number, value: body) in objects.entries) {
        offsets[number] = out.length;
        out.add(latin1.encode('$number 0 obj\n'));
        if (body is String) out.add(latin1.encode(body));
        if (body is TestStream) {
          out
            ..add(latin1.encode('<< ${body.dict} /Length '))
            ..add(latin1.encode('${body.data.length} >>\nstream\n'))
            ..add(body.data)
            ..add(latin1.encode('\nendstream'));
        }
        out.add(latin1.encode('\nendobj\n'));
      }
      final xrefAt = out.length;
      List<int> row(int type, int a, int b) => <int>[type, a >> 8, a & 0xFF, b];
      final rows = <int>[
        ...row(0, 0, 255),
        ...row(1, offsets[1]!, 0),
        ...row(2, 5, 0),
        ...row(2, 5, 1),
        ...row(0, 0, 0),
        ...row(1, offsets[5]!, 0),
        ...row(1, xrefAt, 0),
      ];
      out
        ..add(latin1.encode('6 0 obj\n<< /Type /XRef /Size 7 /W [1 2 1] '))
        ..add(latin1.encode('/Root 1 0 R /Filter /FlateDecode '))
        ..add(
          latin1.encode('/Length ${deflate(Uint8List.fromList(rows)).length}'),
        )
        ..add(latin1.encode(' >>\nstream\n'))
        ..add(deflate(Uint8List.fromList(rows)))
        ..add(
          latin1.encode('\nendstream\nendobj\nstartxref\n$xrefAt\n%%EOF\n'),
        );

      // Act
      final file = PdfFile.open(out.takeBytes())!;

      // Assert
      expect((file.object(2)! as PdfDict).name('Type'), 'Pages');
      expect((file.object(3)! as PdfDict).name('Type'), 'Page');
    });

    test('names a file with an /Encrypt dictionary as encrypted', () {
      // Act
      final file = PdfFile.open(
        pdfOf(_onePage(), trailerExtra: '/Encrypt << /Filter /Standard >>'),
      )!;

      // Assert
      expect(file.encrypted, isTrue);
    });
  });

  group('stream filters', () {
    PdfFile fileWith(TestStream stream) =>
        PdfFile.open(pdfOf(<int, Object>{..._onePage(), 4: stream}))!;

    String decoded(TestStream stream) {
      final file = fileWith(stream);
      return latin1.decode(file.decodeStream(file.object(4)! as PdfStream)!);
    }

    test('inflates /FlateDecode and round-trips deflate', () {
      // Arrange
      final packed = deflate(Uint8List.fromList(latin1.encode('BT ET')));

      // Act & Assert
      expect(decoded(TestStream('/Filter /FlateDecode', packed)), 'BT ET');
      expect(
        inflate(Uint8List.fromList(<int>[1, 2, 3])),
        anyOf(isNull, isEmpty),
      );
    });

    test('decodes /ASCIIHexDecode and /ASCII85Decode', () {
      // Act & Assert
      expect(
        decoded(TestStream('/Filter /ASCIIHexDecode', latin1.encode('4869>'))),
        'Hi',
      );
      expect(
        decoded(
          TestStream(
            '/Filter /ASCII85Decode',
            latin1.encode('87cURD]i,"Ebo80~>'),
          ),
        ),
        'Hello World!',
      );
    });

    test('a filter it does not know decodes to null', () {
      // Arrange
      final file = fileWith(
        const TestStream('/Filter /LZWDecode', <int>[1, 2]),
      );

      // Act & Assert
      expect(file.decodeStream(file.object(4)! as PdfStream), isNull);
    });

    test('undoes PNG predictors row by row', () {
      // Arrange: two rows of two bytes, "Sub" then "Up".
      final data = Uint8List.fromList(<int>[1, 5, 1, 2, 3, 3]);

      // Act
      final rows = pngUnpredict(data, 2, 1)!;

      // Assert
      expect(rows, <int>[5, 6, 8, 9]);
    });
  });
}
