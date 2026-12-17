import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/utils/geohash.dart';

/// The most map tiles one screen asks for (architecture.md D48, the tiles
/// contract): a dozen cells, a dozen cheap reads on the server.
const int mapMaxCells = 12;

/// The zoom at and below which the map shows count bubbles rather than
/// pins (D48): 11, a city and wider.
const double mapClusterMaxZoom = 11;

/// The precision of a cell of pins: 5 characters, about 4.9 by 4.1 km in
/// Israel.
const int mapPinPrecision = 5;

/// The precision of a cell of count bubbles: 4 characters, about 39 by
/// 20 km in Israel.
const int mapClusterPrecision = 4;

/// Which tiles one view of the map reads (D48): pins or count bubbles,
/// and the cells.
///
/// Above [mapClusterMaxZoom] the map shows pins, from the 5-character
/// cells the view touches, as long as there are at most [mapMaxCells] of
/// them (a wide desktop window at street level can touch more). Otherwise
/// it shows bubbles, from the 4-character cells; when even those are more
/// than [mapMaxCells] (the whole country), the dozen nearest the view's
/// centre are read and [truncated] says the rest are left out.
@immutable
final class MapCellPlan {
  /// Creates a plan.
  const new({
    required this.clusters,
    required this.cells,
    required this.truncated,
  });

  /// The plan for a map showing [area] at [zoom]; a null [zoom] (a caller
  /// that does not know it) is read as zoomed in.
  factory of(MapArea area, {double? zoom}) {
    GeohashCover cover(int precision) => geohashCover(
      south: area.south,
      west: area.west,
      north: area.north,
      east: area.east,
      precision: precision,
      maxCells: mapMaxCells,
    );
    if (zoom == null || zoom > mapClusterMaxZoom) {
      final pins = cover(mapPinPrecision);
      if (!pins.truncated) {
        return MapCellPlan(
          clusters: false,
          cells: pins.cells,
          truncated: false,
        );
      }
    }
    final bubbles = cover(mapClusterPrecision);
    return MapCellPlan(
      clusters: true,
      cells: bubbles.cells,
      truncated: bubbles.truncated,
    );
  }

  /// Whether the cells are 4-character cluster cells, drawn as bubbles.
  final bool clusters;

  /// The cells to read, nearest the view's centre first; at most
  /// [mapMaxCells].
  final List<String> cells;

  /// Whether the view touched more cells than were kept.
  final bool truncated;

  /// Whether [other] reads the same cells the same way, in any order.
  bool sameCellsAs(MapCellPlan? other) =>
      other != null &&
      other.clusters == clusters &&
      setEquals(other.cells.toSet(), cells.toSet());

  @override
  bool operator ==(Object other) =>
      other is MapCellPlan &&
      other.clusters == clusters &&
      other.truncated == truncated &&
      listEquals(other.cells, cells);

  @override
  int get hashCode => Object.hash(clusters, truncated, Object.hashAll(cells));

  @override
  String toString() =>
      'MapCellPlan(${clusters ? 'clusters' : 'pins'}, $cells'
      '${truncated ? ', truncated' : ''})';
}
