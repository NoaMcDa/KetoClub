import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/idna_host.dart';

void main() {
  group('asciiHost (R5 T8)', () {
    // Expected values are Python's `str.encode("idna")` for the same names.
    const cases = <String, String>{
      'קפה.co.il': 'xn--8db5ai.co.il',
      'café.example': 'xn--caf-dma.example',
      'www.mañana.example': 'www.xn--maana-pta.example',
      'bücher.example': 'xn--bcher-kva.example',
      'קפה-נואר.co.il': 'xn----0hckf8cvauo.co.il',
      'ü.example': 'xn--tda.example',
    };
    for (final MapEntry(key: unicode, value: ascii) in cases.entries) {
      test('$unicode is sent as $ascii and shown as it was typed', () {
        final host = Uri.parse('https://$unicode/').host;
        expect(host, contains('%'), reason: 'Uri percent-encodes it');
        expect(asciiHost(host), ascii);
        expect(unicodeHost(ascii), unicode);
      });
    }

    test('an ASCII host is returned as it is', () {
      expect(asciiHost('cafe.co.il'), 'cafe.co.il');
      expect(unicodeHost('cafe.co.il'), 'cafe.co.il');
    });

    test('upper-case letters are lower-cased before encoding', () {
      expect(
        asciiHost(Uri.parse('https://CAFÉ.example/').host),
        'xn--caf-dma.example',
      );
    });

    test('escapes that are not UTF-8 or name no host character are '
        'refused', () {
      expect(asciiHost('%ff.example'), isNull);
      expect(asciiHost('a%2fb.example'), isNull);
      expect(asciiHost('a%20b.example'), isNull);
      expect(asciiHost('%zz.example'), isNull);
    });

    test('a label that is not valid Punycode is shown as it is', () {
      expect(unicodeHost('xn--.example'), 'xn--.example');
      expect(unicodeHost('xn--!!.example'), 'xn--!!.example');
      expect(unicodeHost('xn--8db5א.example'), 'xn--8db5א.example');
      expect(unicodeHost('xn--zzzzzzzzzzzzzz.example'), isNotEmpty);
    });
  });
}
