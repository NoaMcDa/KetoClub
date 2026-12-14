import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/venue.dart';

/// The route that opens [ref]'s menu: `/venue/{source}/{platformId}`, with
/// the platform id percent-encoded so a website's URL (architecture.md
/// D19) stays one path segment. `app.dart`'s `venueRefFromPath` reads it
/// back; a slug, a numeric id or a scan's hex id is unchanged by the
/// encoding.
String venueRoutePath(VenueRef ref) =>
    '/venue/${ref.source.name}/${Uri.encodeComponent(ref.platformId)}';

/// What a platform venue reads as when nothing names it (issue #695): a
/// Wolt slug in words, `bon-bon-hertzliya` → `Bon Bon Hertzliya`, since no
/// Wolt menu payload names the venue and a pasted link carries no
/// [VenueOpenHint]; any other platform id (a 10bis number) unchanged.
///
/// Display only: it is a guess at the name, so it is never written to the
/// visit history or the shared menu store, and a real name (a card's hint,
/// a rename) replaces it wherever one is known.
String unnamedVenueName(VenueRef ref) {
  if (ref.source != MenuSource.wolt) return ref.platformId;
  final name = ref.platformId
      .split('-')
      .where((word) => word.isNotEmpty)
      .map((word) => word[0].toUpperCase() + word.substring(1))
      .join(' ');
  return name.isEmpty ? ref.platformId : name;
}

/// What the screen that opens a venue already knows about it, passed as the
/// venue route's `arguments` (issue #307): the name a venue card or a Recent
/// row shows, and the venue's city when known. No documented menu payload
/// names the venue, so without a hint the menu header falls back to the
/// slug. A deep link carries none.
@immutable
final class VenueOpenHint {
  /// Creates a hint naming the venue [name] in [city]; either may be null.
  const new({this.name, this.city});

  /// The venue's display name, or null when the opener does not know it.
  final String? name;

  /// The venue's city, or null when the opener does not know it.
  final String? city;

  @override
  bool operator ==(Object other) =>
      other is VenueOpenHint && other.name == name && other.city == city;

  @override
  int get hashCode => Object.hash(name, city);

  @override
  String toString() => 'VenueOpenHint(name: $name, city: $city)';
}
