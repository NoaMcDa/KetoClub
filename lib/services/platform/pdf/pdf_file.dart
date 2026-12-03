/// A PDF file opened for reading: its cross-reference data, its objects
/// (object streams included) and its stream filters (architecture.md
/// D35).
///
/// Reads what the file's last revision says is current: a classic `xref`
/// table, a cross-reference stream (PDF 1.5) or both, following `/Prev`
/// to older revisions. When that data is missing or does not lead to the
/// catalog, the whole file is scanned for `N G obj` instead, the way
/// viewers repair a damaged file. Pure Dart with no I/O; never throws.
library;

import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:ketoclub/services/platform/pdf/pdf_syntax.dart';

/// The most bytes one stream may inflate to (64 MiB): a page's content, an
/// object stream or a cross-reference stream is far smaller, and a
/// deflate bomb stops here.
const int pdfMaxInflatedBytes = 64 * 1024 * 1024;

/// Where an object lives: at a byte offset, or inside an object stream.
sealed class _Entry {
  const new();
}

final class _AtOffset extends _Entry {
  const new(this.offset);

  final int offset;
}

final class _InStream extends _Entry {
  const new(this.stream, this.index);

  final int stream;
  final int index;
}

/// A PDF file's objects.
final class PdfFile {
  new _(this.bytes, this.trailer, this._entries);

  /// The file's bytes.
  final Uint8List bytes;

  /// The trailer of the last revision (or the repaired one): `/Root`,
  /// `/Encrypt`, `/ID`.
  final PdfDict trailer;

  final Map<int, _Entry> _entries;
  final Map<int, PdfObject?> _cache = <int, PdfObject?>{};
  final Map<int, Map<int, PdfObject>> _objectStreams =
      <int, Map<int, PdfObject>>{};
  final Set<int> _resolving = <int>{};

  /// Opens [bytes] as a PDF, or answers null when no catalog can be found
  /// in it, even by scanning.
  static PdfFile? open(Uint8List bytes) {
    final fromXref = _fromXref(bytes);
    if (fromXref != null && fromXref.catalog != null) return fromXref;
    final repaired = _repair(bytes);
    if (repaired != null && repaired.catalog != null) return repaired;
    return null;
  }

  /// Whether the file is encrypted: its strings and streams cannot be read,
  /// only carried over as they are.
  bool get encrypted => trailer['Encrypt'] != null;

  /// Every object number the file names.
  Iterable<int> get objectNumbers => _entries.keys;

  /// The largest object number the file names.
  int get maxObjectNumber =>
      _entries.keys.fold<int>(0, (max, n) => n > max ? n : max);

  /// The catalog (`/Root`), or null.
  PdfDict? get catalog => switch (resolve(trailer['Root'])) {
    final PdfDict dict => dict,
    _ => null,
  };

  /// Object [number] (any generation), or null when it is missing or
  /// cannot be parsed.
  PdfObject? object(int number) {
    if (_cache.containsKey(number)) return _cache[number];
    if (!_resolving.add(number)) return null;
    PdfObject? found;
    try {
      found = switch (_entries[number]) {
        _AtOffset(:final offset) => _parseAt(offset, number),
        _InStream(:final stream, :final index) => _fromStream(
          stream,
          index,
          number,
        ),
        null => null,
      };
    } on Object {
      found = null;
    } finally {
      _resolving.remove(number);
    }
    _cache[number] = found;
    return found;
  }

  /// [value] with a reference followed to its object; null for a missing
  /// one or a null [value].
  PdfObject? resolve(PdfObject? value) {
    var current = value;
    for (var hops = 0; current is PdfRef && hops < 8; hops++) {
      current = object(current.number);
    }
    return current is PdfRef ? null : current;
  }

  /// The integer [value] names, through a reference, or null.
  int? integer(PdfObject? value) => switch (resolve(value)) {
    PdfInt(:final value) => value,
    PdfReal(:final value) => value.round(),
    _ => null,
  };

  PdfObject? _parseAt(int offset, int number) {
    if (offset < 0 || offset >= bytes.length) return null;
    final lexer = PdfLexer(bytes, offset);
    final num = lexer.readObject();
    final gen = lexer.readObject();
    final keyword = lexer.readObject();
    if (num is! PdfInt ||
        gen is! PdfInt ||
        keyword is! PdfKeyword ||
        keyword.word != 'obj' ||
        num.value != number) {
      return null;
    }
    final value = lexer.readObject();
    if (value == null || value is PdfKeyword) return null;
    if (value is! PdfDict) return value;
    lexer.skipSpace();
    if (!lexer.startsWithWord(lexer.position, 'stream')) return value;
    return _readStream(value, lexer.position + 'stream'.length);
  }

  /// The stream whose dictionary is [dict] and whose `stream` keyword ends
  /// at [afterKeyword].
  PdfStream _readStream(PdfDict dict, int afterKeyword) {
    var start = afterKeyword;
    if (start < bytes.length && bytes[start] == 0x0D) start++;
    if (start < bytes.length && bytes[start] == 0x0A) start++;
    final declared = integer(dict['Length']);
    if (declared != null &&
        declared >= 0 &&
        start + declared <= bytes.length &&
        _endstreamNear(start + declared)) {
      return PdfStream(
        dict,
        Uint8List.sublistView(bytes, start, start + declared),
      );
    }
    // A wrong or missing /Length: the data runs to `endstream`.
    var end = _indexOf(_endstream, start);
    if (end < 0) end = bytes.length;
    var dataEnd = end;
    if (dataEnd > start && bytes[dataEnd - 1] == 0x0A) dataEnd--;
    if (dataEnd > start && bytes[dataEnd - 1] == 0x0D) dataEnd--;
    return PdfStream(dict, Uint8List.sublistView(bytes, start, dataEnd));
  }

  static final Uint8List _endstream = Uint8List.fromList('endstream'.codeUnits);

  bool _endstreamNear(int at) {
    var position = at;
    for (var i = 0; i < 4 && position < bytes.length; i++) {
      if (isPdfSpace(bytes[position])) {
        position++;
      } else {
        break;
      }
    }
    return _matches(_endstream, position);
  }

  bool _matches(Uint8List word, int at) {
    if (at + word.length > bytes.length) return false;
    for (var i = 0; i < word.length; i++) {
      if (bytes[at + i] != word[i]) return false;
    }
    return true;
  }

  int _indexOf(Uint8List word, int from) {
    final last = bytes.length - word.length;
    final first = word[0];
    for (var at = from; at <= last; at++) {
      if (bytes[at] == first && _matches(word, at)) return at;
    }
    return -1;
  }

  PdfObject? _fromStream(int stream, int index, int number) {
    final members = _objectStreams[stream] ?? _loadObjectStream(stream);
    return members[number];
  }

  Map<int, PdfObject> _loadObjectStream(int stream) {
    final members = <int, PdfObject>{};
    _objectStreams[stream] = members;
    final container = object(stream);
    if (container is! PdfStream || encrypted) return members;
    final data = decodeStream(container);
    final count = integer(container.dict['N']);
    final first = integer(container.dict['First']);
    if (data == null || count == null || first == null) return members;
    final lexer = PdfLexer(data);
    final pairs = <(int, int)>[];
    for (var i = 0; i < count; i++) {
      final num = lexer.readObject();
      final offset = lexer.readObject();
      if (num is! PdfInt || offset is! PdfInt) break;
      pairs.add((num.value, offset.value));
    }
    for (final (num, offset) in pairs) {
      final at = first + offset;
      if (at < 0 || at >= data.length) continue;
      final value = PdfLexer(data, at).readObject();
      if (value != null && value is! PdfKeyword) members[num] = value;
    }
    return members;
  }

  /// [stream]'s data with its filters undone, or null when a filter is not
  /// one this reader knows (`/FlateDecode`, with or without a PNG or TIFF
  /// predictor, and the ASCII filters), the data is damaged, or the file
  /// is encrypted.
  Uint8List? decodeStream(PdfStream stream, {bool ignoreEncryption = false}) {
    if (encrypted && !ignoreEncryption) return null;
    final filters = _filters(resolve(stream.dict['Filter']));
    final params = resolve(stream.dict['DecodeParms']);
    if (filters == null) return null;
    var data = stream.data;
    for (var i = 0; i < filters.length; i++) {
      final param = switch (params) {
        final PdfDict dict => dict,
        PdfArray(:final items) when i < items.length => switch (resolve(
          items[i],
        )) {
          final PdfDict dict => dict,
          _ => null,
        },
        _ => null,
      };
      final decoded = _decodeOne(filters[i], data, param);
      if (decoded == null) return null;
      data = decoded;
    }
    return data;
  }

  List<String>? _filters(PdfObject? value) => switch (value) {
    null || PdfNull() => const <String>[],
    PdfName(:final name) => <String>[name],
    PdfArray(:final items) => <String>[
      for (final item in items)
        if (resolve(item) case PdfName(:final name)) name else '?',
    ],
    _ => null,
  };

  Uint8List? _decodeOne(String filter, Uint8List data, PdfDict? params) {
    switch (filter) {
      case 'FlateDecode' || 'Fl':
        final inflated = inflate(data);
        if (inflated == null) return null;
        return _unpredict(inflated, params);
      case 'ASCIIHexDecode' || 'AHx':
        return _asciiHex(data);
      case 'ASCII85Decode' || 'A85':
        return _ascii85(data);
      default:
        return null;
    }
  }

  Uint8List? _unpredict(Uint8List data, PdfDict? params) {
    final predictor = integer(params?['Predictor']) ?? 1;
    if (predictor < 2) return data;
    final colors = integer(params?['Colors']) ?? 1;
    final bits = integer(params?['BitsPerComponent']) ?? 8;
    final columns = integer(params?['Columns']) ?? 1;
    if (colors < 1 || bits < 1 || columns < 1) return null;
    final pixelBytes = (colors * bits + 7) ~/ 8;
    final rowBytes = (colors * bits * columns + 7) ~/ 8;
    if (predictor == 2) {
      if (bits != 8) return null;
      final out = Uint8List.fromList(data);
      for (var row = 0; row + rowBytes <= out.length; row += rowBytes) {
        for (var i = pixelBytes; i < rowBytes; i++) {
          out[row + i] = (out[row + i] + out[row + i - pixelBytes]) & 0xFF;
        }
      }
      return out;
    }
    return pngUnpredict(data, rowBytes, pixelBytes);
  }

  static Uint8List? _asciiHex(Uint8List data) {
    final out = <int>[];
    var high = -1;
    for (final byte in data) {
      if (byte == 0x3E) break;
      final value = switch (byte) {
        >= 0x30 && <= 0x39 => byte - 0x30,
        >= 0x41 && <= 0x46 => byte - 0x37,
        >= 0x61 && <= 0x66 => byte - 0x57,
        _ => -1,
      };
      if (value < 0) continue;
      if (high < 0) {
        high = value;
      } else {
        out.add(high * 16 + value);
        high = -1;
      }
    }
    if (high >= 0) out.add(high * 16);
    return Uint8List.fromList(out);
  }

  static Uint8List? _ascii85(Uint8List data) {
    final out = <int>[];
    final group = <int>[];
    for (var i = 0; i < data.length; i++) {
      final byte = data[i];
      if (byte == 0x7E) break; // ~>
      if (isPdfSpace(byte)) continue;
      if (byte == 0x7A && group.isEmpty) {
        out.addAll(const <int>[0, 0, 0, 0]);
        continue;
      }
      if (byte < 0x21 || byte > 0x75) return null;
      group.add(byte - 0x21);
      if (group.length == 5) {
        _ascii85Group(group, out, 4);
        group.clear();
      }
    }
    if (group.isNotEmpty) {
      final take = group.length - 1;
      while (group.length < 5) {
        group.add(84);
      }
      _ascii85Group(group, out, take);
    }
    return Uint8List.fromList(out);
  }

  static void _ascii85Group(List<int> group, List<int> out, int take) {
    var value = 0;
    for (final digit in group) {
      value = value * 85 + digit;
    }
    final word = <int>[
      (value >> 24) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 8) & 0xFF,
      value & 0xFF,
    ];
    out.addAll(word.take(take));
  }

  // --- opening -------------------------------------------------------------

  static PdfFile? _fromXref(Uint8List bytes) {
    final start = _startXref(bytes);
    if (start == null) return null;
    final entries = <int, _Entry>{};
    PdfDict? newest;
    final visited = <int>{};
    var at = start;
    // A shell file: its xref tables are read before any object, so object
    // lookups (a stream /Length given by reference) wait until it exists.
    final shell = PdfFile._(bytes, const PdfDict(<String, PdfObject>{}), {});
    while (at >= 0 && at < bytes.length && visited.add(at)) {
      final section = _readSection(bytes, at, entries, shell);
      if (section == null) break;
      newest ??= section;
      final xrefStream = section['XRefStm'];
      if (xrefStream is PdfInt && visited.add(xrefStream.value)) {
        _readSection(bytes, xrefStream.value, entries, shell);
      }
      final previous = section['Prev'];
      at = previous is PdfInt ? previous.value : -1;
    }
    return newest == null ? null : PdfFile._(bytes, newest, entries);
  }

  /// The offset `startxref` names, searched for in the last 2 KiB.
  static int? _startXref(Uint8List bytes) {
    final word = 'startxref'.codeUnits;
    final from = bytes.length - 2048 < 0 ? 0 : bytes.length - 2048;
    for (var at = bytes.length - word.length; at >= from; at--) {
      var match = true;
      for (var i = 0; i < word.length; i++) {
        if (bytes[at + i] != word[i]) {
          match = false;
          break;
        }
      }
      if (!match) continue;
      final value = PdfLexer(bytes, at + word.length).readObject();
      return value is PdfInt ? value.value : null;
    }
    return null;
  }

  /// Reads the cross-reference section at [at] into [entries] (an entry
  /// already there, from a newer revision, wins) and answers its trailer.
  static PdfDict? _readSection(
    Uint8List bytes,
    int at,
    Map<int, _Entry> entries,
    PdfFile shell,
  ) {
    final lexer = PdfLexer(bytes, at)..skipSpace();
    if (lexer.startsWithWord(lexer.position, 'xref')) {
      lexer.position += 4;
      return _readTable(lexer, entries);
    }
    final num = lexer.readObject();
    final gen = lexer.readObject();
    final keyword = lexer.readObject();
    if (num is! PdfInt || gen is! PdfInt || keyword is! PdfKeyword) {
      return null;
    }
    final dict = lexer.readObject();
    if (dict is! PdfDict || dict.name('Type') != 'XRef') return null;
    lexer.skipSpace();
    if (!lexer.startsWithWord(lexer.position, 'stream')) return null;
    final stream = shell._readStream(dict, lexer.position + 6);
    // A cross-reference stream is never encrypted (§7.6.1).
    final data = shell.decodeStream(stream, ignoreEncryption: true);
    if (data == null) return null;
    _readStreamEntries(dict, data, entries);
    return dict;
  }

  static PdfDict? _readTable(PdfLexer lexer, Map<int, _Entry> entries) {
    while (true) {
      final first = lexer.readObject();
      if (first is PdfKeyword && first.word == 'trailer') {
        final trailer = lexer.readObject();
        return trailer is PdfDict ? trailer : null;
      }
      final count = lexer.readObject();
      if (first is! PdfInt || count is! PdfInt) return null;
      for (var i = 0; i < count.value; i++) {
        final offset = lexer.readObject();
        final gen = lexer.readObject();
        final kind = lexer.readObject();
        if (offset is! PdfInt || gen is! PdfInt || kind is! PdfKeyword) {
          return null;
        }
        final number = first.value + i;
        if (kind.word == 'n' && !entries.containsKey(number)) {
          entries[number] = _AtOffset(offset.value);
        } else if (kind.word == 'f') {
          entries.putIfAbsent(number, () => const _AtOffset(-1));
        }
      }
    }
  }

  static void _readStreamEntries(
    PdfDict dict,
    Uint8List data,
    Map<int, _Entry> entries,
  ) {
    final widths = switch (dict['W']) {
      PdfArray(:final items) => <int>[
        for (final item in items)
          if (item is PdfInt) item.value else 0,
      ],
      _ => const <int>[],
    };
    if (widths.length < 3) return;
    final size = switch (dict['Size']) {
      PdfInt(:final value) => value,
      _ => 0,
    };
    final index = switch (dict['Index']) {
      PdfArray(:final items) => <int>[
        for (final item in items)
          if (item is PdfInt) item.value else 0,
      ],
      _ => <int>[0, size],
    };
    final rowLength = widths[0] + widths[1] + widths[2];
    if (rowLength <= 0) return;
    var position = 0;
    for (var pair = 0; pair + 1 < index.length; pair += 2) {
      for (var i = 0; i < index[pair + 1]; i++) {
        if (position + rowLength > data.length) return;
        int field(int which, int fallback) {
          final width = widths[which];
          if (width == 0) return fallback;
          var value = 0;
          for (var b = 0; b < width; b++) {
            value = (value << 8) | data[position + b];
          }
          position += width;
          return value;
        }

        final type = field(0, 1);
        final second = field(1, 0);
        final third = field(2, 0);
        final number = index[pair] + i;
        if (entries.containsKey(number)) continue;
        switch (type) {
          case 0:
            entries[number] = const _AtOffset(-1);
          case 1:
            entries[number] = _AtOffset(second);
          case 2:
            entries[number] = _InStream(second, third);
        }
      }
    }
  }

  /// Scans [bytes] for every `N G obj` and uses the last of each number,
  /// with the members of every object stream found, and a trailer from
  /// the last `trailer` dictionary or cross-reference stream naming a
  /// `/Root`, else from the first catalog.
  static PdfFile? _repair(Uint8List bytes) {
    final entries = <int, _Entry>{};
    final positions = <int, int>{};
    final word = 'obj'.codeUnits;
    for (var at = 1; at + 3 <= bytes.length; at++) {
      if (bytes[at] != word[0] ||
          bytes[at + 1] != word[1] ||
          bytes[at + 2] != word[2]) {
        continue;
      }
      if (at + 3 < bytes.length && !_endsToken(bytes[at + 3])) continue;
      final start = _objectHeaderStart(bytes, at);
      if (start == null) continue;
      final number = PdfLexer(bytes, start).readObject();
      if (number is! PdfInt) continue;
      entries[number.value] = _AtOffset(start);
      positions[number.value] = start;
    }
    if (entries.isEmpty) return null;
    final file = PdfFile._(
      bytes,
      const PdfDict(<String, PdfObject>{}),
      entries,
    );
    // Object streams found: their members, unless a top-level object of
    // the same number comes later in the file.
    for (final MapEntry(key: number, value: start)
        in positions.entries.toList()) {
      final candidate = file.object(number);
      if (candidate is! PdfStream || candidate.dict.name('Type') != 'ObjStm') {
        continue;
      }
      final members = file._loadObjectStream(number);
      var index = 0;
      for (final member in members.keys) {
        final existing = positions[member];
        if (existing == null || existing < start) {
          entries[member] = _InStream(number, index);
          file._cache.remove(member);
        }
        index++;
      }
    }
    final trailer = _repairTrailer(bytes, file);
    if (trailer == null) return null;
    return PdfFile._(bytes, trailer, entries)
      .._objectStreams.addAll(file._objectStreams);
  }

  static bool _endsToken(int byte) => isPdfSpace(byte) || isPdfDelimiter(byte);

  /// The offset of `N G` before the `obj` at [at], or null.
  static int? _objectHeaderStart(Uint8List bytes, int at) {
    var position = at - 1;
    int skipSpace() {
      var skipped = 0;
      while (position >= 0 && isPdfSpace(bytes[position])) {
        position--;
        skipped++;
      }
      return skipped;
    }

    int skipDigits() {
      var skipped = 0;
      while (position >= 0 &&
          bytes[position] >= 0x30 &&
          bytes[position] <= 0x39) {
        position--;
        skipped++;
      }
      return skipped;
    }

    if (skipSpace() == 0) return null;
    if (skipDigits() == 0) return null;
    if (skipSpace() == 0) return null;
    if (skipDigits() == 0) return null;
    final start = position + 1;
    if (position >= 0 && !_endsToken(bytes[position])) return null;
    return start;
  }

  static PdfDict? _repairTrailer(Uint8List bytes, PdfFile file) {
    PdfDict? best;
    final word = 'trailer'.codeUnits;
    for (var at = bytes.length - word.length; at >= 0; at--) {
      var match = true;
      for (var i = 0; i < word.length; i++) {
        if (bytes[at + i] != word[i]) {
          match = false;
          break;
        }
      }
      if (!match) continue;
      final dict = PdfLexer(bytes, at + word.length).readObject();
      if (dict is PdfDict && dict['Root'] != null) {
        best = dict;
        break;
      }
    }
    if (best != null && file.resolve(best['Root']) is PdfDict) return best;
    PdfRef? catalog;
    final numbers = file._entries.keys.toList()..sort();
    for (final number in numbers.reversed) {
      final value = file.object(number);
      final dict = switch (value) {
        PdfStream(:final dict) => dict,
        final PdfDict dict => dict,
        _ => null,
      };
      if (dict == null) continue;
      if (dict.name('Type') == 'XRef' && dict['Root'] != null) {
        if (file.resolve(dict['Root']) is PdfDict) return dict;
      }
      if (catalog == null && dict.name('Type') == 'Catalog') {
        catalog = PdfRef(number, 0);
      }
    }
    if (catalog == null) return null;
    return PdfDict(<String, PdfObject>{'Root': catalog});
  }
}

/// [data] inflated (zlib, else raw deflate), or null when it is damaged
/// or would pass [pdfMaxInflatedBytes].
Uint8List? inflate(Uint8List data) {
  try {
    return const ZLibDecoder().decodeBytes(
      data,
      maxOutputSize: pdfMaxInflatedBytes,
    );
  } on Object {
    try {
      return const ZLibDecoder().decodeBytes(
        data,
        raw: true,
        maxOutputSize: pdfMaxInflatedBytes,
      );
    } on Object {
      return null;
    }
  }
}

/// [data] deflated with zlib at the best compression.
Uint8List deflate(Uint8List data) =>
    const ZLibEncoder().encodeBytes(data, level: 9);

/// [data] with PNG row predictors undone (§7.4.4.4): rows of [rowBytes]
/// bytes each preceded by a filter-type byte, [pixelBytes] bytes a pixel.
/// Null when a row names no known filter type.
Uint8List? pngUnpredict(Uint8List data, int rowBytes, int pixelBytes) {
  final rows = data.length ~/ (rowBytes + 1);
  final out = Uint8List(rows * rowBytes);
  for (var row = 0; row < rows; row++) {
    final type = data[row * (rowBytes + 1)];
    final source = row * (rowBytes + 1) + 1;
    final target = row * rowBytes;
    final above = target - rowBytes;
    for (var i = 0; i < rowBytes; i++) {
      final raw = data[source + i];
      final left = i >= pixelBytes ? out[target + i - pixelBytes] : 0;
      final up = row > 0 ? out[above + i] : 0;
      final upLeft = row > 0 && i >= pixelBytes
          ? out[above + i - pixelBytes]
          : 0;
      final predicted = switch (type) {
        0 => 0,
        1 => left,
        2 => up,
        3 => (left + up) >> 1,
        4 => _paeth(left, up, upLeft),
        _ => -1,
      };
      if (predicted < 0) return null;
      out[target + i] = (raw + predicted) & 0xFF;
    }
  }
  return out;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}
