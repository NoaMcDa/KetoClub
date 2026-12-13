import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';
import 'package:ketoclub/utils/geohash.dart';

/// The map tiles routes of KetoClub's backend (architecture.md D48):
/// `GET /v1/map/tiles/{cell}` for one 5-character geohash cell's pins and
/// `GET /v1/map/clusters/{cell4}` for one 4-character cell's count
/// bubbles, each revalidated with `If-None-Match`.
///
/// Sends KetoClub's install id header (the routes' rate-limit key) and
/// never a key or an `Authorization` header.
///
/// Failure mapping:
///
/// - [baseUrl] null: [MapTileFailureReason.notConfigured], with no I/O,
///   not even reading the install id.
/// - A cell that is not a geohash of the route's length:
///   [MapTileFailureReason.badResponse], with nothing sent (the server
///   would refuse it with a 400).
/// - A `ClientException` or anything else thrown before a status:
///   [MapTileFailureReason.backendUnreachable]; a timeout:
///   [MapTileFailureReason.timeout].
/// - `200`: [MapTileBody]; `304`: [MapTileUnchanged].
/// - `404`: [MapTileFailureReason.routeMissing] (a backend older than the
///   routes, or with them off); `429`:
///   [MapTileFailureReason.rateLimited]; any other status, or a body that
///   is not UTF-8: [MapTileFailureReason.badResponse].
final class BackendMapTileClient implements MapTileClient {
  /// Creates a client that sends its requests through [client] to
  /// [baseUrl]; a null [baseUrl] means this build has no backend.
  ///
  /// [installIdStore] is read per request, never at construction.
  new({
    required http.Client client,
    required this.baseUrl,
    required InstallIdStore installIdStore,
    this.timeout = const Duration(seconds: 15),
  })
    // The fields are private and the parameters are not, so initializing
    // formals are not available.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _installIdStore = installIdStore;

  /// KetoClub's backend, or null when this build has none.
  final Uri? baseUrl;

  /// How long one request waits for an answer.
  final Duration timeout;

  final http.Client _client;
  final InstallIdStore _installIdStore;

  /// The pins route, named once.
  static const String _tilesRoute = '/v1/map/tiles/';

  /// The clusters route, named once.
  static const String _clustersRoute = '/v1/map/clusters/';

  @override
  bool get isConfigured => baseUrl != null;

  @override
  Future<MapTileResponse> tile(String cell, {String? etag}) =>
      _get(_tilesRoute, cell, 5, etag);

  @override
  Future<MapTileResponse> clusters(String cell, {String? etag}) =>
      _get(_clustersRoute, cell, 4, etag);

  Future<MapTileResponse> _get(
    String route,
    String cell,
    int length,
    String? etag,
  ) async {
    final base = baseUrl;
    if (base == null) {
      return const MapTileFailed(MapTileFailureReason.notConfigured);
    }
    if (cell.length != length || !isGeohash(cell)) {
      return const MapTileFailed(MapTileFailureReason.badResponse);
    }
    final installId = await _installIdStore.id();
    final http.Response response;
    try {
      response = await _client
          .get(
            _uri(base, '$route$cell'),
            headers: <String, String>{
              'Accept': 'application/json',
              installIdHeader: installId,
              'If-None-Match': ?etag,
            },
          )
          .timeout(timeout);
    } on TimeoutException {
      return const MapTileFailed(MapTileFailureReason.timeout);
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped
      // (issue #278). `services/` may not import dart:io to name them.
      return const MapTileFailed(MapTileFailureReason.backendUnreachable);
    }
    final status = response.statusCode;
    switch (status) {
      case 200:
        final String body;
        try {
          // The backend sends `application/json` with no charset, which
          // `Response.body` would read as Latin-1.
          body = utf8.decode(response.bodyBytes);
        } on FormatException {
          return const MapTileFailed(
            MapTileFailureReason.badResponse,
            statusCode: 200,
          );
        }
        return MapTileBody(body, etag: response.headers['etag']);
      case 304:
        return const MapTileUnchanged();
      case 404:
        return const MapTileFailed(
          MapTileFailureReason.routeMissing,
          statusCode: 404,
        );
      case 429:
        return const MapTileFailed(
          MapTileFailureReason.rateLimited,
          statusCode: 429,
        );
      default:
        return MapTileFailed(
          MapTileFailureReason.badResponse,
          statusCode: status,
        );
    }
  }

  /// [base] with [path] appended, whether or not [base] ends with a slash.
  static Uri _uri(Uri base, String path) {
    final rendered = base.toString();
    final trimmed = rendered.endsWith('/')
        ? rendered.substring(0, rendered.length - 1)
        : rendered;
    return Uri.parse('$trimmed$path');
  }
}
