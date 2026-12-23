import 'dart:convert';

import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/services/storage/map_tile_cache.dart';

/// How long a cell the server confirmed is shown again with no request
/// (architecture.md D48): two minutes. Panning back and forth over the
/// same streets sends nothing; past it the cell is asked again with its
/// `ETag`, which costs the server one cached lookup and a 304 when
/// nothing changed. The server keeps each cell for ten minutes itself.
const Duration mapTileRevalidateAfter = Duration(minutes: 2);

/// The map's tiles through the device's [MapTileCache] (D48): each cell is
/// asked with the `ETag` of the body the device holds, a 304 reuses that
/// body's pins, and a 200 replaces it.
///
/// - A cell confirmed within [revalidateAfter] is answered from the
///   device, with no request.
/// - After [recheck] every cell is asked once more, however lately it was
///   confirmed: the person has just changed the map (issue #830).
/// - When the request fails for want of an answer (a timeout, the server
///   unreachable or busy) and the device holds the cell, its last pins are
///   answered, marked stale; [mapTileCacheMaxAge] bounds how old those
///   can be.
/// - A 404 ([MapTileFailureReason.routeMissing]) is passed on, never
///   answered from the device, so the map turns to the restaurants route.
/// - A body that does not read, or names another cell, is
///   [MapTileFailureReason.badResponse] and is not kept.
///
/// Never throws.
final class CachedMapTileService
    implements MapTileService, RecheckableMapTiles {
  /// Creates the service over [client] and [cache], telling the time by
  /// [clock].
  new({
    required MapTileClient client,
    required MapTileCache cache,
    required Clock clock,
    this.revalidateAfter = mapTileRevalidateAfter,
  })
    // The fields are private and the parameters are not, so initializing
    // formals are not available.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _cache = cache,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _clock = clock;

  /// How long a confirmed cell is reused with no request.
  final Duration revalidateAfter;

  final MapTileClient _client;
  final MapTileCache _cache;
  final Clock _clock;

  /// When [recheck] was last called; a cell confirmed no later is asked.
  DateTime? _recheckedAt;

  /// What a load with neither a tile nor a failure answers; [_load] never
  /// returns one.
  static const MapTileFailed _unread = MapTileFailed(
    MapTileFailureReason.badResponse,
  );

  @override
  bool get isConfigured => _client.isConfigured;

  @override
  void recheck() => _recheckedAt = _clock.now();

  @override
  Future<PinTileResult> pins(String cell) async {
    final outcome = await _load(
      'tiles:$cell',
      cell,
      (etag) => _client.tile(cell, etag: etag),
      PinTile.tryFrom,
      (tile) => tile.cell,
    );
    final tile = outcome.tile;
    if (tile != null) return PinTileRead(tile, stale: outcome.stale);
    return outcome.failure ?? _unread;
  }

  @override
  Future<ClusterTileResult> clusters(String cell) async {
    final outcome = await _load(
      'clusters:$cell',
      cell,
      (etag) => _client.clusters(cell, etag: etag),
      ClusterTile.tryFrom,
      (tile) => tile.cell,
    );
    final tile = outcome.tile;
    if (tile != null) return ClusterTileRead(tile, stale: outcome.stale);
    return outcome.failure ?? _unread;
  }

  /// The tile of [cell] stored under [key]: from the device when it was
  /// confirmed lately, else from [fetch] with the held `ETag`. Exactly one
  /// of `tile` and `failure` is set.
  Future<({T? tile, bool stale, MapTileFailed? failure})>
  _load<T extends Object>(
    String key,
    String cell,
    Future<MapTileResponse> Function(String? etag) fetch,
    T? Function(Object? json) parse,
    String Function(T tile) cellOf,
  ) async {
    if (!_client.isConfigured) {
      return (
        tile: null,
        stale: false,
        failure: const MapTileFailed(MapTileFailureReason.notConfigured),
      );
    }
    T? read(String body) {
      final Object? json;
      try {
        json = jsonDecode(body);
      } on FormatException {
        return null;
      }
      final tile = parse(json);
      return tile != null && cellOf(tile) == cell ? tile : null;
    }

    var held = await _cache.read(key);
    final heldTile = held == null ? null : read(held.body);
    if (heldTile == null) held = null;
    final now = _clock.now();
    final recheckedAt = _recheckedAt;
    if (held != null &&
        heldTile != null &&
        (recheckedAt == null || held.checkedAt.isAfter(recheckedAt)) &&
        now.difference(held.checkedAt) < revalidateAfter) {
      return (tile: heldTile, stale: false, failure: null);
    }
    final response = await fetch(held?.etag);
    switch (response) {
      case MapTileBody(:final body, :final etag):
        final tile = read(body);
        if (tile == null) {
          return (
            tile: null,
            stale: false,
            failure: const MapTileFailed(
              MapTileFailureReason.badResponse,
              statusCode: 200,
            ),
          );
        }
        await _cache.write(
          key,
          CachedTile(body: body, etag: etag, checkedAt: _clock.now()),
        );
        return (tile: tile, stale: false, failure: null);
      case MapTileUnchanged():
        if (held == null || heldTile == null) {
          return (
            tile: null,
            stale: false,
            failure: const MapTileFailed(
              MapTileFailureReason.badResponse,
              statusCode: 304,
            ),
          );
        }
        await _cache.write(key, held.confirmedAt(_clock.now()));
        return (tile: heldTile, stale: false, failure: null);
      case MapTileFailed(:final reason):
        final unanswered = switch (reason) {
          MapTileFailureReason.timeout ||
          MapTileFailureReason.backendUnreachable ||
          MapTileFailureReason.rateLimited => true,
          MapTileFailureReason.notConfigured ||
          MapTileFailureReason.routeMissing ||
          MapTileFailureReason.badResponse => false,
        };
        if (unanswered && heldTile != null) {
          return (tile: heldTile, stale: true, failure: null);
        }
        return (tile: null, stale: false, failure: response);
    }
  }
}
