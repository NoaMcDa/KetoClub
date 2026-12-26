/// Builds the plain-text menu summary shared through `MenuSharer` (issue
/// #54): the preferences it was made for (#930), then the green dishes, then
/// the yellow dishes each followed by their waiter script, in the menu's own
/// language (architecture.md §12) — never the UI's.
library;

import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

/// Builds a plain-text, human-readable summary of a classified menu's safe
/// dishes, for the menu screen's share action (issue #54).
///
/// Pure and static: no I/O, no platform call. **The dietary preferences are
/// the one thing about the user in the result** (#930): the dishes are the
/// right ones for them alone, so a friend has to know which they were. It
/// goes only where the person sends it. [build] is never given a personal
/// note (issue #52) or an install id, so it cannot leak one by accident.
abstract final class MenuShareText {
  /// Whether [build] would list at least one dish: a green or yellow one
  /// that is not a notice line (#460). The menu screen offers Share on this.
  static bool hasContent(Menu menu, MenuAnalysed analysis) =>
      _orderable(menu, analysis).any(
        (dish) =>
            dish.verdict == DishVerdict.orderAsIs ||
            dish.verdict == DishVerdict.modifiable,
      );

  // A notice line ("for allergen information contact the restaurant") is
  // not something to order, whatever verdict it was given (#445). A dish
  // that may have been misread carries a warning the text has no place for
  // (D107).
  static List<AnalysedDish> _orderable(Menu menu, MenuAnalysed analysis) {
    final kinds = dishKindsOf(menu);
    final unsure = <String>{
      for (final dish in menu.allDishes)
        if (dish.unsure) dish.id,
    };
    return <AnalysedDish>[
      for (final dish in analysis.dishes)
        if (kinds[dish.dishId] != DishKind.notice &&
            !unsure.contains(dish.dishId))
          dish,
    ];
  }

  /// Builds the summary for [venueName]'s [menu], judged by [analysis].
  ///
  /// Under the name stand the [preferences] the verdicts answer, by name,
  /// and [safety], the wording the screen shows for some of them (null when
  /// it shows none). They come before the dishes, so nobody reads the dishes
  /// without them (#930). Both are in the menu's language ([languageOf]).
  ///
  /// Lists every [DishVerdict.orderAsIs] dish under a green heading, then
  /// every [DishVerdict.modifiable] dish — each followed by its
  /// [AnalysedDish.modification], the same waiter script the Waiter Card
  /// shows — under a yellow heading. [DishVerdict.nonKeto] dishes and
  /// names in [MenuAnalysed.unclassified] are left out entirely: this is
  /// "what is safe to order here", not a full menu transcript. A notice
  /// line (`DishKind.notice`, issue #445) is left out too. A group
  /// with no dishes is omitted — heading included — rather than printed
  /// empty. After the dishes a line says that what to skip and what was not
  /// read are not in the list (#930). When a model copied a listed dish off a
  /// photograph (D107), the last line says to check the dishes on the menu.
  ///
  /// Both groups keep [MenuAnalysed.dishes]' own order. Every
  /// `MenuClassifier` already produces that list in the menu's own
  /// category order — `HeuristicMenuClassifier` walks `menu.allDishes`,
  /// and Komeet's server answers in the order of the menu it was sent —
  /// so this function does no re-sorting of its own.
  ///
  /// The heading language is the **menu's** language, never the UI's
  /// (architecture.md §12) — detected the same way the heuristic engine
  /// and the waiter script already are ([TextNormaliser.containsHebrew]
  /// over [TextNormaliser.dishSearchText]), applied here across every dish
  /// [menu] carries rather than one dish at a time; see [languageOf].
  static String build({
    required String venueName,
    required Menu menu,
    required MenuAnalysed analysis,
    required List<String> preferences,
    required String? safety,
  }) {
    final isHebrew = languageOf(menu) == 'he';
    final dishes = _orderable(menu, analysis);
    final green = <AnalysedDish>[
      for (final dish in dishes)
        if (dish.verdict == DishVerdict.orderAsIs) dish,
    ];
    final yellow = <AnalysedDish>[
      for (final dish in dishes)
        if (dish.verdict == DishVerdict.modifiable) dish,
    ];

    final heading = isHebrew ? sharePreferencesHe : sharePreferencesEn;
    final lines = <String>[
      venueName,
      heading.replaceAll('{preferences}', preferences.join(', ')),
      if (safety != null) ...['', safety],
    ];
    if (green.isNotEmpty) {
      lines
        ..add('')
        ..add(isHebrew ? shareGreenHeadingHe : shareGreenHeadingEn)
        ..addAll(green.map((dish) => '- ${dish.name}'));
    }
    if (yellow.isNotEmpty) {
      lines
        ..add('')
        ..add(isHebrew ? shareYellowHeadingHe : shareYellowHeadingEn)
        ..addAll(yellow.expand(_yellowLines));
    }
    lines
      ..add('')
      ..add(isHebrew ? shareLeftOutNoteHe : shareLeftOutNoteEn);
    final copied = <String>{
      for (final dish in menu.allDishes)
        if (dish.copied) dish.id,
    };
    if ([...green, ...yellow].any((dish) => copied.contains(dish.dishId))) {
      lines
        ..add('')
        ..add(isHebrew ? shareCopiedNoteHe : shareCopiedNoteEn);
    }
    return lines.join('\n');
  }

  /// The lines one [DishVerdict.modifiable] dish contributes: its name,
  /// then its [AnalysedDish.modification] on its own line — omitted only
  /// when [dish] somehow carries none, which a well-formed
  /// `MenuClassifier` result never does (`AnalysedDish.tryFrom`'s own
  /// invariant), but this function still never prints the literal string
  /// "null" if one slips through.
  static Iterable<String> _yellowLines(AnalysedDish dish) sync* {
    yield '- ${dish.name}';
    final modification = dish.modification;
    if (modification != null && modification.isNotEmpty) {
      // A script holds one instruction per line (architecture.md §6.3);
      // each keeps the same indent under the dish name.
      yield '  ${modification.replaceAll('\n', '\n  ')}';
    }
  }

  /// The language [build] writes in for [menu], `he` or `en`: Hebrew when any
  /// dish's searchable text
  /// ([TextNormaliser.dishSearchText] — name, description and every
  /// option) contains a Hebrew letter ([TextNormaliser.containsHebrew]),
  /// the same test `HeuristicMenuClassifier` runs per dish to pick a
  /// waiter-script language, run once here over the whole menu instead of
  /// once per dish.
  static String languageOf(Menu menu) {
    final buffer = StringBuffer();
    for (final dish in menu.allDishes) {
      buffer
        ..write(TextNormaliser.dishSearchText(dish))
        ..write(' ');
    }
    return TextNormaliser.containsHebrew(buffer.toString()) ? 'he' : 'en';
  }
}
