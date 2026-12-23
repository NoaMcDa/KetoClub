import 'package:ketoclub/models/venue.dart';

/// Where a restaurant page's route begins (the read-only part of issue
/// #661): `/restaurant/{source}/{platformId}`.
const String restaurantRoutePrefix = '/restaurant/';

/// The route of [ref]'s restaurant page, the id percent-encoded as one
/// segment, as `venueRoutePath` writes a menu's.
String restaurantRoutePath(VenueRef ref) =>
    '$restaurantRoutePrefix${ref.source.name}/'
    '${Uri.encodeComponent(ref.platformId)}';

/// The restaurant [path] names, or null when it is no restaurant page's
/// route. Reads back what [restaurantRoutePath] writes, and the address
/// as a browser holds it, decoded once: everything after the source is
/// the id. Never throws.
VenueRef? restaurantRefFromPath(String path) {
  if (!path.startsWith(restaurantRoutePrefix)) return null;
  final rest = path.substring(restaurantRoutePrefix.length);
  final slash = rest.indexOf('/');
  if (slash <= 0) return null;
  final source = MenuSource.tryParse(rest.substring(0, slash));
  if (source == null) return null;
  var id = rest.substring(slash + 1);
  if (id.endsWith('/')) id = id.substring(0, id.length - 1);
  if (id.isEmpty) return null;
  if (id.contains('/')) return VenueRef(source: source, platformId: id);
  // A `%` that begins no escape makes `decodeComponent` throw an error,
  // not an exception: such an address is no restaurant's.
  if (_brokenEscape.hasMatch(id)) return null;
  final String decoded;
  try {
    decoded = Uri.decodeComponent(id);
  } on FormatException {
    return null;
  }
  if (decoded.isEmpty) return null;
  return VenueRef(source: source, platformId: decoded);
}

/// A `%` that begins no percent escape.
final RegExp _brokenEscape = RegExp('%(?![0-9A-Fa-f]{2})');
