import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/venue.dart';

/// A box on the map, in degrees: what the backend's restaurants route
/// asks for (issue #653), in GeoJSON's order, west, south, east, north.
@immutable
final class MapArea {
  /// Creates the box from its four edges, in degrees.
  const new({
    required this.west,
    required this.south,
    required this.east,
    required this.north,
  });

  /// The western edge: the smallest longitude.
  final double west;

  /// The southern edge: the smallest latitude.
  final double south;

  /// The eastern edge: the largest longitude.
  final double east;

  /// The northern edge: the largest latitude.
  final double north;

  /// This box as the backend reads it (`west,south,east,north`), clamped
  /// to the world: longitudes within -180..180, latitudes within -90..90,
  /// each edge to six decimals, which is about ten centimetres.
  String get bboxParameter {
    String edge(double value, double limit) =>
        value.clamp(-limit, limit).toStringAsFixed(6);
    return '${edge(west, 180)},${edge(south, 90)},'
        '${edge(east, 180)},${edge(north, 90)}';
  }

  /// Whether [latitude] and [longitude] lie inside this box, edges included.
  bool contains(double latitude, double longitude) =>
      latitude >= south &&
      latitude <= north &&
      longitude >= west &&
      longitude <= east;

  @override
  bool operator ==(Object other) =>
      other is MapArea &&
      other.west == west &&
      other.south == south &&
      other.east == east &&
      other.north == north;

  @override
  int get hashCode => Object.hash(west, south, east, north);

  @override
  String toString() => 'MapArea($bboxParameter)';
}

/// A restaurant's food-only verdict counts as the backend answers them
/// (D21): the numbers `VerdictCounts` holds on the device, read from the
/// stored analysis on the server.
@immutable
final class RestaurantCounts {
  /// Creates the counts; [hiddenCarbYellow] is part of [yellow].
  const new({
    required this.green,
    required this.yellow,
    required this.hiddenCarbYellow,
    required this.red,
  });

  /// Reads the backend's `{green, yellow, hidden_carb_yellow, red}`, or
  /// null when any is not a whole number of zero or more, or the
  /// hidden-carb part is larger than [yellow]. Never throws.
  static RestaurantCounts? tryFrom(Map<String, Object?> json) {
    final green = json['green'];
    final yellow = json['yellow'];
    final hidden = json['hidden_carb_yellow'];
    final red = json['red'];
    if (green is! int || yellow is! int || hidden is! int || red is! int) {
      return null;
    }
    if (green < 0 || yellow < 0 || hidden < 0 || red < 0) return null;
    if (hidden > yellow) return null;
    return RestaurantCounts(
      green: green,
      yellow: yellow,
      hiddenCarbYellow: hidden,
      red: red,
    );
  }

  /// Food dishes to order as they are.
  final int green;

  /// Food dishes to order with changes, hidden-carb ones included.
  final int yellow;

  /// The part of [yellow] demoted from green by a hidden-carb flag.
  final int hiddenCarbYellow;

  /// Food dishes to skip.
  final int red;

  @override
  bool operator ==(Object other) =>
      other is RestaurantCounts &&
      other.green == green &&
      other.yellow == yellow &&
      other.hiddenCarbYellow == hiddenCarbYellow &&
      other.red == red;

  @override
  int get hashCode => Object.hash(green, yellow, hiddenCarbYellow, red);

  @override
  String toString() =>
      'RestaurantCounts($green, $yellow ($hiddenCarbYellow), $red)';
}

/// One restaurant on the map (issue #653): a menu someone scanned, pasted
/// or read from a website, stored on Komeet's backend with coordinates
/// (its restaurants route, `RestaurantSummary`).
///
/// Carries nothing that names who added it: the backend answers no such
/// field.
@immutable
final class Restaurant {
  /// Creates a restaurant.
  const new({
    required this.ref,
    required this.latitude,
    required this.longitude,
    this.dishCount,
    this.lastSeenAt,
    this.pinGreenCount,
    this.name,
    this.city,
    this.address,
    this.placeId,
    this.score,
    this.counts,
    this.fit,
  });

  /// Reads one `RestaurantSummary` (snake_case), or null when its source,
  /// id, coordinates, dish count or time is missing or malformed. A field
  /// the map can do without (name, city, address, place id) reads as null
  /// when it is not a non-blank string; a score outside 0..10 or counts
  /// that do not read drop both, since the backend sends them together; a
  /// [fit] that does not read is null.
  /// Never throws.
  static Restaurant? tryFrom(Map<String, Object?> json) {
    final rawSource = json['source'];
    final platformId = json['platform_id'];
    final latitude = json['latitude'];
    final longitude = json['longitude'];
    final dishCount = json['dish_count'];
    final lastSeen = json['last_seen_at'];
    if (rawSource is! String || platformId is! String) return null;
    final source = MenuSource.tryParse(rawSource);
    if (source == null || platformId.isEmpty) return null;
    if (latitude is! num || longitude is! num) return null;
    final lat = latitude.toDouble();
    final lon = longitude.toDouble();
    if (!lat.isFinite || !lon.isFinite) return null;
    if (lat.abs() > 90 || lon.abs() > 180) return null;
    if (dishCount is! int || dishCount < 0) return null;
    if (lastSeen is! String) return null;
    final lastSeenAt = DateTime.tryParse(lastSeen);
    if (lastSeenAt == null) return null;

    final rawScore = json['score'];
    final rawCounts = json['counts'];
    final counts = rawCounts is Map<String, Object?>
        ? RestaurantCounts.tryFrom(rawCounts)
        : null;
    final score = rawScore is num ? rawScore.toDouble() : null;
    final scored =
        counts != null &&
        score != null &&
        score.isFinite &&
        score >= 0 &&
        score <= 10;

    return Restaurant(
      ref: VenueRef(source: source, platformId: platformId),
      name: _text(json['name']),
      city: _text(json['city']),
      address: _text(json['address']),
      placeId: _text(json['place_id']),
      latitude: lat,
      longitude: lon,
      score: scored ? score : null,
      counts: scored ? counts : null,
      dishCount: dishCount,
      lastSeenAt: lastSeenAt,
      fit: MenuFit.tryFrom(json['fit']),
    );
  }

  /// Where the menu came from and its id there: the menu route's address.
  final VenueRef ref;

  /// The restaurant's name as the person who added it gave it, or null.
  final String? name;

  /// The city it is in, or null.
  final String? city;

  /// Its street address, or null.
  final String? address;

  /// The maps service's id for the place, or null.
  final String? placeId;

  /// The latitude, in degrees.
  final double latitude;

  /// The longitude, in degrees.
  final double longitude;

  /// The food-only keto score out of 10, or null with no analysis the
  /// backend can read. From the restaurants route it is null exactly when
  /// [counts] is; a map tile's pin (D48) carries a score with no counts.
  final double? score;

  /// The food-only verdict counts, or null: with no [score], and always for
  /// a map tile's pin, which carries only [pinGreenCount] (D48).
  final RestaurantCounts? counts;

  /// The food dishes to order as they are, as a map tile's pin carries
  /// them without the other counts (D48), or null when [counts] holds
  /// them or there is no analysis.
  final int? pinGreenCount;

  /// How many dishes the stored menu holds, of every kind; null for a map
  /// tile's pin, which does not say (D48).
  final int? dishCount;

  /// When the menu was last sent to the store; null for a map tile's pin,
  /// which does not say (D48).
  final DateTime? lastSeenAt;

  /// How its dishes suit each dietary preference (D64), or null when the
  /// server has not read their facts. The map shows it in place of
  /// [score] when the person chose anything but keto alone, and counts
  /// [score] from it where facts answer keto too (D82).
  final MenuFit? fit;

  /// The food dishes to order as they are, from [counts] or, for a map
  /// tile's pin, [pinGreenCount]; zero when neither is known. What the
  /// map's "order as-is" filter reads.
  int get greenCount => counts?.green ?? pinGreenCount ?? 0;

  /// This restaurant with [fit] in place of its own.
  Restaurant withFit(MenuFit? fit) => _copy(fit, score, counts);

  /// This restaurant with [score] and [counts] in place of its own.
  Restaurant withScore(double score, RestaurantCounts counts) =>
      _copy(fit, score, counts);

  Restaurant _copy(MenuFit? fit, double? score, RestaurantCounts? counts) =>
      Restaurant(
        ref: ref,
        name: name,
        city: city,
        address: address,
        placeId: placeId,
        latitude: latitude,
        longitude: longitude,
        score: score,
        counts: counts,
        pinGreenCount: pinGreenCount,
        dishCount: dishCount,
        lastSeenAt: lastSeenAt,
        fit: fit,
      );

  @override
  bool operator ==(Object other) =>
      other is Restaurant &&
      other.ref == ref &&
      other.name == name &&
      other.city == city &&
      other.address == address &&
      other.placeId == placeId &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.score == score &&
      other.counts == counts &&
      other.pinGreenCount == pinGreenCount &&
      other.dishCount == dishCount &&
      other.lastSeenAt == lastSeenAt &&
      other.fit == fit;

  @override
  int get hashCode => Object.hash(
    ref,
    name,
    city,
    address,
    placeId,
    latitude,
    longitude,
    score,
    counts,
    pinGreenCount,
    dishCount,
    lastSeenAt,
    fit,
  );

  @override
  String toString() => 'Restaurant(${ref.cacheKey}, $name, $score)';
}

/// One restaurant with its stored menu and the analysis its counts were
/// read from (the restaurants route's one-restaurant read).
@immutable
final class RestaurantDetail {
  /// Creates the detail of [restaurant].
  const new({
    required this.restaurant,
    required this.menu,
    required this.analysis,
  });

  /// Reads a `RestaurantResponse`, or null when its summary part does not
  /// read ([Restaurant.tryFrom]). A stored menu that does not read is a
  /// null [menu]; an analysis that does not read, or that comes with no
  /// menu that reads, is a null [analysis]. Never throws.
  static RestaurantDetail? tryFrom(Map<String, Object?> json) {
    final restaurant = Restaurant.tryFrom(json);
    if (restaurant == null) return null;
    final rawMenu = json['menu'];
    final menu = rawMenu is Map<String, Object?> ? Menu.tryFrom(rawMenu) : null;
    final rawAnalysis = json['analysis'];
    final analysis = menu != null && rawAnalysis is Map<String, Object?>
        ? MenuAnalysed.tryFrom(rawAnalysis)
        : null;
    return RestaurantDetail(
      restaurant: restaurant,
      menu: menu,
      analysis: analysis,
    );
  }

  /// The restaurant's summary, as the map shows it.
  final Restaurant restaurant;

  /// The stored menu, or null when it could not be read.
  final Menu? menu;

  /// The stored analysis, or null when there is none this build reads.
  final MenuAnalysed? analysis;

  /// The stored [menu] as the device keeps it under [ref], the reference it
  /// was opened by (a map pin's, D48, or a menu link's, issue #736),
  /// whatever reference the menu was sent with; null when there is no
  /// [menu] this build reads.
  Menu? menuAs(VenueRef ref) {
    final stored = menu;
    if (stored == null) return null;
    if (stored.venueRef == ref) return stored;
    return Menu(
      venueRef: ref,
      currency: stored.currency,
      fetchedAt: stored.fetchedAt,
      categories: stored.categories,
      venueName: stored.venueName,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RestaurantDetail &&
      other.restaurant == restaurant &&
      other.menu == menu &&
      other.analysis == analysis;

  @override
  int get hashCode => Object.hash(restaurant, menu, analysis);
}

/// [value] trimmed when it is a non-blank string, else null.
String? _text(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
