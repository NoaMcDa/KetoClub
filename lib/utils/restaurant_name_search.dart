import 'package:flutter/foundation.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

/// The fewest letters and digits a name is searched by over the whole map
/// (architecture.md D101); fewer only filter what the map already shows.
const int nameSearchMinLetters = 2;

/// The longest text a name is searched by over the whole map.
const int nameSearchMaxLength = 80;

/// The most restaurants one search over the whole map shows.
const int nameSearchMaxResults = 10;

/// What a person typed to find a restaurant by its name (D101).
///
/// The one rule for a name, wherever it is looked for: in the restaurants
/// the map shows, in the file shipped with the web app, and, by the same
/// rule in Python (`backend/app/services/map_search.py`), on the server.
/// `test/fixtures/map/name_search.json` holds the cases both must answer.
///
/// Both sides are folded by [TextNormaliser.normalise], so upper and lower
/// case, a geresh, Hebrew points, a hyphen or a run of spaces, and Hebrew
/// final letters make no difference. A text matches when **every** word
/// typed is somewhere in it, also inside a word.
@immutable
final class NameQuery {
  /// Creates the query for [typed].
  new(this.typed)
    : words = List<String>.unmodifiable(
        TextNormaliser.normalise(typed)
            .split(' ')
            .where((word) => word.isNotEmpty),
      );

  /// The text as typed.
  final String typed;

  /// The folded words of [typed]; none for a blank one.
  final List<String> words;

  /// Whether this is enough, and not too much, to search the whole map by.
  bool get canSearchMap =>
      typed.length <= nameSearchMaxLength &&
      words.fold<int>(0, (sum, word) => sum + word.length) >=
          nameSearchMinLetters;

  /// Whether every word is in [text]; true with no word.
  bool matches(String text) {
    if (words.isEmpty) return true;
    final folded = TextNormaliser.normalise(text);
    return words.every(folded.contains);
  }

  /// Those of [items] whose [nameOf] matches, best first: a name that
  /// begins with what was typed, then one where each word typed begins a
  /// word, then the rest; within each by name, then by [idOf].
  List<T> find<T>(
    Iterable<T> items, {
    required String Function(T item) nameOf,
    required String Function(T item) idOf,
  }) {
    final found =
        <({int rank, String name, String id, T item})>[
          for (final item in items)
            if (TextNormaliser.normalise(nameOf(item)) case final name
                when words.every(name.contains))
              (rank: _rank(name), name: name, id: idOf(item), item: item),
        ]..sort((a, b) {
          final byRank = a.rank.compareTo(b.rank);
          if (byRank != 0) return byRank;
          final byName = a.name.compareTo(b.name);
          return byName != 0 ? byName : a.id.compareTo(b.id);
        });
    return <T>[for (final entry in found) entry.item];
  }

  int _rank(String name) {
    if (name.startsWith(words.join(' '))) return 0;
    return words.every((word) => ' $name'.contains(' $word')) ? 1 : 2;
  }
}
