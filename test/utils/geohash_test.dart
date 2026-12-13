import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/utils/geohash.dart';

void main() {
  group('geohashEncode (D48)', () {
    // Reference values from the standard bisection encoder.
    const cases = <(double, double, int, String)>[
      // Wikipedia's examples.
      (57.64911, 10.40744, 11, 'u4pruydqqvj'),
      (42.6, -5.6, 5, 'ezs42'),
      // The tiles contract's example cell, and its cluster cell.
      (32.08, 34.78, 5, 'sv8wr'),
      (32.08, 34.78, 4, 'sv8w'),
      (32.0853, 34.7818, 11, 'sv8wx2zq6tm'),
      (31.25, 34.79, 5, 'sv89z'),
      (32.8, 35, 5, 'svbfs'),
      (-33.8688, 151.2093, 5, 'r3gx2'),
      (40.7128, -74.006, 5, 'dr5re'),
      (0, 0, 5, 's0000'),
      (-90, -180, 5, '00000'),
      (90, 180, 5, 'zzzzz'),
    ];
    for (final (lat, lng, precision, expected) in cases) {
      test('($lat, $lng) at $precision is $expected', () {
        // Act and assert
        expect(geohashEncode(lat, lng, precision), expected);
      });
    }

    test('clamps a point off the world to its edge', () {
      // Act and assert
      expect(geohashEncode(95, 200, 5), 'zzzzz');
      expect(geohashEncode(-95, -200, 4), '0000');
    });

    test('refuses a precision out of range', () {
      // Act and assert
      expect(() => geohashEncode(0, 0, 0), throwsRangeError);
      expect(() => geohashEncode(0, 0, 13), throwsRangeError);
    });

    test('a shorter hash is a prefix of a longer one', () {
      // Act and assert
      expect(
        geohashEncode(32.0853, 34.7818, 11).substring(0, 5),
        geohashEncode(32.0853, 34.7818, 5),
      );
    });
  });

  group('grid sizes', () {
    test('a 5-character cell is 4096 by 8192 cells of 0.0439 degrees', () {
      // Act and assert
      expect(geohashColumns(5), 8192);
      expect(geohashRows(5), 4096);
      expect(geohashCellWidth(5), closeTo(0.0439453, 1e-6));
      expect(geohashCellHeight(5), closeTo(0.0439453, 1e-6));
    });

    test('a 4-character cell is twice as wide as tall', () {
      // Act and assert
      expect(geohashCellWidth(4), 0.3515625);
      expect(geohashCellHeight(4), 0.17578125);
    });
  });

  group('isGeohash', () {
    test('accepts the alphabet in lower case only', () {
      // Act and assert
      expect(isGeohash('sv8wr'), isTrue);
      expect(
        isGeohash('0123456789bcdefghjkmnpqrstuvwxyz'.substring(0, 12)),
        isTrue,
      );
      expect(isGeohash(''), isFalse);
      expect(isGeohash('SV8WR'), isFalse);
      expect(isGeohash('sv8wa'), isFalse);
      expect(isGeohash('sv8wi'), isFalse);
      expect(isGeohash('sv8w/'), isFalse);
      expect(isGeohash('sv8wrsv8wrsv8'), isFalse);
    });
  });

  group('geohashBounds', () {
    test('holds the point the cell was encoded from', () {
      // Act
      final bounds = geohashBounds('sv8wr')!;

      // Assert
      expect(bounds.south, lessThanOrEqualTo(32.08));
      expect(bounds.north, greaterThan(32.08));
      expect(bounds.west, lessThanOrEqualTo(34.78));
      expect(bounds.east, greaterThan(34.78));
      expect(bounds.east - bounds.west, closeTo(geohashCellWidth(5), 1e-12));
      expect(bounds.north - bounds.south, closeTo(geohashCellHeight(5), 1e-12));
    });

    test('of the first cell starts at the south-west corner', () {
      // Act
      final bounds = geohashBounds('0')!;

      // Assert
      expect(bounds, (south: -90.0, west: -180.0, north: -45.0, east: -135.0));
    });

    test('is null for something that is not a geohash', () {
      // Act and assert
      expect(geohashBounds('nope!'), isNull);
    });

    test('round-trips: a cell centre encodes to the cell', () {
      for (final cell in ['sv8wr', 'sv8w', 'ezs42', 'u4pruydqqvj', 'z']) {
        // Arrange
        final b = geohashBounds(cell)!;

        // Act
        final again = geohashEncode(
          (b.south + b.north) / 2,
          (b.west + b.east) / 2,
          cell.length,
        );

        // Assert
        expect(again, cell);
      }
    });
  });

  group('geohashNeighbours', () {
    test('gives the eight cells round one, north first, clockwise', () {
      // The standard neighbours of ezs42.
      // Act and assert
      expect(geohashNeighbours('ezs42'), [
        'ezs48',
        'ezs49',
        'ezs43',
        'ezs41',
        'ezs40',
        'ezefp',
        'ezefr',
        'ezefx',
      ]);
    });

    test('wraps round the antimeridian', () {
      // Act
      final neighbours = geohashNeighbours(geohashEncode(0, 179.99, 5));

      // Assert: east of the last column is the first.
      expect(neighbours[2], geohashEncode(0.01, -179.99, 5));
    });

    test('stops at a pole', () {
      // Act and assert
      expect(geohashNeighbours('zzzzz'), hasLength(5));
      expect(geohashNeighbours('00000'), hasLength(5));
    });

    test('is empty for something that is not a geohash', () {
      // Act and assert
      expect(geohashNeighbours(''), isEmpty);
    });
  });

  group('geohashCover', () {
    test('a box inside one cell is that cell', () {
      // Act
      final cover = geohashCover(
        south: 32.071,
        west: 34.781,
        north: 32.072,
        east: 34.782,
        precision: 5,
        maxCells: 12,
      );

      // Assert
      expect(cover, const GeohashCover(['sv8wr'], truncated: false));
    });

    test('touches every cell under the box, centre first', () {
      // Arrange: a box over the middle of sv8wr reaching into its
      // neighbours on all four sides.
      final b = geohashBounds('sv8wr')!;
      final pad = geohashCellWidth(5) / 4;

      // Act
      final cover = geohashCover(
        south: b.south - pad,
        west: b.west - pad,
        north: b.north + pad,
        east: b.east + pad,
        precision: 5,
        maxCells: 12,
      );

      // Assert
      expect(cover.truncated, isFalse);
      expect(cover.cells.first, 'sv8wr');
      expect(cover.cells.toSet(), {'sv8wr', ...geohashNeighbours('sv8wr')});
    });

    test('keeps the nearest cells, and says so, when there are more', () {
      // Act: all of Israel at 4 characters.
      final cover = geohashCover(
        south: 29.4,
        west: 34.2,
        north: 33.4,
        east: 35.9,
        precision: 4,
        maxCells: 12,
      );

      // Assert
      expect(cover.truncated, isTrue);
      expect(cover.cells, hasLength(12));
      expect(cover.cells.first, geohashEncode(31.4, 35.05, 4));
      expect(cover.cells.toSet(), hasLength(12));
    });

    test('the whole world costs no more than a dozen cells', () {
      // Act
      final cover = geohashCover(
        south: -90,
        west: -180,
        north: 90,
        east: 180,
        precision: 5,
        maxCells: 12,
      );

      // Assert
      expect(cover.cells, hasLength(12));
      expect(cover.truncated, isTrue);
    });

    test('reads crossed edges swapped', () {
      // Act
      final straight = geohashCover(
        south: 32,
        west: 34.7,
        north: 32.1,
        east: 34.8,
        precision: 4,
        maxCells: 12,
      );
      final crossed = geohashCover(
        south: 32.1,
        west: 34.8,
        north: 32,
        east: 34.7,
        precision: 4,
        maxCells: 12,
      );

      // Assert
      expect(crossed, straight);
    });

    test('refuses no cells at all', () {
      // Act and assert
      expect(
        () => geohashCover(
          south: 0,
          west: 0,
          north: 1,
          east: 1,
          precision: 5,
          maxCells: 0,
        ),
        throwsRangeError,
      );
    });

    test('compares by its cells and truncation', () {
      // Arrange
      const a = GeohashCover(['sv8w'], truncated: false);
      const b = GeohashCover(['sv8w'], truncated: false);
      const c = GeohashCover(['sv8w'], truncated: true);

      // Act and assert
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a.toString(), contains('sv8w'));
    });
  });
}
