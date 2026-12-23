import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';

/// Turns a Photon reply into restaurants (issue #651).
///
/// Pure and total: no HTTP, never throws. `PhotonRestaurantSearchService`
/// does the request; this file reads Photon's GeoJSON for places that
/// serve food, as `PhotonPlaceMapper` reads it for streets.
///
/// The rules, in order, for each element of `features`:
///
/// 1. Keep it only when `properties.countrycode` is `IL` in any case,
///    `properties.osm_key` is `amenity` and `properties.osm_value` is one
///    of [eatingPlaceValues], and `geometry.coordinates` is exactly
///    `[longitude, latitude]`, two finite numbers.
/// 2. Its name is `properties.name`, which must hold a letter; a place
///    with none is dropped. Its id is `osm:` and OpenStreetMap's own
///    (`osm_type` `N`, `W` or `R` as `node`, `way` or `relation`, then
///    `/` and the whole number `osm_id`); a feature with neither is
///    dropped.
/// 3. The city is `properties.city`, else `properties.district`, else
///    none. The address is `"<street> <number>, <city>"`, leaving out the
///    number when `properties.housenumber` is blank and the street when
///    `properties.street` holds no letter; just the city when there is no
///    street, and none at all when there is neither.
///
/// Then the places are deduplicated in Photon's order: one is skipped
/// when one already kept has the same id, or the same name (compared as
/// [RestaurantPlace.nameKey] reads it) within [nearDegrees] of it in
/// latitude and in longitude: OpenStreetMap often maps one restaurant
/// twice, as a point and as its building. The first
/// [restaurantSearchMaxResults] kept are returned.
abstract final class PhotonRestaurantMapper {
  /// How close, in degrees of latitude and of longitude each, two places
  /// with the same name must be to count as one (about 100 m north to
  /// south).
  static const double nearDegrees = 0.001;

  /// The `amenity` values that mark a place serving food or drink.
  static const Set<String> eatingPlaceValues = <String>{
    'restaurant',
    'cafe',
    'fast_food',
    'food_court',
    'bar',
    'pub',
    'biergarten',
    'ice_cream',
  };

  /// The restaurants in [decoded], a decoded Photon reply, or null when it
  /// is not one: not an object, or with no `features` list.
  ///
  /// A feature that breaks a rule above, including one that is not an
  /// object, is dropped; it does not fail the reply.
  static List<RestaurantPlace>? map(Object? decoded) {
    if (decoded is! Map<String, Object?>) return null;
    final features = decoded['features'];
    if (features is! List<Object?>) return null;
    final kept = <RestaurantPlace>[];
    for (final feature in features) {
      final place = _place(feature);
      if (place == null || kept.any((k) => _isSame(place, k))) continue;
      kept.add(place);
      if (kept.length == restaurantSearchMaxResults) break;
    }
    return kept;
  }

  static RestaurantPlace? _place(Object? feature) {
    if (feature is! Map<String, Object?>) return null;
    final properties = feature['properties'];
    final geometry = feature['geometry'];
    if (properties is! Map<String, Object?>) return null;
    if (geometry is! Map<String, Object?>) return null;

    final country = properties['countrycode'];
    if (country is! String || country.toUpperCase() != 'IL') return null;
    if (properties['osm_key'] != 'amenity') return null;
    if (!eatingPlaceValues.contains(properties['osm_value'])) return null;

    final coordinates = geometry['coordinates'];
    if (coordinates is! List<Object?> || coordinates.length != 2) return null;
    final longitude = coordinates[0];
    final latitude = coordinates[1];
    if (longitude is! num || latitude is! num) return null;
    if (!longitude.isFinite || !latitude.isFinite) return null;

    final name = _name(properties['name']);
    final id = _osmId(properties['osm_type'], properties['osm_id']);
    if (name == null || id == null) return null;

    final city = _text(properties['city']) ?? _text(properties['district']);
    final street = _name(properties['street']);
    final number = street == null ? null : _text(properties['housenumber']);
    final head = street == null
        ? null
        : (number == null ? street : '$street $number');
    final address = head == null
        ? city
        : (city == null ? head : '$head, $city');
    return RestaurantPlace(
      id: id,
      name: name,
      address: address,
      city: city,
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
    );
  }

  /// Whether [place] repeats [kept], one already kept.
  static bool _isSame(RestaurantPlace place, RestaurantPlace kept) {
    if (place.id == kept.id) return true;
    if (RestaurantPlace.nameKey(place.name) !=
        RestaurantPlace.nameKey(kept.name)) {
      return false;
    }
    return (place.latitude - kept.latitude).abs() <= nearDegrees &&
        (place.longitude - kept.longitude).abs() <= nearDegrees;
  }

  /// OpenStreetMap's id for a feature of [type] (`N`, `W`, `R`) numbered
  /// [number], as `osm:node/123`, or null when either is missing or
  /// malformed.
  static String? _osmId(Object? type, Object? number) {
    final kind = switch (type) {
      'N' => 'node',
      'W' => 'way',
      'R' => 'relation',
      _ => null,
    };
    if (kind == null || number is! int || number <= 0) return null;
    return 'osm:$kind/$number';
  }

  /// [value] trimmed when it is a non-blank string, else null.
  static String? _text(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// [value] as [_text] reads it when it holds a letter, in any script,
  /// else null.
  static String? _name(Object? value) {
    final text = _text(value);
    return text != null && _letter.hasMatch(text) ? text : null;
  }

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);
}
