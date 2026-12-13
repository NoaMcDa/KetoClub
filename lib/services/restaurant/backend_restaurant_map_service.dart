import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/services/storage/install_id_store.dart';

/// Reads the map's restaurants from KetoClub's own backend (issue #653,
/// the routes of #652): `GET /v1/restaurants?bbox=…` for an area and
/// `GET /v1/restaurants/{source}/{platform_id}` for one restaurant.
///
/// Sends KetoClub's install id header (the routes' rate-limit key, which
/// the backend drops at once) and never a key or an `Authorization`
/// header. Reads snake_case bodies (`RestaurantsResponse`,
/// `RestaurantResponse`).
///
/// Failure mapping (the backend's own errors are `{reason, status_code}`):
///
/// - [baseUrl] null: [RestaurantMapFailureReason.notConfigured], with no
///   I/O at all, not even reading the install id.
/// - A `ClientException` or anything else thrown before a status:
///   [RestaurantMapFailureReason.backendUnreachable]; a timeout:
///   [RestaurantMapFailureReason.timeout].
/// - `429`: [RestaurantMapFailureReason.rateLimited].
/// - `404`: [RestaurantMapFailureReason.notFound] for one restaurant whose
///   body names `restaurantNotFound`; any other 404 (a backend with the
///   routes switched off, or older than them) is
///   [RestaurantMapFailureReason.backendUnreachable], as the street
///   search reads a missing route.
/// - Any other status, or a 2xx body of another shape:
///   [RestaurantMapFailureReason.badResponse]. In an area's list, an
///   element that does not read as a [Restaurant] is skipped rather than
///   failing the page.
final class BackendRestaurantMapService implements RestaurantMapService {
  /// Creates a service that sends its requests through [client] to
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

  /// The route's path, named once.
  static const String _route = '/v1/restaurants';

  @override
  bool get isConfigured => baseUrl != null;

  @override
  Future<RestaurantsResult> inArea(
    MapArea area, {
    int limit = restaurantsPageLimit,
    int offset = 0,
  }) async {
    final base = baseUrl;
    if (base == null) return _notConfigured;
    final uri = _uri(base, _route).replace(
      queryParameters: <String, String>{
        'bbox': area.bboxParameter,
        'limit': '${limit.clamp(1, restaurantsPageLimit)}',
        'offset': '${offset < 0 ? 0 : offset}',
      },
    );
    final response = await _get(uri);
    if (response is RestaurantMapFailed) return response;
    final ok = response as http.Response;
    final status = ok.statusCode;
    if (status != 200) return _failure(ok, single: false);
    final decoded = _decode(ok.bodyBytes);
    if (decoded is! Map<String, Object?>) return _badBody;
    final raw = decoded['restaurants'];
    final next = decoded['next_offset'];
    if (raw is! List<Object?>) return _badBody;
    if (next != null && next is! int) return _badBody;
    final restaurants = <Restaurant>[];
    for (final element in raw) {
      if (element is! Map<String, Object?>) continue;
      final restaurant = Restaurant.tryFrom(element);
      if (restaurant != null) restaurants.add(restaurant);
    }
    return RestaurantsFound(
      List<Restaurant>.unmodifiable(restaurants),
      nextOffset: next as int?,
    );
  }

  @override
  Future<RestaurantResult> read(VenueRef ref) async {
    final first = await _readAt(ref);
    // A place's menus share one pin whatever their source (D47), so a
    // `place/` key the pin filed under one source may be stored under the
    // other: try it once before saying the restaurant is not there.
    final other = switch (ref.source) {
      MenuSource.scan => MenuSource.website,
      MenuSource.website => MenuSource.scan,
      _ => null,
    };
    if (first is RestaurantMapFailed &&
        first.reason == RestaurantMapFailureReason.notFound &&
        other != null &&
        ref.platformId.startsWith('place/')) {
      return await _readAt(VenueRef(source: other, platformId: ref.platformId));
    }
    return first;
  }

  Future<RestaurantResult> _readAt(VenueRef ref) async {
    final base = baseUrl;
    if (base == null) return _notConfigured;
    final uri = _uri(
      base,
      '$_route/${ref.source.name}/'
      '${Uri.encodeComponent(ref.platformId)}',
    );
    final response = await _get(uri);
    if (response is RestaurantMapFailed) return response;
    final ok = response as http.Response;
    if (ok.statusCode != 200) return _failure(ok, single: true);
    final decoded = _decode(ok.bodyBytes);
    if (decoded is! Map<String, Object?>) return _badBody;
    final detail = RestaurantDetail.tryFrom(decoded);
    if (detail == null) return _badBody;
    return RestaurantRead(detail);
  }

  /// One GET of [uri] with the install id: the response, or the
  /// [RestaurantMapFailed] it never came back as.
  Future<Object> _get(Uri uri) async {
    final installId = await _installIdStore.id();
    try {
      return await _client
          .get(
            uri,
            headers: <String, String>{
              'Accept': 'application/json',
              installIdHeader: installId,
            },
          )
          .timeout(timeout);
    } on TimeoutException {
      return const RestaurantMapFailed(RestaurantMapFailureReason.timeout);
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped: a
      // TLS HandshakeException, a SocketException while the body is read
      // (issue #278). `services/` may not import dart:io to name them.
      return const RestaurantMapFailed(
        RestaurantMapFailureReason.backendUnreachable,
      );
    }
  }

  static const RestaurantMapFailed _notConfigured = RestaurantMapFailed(
    RestaurantMapFailureReason.notConfigured,
  );

  static const RestaurantMapFailed _badBody = RestaurantMapFailed(
    RestaurantMapFailureReason.badResponse,
  );

  /// The failure a non-200 [response] reads as; [single] says whether it
  /// answered a one-restaurant read, where a 404 naming
  /// `restaurantNotFound` is [RestaurantMapFailureReason.notFound].
  static RestaurantMapFailed _failure(
    http.Response response, {
    required bool single,
  }) {
    final status = response.statusCode;
    final reason = switch (status) {
      429 => RestaurantMapFailureReason.rateLimited,
      404 when single && _errorReason(response) == 'restaurantNotFound' =>
        RestaurantMapFailureReason.notFound,
      404 => RestaurantMapFailureReason.backendUnreachable,
      _ => RestaurantMapFailureReason.badResponse,
    };
    return RestaurantMapFailed(reason, statusCode: status);
  }

  /// The `reason` of the backend's `{reason, status_code}` error body, or
  /// null when it is not one.
  static String? _errorReason(http.Response response) {
    final decoded = _decode(response.bodyBytes);
    if (decoded is! Map<String, Object?>) return null;
    final reason = decoded['reason'];
    return reason is String ? reason : null;
  }

  /// [body] decoded as UTF-8 JSON, or null when it is not. The backend
  /// sends `application/json` with no charset, which `Response.body` would
  /// read as Latin-1.
  static Object? _decode(List<int> body) {
    try {
      return jsonDecode(utf8.decode(body));
    } on FormatException {
      return null;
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
