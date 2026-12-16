import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/venue.dart';

/// A place the user can choose to look around instead of the device's own
/// position (issue #443): a city KetoClub knows by name, with the
/// coordinates a nearby search is made at.
///
/// Its names are data, not UI copy: a proper noun in each of the two UI
/// languages, read through [nameFor]. That is why they live here and not in
/// the ARB files, the same exception the keto vocabulary makes
/// (architecture.md §12).
@immutable
final class KnownPlace {
  /// Creates a place addressed by [id], named [nameEn] and [nameHe], at
  /// [latitude] and [longitude] in degrees.
  const new({
    required this.id,
    required this.nameEn,
    required this.nameHe,
    required this.latitude,
    required this.longitude,
  });

  /// A stable identifier, lower-case ASCII with hyphens: what
  /// `AppSettings.discoveryPlaceId` stores. Never shown, and never reused
  /// for another place.
  final String id;

  /// The place's name in English.
  final String nameEn;

  /// The place's name in Hebrew.
  final String nameHe;

  /// The latitude of the place's approximate centre, in degrees.
  final double latitude;

  /// The longitude of the place's approximate centre, in degrees.
  final double longitude;

  /// The name to show in the UI language [languageCode]: [nameHe] for
  /// `he`, [nameEn] for anything else.
  String nameFor(String languageCode) => languageCode == 'he' ? nameHe : nameEn;

  @override
  bool operator ==(Object other) =>
      other is KnownPlace &&
      other.id == id &&
      other.nameEn == nameEn &&
      other.nameHe == nameHe &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(id, nameEn, nameHe, latitude, longitude);

  @override
  String toString() => 'KnownPlace($id)';
}

/// A street, or an address on one, that a street search found (issue
/// #449): what the user can choose to look around instead of a city.
///
/// Unlike a [KnownPlace] it is not bundled data but an answer from a
/// geocoder, so its [label] is shown as the geocoder wrote it — in the
/// language the search was made in, most often Hebrew — and only
/// [label], [latitude] and [longitude] are kept on the device once it is
/// chosen ([toJson]). [city] is for display while choosing and is not
/// stored.
@immutable
final class StreetPlace {
  /// Creates a street labelled [label], in [city] when known, at
  /// [latitude] and [longitude] in degrees.
  const new({
    required this.label,
    required this.latitude,
    required this.longitude,
    this.city,
  });

  /// Reads a street written by [toJson], or a search answer carrying
  /// `label`, `latitude`, `longitude` and an optional `city`.
  ///
  /// Returns null, never throws, when `label` is not a non-blank string,
  /// or either coordinate is not a finite number within its range. A
  /// `city` that is not a non-blank string reads as null.
  static StreetPlace? tryFrom(Map<String, Object?> json) {
    final label = json['label'];
    final latitude = json['latitude'];
    final longitude = json['longitude'];
    if (label is! String || label.trim().isEmpty) return null;
    if (latitude is! num || longitude is! num) return null;
    final lat = latitude.toDouble();
    final lon = longitude.toDouble();
    if (!lat.isFinite || !lon.isFinite) return null;
    if (lat.abs() > 90 || lon.abs() > 180) return null;
    final city = json['city'];
    return StreetPlace(
      label: label.trim(),
      city: city is String && city.trim().isNotEmpty ? city.trim() : null,
      latitude: lat,
      longitude: lon,
    );
  }

  /// What is shown for the street: `"<street> <number>, <city>"`, without
  /// the number or the city when the geocoder had none.
  final String label;

  /// The city the street is in, when the geocoder named one.
  final String? city;

  /// The latitude of the street or address, in degrees.
  final double latitude;

  /// The longitude of the street or address, in degrees.
  final double longitude;

  /// The stored form: [label], [latitude] and [longitude] only.
  Map<String, Object?> toJson() => <String, Object?>{
    'label': label,
    'latitude': latitude,
    'longitude': longitude,
  };

  @override
  bool operator ==(Object other) =>
      other is StreetPlace &&
      other.label == label &&
      other.city == city &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(label, city, latitude, longitude);

  // Never the label: a street the user chose is where they are looking,
  // and a toString reaches logs and test output.
  @override
  String toString() => 'StreetPlace(…)';
}

/// The southern edge of the area a restaurant on KetoClub's map may lie
/// in, in degrees of latitude (issue #651): the backend's Israel box
/// (#652), which is also the street search's.
const double mapAreaMinLatitude = 29.4;

/// The northern edge of the map's area, in degrees of latitude.
const double mapAreaMaxLatitude = 33.4;

/// The western edge of the map's area, in degrees of longitude.
const double mapAreaMinLongitude = 34.2;

/// The eastern edge of the map's area, in degrees of longitude.
const double mapAreaMaxLongitude = 35.9;

/// Whether [ref] addresses a menu by the restaurant it is on the map at
/// (issue #722): the shared menu store's key for a place's menu,
/// `place/<id>` ([RestaurantPlace.storeKey]), under a source the store
/// keeps, which is how a map pin opens it (D46, D48).
///
/// Such a menu's restaurant is already named and placed: it is called by
/// the restaurant's stored name, never by this key, and is never asked
/// "Which restaurant is this?" again. No other reference starts so: a scan
/// is a hex fingerprint (D23) and a website an `http(s)` address (D19).
bool isPlaceRef(VenueRef ref) =>
    (ref.source == MenuSource.scan || ref.source == MenuSource.website) &&
    ref.platformId.startsWith(RestaurantPlace.storeKeyPrefix);

/// The restaurant a menu belongs to, as the user picked it after a scan,
/// a paste or a website menu (issue #651): its name, address and
/// coordinates, and an [id] two people picking the same restaurant share.
///
/// Either a place a restaurant search found ([id] `osm:<type>/<number>`,
/// OpenStreetMap's own id) or one the user added by hand
/// ([RestaurantPlace.byHand], [id] starting [byHandIdPrefix]). It is kept
/// on the device beside the menu's visit ([toJson]) and sent with the
/// menu to the shared menu store only when the user shares it.
@immutable
final class RestaurantPlace {
  /// Creates the place [id], named [name], at [latitude] and [longitude]
  /// in degrees, at [address] in [city] when either is known.
  const new({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.address,
    this.city,
  });

  /// A place the user added by hand (issue #651): [name], at the street
  /// or address [street] a street search found.
  ///
  /// Its [id] is [byHandIdPrefix], the street's coordinates to five
  /// decimals (about a metre) and a hash of the name as [nameKey] reads
  /// it, so two people who add the same restaurant by hand at the same
  /// street search answer share one id. [name] is trimmed and its runs of
  /// white space collapsed.
  // ignore: unnecessary_type_name_in_constructor
  factory RestaurantPlace.byHand({
    required String name,
    required StreetPlace street,
  }) {
    final cleanName = name.trim().replaceAll(_spaces, ' ');
    final lat = street.latitude.toStringAsFixed(5);
    final lon = street.longitude.toStringAsFixed(5);
    final hash = _nameHash(nameKey(cleanName));
    return RestaurantPlace(
      id: '$byHandIdPrefix$lat,$lon:$hash',
      name: cleanName,
      address: street.label,
      city: street.city,
      latitude: street.latitude,
      longitude: street.longitude,
    );
  }

  /// Reads a place written by [toJson].
  ///
  /// Returns null, never throws, when `id` or `name` is not a non-blank
  /// string or a coordinate is not a finite number within its range. An
  /// `address` or `city` that is not a non-blank string reads as null.
  static RestaurantPlace? tryFrom(Map<String, Object?> json) {
    final id = _text(json['id']);
    final name = _text(json['name']);
    final latitude = json['latitude'];
    final longitude = json['longitude'];
    if (id == null || name == null) return null;
    if (latitude is! num || longitude is! num) return null;
    final lat = latitude.toDouble();
    final lon = longitude.toDouble();
    if (!lat.isFinite || !lon.isFinite) return null;
    if (lat.abs() > 90 || lon.abs() > 180) return null;
    return RestaurantPlace(
      id: id,
      name: name,
      address: _text(json['address']),
      city: _text(json['city']),
      latitude: lat,
      longitude: lon,
    );
  }

  /// What starts the [id] of a place added by hand.
  static const String byHandIdPrefix = 'hand:';

  /// What starts the shared menu store's key for a menu of a place
  /// ([storeKey]).
  static const String storeKeyPrefix = 'place/';

  /// The longest [id] the shared menu store keeps (#652's `place_id`).
  static const int maxIdLength = 200;

  /// [name] as two spellings of one restaurant compare: trimmed, lower
  /// case, runs of white space as one space.
  static String nameKey(String name) =>
      name.trim().toLowerCase().replaceAll(_spaces, ' ');

  /// The place's own id: `osm:node/123` for an OpenStreetMap place, or
  /// [byHandIdPrefix] and the rest [RestaurantPlace.byHand] describes.
  final String id;

  /// The restaurant's name, as the search found it or the user typed it.
  final String name;

  /// The street address, `"<street> <number>, <city>"`, when known.
  final String? address;

  /// The city the restaurant is in, when known.
  final String? city;

  /// The restaurant's latitude, in degrees.
  final double latitude;

  /// The restaurant's longitude, in degrees.
  final double longitude;

  /// Whether the user added this place by hand rather than picking it
  /// from a search.
  bool get isByHand => id.startsWith(byHandIdPrefix);

  /// Whether the place lies in the area KetoClub's map covers (the
  /// backend refuses coordinates outside it) and its [id] fits the store.
  bool get canGoOnMap =>
      latitude >= mapAreaMinLatitude &&
      latitude <= mapAreaMaxLatitude &&
      longitude >= mapAreaMinLongitude &&
      longitude <= mapAreaMaxLongitude &&
      id.length <= maxIdLength;

  /// The key the shared menu store keeps this place's menu under, in place
  /// of the menu's own reference (issue #651): `place/<id>`, so every menu
  /// of one restaurant lands on one row, one pin on the map.
  String get storeKey => '$storeKeyPrefix$id';

  /// The stored form: every field, an unknown [address] or [city] left
  /// out.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'address': ?address,
    'city': ?city,
    'latitude': latitude,
    'longitude': longitude,
  };

  @override
  bool operator ==(Object other) =>
      other is RestaurantPlace &&
      other.id == id &&
      other.name == name &&
      other.address == address &&
      other.city == city &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(id, name, address, city, latitude, longitude);

  // Never the name or the address: where the user ate reaches no log.
  @override
  String toString() => 'RestaurantPlace(…)';

  static final RegExp _spaces = RegExp(r'\s+');

  /// [value] trimmed when it is a non-blank string, else null.
  static String? _text(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Eight hex digits of a 31-multiplier rolling hash of [key]'s UTF-16
  /// code units, kept under 2^30 so it is exact on the web too.
  static String _nameHash(String key) {
    var hash = 17;
    for (final unit in key.codeUnits) {
      hash = (hash * 31 + unit) & 0x3fffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
