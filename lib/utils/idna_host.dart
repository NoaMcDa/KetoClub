/// A host name with letters outside ASCII (`קפה.co.il`) in the two forms
/// it has: the ASCII one a request is sent to (`xn--8db5ai.co.il`, RFC 3492
/// Punycode per label, "IDNA") and the Unicode one a person reads.
///
/// Dart's `Uri.parse` percent-encodes such a host
/// (`%D7%A7%D7%A4%D7%94.co.il`), which is not a valid host at all (R5 T8).
/// The backend's twin is `_ascii_host` in `backend/app/website/ref.py`;
/// change both together. Pure and never throws.
library;

const int _base = 36;
const int _tMin = 1;
const int _tMax = 26;
const int _skew = 38;
const int _damp = 700;
const int _initialBias = 72;
const int _initialN = 128;
const String _acePrefix = 'xn--';

/// The characters an ASCII label may hold once decoded.
final RegExp _asciiHostChar = RegExp(r'^[a-z0-9._-]$');

/// A `%` not followed by two hex digits, which `Uri.decodeComponent`
/// refuses with an error rather than an exception.
final RegExp _badEscape = RegExp('%(?![0-9A-Fa-f]{2})');

/// [host], as `Uri.host` gives it (lower-cased ASCII, any other letter
/// percent-encoded), in its ASCII form: each label holding a non-ASCII
/// letter becomes `xn--` and its Punycode, lower-cased first. A host
/// with no `%` is returned as it is. Null when the escapes are not UTF-8
/// or decode to an ASCII character a host name cannot hold (`/`, `%`, a
/// space).
String? asciiHost(String host) {
  if (!host.contains('%')) return host;
  if (_badEscape.hasMatch(host)) return null;
  final String decoded;
  try {
    decoded = Uri.decodeComponent(host).toLowerCase();
  } on FormatException {
    return null;
  }
  final labels = <String>[];
  for (final label in decoded.split('.')) {
    var ascii = true;
    for (final rune in label.runes) {
      if (rune < 0x80) {
        if (!_asciiHostChar.hasMatch(String.fromCharCode(rune))) return null;
      } else {
        ascii = false;
      }
    }
    labels.add(ascii ? label : '$_acePrefix${_encode(label.runes.toList())}');
  }
  return labels.join('.');
}

/// [host] for a person to read: each `xn--` label decoded back to its
/// letters (`xn--8db5ai.co.il` is `קפה.co.il`). A label that does not
/// decode is kept as it is.
String unicodeHost(String host) => host
    .split('.')
    .map((label) {
      if (!label.toLowerCase().startsWith(_acePrefix)) return label;
      final decoded = _decode(label.substring(_acePrefix.length));
      return decoded == null ? label : String.fromCharCodes(decoded);
    })
    .join('.');

int _adapt(int delta, int numPoints, {required bool firstTime}) {
  var d = firstTime ? delta ~/ _damp : delta ~/ 2;
  d += d ~/ numPoints;
  var k = 0;
  while (d > ((_base - _tMin) * _tMax) ~/ 2) {
    d ~/= _base - _tMin;
    k += _base;
  }
  return k + ((_base - _tMin + 1) * d) ~/ (d + _skew);
}

String _digit(int d) => String.fromCharCode(d < 26 ? 0x61 + d : 0x16 + d);

int _threshold(int k, int bias) {
  if (k <= bias) return _tMin;
  if (k >= bias + _tMax) return _tMax;
  return k - bias;
}

/// RFC 3492 §6.3, for [input] code points.
String _encode(List<int> input) {
  final out = StringBuffer();
  for (final c in input) {
    if (c < 0x80) out.writeCharCode(c);
  }
  final basic = out.length;
  var handled = basic;
  if (basic > 0) out.write('-');
  var n = _initialN;
  var delta = 0;
  var bias = _initialBias;
  while (handled < input.length) {
    var m = 0x10FFFF + 1;
    for (final c in input) {
      if (c >= n && c < m) m = c;
    }
    delta += (m - n) * (handled + 1);
    n = m;
    for (final c in input) {
      if (c < n) delta++;
      if (c == n) {
        var q = delta;
        for (var k = _base; ; k += _base) {
          final t = _threshold(k, bias);
          if (q < t) break;
          out.write(_digit(t + (q - t) % (_base - t)));
          q = (q - t) ~/ (_base - t);
        }
        out.write(_digit(q));
        bias = _adapt(delta, handled + 1, firstTime: handled == basic);
        delta = 0;
        handled++;
      }
    }
    delta++;
    n++;
  }
  return out.toString();
}

int? _digitValue(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x16;
  if (c >= 0x41 && c <= 0x5A) return c - 0x41;
  if (c >= 0x61 && c <= 0x7A) return c - 0x61;
  return null;
}

/// RFC 3492 §6.2: the code points [input] encodes, or null when it is not
/// valid Punycode.
List<int>? _decode(String input) {
  final cut = input.lastIndexOf('-');
  final output = <int>[];
  for (final c in (cut < 0 ? '' : input.substring(0, cut)).codeUnits) {
    if (c >= 0x80) return null;
    output.add(c);
  }
  var n = _initialN;
  var i = 0;
  var bias = _initialBias;
  var index = cut < 0 ? 0 : cut + 1;
  final units = input.codeUnits;
  while (index < units.length) {
    final oldI = i;
    var w = 1;
    for (var k = _base; ; k += _base) {
      if (index >= units.length) return null;
      final digit = _digitValue(units[index++]);
      if (digit == null) return null;
      i += digit * w;
      final t = _threshold(k, bias);
      if (digit < t) break;
      w *= _base - t;
      if (i > 0x10FFFF * (output.length + 1)) return null;
    }
    bias = _adapt(i - oldI, output.length + 1, firstTime: oldI == 0);
    n += i ~/ (output.length + 1);
    i %= output.length + 1;
    if (n > 0x10FFFF || (n >= 0xD800 && n <= 0xDFFF)) return null;
    output.insert(i, n);
    i++;
  }
  return output.isEmpty ? null : output;
}
