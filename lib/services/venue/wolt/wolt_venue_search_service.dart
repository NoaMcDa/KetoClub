import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/venue/venue_search_service.dart';
import 'package:ketoclub/services/venue/wolt/wolt_venue_mapper.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/geo.dart';
import 'package:ketoclub/utils/wolt_headers.dart';

/// Searches Wolt's discovery endpoints for venues
/// (`phase2_discovery_research.md` §2, §5, issue #39).
///
/// This class does HTTP and the failure mapping only; turning a page into
/// venues is entirely [WoltVenueMapper]'s job, so a change to Wolt's JSON
/// shape never touches this file.
///
/// **Phones only (architecture.md D39).** A phone calls Wolt itself —
/// `GET consumer-api.wolt.com/v1/pages/restaurants?lat=&lon=` and
/// `POST restaurant-api.wolt.com/v1/pages/search` — with the header set
/// wolt.com itself sends (§2.2), including a browser `User-Agent`.
/// KetoClub's backend no longer searches Wolt for anyone, and Wolt grants
/// CORS only to wolt.com, so in a browser ([runsInBrowser]) nothing is
/// sent and the search answers [VenueSearchFailureReason.blockedByBrowser]
/// at once.
final class WoltVenueSearchService implements VenueSearchService {
  /// Creates a service that sends its requests through [client].
  ///
  /// [runsInBrowser] defaults to [kIsWeb] and exists so a test can
  /// exercise the browser rule on any platform. [random] is the source of
  /// the per-instance web client id and defaults to [Random.secure];
  /// nothing is drawn from it until the first direct request, so the
  /// constructor performs no work at all.
  new({
    required http.Client client,
    this.runsInBrowser = kIsWeb,
    Random? random,
  })
    // The fields are private and the parameters are not, so initializing
    // formals are not available.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason as above: a private field, a public parameter name.
       // ignore: prefer_initializing_formals
       _random = random;

  /// How long a search waits for an answer before reporting
  /// [VenueSearchFailureReason.timeout]; the same budget as the menu
  /// adapter's.
  static const Duration _timeout = Duration(seconds: 15);

  final http.Client _client;

  final Random? _random;

  /// Whether requests would go out through a browser, where a call to
  /// Wolt is refused by CORS, so none is sent.
  final bool runsInBrowser;

  /// The `x-wolt-web-clientid` value: a random UUID generated once per
  /// service instance, the way wolt.com keeps one per browser.
  ///
  /// Deliberately **not** KetoClub's install id, which is sent to
  /// KetoClub's backend and nowhere else (D12,
  /// `phase2_discovery_research.md` §2.2).
  late final String _webClientId = woltWebClientId(_random ?? Random.secure());

  /// False in a browser ([runsInBrowser]), where nothing is ever sent.
  @override
  bool get isAvailable => !runsInBrowser;

  @override
  Future<VenueSearchResult> nearby({
    required double latitude,
    required double longitude,
    required String language,
  }) async {
    if (runsInBrowser) {
      return const VenueSearchFailed(VenueSearchFailureReason.blockedByBrowser);
    }
    final uri = Uri.https('consumer-api.wolt.com', '/v1/pages/restaurants', {
      'lat': '$latitude',
      'lon': '$longitude',
    });
    final result = await _send(
      () => _client.get(uri, headers: _headers(language, isPost: false)),
    );
    return _sorted(result, latitude, longitude);
  }

  @override
  Future<VenueSearchResult> byName(
    String query, {
    required String language,
    double? latitude,
    double? longitude,
  }) async {
    final q = _clip(query.trim());
    if (q.isEmpty) return const VenuesFound(<Venue>[]);
    if (runsInBrowser) {
      return const VenueSearchFailed(VenueSearchFailureReason.blockedByBrowser);
    }
    final hasPosition = latitude != null && longitude != null;
    final body = <String, Object?>{
      'q': q,
      'target': 'venues',
      if (hasPosition) 'lat': latitude,
      if (hasPosition) 'lon': longitude,
    };
    final result = await _send(
      () => _client.post(
        Uri.https('restaurant-api.wolt.com', '/v1/pages/search'),
        headers: _headers(language, isPost: true),
        body: jsonEncode(body),
      ),
    );
    if (latitude == null || longitude == null) return result;
    return _sorted(result, latitude, longitude);
  }

  /// The request headers: §2.2's web set ([woltWebHeaders]), sent only
  /// natively (a browser sends nothing), where the User-Agent is ours to
  /// set.
  Map<String, String> _headers(String language, {required bool isPost}) =>
      <String, String>{
        'Accept': 'application/json',
        if (isPost) 'Content-Type': 'application/json',
        ...woltWebHeaders(language: language, webClientId: _webClientId),
      };

  /// Sends one request and maps every outcome to a result. Never throws.
  Future<VenueSearchResult> _send(
    Future<http.Response> Function() request,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(_timeout);
    } on TimeoutException {
      return const VenueSearchFailed(VenueSearchFailureReason.timeout);
    } on Exception {
      // http.ClientException, and what IOClient lets through unwrapped: a
      // TLS HandshakeException, a SocketException while the body is read
      // (issue #278). `services/` may not import dart:io to name them.
      return const VenueSearchFailed(VenueSearchFailureReason.offline);
    }

    final statusCode = response.statusCode;
    if (statusCode == 429) {
      return const VenueSearchFailed(VenueSearchFailureReason.rateLimited);
    }
    if (statusCode < 200 || statusCode >= 300) {
      return VenueSearchFailed(
        VenueSearchFailureReason.platformChanged,
        statusCode: statusCode,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      return const VenueSearchFailed(VenueSearchFailureReason.platformChanged);
    }
    if (decoded is! Map<String, Object?>) {
      return const VenueSearchFailed(VenueSearchFailureReason.platformChanged);
    }
    final venues = WoltVenueMapper.map(decoded);
    if (venues == null) {
      return const VenueSearchFailed(VenueSearchFailureReason.platformChanged);
    }
    return VenuesFound(List<Venue>.unmodifiable(venues));
  }

  /// [result] with its venues nearest first from ([latitude],
  /// [longitude]); a failure is returned unchanged.
  static VenueSearchResult _sorted(
    VenueSearchResult result,
    double latitude,
    double longitude,
  ) => switch (result) {
    VenuesFound(:final venues) => VenuesFound(
      List<Venue>.unmodifiable(
        sortNearestFirst(venues, latitude: latitude, longitude: longitude),
      ),
    ),
    VenueSearchFailed() => result,
  };

  /// [query] cut to [venueSearchMaxQueryLength] characters (Unicode code
  /// points).
  static String _clip(String query) {
    final runes = query.runes;
    if (runes.length <= venueSearchMaxQueryLength) return query;
    return String.fromCharCodes(runes.take(venueSearchMaxQueryLength)).trim();
  }
}
