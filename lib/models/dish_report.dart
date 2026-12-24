import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/venue.dart';

/// What a diner says is wrong with a dish's verdict (issue #543,
/// architecture.md D103), by the name the backend's report route reads.
enum DishReportReason {
  /// The dish holds something that does not suit.
  unsuitable,

  /// The dish suits after all.
  suitable,

  /// The line for the waiter is wrong.
  waiterLine,

  /// The dish's name or description was misread.
  misread,

  /// Something else.
  other,
}

/// What an unsuitable dish holds, by its reporter: a fact about the dish,
/// never the preference it matters to.
enum DishContent {
  /// Sugar, or something sweetened.
  sugar,

  /// Flour or bread.
  flour,

  /// Dairy.
  dairy,

  /// Egg.
  egg,

  /// Meat or poultry.
  meat,

  /// Fish.
  fish,

  /// Shellfish.
  shellfish,
}

/// A report that one dish was marked wrong (issue #543, D103): the dish as
/// the menu prints it, what the app showed, and what the diner chose. It
/// holds no words of theirs, and neither who they are nor which preferences
/// they set.
@immutable
final class DishReport {
  /// A report of [name] under [category].
  ///
  /// [restaurant] is the menu on the map the dish is on, or null for a menu
  /// that is not on the map, which is never named. [contains] is sent only
  /// with [DishReportReason.unsuitable].
  const new({
    required this.name,
    required this.reason,
    this.description = '',
    this.category = '',
    this.restaurant,
    this.shown,
    this.contains = const <DishContent>{},
  });

  /// The report of [row] as the menu lists it, with the verdict it shows.
  new ofRow(
    DishRow row, {
    required DishReportReason reason,
    VenueRef? restaurant,
    Set<DishContent> contains = const <DishContent>{},
  }) : this(
         name: row.dish.name,
         description: row.dish.description,
         category: row.category,
         shown: row.analysis?.verdict,
         reason: reason,
         restaurant: restaurant,
         contains: contains,
       );

  /// The dish's name.
  final String name;

  /// The dish's description; empty when it has none.
  final String description;

  /// The heading the dish is under; empty when it has none.
  final String category;

  /// The menu on the map the dish is on, or null.
  final VenueRef? restaurant;

  /// The verdict the app showed, or null for a dish that was not read.
  final DishVerdict? shown;

  /// What is wrong.
  final DishReportReason reason;

  /// What the dish holds, by the diner.
  final Set<DishContent> contains;

  /// The longest name the backend takes.
  static const int maxNameLength = 200;

  /// The longest description or heading the backend takes.
  static const int maxTextLength = 300;

  /// The body the backend's report route reads.
  Map<String, Object?> toJson() => <String, Object?>{
    'dish': <String, Object?>{
      'name': _cut(name, maxNameLength),
      'description': _cut(description, maxTextLength),
      'category': _cut(category, maxTextLength),
      if (restaurant case final place?)
        'restaurant': <String, Object?>{
          'source': place.source.name,
          'platform_id': place.platformId,
        },
      'shown': shown?.name ?? 'unread',
      if (reason == DishReportReason.unsuitable && contains.isNotEmpty)
        'contains': <String>[for (final content in contains) content.name],
    },
    'reason': reason.name,
  };

  /// [text] at most [length] characters long, never half of one.
  static String _cut(String text, int length) => text.runes.length <= length
      ? text
      : String.fromCharCodes(text.runes.take(length));

  @override
  bool operator ==(Object other) =>
      other is DishReport &&
      other.name == name &&
      other.description == description &&
      other.category == category &&
      other.restaurant == restaurant &&
      other.shown == shown &&
      other.reason == reason &&
      setEquals(other.contains, contains);

  @override
  int get hashCode => Object.hash(name, category, restaurant, shown, reason);
}
