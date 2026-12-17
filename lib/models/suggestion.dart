import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/venue.dart';

/// What a signed-in diner can suggest (issue #662). Each waits in the
/// owner's review queue (issue #660) before it changes anything.
enum SuggestionKind {
  /// A better line to say to the waiter for one dish.
  waiterLine,

  /// The restaurant's menu is out of date.
  outdatedMenu,

  /// The restaurant's name, address or city is wrong.
  placeCorrection,

  /// A restaurant that should be on the map.
  newRestaurant;

  /// The kind whose [name] equals [wire], or null.
  static SuggestionKind? tryParse(Object? wire) {
    for (final kind in values) {
      if (kind.name == wire) return kind;
    }
    return null;
  }
}

/// The shortest waiter line the backend takes, in characters.
const int suggestionTextMinLength = 5;

/// The longest waiter line or note the backend takes, in characters.
const int suggestionTextMaxLength = 300;

/// The longest name or address the backend takes, in characters.
const int suggestionNameMaxLength = 120;

/// The longest city the backend takes, in characters.
const int suggestionCityMaxLength = 80;

/// One of the person's own suggestions, as they see it (issue #662).
@immutable
final class MySuggestion {
  /// A suggestion as the backend answered it.
  const new({
    required this.id,
    required this.kind,
    required this.status,
    required this.content,
    required this.createdAt,
    this.restaurant,
    this.reviewedAt,
  });

  /// The server's id for it.
  final String id;

  /// What kind of suggestion it is.
  final SuggestionKind kind;

  /// Where it stands.
  final ContributionStatus status;

  /// The restaurant it is about, or null for a new restaurant.
  final VenueRef? restaurant;

  /// What it says.
  final Map<String, Object?> content;

  /// When it was sent, UTC.
  final DateTime createdAt;

  /// When the owner decided it, UTC, or null.
  final DateTime? reviewedAt;

  /// The text field [content] holds under [key], or null when blank.
  String? text(String key) {
    final value = content[key];
    return value is String && value.trim().isNotEmpty ? value : null;
  }

  /// The suggestion read from the backend's JSON, or null when it is not
  /// that shape (or of a kind this build does not know).
  static MySuggestion? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final id = json['id'];
    final kind = SuggestionKind.tryParse(json['kind']);
    final status = ContributionStatus.tryParse(json['status']);
    final content = json['content'];
    final createdAt = _time(json['created_at']);
    final reviewed = json['reviewed_at'];
    if (id is! String || id.isEmpty || kind == null || status == null) {
      return null;
    }
    if (content is! Map<String, Object?> || createdAt == null) return null;
    if (reviewed != null && _time(reviewed) == null) return null;
    return MySuggestion(
      id: id,
      kind: kind,
      status: status,
      restaurant: _ref(json['restaurant']),
      content: Map<String, Object?>.unmodifiable(content),
      createdAt: createdAt,
      reviewedAt: _time(reviewed),
    );
  }
}

/// An approved waiter line, as everyone sees it on the restaurant's page.
@immutable
final class SuggestedWaiterLine {
  /// A line for the dish [dishName].
  const new({
    required this.id,
    required this.dishId,
    required this.dishName,
    required this.text,
    this.author,
  });

  /// The contribution's id: what a report of it names.
  final String id;

  /// The dish's id on the stored menu.
  final String dishId;

  /// The dish's name.
  final String dishName;

  /// The line.
  final String text;

  /// Its author's nickname, or null (anonymous).
  final String? author;

  /// The line read from the backend's JSON, or null.
  static SuggestedWaiterLine? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final id = json['id'];
    final dishId = json['dish_id'];
    final dishName = json['dish_name'];
    final text = json['text'];
    final author = json['author'];
    if (id is! String || dishId is! String || dishName is! String) {
      return null;
    }
    if (text is! String || text.isEmpty) return null;
    if (author != null && author is! String) return null;
    return SuggestedWaiterLine(
      id: id,
      dishId: dishId,
      dishName: dishName,
      text: text,
      author: author as String?,
    );
  }
}

/// What approved suggestions show everyone about one restaurant (issue
/// #662).
@immutable
final class RestaurantSuggestions {
  /// The restaurant's approved [waiterLines], and, when diners said its
  /// menu is out of date since it was last uploaded, since when.
  const new({
    this.waiterLines = const <SuggestedWaiterLine>[],
    this.outdatedSince,
  });

  /// Nothing to show.
  static const RestaurantSuggestions none = RestaurantSuggestions();

  /// The approved waiter lines, newest first.
  final List<SuggestedWaiterLine> waiterLines;

  /// Since when diners say the menu is out of date, or null.
  final DateTime? outdatedSince;

  /// Whether there is anything to show.
  bool get isEmpty => waiterLines.isEmpty && outdatedSince == null;

  /// The answer read from the backend's JSON, or null. A line that does
  /// not read is skipped.
  static RestaurantSuggestions? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final lines = json['waiter_lines'];
    final outdated = json['outdated'];
    if (lines is! List<Object?>) return null;
    DateTime? since;
    if (outdated != null) {
      if (outdated is! Map<String, Object?>) return null;
      since = _time(outdated['since']);
      if (since == null) return null;
    }
    return RestaurantSuggestions(
      waiterLines: List<SuggestedWaiterLine>.unmodifiable(<SuggestedWaiterLine>[
        for (final line in lines) ?SuggestedWaiterLine.tryFrom(line),
      ]),
      outdatedSince: since,
    );
  }
}

VenueRef? _ref(Object? json) {
  if (json is! Map<String, Object?>) return null;
  final source = json['source'];
  final platformId = json['platform_id'];
  if (source is! String || platformId is! String || platformId.isEmpty) {
    return null;
  }
  final parsed = MenuSource.tryParse(source);
  return parsed == null
      ? null
      : VenueRef(source: parsed, platformId: platformId);
}

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toUtc() : null;
