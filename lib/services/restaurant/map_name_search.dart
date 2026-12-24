import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';

/// What [MapNameSearch.search] came to.
@immutable
sealed class MapNameResult {
  /// Subclasses only.
  const new();
}

/// The restaurants whose name matches, best first, possibly none.
@immutable
final class MapNamesFound extends MapNameResult {
  /// Creates the answer.
  const new(this.pins, {this.more = false, this.serverFailure});

  /// The restaurants, as a map tile holds them.
  final List<TilePin> pins;

  /// Whether more match than were answered.
  final bool more;

  /// Why the server did not answer, when these are from the file shipped
  /// with the app instead (D72) and may be out of date; else null.
  final MapTileFailureReason? serverFailure;

  @override
  bool operator ==(Object other) =>
      other is MapNamesFound &&
      listEquals(other.pins, pins) &&
      other.more == more &&
      other.serverFailure == serverFailure;

  @override
  int get hashCode => Object.hash(Object.hashAll(pins), more, serverFailure);

  @override
  String toString() => 'MapNamesFound(${pins.length} pins, more: $more)';
}

/// The search could not be made, for [reason]: the map's own reasons,
/// since it asks the same server.
@immutable
final class MapNamesFailed extends MapNameResult {
  /// Creates the failure.
  const new(this.reason);

  /// Why.
  final MapTileFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is MapNamesFailed && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'MapNamesFailed(${reason.name})';
}

/// Finds a restaurant by its name among every restaurant on the map, not
/// only those of the area shown (architecture.md D101).
///
/// Interface only; `di.dart` constructs the concrete one. Never throws.
abstract interface class MapNameSearch {
  /// Whether there is anything to search; false answers
  /// [MapTileFailureReason.notConfigured] with no I/O.
  bool get isConfigured;

  /// The restaurants whose name holds every word of [name], which the
  /// caller has found long enough (`NameQuery.canSearchMap`).
  Future<MapNameResult> search(String name);
}

/// A [MapNameSearch] for a build with no backend: never configured.
final class NoMapNameSearch implements MapNameSearch {
  /// Creates the search.
  const new();

  @override
  bool get isConfigured => false;

  @override
  Future<MapNameResult> search(String name) async =>
      const MapNamesFailed(MapTileFailureReason.notConfigured);
}

/// Asks the server, and searches the file shipped with the web app (D72)
/// when the server gives no answer.
///
/// With no server there is no search, whatever the file holds: the map
/// then shows no restaurants at all.
final class FallbackMapNameSearch implements MapNameSearch {
  /// Creates the search over the server's and the saved file's.
  const new({required MapNameSearch server, required MapNameSearch saved})
    // The fields are private and the parameters are not, so initializing
    // formals are not available.
    // ignore: prefer_initializing_formals
    : _server = server,
      // Same reason as above.
      // ignore: prefer_initializing_formals
      _saved = saved;

  final MapNameSearch _server;
  final MapNameSearch _saved;

  @override
  bool get isConfigured => _server.isConfigured;

  @override
  Future<MapNameResult> search(String name) async {
    final answer = await _server.search(name);
    if (answer is! MapNamesFailed ||
        !_server.isConfigured ||
        !_saved.isConfigured) {
      return answer;
    }
    return switch (await _saved.search(name)) {
      // A name the file does not have may still be on the map.
      MapNamesFound(:final pins, :final more) when pins.isNotEmpty =>
        MapNamesFound(pins, more: more, serverFailure: answer.reason),
      _ => answer,
    };
  }
}
