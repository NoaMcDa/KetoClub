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
///
/// A menu read from photographed or PDF pages (a dish carries its page,
/// D22) is named by its first lines that hold words ([holdsWords], issue
/// #628): the first lines a reader gives are often a logo, a heading or a
/// misread fragment, not a dish. Such a line loses the marks at its ends
/// ([_trimmedLine]). When fewer than [menuNameDishCount] lines hold words,
/// the first other lines fill in, so a menu is never left without a name
/// it had.
List<String> firstDishNamesOf(Menu menu, {Map<String, DishKind>? kinds}) {
  final kindOf = kinds ?? dishKindsOf(menu);
  final dishes = menu.allDishes;
  final names = <String>[
    for (final dish in dishes)
      if (kindOf[dish.id] != DishKind.notice && dish.name.trim().isNotEmpty)
        dish.name.trim(),
  ];
  if (!dishes.any((dish) => dish.page != null)) {
    return names.take(menuNameDishCount).toList(growable: false);
  }
  final words = <String>[];
  final others = <String>[];
  for (final name in names) {
    (holdsWords(name) ? words : others).add(_trimmedLine(name));
  }
  return <String>[
    ...words,
    ...others.where((name) => name.isNotEmpty),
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

/// The marks a read line may begin or end with that are no part of a
/// name: sentence punctuation, bullets, dashes and separators.
final RegExp _edgeMarks = RegExp('^$_edgeMarkRun|$_edgeMarkRun\$');

/// A run of the marks [_edgeMarks] strips.
const String _edgeMarkRun = r'[\s.,;:!?…·•*|/\\\-–—־]+';

/// Everything that is not a letter at the start or the end of a line.
final RegExp _edgeNonLetters = RegExp(r'^[^\p{L}]+|[^\p{L}]+$', unicode: true);

/// One word: letters, with the marks a word may hold inside it or end
/// with (an apostrophe or geresh, gershayim, a hyphen or maqaf).
final RegExp _word = RegExp("^\\p{L}[\\p{L}'’׳\"״\\-־]*\$", unicode: true);

final RegExp _letter = RegExp(r'\p{L}', unicode: true);
final RegExp _hebrewLetter = RegExp('[א-ת]');
final RegExp _latinLetter = RegExp('[A-Za-zÀ-ɏ]');
final RegExp _whitespace = RegExp(r'\s+');

/// [name] without the marks at its ends that are no part of it: "מרק
/// עדשים." names a dish "מרק עדשים".
String _trimmedLine(String name) => name.replaceAll(_edgeMarks, '');

/// Whether [name], a line read from a page, holds words (issue #628): at
/// least two words, each of two letters or more, in one script, with
/// nothing else between its first and last letter.
///
/// What it turns away is what a reader makes of a logo, a column heading
/// or a smudge: a lone word ("שלום"), words split by a full stop or a
/// slash ("פיצה. פסטה", "קטן / גדול"), a line with a number or a stray
/// single letter in it, and Hebrew with Latin letters among it ("סלט ירוק
/// XQ"), which is how misread Hebrew comes out. Marks and digits before
/// the first letter and after the last are not counted against a line ("2
/// ביצים קשות", "סלט ירוק...").
bool holdsWords(String name) {
  final core = name.replaceAll(_edgeNonLetters, '');
  if (core.isEmpty) return false;
  if (_hebrewLetter.hasMatch(core) && _latinLetter.hasMatch(core)) {
    return false;
  }
  final tokens = core.split(_whitespace);
  if (tokens.length < 2) return false;
  return tokens.every(
    (token) => _word.hasMatch(token) && _letter.allMatches(token).length >= 2,
  );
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
