import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/utils/geohash.dart';
import 'package:ketoclub/utils/map_filters.dart';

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

/// Where the map looks: its middle and its zoom.
typedef MapViewpoint = ({MapPoint centre, double zoom});

/// Where a map showing [clusters] as count bubbles goes to show pins
/// instead (issue #782): the widest view of the same size that is read as
/// pins ([MapCellPlan]), placed to hold as many of the restaurants as it
/// can, with the area it then shows.
///
/// [area] is what the map shows at [zoom]. [clusters] must not be empty.
({MapViewpoint viewpoint, MapArea area}) closeUpOf(
  List<MapCluster> clusters, {
  required MapArea area,
  required double zoom,
}) {
  var closer = math.max(mapClusterMaxZoom, zoom.floorToDouble()) + 1;
  while (true) {
    final scale = math.pow(2, zoom - closer);
    final width = (area.east - area.west) * scale;
    final height = (area.north - area.south) * scale;
    final centre = _fullestCentre(clusters, width: width, height: height);
    // A little more than the view is planned for: the map's own edges fall
    // a hair elsewhere, which must not tip it back to bubbles.
    final plan = MapCellPlan.of(
      _around(centre, width: width * 1.05, height: height * 1.05),
      zoom: closer,
    );
    if (!plan.clusters || closer >= _closestZoom) {
      return (
        viewpoint: (centre: centre, zoom: closer),
        area: _around(centre, width: width, height: height),
      );
    }
    closer++;
  }
}

/// What a map showing [area] at [zoom] shows once it is moved to [centre]
/// at the zoom [at].
MapArea areaAround(
  MapPoint centre, {
  required MapArea area,
  required double zoom,
  required double at,
}) {
  final scale = math.pow(2, zoom - at);
  return _around(
    centre,
    width: (area.east - area.west) * scale,
    height: (area.north - area.south) * scale,
  );
}

/// A street, past which going closer shows no more.
const double _closestZoom = 18;

/// The middle of the clusters that a view of [width] by [height] degrees
/// holds the most restaurants of, looking around each cluster in turn.
MapPoint _fullestCentre(
  List<MapCluster> clusters, {
  required double width,
  required double height,
}) {
  var held = const <MapCluster>[];
  var most = 0;
  for (final middle in clusters) {
    final around = <MapCluster>[
      for (final cluster in clusters)
        if ((cluster.longitude - middle.longitude).abs() <= width / 2 &&
            (cluster.latitude - middle.latitude).abs() <= height / 2)
          cluster,
    ];
    final count = around.fold<int>(0, (sum, cluster) => sum + cluster.count);
    if (count > most) {
      most = count;
      held = around;
    }
  }
  final latitudes = held.map((cluster) => cluster.latitude);
  final longitudes = held.map((cluster) => cluster.longitude);
  return (
    latitude: (latitudes.reduce(math.min) + latitudes.reduce(math.max)) / 2,
    longitude: (longitudes.reduce(math.min) + longitudes.reduce(math.max)) / 2,
  );
}

MapArea _around(
  MapPoint centre, {
  required double width,
  required double height,
}) => MapArea(
  west: centre.longitude - width / 2,
  south: centre.latitude - height / 2,
  east: centre.longitude + width / 2,
  north: centre.latitude + height / 2,
);
