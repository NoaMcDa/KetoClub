/// Builds small PDF files for the PDF reader and shrinker tests
/// (architecture.md D35), byte by byte, so each test states exactly the
/// structure it reads.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// A stream object: [dict] is the dictionary's inside, without `/Length`.
final class TestStream {
  /// Creates a stream of [data] under [dict].
  const new(this.dict, this.data);

  /// The dictionary's entries, e.g. `/Type /XObject`.
  final String dict;

  /// The stream's bytes, as stored.
  final List<int> data;
}

/// A PDF of [objects] (number to body: a `String` or a [TestStream]) with
/// a classic cross-reference table and a trailer naming [root].
Uint8List pdfOf(
  Map<int, Object> objects, {
  int root = 1,
  String trailerExtra = '',
}) {
  final out = BytesBuilder()..add(latin1.encode('%PDF-1.7\n'));
  final offsets = _writeObjects(out, objects);
  _writeXref(out, offsets, objects, root: root, extra: trailerExtra);
  return out.takeBytes();
}

/// [base] with an incremental update appended: [objects] written again
/// after its end, with a cross-reference section that points back at
/// [base]'s through `/Prev`.
Uint8List appendRevision(
  Uint8List base,
  Map<int, Object> objects, {
  int root = 1,
}) {
  final text = latin1.decode(base);
  final at = text.lastIndexOf('startxref');
  final prev = int.parse(
    text.substring(at + 'startxref'.length).trim().split(RegExp(r'\s')).first,
  );
  final out = BytesBuilder()
    ..add(base)
    ..addByte(0x0A);
  final offsets = _writeObjects(out, objects, start: base.length + 1);
  _writeXref(
    out,
    offsets,
    objects,
    root: root,
    extra: '/Prev $prev',
    start: base.length + 1,
  );
  return out.takeBytes();
}

Map<int, int> _writeObjects(
  BytesBuilder out,
  Map<int, Object> objects, {
  int start = 0,
}) {
  final offsets = <int, int>{};
  for (final MapEntry(key: number, value: body) in objects.entries) {
    offsets[number] = start + out.length;
    out.add(latin1.encode('$number 0 obj\n'));
    switch (body) {
      case final String text:
        out.add(latin1.encode(text));
      case TestStream(:final dict, :final data):
        out
          ..add(latin1.encode('<< $dict /Length ${data.length} >>\nstream\n'))
          ..add(data)
          ..add(latin1.encode('\nendstream'));
    }
    out.add(latin1.encode('\nendobj\n'));
  }
  return offsets;
}

void _writeXref(
  BytesBuilder out,
  Map<int, int> offsets,
  Map<int, Object> objects, {
  required int root,
  required String extra,
  int start = 0,
}) {
  final xref = start + out.length;
  final size = objects.keys.fold(0, max) + 1;
  final table = StringBuffer('xref\n0 1\n0000000000 65535 f\r\n');
  for (final number in offsets.keys.toList()..sort()) {
    table
      ..write('$number 1\n')
      ..write('${offsets[number].toString().padLeft(10, '0')} 00000 n\r\n');
  }
  out.add(
    latin1.encode(
      '${table}trailer\n<< /Size $size /Root $root 0 R $extra >>\n'
      'startxref\n$xref\n%%EOF\n',
    ),
  );
}

/// [length] bytes no compressor can shrink, from [seed].
Uint8List noise(int length, {int seed = 1}) {
  final random = Random(seed);
  return Uint8List.fromList(
    List<int>.generate(length, (_) => random.nextInt(256)),
  );
}

/// A page's content stream that shows [text] in font `/F1`.
String textContent(String text) => 'BT /F1 12 Tf 72 700 Td ($text) Tj ET';

/// The menu line a text page shows: well over the reader's 20 letters.
const String menuLine = 'Grilled salmon with lemon butter and greens';
