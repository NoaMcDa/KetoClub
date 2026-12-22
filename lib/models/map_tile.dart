import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';

/// Where a map tile's pin came from (architecture.md D48): the backend's
/// `source` on each pin of its tiles route.
enum PinSource {
  /// Photographed pages read by the server.
  scan,

  /// Menu text pasted into the Scan tab.
  paste,

  /// A restaurant's own website.
  website,

  /// A PDF menu.
  pdf,

  /// Added by KetoClub's own script (#649: "added by KetoClub").
  seed;

  /// The source whose [name] equals [wire], or null when none does.
  static PinSource? tryParse(String wire) {
    for (final source in PinSource.values) {
      if (source.name == wire) return source;
    }
    return null;
  }

  /// The [MenuSource] the map files this pin under: its filter's two
  /// sources (`mapSources`) and the address of its page and menu. A scan,
  /// a paste and a PDF are read from what a person supplied, so they are
  /// [MenuSource.scan]; a website and KetoClub's own script, which reads
  /// restaurants' websites, are [MenuSource.website].
  MenuSource get menuSource => switch (this) {
    PinSource.scan || PinSource.paste || PinSource.pdf => MenuSource.scan,
    PinSource.website || PinSource.seed => MenuSource.website,
  };
}

/// One restaurant as a map tile holds it (D48): the compact pin the
/// backend keeps in the tile's document, read in one request with every
/// other pin of its ~5 km cell.
@immutable
final class TilePin {
  /// Creates a pin.
  const new({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.green,
    required this.source,
    this.name,
    this.score,
    this.fit,
  });

  /// Reads one pin of a tile's `pins`, or null when its id or coordinates
  /// are missing or malformed. A name that is not a non-blank string reads
  /// as null; a score that is not a number from 0 to 10 reads as null; a
  /// green count that is not a whole number of zero or more reads as 0;
  /// a source this build does not know reads as [PinSource.scan], so a new
  /// one on the server never hides a pin; a [fit] that does not read is
  /// null. Never throws.
  static TilePin? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final id = json['id'];
    final lat = json['lat'];
    final lng = json['lng'];
    if (id is! String || id.trim().isEmpty) return null;
    if (lat is! num || lng is! num) return null;
    final latitude = lat.toDouble();
    final longitude = lng.toDouble();
    if (!latitude.isFinite || !longitude.isFinite) return null;
    if (latitude.abs() > 90 || longitude.abs() > 180) return null;
    final rawName = json['name'];
    final name = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : null;
    final rawScore = json['score'];
    final score = rawScore is num ? rawScore.toDouble() : null;
    final green = json['green'];
    final source = json['source'];
    return TilePin(
      id: id,
      name: name,
      latitude: latitude,
      longitude: longitude,
      score: score != null && score.isFinite && score >= 0 && score <= 10
          ? score
          : null,
      green: green is int && green >= 0 ? green : 0,
      source:
          (source is String ? PinSource.tryParse(source) : null) ??
          PinSource.scan,
      fit: MenuFit.tryFrom(json['fit']),
    );
  }

  /// The restaurant's id on the backend (`place_<id>`).
  final String id;

  /// Its name, or null.
  final String? name;

  /// The latitude, in degrees.
  final double latitude;

  /// The longitude, in degrees.
  final double longitude;

  /// The food-only keto score out of 10, or null with no analysis.
  final double? score;

  /// How many food dishes are to order as they are.
  final int green;

  /// Where its menu came from.
  final PinSource source;

  /// How its dishes suit each dietary preference (D64), or null when the
  /// server has not read their facts.
  final MenuFit? fit;

  /// The pin as a [Restaurant] the map, its List and its filters read:
  /// addressed by the stored menu's own key ([refOfPin]), with the score
  /// and the green count and no other counts, dish count or time, which
  /// the restaurant's page reads when it opens.
  Restaurant toRestaurant() => Restaurant(
    ref: refOfPin(id, source),
    name: name,
    latitude: latitude,
    longitude: longitude,
    score: score,
    pinGreenCount: score == null ? null : green,
    fit: fit,
  );

  @override
  bool operator ==(Object other) =>
      other is TilePin &&
      other.id == id &&
      other.name == name &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.score == score &&
      other.green == green &&
      other.source == source &&
      other.fit == fit;

  @override
  int get hashCode =>
      Object.hash(id, name, latitude, longitude, score, green, source, fit);

  @override
  String toString() => 'TilePin($id, $name, $score)';
}

/// The pins of one 5-character geohash cell (D48), as
/// the backend's tiles route answers them.
@immutable
final class PinTile {
  /// Creates the tile of [cell] holding [pins].
  const new({required this.cell, required this.pins});

  /// Reads `{"cell": "...", "pins": [...]}`, or null when [json] is of
  /// another shape. A pin that does not read is skipped rather than
  /// failing the tile. Never throws.
  static PinTile? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final cell = json['cell'];
    final raw = json['pins'];
    if (cell is! String || raw is! List<Object?>) return null;
    return PinTile(
      cell: cell,
      pins: List<TilePin>.unmodifiable(raw.map(TilePin.tryFrom).nonNulls),
    );
  }

  /// The cell's geohash.
  final String cell;

  /// Its pins, possibly none.
  final List<TilePin> pins;

  @override
  bool operator ==(Object other) =>
      other is PinTile && other.cell == cell && listEquals(other.pins, pins);

  @override
  int get hashCode => Object.hash(cell, Object.hashAll(pins));

  @override
  String toString() => 'PinTile($cell, ${pins.length} pins)';
}

/// How many restaurants one 5-character cell holds, and where their middle
/// is (D48): one entry of a cluster tile, drawn as a count bubble when the
/// map is zoomed out.
@immutable
final class MapCluster {
  /// Creates the cluster of [cell].
  const new({
    required this.cell,
    required this.count,
    required this.latitude,
    required this.longitude,
  });

  /// Reads one `{"cell", "count", "lat", "lng"}`, or null when any is
  /// missing or malformed, or [count] is not a whole number of one or
  /// more. Never throws.
  static MapCluster? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final cell = json['cell'];
    final count = json['count'];
    final lat = json['lat'];
    final lng = json['lng'];
    if (cell is! String || cell.isEmpty) return null;
    if (count is! int || count < 1) return null;
    if (lat is! num || lng is! num) return null;
    final latitude = lat.toDouble();
    final longitude = lng.toDouble();
    if (!latitude.isFinite || !longitude.isFinite) return null;
    if (latitude.abs() > 90 || longitude.abs() > 180) return null;
    return MapCluster(
      cell: cell,
      count: count,
      latitude: latitude,
      longitude: longitude,
    );
  }

  /// The 5-character cell the restaurants are in.
  final String cell;

  /// How many restaurants it holds.
  final int count;

  /// The mean latitude of its pins, in degrees.
  final double latitude;

  /// The mean longitude of its pins, in degrees.
  final double longitude;

  @override
  bool operator ==(Object other) =>
      other is MapCluster &&
      other.cell == cell &&
      other.count == count &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(cell, count, latitude, longitude);

  @override
  String toString() => 'MapCluster($cell, $count)';
}

/// The clusters of one 4-character geohash cell (D48), as
/// the backend's clusters route answers them: one per 5-character child
/// cell that holds a restaurant.
@immutable
final class ClusterTile {
  /// Creates the tile of [cell] holding [clusters].
  const new({required this.cell, required this.clusters});

  /// Reads `{"cell": "...", "clusters": [...]}`, or null when [json] is of
  /// another shape. A cluster that does not read is skipped. Never throws.
  static ClusterTile? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final cell = json['cell'];
    final raw = json['clusters'];
    if (cell is! String || raw is! List<Object?>) return null;
    return ClusterTile(
      cell: cell,
      clusters: List<MapCluster>.unmodifiable(
        raw.map(MapCluster.tryFrom).nonNulls,
      ),
    );
  }

  /// The cell's geohash.
  final String cell;

  /// Its clusters, possibly none.
  final List<MapCluster> clusters;

  @override
  bool operator ==(Object other) =>
      other is ClusterTile &&
      other.cell == cell &&
      listEquals(other.clusters, clusters);

  @override
  int get hashCode => Object.hash(cell, Object.hashAll(clusters));

  @override
  String toString() => 'ClusterTile($cell, ${clusters.length} clusters)';
}

/// The stored menu a pin's [id] stands for (D47's `restaurant_id`, read
/// back by D48): the backend names a restaurant `place_<key>` for a menu
/// keyed `place/<key>` (D46) and `ref_<source>_<key>` for any other, each
/// key percent-encoded. This undoes that so the restaurant's page and menu
/// are read by the restaurant read route at `<source>/<key>`. A place's
/// menus share one pin whatever their source, so a `place_` pin takes
/// [source]'s [PinSource.menuSource] and the read tries the other source
/// when that one is not found (`BackendRestaurantMapService.read`). An id
/// that does not decode (a hashed `h_` id, or one from a newer backend) is
/// kept as it is.
VenueRef refOfPin(String id, PinSource source) {
  const place = 'place_';
  const other = 'ref_';
  if (id.startsWith(place) && !id.startsWith('${place}h_')) {
    final key = _decoded(id.substring(place.length));
    if (key != null) {
      return VenueRef(source: source.menuSource, platformId: 'place/$key');
    }
  } else if (id.startsWith(other)) {
    final rest = id.substring(other.length);
    final cut = rest.indexOf('_');
    if (cut > 0 && !rest.startsWith('h_', cut + 1)) {
      final named = MenuSource.values.where(
        (s) => s.name == rest.substring(0, cut),
      );
      final key = _decoded(rest.substring(cut + 1));
      if (named.isNotEmpty && key != null && key.isNotEmpty) {
        return VenueRef(source: named.first, platformId: key);
      }
    }
  }
  return VenueRef(source: source.menuSource, platformId: id);
}

final RegExp _badEscape = RegExp('%(?![0-9A-Fa-f]{2})');

String? _decoded(String text) {
  if (_badEscape.hasMatch(text)) return null;
  try {
    return Uri.decodeComponent(text);
  } on FormatException {
    return null;
  }
}
