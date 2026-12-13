import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/utils/geohash.dart';

/// A scripted [MapTileService] for tests (architecture.md D48).
///
/// A pins cell answers the [heldPins] whose 5-character geohash is that
/// cell; a clusters cell answers the [heldClusters] whose cell begins with
/// it.
/// [failures] overrides one cell's answer, and [failAll], when set,
/// every cell's. Every call is recorded. [gate], when set, holds every
/// answer until it completes.
class FakeMapTileService implements MapTileService {
  /// Creates a fake holding [heldPins] and [heldClusters], configured unless
  /// [isConfigured] is false.
  new({
    this.heldPins = const <TilePin>[],
    this.heldClusters = const <MapCluster>[],
    this.isConfigured = true,
  });

  @override
  final bool isConfigured;

  /// Every pin the fake holds.
  List<TilePin> heldPins;

  /// Every cluster the fake holds.
  List<MapCluster> heldClusters;

  /// One cell's failure, by cell.
  final Map<String, MapTileFailed> failures = <String, MapTileFailed>{};

  /// When set, every cell answers it.
  MapTileFailed? failAll;

  /// When non-null, every call waits for it before answering.
  Future<void>? gate;

  /// Every pins cell asked, in order.
  final List<String> pinCalls = <String>[];

  /// Every clusters cell asked, in order.
  final List<String> clusterCalls = <String>[];

  @override
  Future<PinTileResult> pins(String cell) async {
    pinCalls.add(cell);
    await gate;
    final failure = failAll ?? failures[cell];
    if (failure != null) return failure;
    return PinTileRead(
      PinTile(
        cell: cell,
        pins: <TilePin>[
          for (final pin in heldPins)
            if (geohashEncode(pin.latitude, pin.longitude, 5) == cell) pin,
        ],
      ),
    );
  }

  @override
  Future<ClusterTileResult> clusters(String cell) async {
    clusterCalls.add(cell);
    await gate;
    final failure = failAll ?? failures[cell];
    if (failure != null) return failure;
    return ClusterTileRead(
      ClusterTile(
        cell: cell,
        clusters: <MapCluster>[
          for (final cluster in heldClusters)
            if (cluster.cell.startsWith(cell)) cluster,
        ],
      ),
    );
  }
}

/// A pin for tests at [latitude] and [longitude], scored [score].
TilePin samplePin(
  String id, {
  String? name,
  double latitude = 32.08,
  double longitude = 34.78,
  double? score = 7.5,
  int green = 6,
  PinSource source = PinSource.scan,
}) => TilePin(
  id: id,
  name: name ?? 'Place $id',
  latitude: latitude,
  longitude: longitude,
  score: score,
  green: green,
  source: source,
);
