import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/map_tile.dart';

/// Why a map tile could not be had (architecture.md D48). Every reason is
/// distinct (§10).
enum MapTileFailureReason {
  /// This build has no Komeet backend: nothing was sent.
  notConfigured,

  /// The request did not complete within the client's timeout.
  timeout,

  /// The backend could not be reached: a socket, DNS or TLS failure before
  /// any HTTP status came back.
  backendUnreachable,

  /// The backend answered 429: this install asked too often.
  rateLimited,

  /// The backend answered 404: it is older than the tiles routes, or has
  /// them switched off. The map then reads the restaurants route's
  /// box instead, the one route such a backend has.
  routeMissing,

  /// The backend answered something this client cannot read: another
  /// status (a refused cell is 400), a 2xx body of another shape, or a 304
  /// for a cell the device holds no body for.
  badResponse,
}

/// What one tile request came to at the HTTP level ([MapTileClient]).
@immutable
sealed class MapTileResponse {
  /// Subclasses only.
  const new();
}

/// A 200: the cell's [body] (UTF-8 text) and its [etag], if it had one.
@immutable
final class MapTileBody extends MapTileResponse {
  /// Creates the answer.
  const new(this.body, {this.etag});

  /// The body, decoded from UTF-8.
  final String body;

  /// The response's `ETag` header, exactly as sent, or null.
  final String? etag;

  @override
  bool operator ==(Object other) =>
      other is MapTileBody && other.body == body && other.etag == etag;

  @override
  int get hashCode => Object.hash(body, etag);
}

/// A 304: the body behind the `If-None-Match` sent is still current.
@immutable
final class MapTileUnchanged extends MapTileResponse {
  /// Creates the answer.
  const new();

  @override
  bool operator ==(Object other) => other is MapTileUnchanged;

  @override
  int get hashCode => (MapTileUnchanged).hashCode;
}

/// What [MapTileService.pins] came to.
@immutable
sealed class PinTileResult {
  /// Subclasses only.
  const new();
}

/// The cell's pins; [stale] when the server could not be asked and these
/// are the device's last copy.
@immutable
final class PinTileRead extends PinTileResult {
  /// Creates the answer.
  const new(this.tile, {this.stale = false});

  /// The tile.
  final PinTile tile;

  /// Whether the server could not confirm it this time.
  final bool stale;

  @override
  bool operator ==(Object other) =>
      other is PinTileRead && other.tile == tile && other.stale == stale;

  @override
  int get hashCode => Object.hash(tile, stale);
}

/// What [MapTileService.clusters] came to.
@immutable
sealed class ClusterTileResult {
  /// Subclasses only.
  const new();
}

/// The cell's clusters; [stale] as for [PinTileRead].
@immutable
final class ClusterTileRead extends ClusterTileResult {
  /// Creates the answer.
  const new(this.tile, {this.stale = false});

  /// The tile.
  final ClusterTile tile;

  /// Whether the server could not confirm it this time.
  final bool stale;

  @override
  bool operator ==(Object other) =>
      other is ClusterTileRead && other.tile == tile && other.stale == stale;

  @override
  int get hashCode => Object.hash(tile, stale);
}

/// A tile request failed, for [reason]. Answers all three sealed results,
/// so one failure type serves the client and the service alike.
@immutable
final class MapTileFailed
    implements MapTileResponse, PinTileResult, ClusterTileResult {
  /// Creates the failure; [statusCode] is the HTTP status behind it, for
  /// diagnosis, never for the user.
  const new(this.reason, {this.statusCode});

  /// Why.
  final MapTileFailureReason reason;

  /// The HTTP status behind [reason], when there is one.
  final int? statusCode;

  @override
  bool operator ==(Object other) =>
      other is MapTileFailed &&
      other.reason == reason &&
      other.statusCode == statusCode;

  @override
  int get hashCode => Object.hash(reason, statusCode);

  @override
  String toString() => 'MapTileFailed(${reason.name})';
}

/// The two tiles routes of Komeet's backend (D48), at the HTTP level:
/// one cell's body, or "unchanged" when the `etag` sent still names it.
///
/// Interface only; `di.dart` constructs the concrete one. Never throws.
abstract interface class MapTileClient {
  /// Whether this build has a backend to ask; false answers
  /// [MapTileFailureReason.notConfigured] with no I/O.
  bool get isConfigured;

  /// The tiles route for [cell], a 5-character geohash, sending
  /// `If-None-Match: etag` when [etag] is given.
  Future<MapTileResponse> tile(String cell, {String? etag});

  /// The clusters route for [cell], a 4-character geohash, likewise.
  Future<MapTileResponse> clusters(String cell, {String? etag});
}

/// The map's pins and count bubbles, cell by cell (D48): what the map
/// reads in place of one request per area, so a screen costs at most a
/// dozen cheap reads on the server and nothing at all for a cell the
/// device already holds unchanged.
///
/// Interface only; `di.dart` constructs the concrete one. Never throws.
abstract interface class MapTileService {
  /// Whether this build has a backend to ask; false answers
  /// [MapTileFailureReason.notConfigured] with no I/O.
  bool get isConfigured;

  /// The pins of [cell], a 5-character geohash.
  Future<PinTileResult> pins(String cell);

  /// The count bubbles of [cell], a 4-character geohash.
  Future<ClusterTileResult> clusters(String cell);
}

/// Tiles that answer some cells from the device, and can be told to ask the
/// server about each one again (issue #830).
///
/// Beside [MapTileService], not in it: only a service that keeps answers has
/// anything to ask again.
abstract interface class RecheckableMapTiles {
  /// From now on no cell is answered from the device until the server has
  /// confirmed it once more. Sends nothing itself.
  void recheck();
}

/// A [MapTileService] for a build with no backend: never configured, and
/// every call answers [MapTileFailureReason.notConfigured] with no I/O.
final class NoMapTileService implements MapTileService {
  /// Creates the service.
  const new();

  static const MapTileFailed _none = MapTileFailed(
    MapTileFailureReason.notConfigured,
  );

  @override
  bool get isConfigured => false;

  @override
  Future<PinTileResult> pins(String cell) async => _none;

  @override
  Future<ClusterTileResult> clusters(String cell) async => _none;
}
