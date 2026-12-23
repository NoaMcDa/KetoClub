/// Geohash, pure (architecture.md D48): the cell names the backend's map
/// tiles are addressed by (its tiles route at five characters, its clusters
/// route at four).
///
/// A geohash of precision `p` is `5p` bits, longitude and latitude
/// interleaved, longitude first, written in [geohashAlphabet]. So a cell
/// is a grid square: [geohashColumns] across the world's longitudes and
/// [geohashRows] up its latitudes. Everything here works on that grid's
/// column and row numbers, so a cell's name and its neighbours come from
/// whole numbers, never from repeated halving of a double.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// The 32 characters a geohash is written in: the digits and the lower
/// case letters less `a`, `i`, `l` and `o`.
const String geohashAlphabet = '0123456789bcdefghjkmnpqrstuvwxyz';

/// The longest precision this file accepts: twelve characters, under a
/// few centimetres, and 60 bits, which a Dart `int` holds on every
/// platform the app builds for (the web's 53-bit integers included: each
/// axis is at most 30 bits).
const int geohashMaxPrecision = 12;

/// The longitude bits of a geohash of [precision]: the first bit and every
/// second one after it, so one more than the latitude's when `5p` is odd.
int _lngBits(int precision) => (5 * precision + 1) ~/ 2;

/// The latitude bits of a geohash of [precision].
int _latBits(int precision) => (5 * precision) ~/ 2;

/// How many cells of [precision] lie across the world's longitudes.
int geohashColumns(int precision) => 1 << _lngBits(_checked(precision));

/// How many cells of [precision] lie up the world's latitudes.
int geohashRows(int precision) => 1 << _latBits(_checked(precision));

/// The width of a cell of [precision], in degrees of longitude.
double geohashCellWidth(int precision) => 360 / geohashColumns(precision);

/// The height of a cell of [precision], in degrees of latitude.
double geohashCellHeight(int precision) => 180 / geohashRows(precision);

int _checked(int precision) {
  if (precision < 1 || precision > geohashMaxPrecision) {
    throw RangeError.range(precision, 1, geohashMaxPrecision, 'precision');
  }
  return precision;
}

/// The column of the cell of [precision] holding [longitude], clamped to
/// the world: 180° falls in the last column, as a geohash encoder puts it.
int _column(double longitude, int precision) {
  final columns = geohashColumns(precision);
  final index = ((longitude.clamp(-180.0, 180.0) + 180) / 360 * columns)
      .floor();
  return index.clamp(0, columns - 1);
}

/// The row of the cell of [precision] holding [latitude], clamped.
int _row(double latitude, int precision) {
  final rows = geohashRows(precision);
  final index = ((latitude.clamp(-90.0, 90.0) + 90) / 180 * rows).floor();
  return index.clamp(0, rows - 1);
}

/// The geohash of the cell at [column] and [row] of the [precision] grid:
/// the two numbers' bits interleaved, longitude first.
String _name(int column, int row, int precision) {
  var lngBit = _lngBits(precision) - 1;
  var latBit = _latBits(precision) - 1;
  final out = StringBuffer();
  var value = 0;
  for (var bit = 0; bit < 5 * precision; bit++) {
    final int next;
    if (bit.isEven) {
      next = (column >> lngBit) & 1;
      lngBit--;
    } else {
      next = (row >> latBit) & 1;
      latBit--;
    }
    value = (value << 1) | next;
    if (bit % 5 == 4) {
      out.write(geohashAlphabet[value]);
      value = 0;
    }
  }
  return out.toString();
}

/// The geohash of [precision] characters (1 to [geohashMaxPrecision]) of
/// the cell holding [latitude] and [longitude], clamped to the world.
///
/// The same names as the standard encoder: `geohashEncode(57.64911,
/// 10.40744, 11)` is `u4pruydqqvj`. Throws a [RangeError] for a precision
/// out of range, which is a programming error, never a user's input.
String geohashEncode(double latitude, double longitude, int precision) {
  _checked(precision);
  return _name(
    _column(longitude, precision),
    _row(latitude, precision),
    precision,
  );
}

/// Whether [cell] is a geohash: 1 to [geohashMaxPrecision] characters of
/// [geohashAlphabet], in lower case.
bool isGeohash(String cell) {
  if (cell.isEmpty || cell.length > geohashMaxPrecision) return false;
  for (final unit in cell.split('')) {
    if (!geohashAlphabet.contains(unit)) return false;
  }
  return true;
}

/// A cell's edges, in degrees.
typedef GeohashBounds = ({
  double south,
  double west,
  double north,
  double east,
});

/// The column and row of [cell] in the grid of its own precision, or null
/// when [cell] is not a geohash.
({int column, int row})? _indices(String cell) {
  if (!isGeohash(cell)) return null;
  var column = 0;
  var row = 0;
  var bit = 0;
  for (final unit in cell.split('')) {
    final value = geohashAlphabet.indexOf(unit);
    for (var shift = 4; shift >= 0; shift--) {
      final next = (value >> shift) & 1;
      if (bit.isEven) {
        column = (column << 1) | next;
      } else {
        row = (row << 1) | next;
      }
      bit++;
    }
  }
  return (column: column, row: row);
}

/// The edges of [cell], or null when it is not a geohash.
GeohashBounds? geohashBounds(String cell) {
  final at = _indices(cell);
  if (at == null) return null;
  final width = geohashCellWidth(cell.length);
  final height = geohashCellHeight(cell.length);
  final west = -180 + at.column * width;
  final south = -90 + at.row * height;
  return (south: south, west: west, north: south + height, east: west + width);
}

/// The cells beside [cell], of its precision, starting north and going
/// clockwise: north, north-east, east, south-east, south, south-west,
/// west, north-west. East and west wrap round the antimeridian; a cell on
/// a pole has no neighbours past it, so fewer than eight come back. Empty
/// when [cell] is not a geohash.
List<String> geohashNeighbours(String cell) {
  final at = _indices(cell);
  if (at == null) return const <String>[];
  final precision = cell.length;
  final columns = geohashColumns(precision);
  final rows = geohashRows(precision);
  const steps = <(int, int)>[
    (0, 1),
    (1, 1),
    (1, 0),
    (1, -1),
    (0, -1),
    (-1, -1),
    (-1, 0),
    (-1, 1),
  ];
  return <String>[
    for (final (dx, dy) in steps)
      if (at.row + dy >= 0 && at.row + dy < rows)
        _name((at.column + dx) % columns, at.row + dy, precision),
  ];
}

/// The cells of one precision that cover a box, nearest its centre first
/// ([geohashCover]).
@immutable
final class GeohashCover {
  /// Creates a cover of [cells]; [truncated] when the box needed more.
  const new(this.cells, {required this.truncated});

  /// The cells, nearest the box's centre first.
  final List<String> cells;

  /// Whether the box needed more cells than were asked for, so [cells]
  /// leaves its outer part out.
  final bool truncated;

  @override
  bool operator ==(Object other) =>
      other is GeohashCover &&
      other.truncated == truncated &&
      listEquals(other.cells, cells);

  @override
  int get hashCode => Object.hash(truncated, Object.hashAll(cells));

  @override
  String toString() => 'GeohashCover($cells, truncated: $truncated)';
}

/// The cells of [precision] that a box from [south] to [north] and [west]
/// to [east] touches, at most [maxCells] of them, nearest the box's centre
/// first.
///
/// The box is clamped to the world first, and a box whose edges cross
/// (west past east, south past north) is read with them swapped. When it
/// touches more than [maxCells] cells, the [maxCells] nearest its centre
/// come back, measured in kilometres on the ground (a cell is wider than
/// it is tall away from the equator), with [GeohashCover.truncated] set.
/// The grid is never enumerated whole, so a box of the whole world costs
/// as little as a street's. Ties are broken by row, then column, so the
/// answer is the same on every call.
GeohashCover geohashCover({
  required double south,
  required double west,
  required double north,
  required double east,
  required int precision,
  required int maxCells,
}) {
  _checked(precision);
  if (maxCells < 1) throw RangeError.value(maxCells, 'maxCells');
  final lowLat = math.min(south, north);
  final highLat = math.max(south, north);
  final lowLng = math.min(west, east);
  final highLng = math.max(west, east);
  final c0 = _column(lowLng, precision);
  final c1 = _column(highLng, precision);
  final r0 = _row(lowLat, precision);
  final r1 = _row(highLat, precision);
  final total = (c1 - c0 + 1) * (r1 - r0 + 1);
  final centreColumn = _column((lowLng + highLng) / 2, precision);
  final centreRow = _row((lowLat + highLat) / 2, precision);
  // A cell's ground size in arbitrary units: its height in degrees of
  // latitude, its width in degrees shrunk by the cosine of the latitude.
  final midLat = ((lowLat + highLat) / 2).clamp(-89.0, 89.0);
  final width = geohashCellWidth(precision) * math.cos(midLat * math.pi / 180);
  final height = geohashCellHeight(precision);
  // Every cell within maxCells steps of the centre is enough to hold the
  // nearest maxCells, whatever a cell's shape.
  final reach = total <= maxCells ? 0 : maxCells;
  final fromColumn = reach == 0 ? c0 : math.max(c0, centreColumn - reach);
  final toColumn = reach == 0 ? c1 : math.min(c1, centreColumn + reach);
  final fromRow = reach == 0 ? r0 : math.max(r0, centreRow - reach);
  final toRow = reach == 0 ? r1 : math.min(r1, centreRow + reach);
  final candidates =
      <({int column, int row, double distance})>[
        for (var row = fromRow; row <= toRow; row++)
          for (var column = fromColumn; column <= toColumn; column++)
            (
              column: column,
              row: row,
              distance:
                  math.pow((column - centreColumn) * width, 2) +
                  math.pow((row - centreRow) * height, 2).toDouble(),
            ),
      ]..sort((a, b) {
        final byDistance = a.distance.compareTo(b.distance);
        if (byDistance != 0) return byDistance;
        final byRow = a.row.compareTo(b.row);
        return byRow != 0 ? byRow : a.column.compareTo(b.column);
      });
  final kept = candidates.take(maxCells);
  return GeohashCover(
    List<String>.unmodifiable(<String>[
      for (final cell in kept) _name(cell.column, cell.row, precision),
    ]),
    truncated: total > maxCells,
  );
}
