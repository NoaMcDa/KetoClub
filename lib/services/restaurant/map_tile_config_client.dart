import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:http/http.dart' as http;
import 'package:ketoclub/utils/map_tiles.dart';

/// Asks KetoClub's backend where the map's background tiles come from
/// (architecture.md D63), so the tile provider can change without an app
/// update. Interface only: `di.dart` picks the implementation. Never
/// throws.
abstract interface class MapTileConfigClient {
  /// The backend's answer: one request, or none with no backend.
  Future<MapTileConfigResult> fetch();
}

/// Why the backend's tile source could not be read. The app then keeps
/// the source it already has; none of these is shown to anyone.
enum MapTileConfigFailureReason {
  /// This build has no backend; nothing was sent.
  notConfigured,

  /// The backend could not be reached.
  backendUnreachable,

  /// The backend did not answer in time.
  timeout,

  /// Too many requests from this address for now.
  rateLimited,

  /// A backend older than the route (404).
  routeMissing,

  /// An answer the app could not read, or a source it may not use.
  badResponse,
}

/// What asking for the tile source came to.
@immutable
sealed class MapTileConfigResult {
  /// Const constructor so subclasses can be const.
  const new();
}

/// The backend names [source]: draw the map from it.
@immutable
final class MapTileConfigServed extends MapTileConfigResult {
  /// The answer naming [source].
  const new(this.source);

  /// The tile source the backend names, already checked.
  final MapTileSource source;

  @override
  bool operator ==(Object other) =>
      other is MapTileConfigServed && other.source == source;

  @override
  int get hashCode => source.hashCode;
}

/// The backend names no source: the app uses its own.
@immutable
final class MapTileConfigBuiltIn extends MapTileConfigResult {
  /// The answer.
  const new();

  @override
  bool operator ==(Object other) => other is MapTileConfigBuiltIn;

  @override
  int get hashCode => 0;
}

/// The source could not be read, for [reason].
@immutable
final class MapTileConfigFailed extends MapTileConfigResult {
  /// The answer naming [reason].
  const new(this.reason);

  /// Why.
  final MapTileConfigFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is MapTileConfigFailed && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;
}

/// [MapTileConfigClient] over KetoClub's backend's `GET /v1/map/config`.
///
/// Sends no install id, no key and no `Authorization` header: the answer
/// is the same for everyone. The body is read only up to [maxBodyBytes].
///
/// Failure mapping: no [baseUrl]: [MapTileConfigFailureReason.notConfigured]
/// with no I/O; a thrown exception:
/// [MapTileConfigFailureReason.backendUnreachable]; a timeout:
/// [MapTileConfigFailureReason.timeout]; `429`:
/// [MapTileConfigFailureReason.rateLimited]; `404`:
/// [MapTileConfigFailureReason.routeMissing]; any other status, a body
/// over [maxBodyBytes], one that is not the route's JSON, or a source
/// [MapTileSource.fromServer] refuses:
/// [MapTileConfigFailureReason.badResponse]. Both values null is
/// [MapTileConfigBuiltIn].
final class BackendMapTileConfigClient implements MapTileConfigClient {
  /// A client sending through [client] to [baseUrl] (null: no backend).
  /// [userAgentPackageName] is carried into a served source, as the
  /// build's own source carries it.
  new({
    required http.Client client,
    required this.baseUrl,
    this.userAgentPackageName = 'club.keto.app',
    this.timeout = const Duration(seconds: 10),
  })
    // The field is private and the parameter is not.
    // ignore: prefer_initializing_formals
    : _client = client;

  /// KetoClub's backend, or null when this build has none.
  final Uri? baseUrl;

  /// The app's id in a served source's tile requests.
  final String userAgentPackageName;

  /// How long one request waits.
  final Duration timeout;

  final http.Client _client;

  /// The route's path, named once.
  static const String _route = '/v1/map/config';

  /// The largest answer read; the route's is about 200 bytes.
  static const int maxBodyBytes = 4096;

  @override
  Future<MapTileConfigResult> fetch() async {
    final base = baseUrl;
    if (base == null) {
      return const MapTileConfigFailed(
        MapTileConfigFailureReason.notConfigured,
      );
    }
    final http.Response response;
    try {
      response = await _client
          .get(
            _uri(base),
            headers: <String, String>{'Accept': 'application/json'},
          )
          .timeout(timeout);
    } on TimeoutException {
      return const MapTileConfigFailed(MapTileConfigFailureReason.timeout);
    } on Exception {
      // http.ClientException and what IOClient lets through unwrapped;
      // `services/` may not import dart:io to name them.
      return const MapTileConfigFailed(
        MapTileConfigFailureReason.backendUnreachable,
      );
    }
    return switch (response.statusCode) {
      200 => _read(response.bodyBytes),
      404 => const MapTileConfigFailed(MapTileConfigFailureReason.routeMissing),
      429 => const MapTileConfigFailed(MapTileConfigFailureReason.rateLimited),
      _ => const MapTileConfigFailed(MapTileConfigFailureReason.badResponse),
    };
  }

  MapTileConfigResult _read(List<int> bytes) {
    const bad = MapTileConfigFailed(MapTileConfigFailureReason.badResponse);
    if (bytes.length > maxBodyBytes) return bad;
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return bad;
    }
    if (decoded is! Map<String, Object?>) return bad;
    final template = decoded['tile_url_template'];
    final attribution = decoded['attribution'];
    if (template == null && attribution == null) {
      return const MapTileConfigBuiltIn();
    }
    if (template is! String || attribution is! String) return bad;
    final source = MapTileSource.fromServer(
      urlTemplate: template,
      attribution: attribution,
      userAgentPackageName: userAgentPackageName,
    );
    return source == null ? bad : MapTileConfigServed(source);
  }

  /// [base] with the route appended, whether or not it ends with a slash.
  static Uri _uri(Uri base) {
    final path = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(path: '$path$_route');
  }
}

/// The [MapTileConfigClient] of a build with no backend: sends nothing.
final class NoMapTileConfigClient implements MapTileConfigClient {
  /// The client that never asks.
  const new();

  @override
  Future<MapTileConfigResult> fetch() async =>
      const MapTileConfigFailed(MapTileConfigFailureReason.notConfigured);
}
