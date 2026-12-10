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
  /// [englishShareThreshold] of the counted ones.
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
  /// nothing counted, [MenuLanguage.en] when the Latin dishes are more than
  /// [englishShareThreshold] of the counted ones, [MenuLanguage.other]
  /// when the Latin and other-script dishes together are, else
  /// [MenuLanguage.he].
  MenuLanguage get language {
    final counted = hebrew + latin + otherScript;
    if (counted == 0) return MenuLanguage.unknown;
    final share = englishShareThreshold * counted;
    if (latin > share) return MenuLanguage.en;
    return latin + otherScript > share ? MenuLanguage.other : MenuLanguage.he;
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
/// ([menuScriptTally], [englishShareThreshold]). Pure; never throws.
///
/// A Hebrew menu, a menu with no letters and a half-Hebrew menu read as
/// they did before [MenuLanguage.other] existed: only a menu most of whose
/// dishes have no Hebrew letter changed.
MenuLanguage menuLanguageOf(Menu menu) => menuScriptTally(menu).language;
