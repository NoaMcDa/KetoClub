import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/direction_isolate.dart';

void main() {
  group('directionIsolated (issue #638)', () {
    test('wraps the text in a first-strong isolate and its pop', () {
      // Act
      final isolated = directionIsolated('Haifa');

      // Assert
      expect(isolated.codeUnits.first, 0x2068);
      expect(isolated.codeUnits.last, 0x2069);
      expect(isolated.substring(1, isolated.length - 1), 'Haifa');
    });

    test('the two marks are the Unicode isolates, one code unit each', () {
      expect(firstStrongIsolate.codeUnits, <int>[0x2068]);
      expect(popDirectionalIsolate.codeUnits, <int>[0x2069]);
    });
  });
}
