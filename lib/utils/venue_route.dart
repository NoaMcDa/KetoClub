import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';

/// The route that opens [ref]'s menu: `/venue/{source}/{platformId}`, with
/// the platform id percent-encoded so a website's URL (architecture.md
/// D19) stays one path segment. `app.dart`'s `venueRefFromPath` reads it
/// back; a slug, a numeric id or a scan's hex id is unchanged by the
/// encoding.
///
/// **In a browser the address bar shows it decoded once** (issue #635):
/// Flutter's web engine runs `Uri.decodeComponent` over a route's name
/// before it writes the address, so a website's menu stands at
/// `/venue/website/https://cafe.co.il/menu?lang=he`. That is why the id is
/// encoded here and never written unescaped: decoded once, the encoded
/// form gives the site's address back character for character, where an
/// unescaped one would have the escapes of its own query string decoded.
/// `venueRefFromPath` reads both forms, and `generateRoute` names the
/// route with this one whichever it was given.
String venueRoutePath(VenueRef ref) =>
    '/venue/${ref.source.name}/${Uri.encodeComponent(ref.platformId)}';

/// The app's own address for [ref]'s menu when the app runs at [base], or
/// null when it has none: [base] is not a web address (a phone build), or
/// [ref] is a pasted or scanned menu, which only the device that keeps it
/// can open. A scanned menu the map opened by its restaurant's place
/// ([isPlaceRef]) has one: any device reads it from KetoClub's store by
/// that place (issue #738).
///
/// What a page that could not open a platform's menu offers to copy when
/// no link was pasted (issue #623): a deep link carries the venue's
/// reference alone, and a Wolt address built from it would name a city it
/// was never given.
String? appLinkFor(VenueRef ref, Uri base) {
  if (ref.source == MenuSource.scan && !isPlaceRef(ref)) return null;
  if (!base.isScheme('http') && !base.isScheme('https')) return null;
  return base.resolve(venueRoutePath(ref)).toString();
}

/// The tab a menu was opened from, which a page that could not open it
/// goes back to, by name (issue #623).
enum VenueOpener {
  /// The Explore tab, and every opener that says nothing else: a venue
  /// card, a pasted link, the Continue row, a deep link.
  explore,

  /// The Scan tab: its Website mode, a paste, a scan or a QR code.
  scan,

  /// The Map tab: a restaurant's pin, card, row or page (issue #792).
  map,
}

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
/// venue route's `arguments` (issue #307): the name a map card, the
/// Continue row or a Recent row shows, and the venue's city when known.
/// No documented menu payload names the venue, so without a hint the menu
/// header falls back to the slug. A deep link carries none.
///
/// A link the user pasted rides along as [link] (issue #606), so a menu
/// that cannot be opened here can offer the very link to copy, and the tab
/// it was opened from as [opener] (issue #623), so that page can go back
/// there and say so.
@immutable
final class VenueOpenHint {
  /// Creates a hint naming the venue [name] in [city], opened from [link]
  /// on the [opener] tab; [name], [city] and [link] may each be null.
  const new({
    this.name,
    this.city,
    this.link,
    this.opener = VenueOpener.explore,
  });

  /// The venue's display name, or null when the opener does not know it.
  final String? name;

  /// The venue's city, or null when the opener does not know it.
  final String? city;

  /// The link the user pasted to open the venue, or null when it was not
  /// opened from a pasted link.
  final String? link;

  /// The tab the venue was opened from; [VenueOpener.explore] when the
  /// opener says nothing else.
  final VenueOpener opener;

  @override
  bool operator ==(Object other) =>
      other is VenueOpenHint &&
      other.name == name &&
      other.city == city &&
      other.link == link &&
      other.opener == opener;

  @override
  int get hashCode => Object.hash(name, city, link, opener);

  @override
  String toString() =>
      'VenueOpenHint(name: $name, city: $city, link: $link, '
      'opener: ${opener.name})';
}

/// The Explore page's route (issue #653): the Wolt and 10bis list that
/// was the first tab before the restaurant map, now a page under the Map
/// tab. Named here, beside the venue route, so the menu screen's way back
/// can name it without importing the Explore screen.
const String exploreRoutePath = '/explore';
