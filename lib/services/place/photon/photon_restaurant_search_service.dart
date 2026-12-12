import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/services/place/photon/photon_place_search_service.dart';
import 'package:ketoclub/services/place/photon/photon_restaurant_mapper.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';

/// Searches for restaurants, cafés and other places serving food in
/// Israel with Photon, komoot's public OpenStreetMap geocoder, straight
/// from the device (issue #651).
///
/// This class does HTTP and the failure mapping only; reading Photon's
/// reply is [PhotonRestaurantMapper]'s job. It works in a browser too:
/// Photon answers every origin with `Access-Control-Allow-Origin: *`.
///
/// One request per search: `GET /api/` on Photon's host with the
/// query, `limit=20`, `lang=en` for an English UI and `lang=default` for
/// any other (Photon has no Hebrew), the same box around Israel as the
/// street search, and `osm_tag=amenity`, which keeps only amenities; the
/// mapper keeps the ones that serve food. Nothing else is sent: no
/// install id, no key and no position. The host and the phone's
/// `User-Agent` are the street search's
/// ([PhotonPlaceSearchService.host], [PhotonPlaceSearchService
/// .photonUserAgent]), and a browser sends its own, as there.
///
/// Failure mapping, as the street search's: a `ClientException` is
/// [PlaceSearchFailureReason.offline], the time budget running out is
/// [PlaceSearchFailureReason.timeout], `429` is
/// [PlaceSearchFailureReason.rateLimited], and any other non-2xx status or
/// a body [PhotonRestaurantMapper] cannot read is
/// [PlaceSearchFailureReason.providerChanged].
final class PhotonRestaurantSearchService implements RestaurantSearchService {
  /// Creates a service that sends its requests through [client].
  ///
  /// [runsInBrowser] defaults to [kIsWeb] and exists so a test can check
  /// the browser's headers on any platform.
  new({
    required http.Client client,
    this.timeout = const Duration(seconds: 10),
    this.runsInBrowser = kIsWeb,
  })
    // The field is private and the parameter is not, so an initializing
    // formal is not available.
    // ignore: prefer_initializing_formals
    : _client = client;

  /// How long a search waits for Photon before reporting
  /// [PlaceSearchFailureReason.timeout].
  final Duration timeout;

  /// Whether requests go out through a browser, which sends its own
  /// `User-Agent` and refuses to let a page set one.
  final bool runsInBrowser;

  final http.Client _client;

  /// How many features Photon is asked for: more than are shown, since
  /// amenities that serve no food and repeats are dropped by
  /// [PhotonRestaurantMapper].
  static const String requestLimit = '20';

  @override
  Future<RestaurantSearchResult> search(
    String query, {
    required String language,
  }) async {
    final q = placeSearchQuery(query);
    if (q == null) return const RestaurantPlacesFound(<RestaurantPlace>[]);
    final uri = Uri.https(
      PhotonPlaceSearchService.host,
      '/api/',
      <String, Object>{
        'q': q,
        'limit': requestLimit,
        'lang': language == 'en' ? 'en' : 'default',
        'bbox': PhotonPlaceSearchService.israelBoundingBox,
        'osm_tag': 'amenity',
      },
    );

    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: <String, String>{
              'Accept': 'application/json',
              if (!runsInBrowser)
                'User-Agent': PhotonPlaceSearchService.photonUserAgent,
            },
          )
          .timeout(timeout);
    } on TimeoutException {
      return const RestaurantSearchFailed(PlaceSearchFailureReason.timeout);
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped
      // (issue #278). `services/` may not import dart:io to name them.
      return const RestaurantSearchFailed(PlaceSearchFailureReason.offline);
    }

    final status = response.statusCode;
    if (status == 429) {
      return const RestaurantSearchFailed(
        PlaceSearchFailureReason.rateLimited,
        statusCode: 429,
      );
    }
    if (status < 200 || status >= 300) {
      return RestaurantSearchFailed(
        PlaceSearchFailureReason.providerChanged,
        statusCode: status,
      );
    }
    final Object? decoded;
    try {
      // Photon sends `application/json` with no charset; JSON is UTF-8.
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return const RestaurantSearchFailed(
        PlaceSearchFailureReason.providerChanged,
      );
    }
    final places = PhotonRestaurantMapper.map(decoded);
    if (places == null) {
      return const RestaurantSearchFailed(
        PlaceSearchFailureReason.providerChanged,
      );
    }
    return RestaurantPlacesFound(List<RestaurantPlace>.unmodifiable(places));
  }
}
