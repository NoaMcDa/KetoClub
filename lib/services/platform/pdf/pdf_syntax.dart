/// PDF objects (ISO 32000-1 §7.3): the model the scan path's PDF shrinker
/// reads a file into and writes a smaller one from (architecture.md D35).
///
/// Pure Dart with no I/O, so it builds for the web and runs the same on
/// every platform. Every value keeps its bytes exactly — a real number its
/// text, a string its bytes — so an object written back is the object that
/// was read, encrypted strings included.
library;

import 'dart:convert';
import 'dart:typed_data';

/// A PDF object.
sealed class PdfObject {
  const new();
}

/// `null`.
final class PdfNull extends PdfObject {
  const new _();

  /// The one null.
  static const PdfNull instance = PdfNull._();
}

/// `true` or `false`.
final class PdfBool extends PdfObject {
  /// Creates a boolean holding [value].
  const new({required this.value});

  /// The boolean.
  final bool value;
}

/// An integer.
final class PdfInt extends PdfObject {
  /// Creates an integer holding [value].
  const new(this.value);

  /// The integer.
  final int value;
}

/// A real number, kept as the text it was written as so that writing it
/// back changes nothing.
final class PdfReal extends PdfObject {
  /// Creates a real written as [text].
  const new(this.text);

  /// The number as written, such as `841.89` or `-.5`.
  final String text;

  /// The number's value; 0 when [text] is malformed.
  double get value => double.tryParse(text) ?? double.tryParse('0$text') ?? 0;
}

/// A string: its bytes, which may be encrypted or binary.
final class PdfString extends PdfObject {
  /// Creates a string of [bytes], written in hexadecimal when [hex].
  const new(this.bytes, {this.hex = false});

  /// The string's bytes.
  final Uint8List bytes;

  /// Whether it was written as `<…>` rather than `(…)`.
  final bool hex;
}

/// A name, without its leading `/` and with `#xx` escapes decoded.
final class PdfName extends PdfObject {
  /// Creates the name [name].
  const new(this.name);

  /// The name's characters, one per byte.
  final String name;
}

/// An array.
final class PdfArray extends PdfObject {
  /// Creates an array of [items].
  const new(this.items);

  /// The array's items, in order.
  final List<PdfObject> items;
}

/// A dictionary.
final class PdfDict extends PdfObject {
  /// Creates a dictionary of [entries], keyed by name without `/`.
  const new(this.entries);

  /// The entries in the order they were read.
  final Map<String, PdfObject> entries;

  /// The value under [key], or null.
  PdfObject? operator [](String key) => entries[key];

  /// The name under [key], or null when the value is not a name.
  String? name(String key) => switch (entries[key]) {
    PdfName(:final name) => name,
    _ => null,
  };
}

/// A reference to indirect object [number], generation [generation].
final class PdfRef extends PdfObject {
  /// Creates a reference to object [number] of [generation].
  const new(this.number, this.generation);

  /// The object number.
  final int number;

  /// The generation number.
  final int generation;
}

/// A stream: its dictionary and its data exactly as stored (still
/// encoded by its filters, and encrypted when the file is).
final class PdfStream extends PdfObject {
  /// Creates a stream of [dict] and encoded [data].
  const new(this.dict, this.data);

  /// The stream's dictionary.
  final PdfDict dict;

  /// The encoded data between `stream` and `endstream`.
  final Uint8List data;
}

/// A keyword that is not an object: an operator in a content stream, or
/// `obj`, `endobj`, `stream`, `R`, `xref`, `trailer` in a file.
final class PdfKeyword extends PdfObject {
  /// Creates the keyword [word].
  const new(this.word);

  /// The keyword.
  final String word;
}

/// Whether [byte] is PDF white space (§7.2.2).
bool isPdfSpace(int byte) =>
    byte == 0x20 ||
    byte == 0x0A ||
    byte == 0x0D ||
    byte == 0x09 ||
    byte == 0x0C ||
    byte == 0x00;

/// Whether [byte] is a PDF delimiter (§7.2.2).
bool isPdfDelimiter(int byte) =>
    byte == 0x28 || // (
    byte == 0x29 || // )
    byte == 0x3C || // <
    byte == 0x3E || // >
    byte == 0x5B || // [
    byte == 0x5D || // ]
    byte == 0x7B || // {
    byte == 0x7D || // }
    byte == 0x2F || // /
    byte == 0x25; // %

/// Whether [byte] ends a token: white space, a delimiter, or past the end.
bool _ends(int byte) => isPdfSpace(byte) || isPdfDelimiter(byte);

/// Reads PDF objects from [bytes], starting at [position].
///
/// Tolerant: malformed input yields what can be read (a number cut short,
/// a string with no closing parenthesis ends at the end of the input), and
/// [readObject] answers null only at the end. Never throws a parse error;
/// a [RangeError] cannot escape, because every read checks the length.
final class PdfLexer {
  /// Creates a lexer over [bytes] at [position].
  new(this.bytes, [this.position = 0]);

  /// The input.
  final Uint8List bytes;

  /// The offset of the next byte to read.
  int position;

  /// How deep arrays and dictionaries may nest before the rest of one is
  /// read as null: no menu needs more, and a hostile file cannot recurse
  /// the parser into a stack overflow.
  static const int maxDepth = 64;

  int _byte(int at) => at < bytes.length ? bytes[at] : -1;

  /// Skips white space and comments.
  void skipSpace() {
    while (position < bytes.length) {
      final byte = bytes[position];
      if (isPdfSpace(byte)) {
        position++;
      } else if (byte == 0x25) {
        while (position < bytes.length &&
            bytes[position] != 0x0A &&
            bytes[position] != 0x0D) {
          position++;
        }
      } else {
        return;
      }
    }
  }

  /// Whether the input at [at] spells [word] followed by a token end.
  bool startsWithWord(int at, String word) {
    if (at + word.length > bytes.length) return false;
    for (var i = 0; i < word.length; i++) {
      if (bytes[at + i] != word.codeUnitAt(i)) return false;
    }
    return _ends(_byte(at + word.length));
  }

  /// The next object, a [PdfKeyword] for a bare word (an operator, `obj`,
  /// `R`, `]`, `>>`), or null at the end of the input. Integers followed
  /// by another integer and `R` read as a [PdfRef].
  PdfObject? readObject([int depth = 0]) {
    skipSpace();
    if (position >= bytes.length) return null;
    final byte = bytes[position];
    switch (byte) {
      case 0x2F: // /
        return _readName();
      case 0x28: // (
        return _readLiteralString();
      case 0x3C: // <
        if (_byte(position + 1) == 0x3C) {
          position += 2;
          return _readDict(depth);
        }
        return _readHexString();
      case 0x3E: // >
        if (_byte(position + 1) == 0x3E) {
          position += 2;
          return const PdfKeyword('>>');
        }
        position++;
        return const PdfKeyword('>');
      case 0x5B: // [
        position++;
        return _readArray(depth);
      case 0x5D: // ]
        position++;
        return const PdfKeyword(']');
      case 0x7B || 0x7D: // { }
        position++;
        return PdfKeyword(String.fromCharCode(byte));
      case 0x29: // ) with no opening: skip it.
        position++;
        return const PdfKeyword(')');
    }
    if (byte == 0x2B || byte == 0x2D || byte == 0x2E || _isDigit(byte)) {
      return _readNumberOrRef();
    }
    return _readKeyword();
  }

  static bool _isDigit(int byte) => byte >= 0x30 && byte <= 0x39;

  PdfObject _readKeyword() {
    final start = position;
    while (position < bytes.length && !_ends(bytes[position])) {
      position++;
    }
    if (position == start) {
      // A byte that starts no token (never a delimiter, never space).
      position++;
    }
    final word = String.fromCharCodes(bytes, start, position);
    return switch (word) {
      'true' => const PdfBool(value: true),
      'false' => const PdfBool(value: false),
      'null' => PdfNull.instance,
      _ => PdfKeyword(word),
    };
  }

  PdfObject _readNumber() {
    final start = position;
    var real = false;
    while (position < bytes.length) {
      final byte = bytes[position];
      if (_isDigit(byte) ||
          ((byte == 0x2B || byte == 0x2D) && position == start)) {
        position++;
      } else if (byte == 0x2E) {
        real = true;
        position++;
      } else {
        break;
      }
    }
    final text = String.fromCharCodes(bytes, start, position);
    if (!real) {
      final value = int.tryParse(text);
      if (value != null) return PdfInt(value);
    }
    return PdfReal(text);
  }

  PdfObject _readNumberOrRef() {
    final first = _readNumber();
    if (first is! PdfInt || first.value < 0) return first;
    final mark = position;
    skipSpace();
    if (position < bytes.length && _isDigit(bytes[position])) {
      final second = _readNumber();
      if (second is PdfInt) {
        skipSpace();
        if (position < bytes.length &&
            bytes[position] == 0x52 && // R
            _ends(_byte(position + 1))) {
          position++;
          return PdfRef(first.value, second.value);
        }
      }
    }
    position = mark;
    return first;
  }

  PdfName _readName() {
    position++;
    final codes = <int>[];
    while (position < bytes.length && !_ends(bytes[position])) {
      final byte = bytes[position];
      if (byte == 0x23 && position + 2 < bytes.length) {
        final high = _hexValue(bytes[position + 1]);
        final low = _hexValue(bytes[position + 2]);
        if (high >= 0 && low >= 0) {
          codes.add(high * 16 + low);
          position += 3;
          continue;
        }
      }
      codes.add(byte);
      position++;
    }
    return PdfName(String.fromCharCodes(codes));
  }

  static int _hexValue(int byte) {
    if (byte >= 0x30 && byte <= 0x39) return byte - 0x30;
    if (byte >= 0x41 && byte <= 0x46) return byte - 0x41 + 10;
    if (byte >= 0x61 && byte <= 0x66) return byte - 0x61 + 10;
    return -1;
  }

  PdfString _readLiteralString() {
    position++;
    final out = BytesBuilder(copy: false);
    final run = <int>[];
    var depth = 1;
    while (position < bytes.length) {
      final byte = bytes[position++];
      if (byte == 0x5C) {
        // A backslash escape (§7.3.4.2).
        if (position >= bytes.length) break;
        final next = bytes[position++];
        switch (next) {
          case 0x6E:
            run.add(0x0A);
          case 0x72:
            run.add(0x0D);
          case 0x74:
            run.add(0x09);
          case 0x62:
            run.add(0x08);
          case 0x66:
            run.add(0x0C);
          case 0x0D:
            // A line continuation: the end of line is dropped.
            if (_byte(position) == 0x0A) position++;
          case 0x0A:
            break;
          default:
            if (next >= 0x30 && next <= 0x37) {
              var value = next - 0x30;
              for (var i = 0; i < 2; i++) {
                final digit = _byte(position);
                if (digit < 0x30 || digit > 0x37) break;
                value = value * 8 + digit - 0x30;
                position++;
              }
              run.add(value & 0xFF);
            } else {
              run.add(next);
            }
        }
        continue;
      }
      if (byte == 0x28) depth++;
      if (byte == 0x29) {
        depth--;
        if (depth == 0) break;
      }
      run.add(byte);
    }
    out.add(run);
    return PdfString(out.takeBytes());
  }

  PdfString _readHexString() {
    position++;
    final out = <int>[];
    var high = -1;
    while (position < bytes.length) {
      final byte = bytes[position++];
      if (byte == 0x3E) break;
      final value = _hexValue(byte);
      if (value < 0) continue;
      if (high < 0) {
        high = value;
      } else {
        out.add(high * 16 + value);
        high = -1;
      }
    }
    if (high >= 0) out.add(high * 16);
    return PdfString(Uint8List.fromList(out), hex: true);
  }

  PdfObject _readArray(int depth) {
    final items = <PdfObject>[];
    while (true) {
      final item = readObject(depth + 1);
      if (item == null) break;
      if (item is PdfKeyword) {
        if (item.word == ']') break;
        // A stray keyword inside an array is not an object; skip it.
        continue;
      }
      if (depth >= maxDepth) continue;
      items.add(item);
    }
    return depth >= maxDepth ? PdfNull.instance : PdfArray(items);
  }

  PdfObject _readDict(int depth) {
    final entries = <String, PdfObject>{};
    while (true) {
      final key = readObject(depth + 1);
      if (key == null) break;
      if (key is PdfKeyword) {
        if (key.word == '>>') break;
        continue;
      }
      if (key is! PdfName) continue;
      final mark = position;
      final value = readObject(depth + 1);
      if (value == null) break;
      if (value is PdfKeyword) {
        if (value.word == '>>') {
          entries[key.name] = PdfNull.instance;
          break;
        }
        // A key with no value before the next key: read it as null.
        position = mark;
        skipSpace();
        if (_byte(position) == 0x2F) {
          entries[key.name] = PdfNull.instance;
        }
        continue;
      }
      entries[key.name] = value;
    }
    return depth >= maxDepth ? PdfNull.instance : PdfDict(entries);
  }
}

/// Writes PDF objects as bytes.
final class PdfWriter {
  /// The bytes written so far.
  final BytesBuilder out = BytesBuilder(copy: false);

  /// How many bytes have been written.
  int get length => out.length;

  /// Writes [text], one byte per character.
  void ascii(String text) => out.add(latin1.encode(text));

  /// Writes [bytes] as they are.
  void raw(List<int> bytes) => out.add(bytes);

  /// Writes [object] in its compact form; [ref] maps a reference to the
  /// object written in its place (a reference, or [PdfNull.instance] for
  /// an object that is not written).
  void object(PdfObject object, PdfObject Function(PdfRef ref) ref) {
    switch (object) {
      case PdfNull():
        ascii('null');
      case PdfBool(:final value):
        ascii(value ? 'true' : 'false');
      case PdfInt(:final value):
        ascii('$value');
      case PdfReal(:final text):
        ascii(text.isEmpty ? '0' : text);
      case PdfString(:final bytes, :final hex):
        hex ? _hexString(bytes) : _literalString(bytes);
      case PdfName(:final name):
        _name(name);
      case PdfArray(:final items):
        ascii('[');
        for (var i = 0; i < items.length; i++) {
          if (i > 0) ascii(' ');
          this.object(items[i], ref);
        }
        ascii(']');
      case PdfDict():
        _dict(object, ref);
      case final PdfRef reference:
        final target = ref(reference);
        if (target is PdfRef) {
          ascii('${target.number} ${target.generation} R');
        } else {
          this.object(target, ref);
        }
      case PdfStream(:final dict, :final data):
        final entries = Map<String, PdfObject>.of(dict.entries)
          ..['Length'] = PdfInt(data.length);
        _dict(PdfDict(entries), ref);
        ascii('\nstream\n');
        raw(data);
        ascii('\nendstream');
      case PdfKeyword(:final word):
        ascii(word);
    }
  }

  void _dict(PdfDict dict, PdfObject Function(PdfRef ref) ref) {
    ascii('<<');
    for (final MapEntry(:key, :value) in dict.entries.entries) {
      _name(key);
      ascii(' ');
      object(value, ref);
    }
    ascii('>>');
  }

  void _name(String name) {
    final codes = <int>[0x2F];
    for (final code in name.codeUnits) {
      final byte = code & 0xFF;
      if (byte < 0x21 || byte > 0x7E || byte == 0x23 || _ends(byte)) {
        codes
          ..add(0x23)
          ..addAll(latin1.encode(byte.toRadixString(16).padLeft(2, '0')));
      } else {
        codes.add(byte);
      }
    }
    raw(codes);
  }

  void _hexString(Uint8List bytes) {
    final buffer = StringBuffer('<');
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    buffer.write('>');
    ascii(buffer.toString());
  }

  void _literalString(Uint8List bytes) {
    final codes = <int>[0x28];
    for (final byte in bytes) {
      switch (byte) {
        case 0x28 || 0x29 || 0x5C:
          codes
            ..add(0x5C)
            ..add(byte);
        case 0x0D:
          codes
            ..add(0x5C)
            ..add(0x72);
        default:
          codes.add(byte);
      }
    }
    codes.add(0x29);
    raw(codes);
  }
}
