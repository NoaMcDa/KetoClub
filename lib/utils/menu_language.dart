/// The language a menu is written in, decided by the script of its dishes
/// (architecture.md D40; issue #579).
///
/// Keton 0.4 learned from Hebrew menus and misjudges English ones, and
/// any other language as well (issue #632), so the engine that answers a
/// menu is chosen by its language. This file only
/// *reads* the language; which engine answers each one is decided in one
/// place on each side (`unservedLanguageFailure` in the app,
/// `engine_plan` on the server).
///
/// Pure, and ported to the server as `backend/app/keto/language.py`; the
/// golden `menu_language.json` pins the two together (D25). It reads dish
/// text only, never a category heading: a pasted menu's first heading is
/// named in the UI's language, which must not decide the menu's.
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

/// The languages [menuLanguageOf] tells apart. Matched to the wire and the
/// goldens by [name].
enum MenuLanguage {
  /// Hebrew: the dishes with no Hebrew letter are not more than
  /// [englishShareThreshold] of the counted ones, or the menu has a Hebrew
  /// part of its own beside them ([MenuScriptTally.bilingual], #725).
  he,

  /// English: more than [englishShareThreshold] of the counted dishes are
  /// written in Latin script with no Hebrew letter.
  en,

  /// No dish has a letter to go by: only digits and symbols.
  unknown,

  /// Another language (issue #632): more than [englishShareThreshold] of
  /// the counted dishes have no Hebrew letter, and the Latin ones alone
  /// are not that many. A Russian or an Arabic menu, whatever its script.
  /// Declared last, so the three older values keep their indexes.
  other,
}

/// The share of a menu's counted dishes that must be written in Latin
/// script only for the menu to be [MenuLanguage.en] (D40): a strict
/// majority. A tie stays [MenuLanguage.he], so a Hebrew menu that prints
/// half its dish names in English keeps its analysis. The same share of
/// dishes with no Hebrew letter, in any script, makes the menu
/// [MenuLanguage.other] (issue #632). The server's
/// `ENGLISH_SHARE_THRESHOLD` is the same number (the golden pins it).
const double englishShareThreshold = 0.5;

/// The least share of a menu's counted dishes its Hebrew dishes must be
/// for the menu to have a Hebrew part of its own (#725): a menu printed
/// once in Hebrew and once in English sits near half, and its English
/// half usually holds a few more lines (Anastasia: 52 Hebrew to 58 Latin,
/// 47%), while an English menu naming a dish or two in Hebrew sits far
/// lower. The server's `HEBREW_PART_SHARE` is the same number (the golden
/// pins it).
const double hebrewPartShare = 0.4;

/// The fewest Hebrew dishes that make a Hebrew part of their own (#725):
/// two Hebrew names on a five-dish English menu are 40% of it, and are
/// still an English menu. The server's `HEBREW_PART_MIN_DISHES` is the
/// same number.
const int hebrewPartMinDishes = 3;

/// A Latin letter: ASCII, Latin-1 Supplement without × and ÷, and Latin
/// Extended-A and -B (café, jalapeño, crème brûlée). The server's port
/// uses the same ranges.
final RegExp _latinLetter = RegExp('[A-Za-zÀ-ÖØ-öø-ɏ]');

/// A letter of any script (`\p{L}`): Cyrillic, Arabic, Greek, Thai.
final RegExp _letter = RegExp(r'\p{L}', unicode: true);

/// The script one dish is written in, from its name and description only.
enum _DishScript { hebrew, latin, other, none }

_DishScript _scriptOf(Dish dish) {
  final text = '${dish.name} ${dish.description}';
  // The test the waiter lines use for a dish's language (§12): any Hebrew
  // letter makes it a Hebrew dish, "המבורגר BBQ" included.
  if (TextNormaliser.containsHebrew(text)) return _DishScript.hebrew;
  if (_latinLetter.hasMatch(text)) return _DishScript.latin;
  // Letters, and none of them Hebrew or Latin (issue #632): "Борщ".
  if (_letter.hasMatch(text)) return _DishScript.other;
  return _DishScript.none;
}

/// How many of a menu's dishes [menuScriptTally] counted as Hebrew, as
/// Latin and as another script, and whether only its food dishes were
/// counted.
@immutable
final class MenuScriptTally {
  /// Creates a tally of [hebrew], [latin] and [otherScript] dishes;
  /// [foodOnly] says the counts cover food dishes alone.
  const new({
    required this.hebrew,
    required this.latin,
    required this.foodOnly,
    this.otherScript = 0,
  });

  /// Counted dishes with a Hebrew letter in their name or description.
  final int hebrew;

  /// Counted dishes with a Latin letter and no Hebrew one.
  final int latin;

  /// Counted dishes with letters, none of them Hebrew or Latin (issue
  /// #632): Cyrillic, Arabic, Greek.
  final int otherScript;

  /// Whether the counts cover the food dishes only ([DishKind.food]); false
  /// when no food dish had a letter, and every dish but a notice line was
  /// counted instead.
  final bool foodOnly;

  /// The language these counts make the menu: [MenuLanguage.unknown] with
  /// nothing counted, [MenuLanguage.he] when the dishes with no Hebrew
  /// letter are not more than [englishShareThreshold] of the counted ones
  /// or the menu is [bilingual], else [MenuLanguage.en] when the Latin
  /// dishes alone are more than that share and [MenuLanguage.other] when
  /// they are not.
  MenuLanguage get language {
    final counted = hebrew + latin + otherScript;
    if (counted == 0) return MenuLanguage.unknown;
    final share = englishShareThreshold * counted;
    if (latin + otherScript <= share || bilingual) return MenuLanguage.he;
    return latin > share ? MenuLanguage.en : MenuLanguage.other;
  }

  /// Whether the menu has a Hebrew part of its own beside a larger part in
  /// other scripts (#725): more than [englishShareThreshold] of the counted
  /// dishes have no Hebrew letter, yet the Hebrew ones are at least
  /// [hebrewPartShare] of them and at least [hebrewPartMinDishes]: a menu
  /// printed in Hebrew and then in English. It is [MenuLanguage.he], and
  /// only its Hebrew part goes to an engine ([servedPartOf]): the other
  /// dishes are its copies in a language no engine answers yet (D40).
  bool get bilingual {
    final counted = hebrew + latin + otherScript;
    if (counted == 0) return false;
    if (latin + otherScript <= englishShareThreshold * counted) return false;
    return hebrew >= hebrewPartMinDishes && hebrew >= hebrewPartShare * counted;
  }

  @override
  bool operator ==(Object other) =>
      other is MenuScriptTally &&
      other.hebrew == hebrew &&
      other.latin == latin &&
      other.otherScript == otherScript &&
      other.foodOnly == foodOnly;

  @override
  int get hashCode => Object.hash(hebrew, latin, otherScript, foodOnly);

  @override
  String toString() =>
      'MenuScriptTally(hebrew: $hebrew, latin: $latin, '
      'otherScript: $otherScript, foodOnly: $foodOnly)';
}

/// Counts [menu]'s dishes by script (D40): each dish id once, with the
/// kind its first listing gives it ([dishKindsOf]); never a notice line,
/// and never a dish with no letter.
///
/// Only food dishes are counted when any food dish has a letter: a Hebrew
/// bar menu that lists its cocktails and beers by their English names is
/// still Hebrew by its food, as its keto score counts food alone (D21).
/// With no such food dish, every dish but a notice line is counted.
MenuScriptTally menuScriptTally(Menu menu) {
  final kinds = dishKindsOf(menu);
  final seen = <String>{};
  var foodHebrew = 0;
  var foodLatin = 0;
  var foodOther = 0;
  var allHebrew = 0;
  var allLatin = 0;
  var allOther = 0;
  for (final dish in menu.allDishes) {
    if (!seen.add(dish.id)) continue;
    final kind = kinds[dish.id] ?? DishKind.food;
    if (kind == DishKind.notice) continue;
    switch (_scriptOf(dish)) {
      case _DishScript.hebrew:
        allHebrew++;
        if (kind == DishKind.food) foodHebrew++;
      case _DishScript.latin:
        allLatin++;
        if (kind == DishKind.food) foodLatin++;
      case _DishScript.other:
        allOther++;
        if (kind == DishKind.food) foodOther++;
      case _DishScript.none:
        break;
    }
  }
  if (foodHebrew + foodLatin + foodOther > 0) {
    return MenuScriptTally(
      hebrew: foodHebrew,
      latin: foodLatin,
      otherScript: foodOther,
      foodOnly: true,
    );
  }
  return MenuScriptTally(
    hebrew: allHebrew,
    latin: allLatin,
    otherScript: allOther,
    foodOnly: false,
  );
}

/// The language [menu] is written in, by the script most of its dishes use
/// ([menuScriptTally], [englishShareThreshold]), or Hebrew when it has a
/// Hebrew part of its own ([MenuScriptTally.bilingual], #725). Pure; never
/// throws.
///
/// A Hebrew menu, a menu with no letters and a half-Hebrew menu read as
/// they did before [MenuLanguage.other] existed: only a menu most of whose
/// dishes have no Hebrew letter changed.
MenuLanguage menuLanguageOf(Menu menu) => menuScriptTally(menu).language;

/// A menu's part an engine answers, and the names of the dishes set aside
/// from it ([servedPartOf], #725).
typedef ServedMenuPart = ({Menu menu, List<String> withheld});

/// [menu] split into the part an engine answers, its `menu`, and the
/// names of the dishes it leaves unclassified, its `withheld` (#725,
/// D40).
///
/// For a [MenuScriptTally.bilingual] menu, every dish but a notice line
/// whose name and description have letters and no Hebrew one is withheld
/// (decided by each dish id's first listing, as [menuScriptTally] counts
/// it): its English copies, its drinks named in English and any dish in
/// another script. Each listing of a withheld dish is taken out and its
/// name kept, in menu order, and a category left with no dish is dropped;
/// the rest keeps its ids, order and headings. Any other menu is [menu]
/// itself, with nothing withheld.
///
/// The engines judge the served part and the caller adds the withheld
/// names to the analysis's unclassified ones, so the English copies are
/// shown, never judged, until an engine answers English. The server's
/// `served_part` is the same split (the golden pins the names).
ServedMenuPart servedPartOf(Menu menu) {
  if (!menuScriptTally(menu).bilingual) {
    return (menu: menu, withheld: const <String>[]);
  }
  final kinds = dishKindsOf(menu);
  final seen = <String>{};
  final withheldIds = <String>{};
  for (final dish in menu.allDishes) {
    if (!seen.add(dish.id)) continue;
    if ((kinds[dish.id] ?? DishKind.food) == DishKind.notice) continue;
    final script = _scriptOf(dish);
    if (script == _DishScript.latin || script == _DishScript.other) {
      withheldIds.add(dish.id);
    }
  }
  final withheld = <String>[];
  final categories = <MenuCategory>[];
  for (final category in menu.categories) {
    final kept = <Dish>[];
    for (final dish in category.dishes) {
      if (withheldIds.contains(dish.id)) {
        withheld.add(dish.name);
      } else {
        kept.add(dish);
      }
    }
    if (kept.isEmpty) continue;
    categories.add(
      MenuCategory(id: category.id, name: category.name, dishes: kept),
    );
  }
  return (
    menu: Menu(
      venueRef: menu.venueRef,
      currency: menu.currency,
      fetchedAt: menu.fetchedAt,
      categories: categories,
      venueName: menu.venueName,
    ),
    withheld: withheld,
  );
}
