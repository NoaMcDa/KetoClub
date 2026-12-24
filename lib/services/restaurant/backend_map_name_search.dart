import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/services/restaurant/map_name_search.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';

/// The map's search by name on Komeet's backend (architecture.md D101):
/// `GET /v1/map/search?name=...`.
///
/// Sends the name and nothing else: no key, no `Authorization` header, no
/// install id and no position. Failures map as `BackendMapTileClient`'s
/// do; a backend older than the route answers 404,
/// [MapTileFailureReason.routeMissing].
final class BackendMapNameSearch implements MapNameSearch {
  /// Creates a search that sends its requests through [client] to
  /// [baseUrl]; a null [baseUrl] means this build has no backend.
  new({
    required http.Client client,
    required this.baseUrl,
    this.timeout = const Duration(seconds: 10),
  })
    // The field is private and the parameter is not.
    // ignore: prefer_initializing_formals
    : _client = client;

  /// Komeet's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long one request waits for an answer.
  final Duration timeout;

  final http.Client _client;

  /// The route, named once.
  static const String _route = '/v1/map/search';

  @override
  bool get isConfigured => baseUrl != null;

  @override
  Future<MapNameResult> search(String name) async {
    final base = baseUrl;
    if (base == null) {
      return const MapNamesFailed(MapTileFailureReason.notConfigured);
    }
    final http.Response response;
    try {
      response = await _client
          .get(
            _uri(base, name),
            headers: const <String, String>{'Accept': 'application/json'},
          )
          .timeout(timeout);
    } on TimeoutException {
      return const MapNamesFailed(MapTileFailureReason.timeout);
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped
      // (issue #278). `services/` may not import dart:io to name them.
      return const MapNamesFailed(MapTileFailureReason.backendUnreachable);
    }
    return switch (response.statusCode) {
      200 =>
        _read(response) ??
            const MapNamesFailed(MapTileFailureReason.badResponse),
      404 => const MapNamesFailed(MapTileFailureReason.routeMissing),
      429 => const MapNamesFailed(MapTileFailureReason.rateLimited),
      _ => const MapNamesFailed(MapTileFailureReason.badResponse),
    };
  }

  /// The answer, or null when it is of another shape. A pin that does not
  /// read is skipped, as in a tile.
  static MapNamesFound? _read(http.Response response) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
    if (json is! Map<String, Object?>) return null;
    final pins = json['pins'];
    if (pins is! List<Object?>) return null;
    return MapNamesFound(
      List<TilePin>.unmodifiable(pins.map(TilePin.tryFrom).nonNulls),
      more: json['more'] == true,
    );
  }

  /// The route under [base], whether or not [base] ends with a slash.
  static Uri _uri(Uri base, String name) {
    final rendered = base.toString();
    final trimmed = rendered.endsWith('/')
        ? rendered.substring(0, rendered.length - 1)
        : rendered;
    return Uri.parse('$trimmed$_route')
        .replace(queryParameters: <String, String>{'name': name});
  }
}
