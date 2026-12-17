/// One name per menu (issue #609): what a menu is called on the menu
/// screen, in its app bar and its browser-tab title, in the Recent list and
/// the text Share sends, and the small label under that name saying where
/// it came from.
///
/// The rule: the name a person or the restaurant gave it (a rename, the
/// opener's name, the menu's own); else, for a pasted or scanned menu, its
/// first dishes; else a website's host, or a platform's reference; and
/// only when nothing else is known, what its source is called. The label
/// under it names the source — "Wolt", "Scanned menu", "Pasted menu", a
/// website's host — and never repeats the name: a website named by its
/// host is labelled "Restaurant website".
///
/// A menu the map opened by its restaurant's place (`place/<id>`,
/// [isPlaceRef], issue #722) is the restaurant's: named by its stored
/// name, else "Unnamed restaurant" as the map calls it, and never by that
/// key, which is no address and no name.
library;

import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/utils/direction_isolate.dart';
import 'package:ketoclub/utils/menu_name.dart';
import 'package:ketoclub/utils/venue_route.dart';

/// The name [ref]'s menu goes by (issue #609): [name] when it has a
/// non-blank one; else, for a pasted or scanned menu, its first dishes
/// ([firstDishNames], with an ellipsis when [dishCount] says it lists
/// more), or what its [origin] is called when none is known; a website's
/// host; and a platform menu's reference, a Wolt slug in words
/// ([unnamedVenueName], issue #695). A menu opened by its restaurant's
/// place ([isPlaceRef], issue #722) with no name is "Unnamed restaurant",
/// as its pin is, never its store key.
String menuName(
  VenueRef ref,
  AppLocalizations l10n, {
  String? name,
  List<String> firstDishNames = const <String>[],
  int? dishCount,
  ScanOrigin origin = ScanOrigin.unknown,
}) {
  if (name != null && name.trim().isNotEmpty) return name;
  if (isPlaceRef(ref)) return l10n.mapUnnamedRestaurant;
  return switch (ref.source) {
    MenuSource.scan =>
      dishesTitle(firstDishNames, dishCount: dishCount) ??
          scanSourceName(origin, l10n),
    MenuSource.website => VenueRefResolver.websiteHost(ref) ?? ref.platformId,
    MenuSource.wolt ||
    MenuSource.tenbis ||
    MenuSource.tabit ||
    MenuSource.ontopo => unnamedVenueName(ref),
  };
}

/// What [ref]'s source is called (architecture.md §10): a platform's brand,
/// which does not translate and so is no l10n key; a website's own host
/// (D19), or "Restaurant website" for a website menu the map opened by its
/// restaurant's place, whose reference is no address (issue #722); and
/// for a pasted or scanned menu, which has no brand, the word for its
/// [origin].
String menuSourceName(
  VenueRef ref,
  AppLocalizations l10n, {
  ScanOrigin origin = ScanOrigin.unknown,
}) => switch (ref.source) {
  MenuSource.wolt => 'Wolt',
  MenuSource.tenbis => '10bis',
  MenuSource.tabit => 'Tabit',
  MenuSource.ontopo => 'Ontopo',
  MenuSource.scan => scanSourceName(origin, l10n),
  MenuSource.website =>
    VenueRefResolver.websiteHost(ref) ??
        (isPlaceRef(ref) ? l10n.sourceWebsite : ref.platformId),
};

/// What a menu kept under `MenuSource.scan` is called by its [origin]:
/// "Scanned menu", "Pasted menu", or, when nothing tells the two apart,
/// "Scanned or pasted menu".
String scanSourceName(ScanOrigin origin, AppLocalizations l10n) =>
    switch (origin) {
      ScanOrigin.pages => l10n.sourceScanned,
      ScanOrigin.paste => l10n.sourcePasted,
      ScanOrigin.unknown => l10n.sourceScanOrPaste,
    };

/// The small label under a menu called [title] (issue #609): its source
/// ([menuSourceName]) with the venue's [city] beside it when known — but
/// never [title] again. A website whose name is its host is labelled
/// "Restaurant website"; any other source named as its title is left out,
/// leaving the city alone, or null when there is no city either.
///
/// The city is direction-isolated (issue #638), by `sourceWithCity`'s own
/// marks or, alone, by [directionIsolated]: it is the one part of the
/// line that may be in the other language, and a Hebrew city in an
/// English line otherwise pulls the age's number to its far side.
String? menuSourceLabel(
  VenueRef ref,
  AppLocalizations l10n, {
  required String title,
  ScanOrigin origin = ScanOrigin.unknown,
  String? city,
}) {
  String? source = menuSourceName(ref, l10n, origin: origin);
  if (source == title) {
    source = ref.source == MenuSource.website ? l10n.sourceWebsite : null;
  }
  if (city == null || city.trim().isEmpty) return source;
  return source == null
      ? directionIsolated(city)
      : l10n.sourceWithCity(source, city);
}

/// A menu's line under its name: [label] (from [menuSourceLabel]) and
/// [when], or [when] alone when there is no label.
String menuSourceLine(String? label, String when, AppLocalizations l10n) =>
    label == null ? when : l10n.menuSourceLine(label, when);

/// Whether the menu [controller] has open for [ref] was photographed or
/// pasted, when [ref] is a scanned or pasted menu (issue #609):
/// [pagesHeld] says its pages are still in memory. [ScanOrigin.unknown]
/// for every other source.
ScanOrigin openMenuOrigin(
  MenuController controller,
  VenueRef ref, {
  bool pagesHeld = false,
}) => ref.source == MenuSource.scan
    ? ScanOrigin.of(controller.menu, pagesHeld: pagesHeld)
    : ScanOrigin.unknown;

/// The name the menu [controller] has open for [ref] goes by ([menuName]):
/// the menu's own, else the name the opener passed ([hintName]) until the
/// menu is opened and the name the visit history remembers after (#457),
/// else its first dishes, host, reference or source.
String openMenuName(
  MenuController controller,
  VenueRef ref,
  AppLocalizations l10n, {
  String? hintName,
  bool pagesHeld = false,
}) => menuName(
  ref,
  l10n,
  name:
      controller.venueName ??
      (controller.isOpened ? controller.historyName : hintName),
  firstDishNames: controller.firstDishNames,
  dishCount: controller.totalDishCount,
  origin: openMenuOrigin(controller, ref, pagesHeld: pagesHeld),
);
