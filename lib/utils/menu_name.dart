/// The parts of a menu's name that need no words of the interface (issue
/// #609): the first dishes a menu no one named is called by, and whether a
/// menu kept under `MenuSource.scan` was photographed or pasted.
///
/// `widgets/menu_name_copy.dart` turns these into the one name every
/// screen gives a menu. Pure.
library;

import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/utils/dish_kind.dart';

/// How many dish names a menu no one named is called by.
const int menuNameDishCount = 2;

/// The names of [menu]'s first [menuNameDishCount] dishes, trimmed, skipping
/// blanks and a restaurant's notice lines (#445): what a pasted or scanned
/// menu, which no platform names, is called (issues #591, #609), so two of
/// them read apart. [kinds] is [dishKindsOf] of [menu] when the caller has
/// it already.
List<String> firstDishNamesOf(Menu menu, {Map<String, DishKind>? kinds}) {
  final kindOf = kinds ?? dishKindsOf(menu);
  return <String>[
    for (final dish in menu.allDishes)
      if (kindOf[dish.id] != DishKind.notice && dish.name.trim().isNotEmpty)
        dish.name.trim(),
  ].take(menuNameDishCount).toList(growable: false);
}

/// What starts a dish's ingredient list after its name, on the one line a
/// pasted or scanned menu gives a dish: a dash with a space on either
/// side, a colon, an opening bracket, a comma or a vertical bar. A hyphen
/// or a maqaf inside a word ("קפה-מאפה", "בית־קפה") starts nothing.
final RegExp _ingredientListStart = RegExp(r'\s[-–—־]\s|[:(\[,|]');

/// [name] without the ingredient list a menu wrote after it (issue #624):
/// "סלט יווני - עגבניות, מלפפון, פטה" is "סלט יווני". The whole of [name],
/// trimmed, when nothing is left before the list.
String dishNameOnly(String name) {
  final start = _ingredientListStart.firstMatch(name)?.start;
  if (start == null) return name.trim();
  final only = name.substring(0, start).trim();
  return only.isEmpty ? name.trim() : only;
}

/// A menu no one named, called by its first dishes [names], with an
/// ellipsis when it lists more than those ([dishCount]); null when [names]
/// is empty.
///
/// The dishes' names only, never their ingredient lists ([dishNameOnly],
/// issue #624): a menu's name is read in a row, a title and a tab, and two
/// ingredient lists made it three lines of commas.
String? dishesTitle(List<String> names, {int? dishCount}) {
  if (names.isEmpty) return null;
  final more = (dishCount ?? names.length) > names.length;
  return '${names.map(dishNameOnly).join(', ')}${more ? '…' : ''}';
}

/// Where a menu kept under `MenuSource.scan` came from: both a scan and a
/// paste are addressed by their dishes' fingerprint (D23), so only the
/// dishes, or the pages still in memory, tell the two apart.
enum ScanOrigin {
  /// Photographed or picked pages, or a PDF: the server reads them, and
  /// every dish it reads carries its page (D22).
  pages,

  /// Text pasted into the Scan tab: no dish carries a page (D18).
  paste,

  /// Nothing on hand tells the two apart: the menu has not loaded yet, or
  /// is no longer on this device.
  unknown;

  /// The origin [menu] shows: [pages] when any dish carries its page or
  /// [pagesHeld] says the pages are still in memory, [paste] for dishes
  /// with no page, [unknown] with no dish to go by.
  static ScanOrigin of(Menu? menu, {bool pagesHeld = false}) {
    if (pagesHeld) return pages;
    if (menu == null) return unknown;
    final dishes = menu.allDishes;
    if (dishes.isEmpty) return unknown;
    return dishes.any((dish) => dish.page != null) ? pages : paste;
  }
}
