/// Which dishes the menu itself says cannot be changed (D78): "אין אפשרות
/// לשינויים", "no substitutions". A change is then a question to ask, never
/// something to order.
///
/// Read in code, from the menu's own text. A sentence counts only when it
/// says that and nothing more, so "אין שינויים במשלוחים" and "no changes to
/// the business lunch" do not count: when in doubt, nothing changes.
library;

import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/utils/dish_kind.dart';

/// The ids of [menu]'s dishes that cannot be changed: every dish, when a
/// line of its own says so; the dishes under a heading that says so; and a
/// dish that says so of itself.
Set<String> dishesWithNoChanges(Menu menu) {
  late final kinds = dishKindsOf(menu);
  final fixed = <String>{};
  for (final category in menu.categories) {
    final ids = category.dishes.map((dish) => dish.id);
    final heading = _fragments(category.name);
    if (heading.any(_refuses) && !_exempts(category.name)) {
      final alone = heading.every(_refusesOrGreets);
      final priced = category.dishes.any((dish) => dish.price > 0);
      if (alone && !priced && !_limits(category.name)) return _allOf(menu);
      fixed.addAll(ids);
    }
    for (final dish in category.dishes) {
      final text = '${dish.name}\n${dish.description}';
      final said = _fragments(text);
      if (!said.any(_refuses) || _exempts(text)) continue;
      // A line that is no dish speaks for the whole menu.
      final isLine =
          kinds[dish.id] == DishKind.notice ||
          (dish.price == 0 && _fragments(dish.name).every(_refusesOrGreets));
      if (!isLine) {
        fixed.add(dish.id);
      } else if (!_limits(text)) {
        return _allOf(menu);
      }
    }
  }
  return fixed;
}

Set<String> _allOf(Menu menu) => <String>{
  for (final dish in menu.allDishes) dish.id,
};

/// The sentences and clauses of [text], lower case, with single spaces, no
/// apostrophes, and "or" for a slash.
List<String> _fragments(String text) => <String>[
  for (final part in text.toLowerCase().split(_ends))
    if (part
            .replaceAll(_apostrophes, '')
            .replaceAll('/', _hebrew.hasMatch(part) ? ' או ' : ' or ')
            .replaceAll(_spaces, ' ')
            .trim()
        case final String words when words.isNotEmpty)
      words,
];

final RegExp _ends = RegExp(r'[.!?;,:\n\r()\[\]*•·|–—]|\s-+\s');
final RegExp _apostrophes = RegExp('[\'’׳"״]');
final RegExp _spaces = RegExp(r'[\s\-־&]+');
final RegExp _hebrew = RegExp('[א-ת]');

bool _refuses(String fragment) =>
    _refusal.hasMatch(fragment) || _refusalEn.hasMatch(fragment);

bool _refusesOrGreets(String fragment) =>
    _refuses(fragment) || _greeting.hasMatch(fragment);

/// Whether [text] speaks of one meal, one day or one kind of guest.
bool _limits(String text) => _limit.hasMatch(text);

/// Whether [text] speaks of delivery, of an exception or of changing an
/// order that was sent: not of the dishes.
bool _exempts(String text) => _exempt.hasMatch(text);

// Dart's \b is ASCII only, so every phrase is matched from end to end.
// ignore_for_file: missing_whitespace_between_adjacent_strings

const String _hello =
    'שימו לב|נא לשים לב|לתשומת לבכם|לידיעתכם|לקוחות יקרים|אורחים יקרים'
    '|הערה|חשוב|לצערנו|מצטערים|מתנצלים|תודה|תודה רבה|תודה על ההבנה|בתיאבון'
    '|please note|kindly note|note|important|sorry|we are sorry|were sorry'
    '|unfortunately|please|thank you|thanks|dear customers|dear guests';

const String _changes =
    '(?:ה)?(?:שינויים|שינוי|החלפות|החלפה)'
    '(?: ?(?:או |ו)(?:ה)?(?:שינויים|שינוי|החלפות|החלפה|תוספות|התאמות))*';

const String _changesEn =
    '(?:menu )?(?:substitutions?|modifications?|changes?|alterations?|swaps?)'
    '(?:(?: and| or)? (?:substitutions?|modifications?|changes?|alterations?'
    '|swaps?|additions?|special requests?))*';

final RegExp _greeting = RegExp('^(?:$_hello)\$');

final RegExp _refusal = RegExp(
  '^(?:(?:$_hello) )?(?:ש|כי )?(?:'
  '(?:אין|לא ניתן|אי אפשר|לא אפשרי|ללא|בלי)(?: כל| שום)?(?: אפשרות)?'
  ' (?:ל|לבצע |לעשות |לערוך |לבקש )?$_changes'
  '|(?:אין אפשרות|אין|לא ניתן|אי אפשר) לשנות'
  '|(?:אנחנו |אנו )?לא (?:יתאפשרו|מתאפשרים|אפשריים|יתקבלו|מתקבלים|מבצעים'
  '|עושים|מאפשרים) $_changes'
  '|$_changes לא (?:יתאפשרו|מתאפשרים|אפשריים|יתקבלו|מתקבלים)'
  ')(?: (?:ב|את |של )?(?:כל )?(?:ה)?'
  '(?:מנות|מנה|תפריט|מרכיבים|מרכיבי המנה|מרכיבי המנות|הרכב המנה|הרכב המנות'
  '|מנות התפריט|מנות שבתפריט))?(?: כלל| תודה| בבקשה)*'
  r'$',
);

final RegExp _refusalEn = RegExp(
  '^(?:(?:$_hello) )?(?:that )?(?:'
  '(?:there are )?(?:strictly |absolutely )?no $_changesEn'
  '|(?:we )?(?:do not|dont|cannot|cant|can not|are unable to|are not able to)'
  ' (?:allow|accept|offer|make|do|permit|accommodate) (?:any )?$_changesEn'
  '|$_changesEn (?:are |is )?(?:not (?:allowed|possible|permitted|accepted'
  '|available)|(?:politely|respectfully) (?:declined|refused))'
  ')(?: (?:are |is )?(?:allowed|possible|permitted|accepted))?'
  '(?: (?:to|on|in) (?:the |our |any |any of our |all )?'
  '(?:menu|menu items?|dish|dishes|items?))?'
  '(?: please| thank you| thanks)*'
  r'$',
);

final RegExp _limit = RegExp(
  'עסקי|צהריים|צהרים|בוקר|ילדים|שישי|שבת|חג|ערב|סופ["״]ש|סוף שבוע|קבוצ'
  '|אירוע|(?<!לא )מבצע|דיל|טעימות|מסוימ|חלק מה'
  '|lunch|business|breakfast|brunch|dinner|kids?|child|weekend|friday'
  '|saturday|holiday|groups?|event|deal|tasting|set menu|some|certain'
  '|selected|peak',
  caseSensitive: false,
);

final RegExp _exempt = RegExp(
  'משלוח|טייק|איסוף|אונליין|למעט|חוץ מ|אלא|מלבד|פרט ל|לאחר|אחרי|הזמנ'
  '|deliver|take ?-?away|take ?-?out|pick ?-?up|online|except|unless'
  '|other than|after|once|order',
  caseSensitive: false,
);
