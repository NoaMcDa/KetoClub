import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/services/place/place_search_service.dart';

/// The most places a restaurant search answers with (issue #651).
const int restaurantSearchMaxResults = 8;

/// The result of a restaurant search (issue #651).
///
/// Not constructed directly; use [RestaurantPlacesFound] or
/// [RestaurantSearchFailed].
@immutable
sealed class RestaurantSearchResult {
  /// Subclasses only.
  const new();
}

/// The search answered with places, possibly none.
@immutable
final class RestaurantPlacesFound extends RestaurantSearchResult {
  /// Creates a result carrying [places], already in display order.
  const new(this.places);

  /// The matches, at most [restaurantSearchMaxResults], no two with the
  /// same id, best first.
  final List<RestaurantPlace> places;

  @override
  bool operator ==(Object other) =>
      other is RestaurantPlacesFound && listEquals(other.places, places);

  @override
  int get hashCode => Object.hashAll(places);

  @override
  String toString() => 'RestaurantPlacesFound(${places.length} places)';
}

/// No list of places could be produced, for [reason].
///
/// The reasons are the street search's ([PlaceSearchFailureReason]): the
/// same geocoder answers both, and fails the same ways.
@immutable
final class RestaurantSearchFailed extends RestaurantSearchResult {
  /// Creates a failed result for [reason]. [statusCode] is the HTTP
  /// status behind it when there was one, for diagnosis, never for the
  /// user.
  const new(this.reason, {this.statusCode});

  /// Why the search failed.
  final PlaceSearchFailureReason reason;

  /// The HTTP status code that triggered [reason], when there is one.
  final int? statusCode;

  @override
  bool operator ==(Object other) =>
      other is RestaurantSearchFailed &&
      other.reason == reason &&
      other.statusCode == statusCode;

  @override
  int get hashCode => Object.hash(reason, statusCode);

  @override
  String toString() => 'RestaurantSearchFailed($reason)';
}

/// Turns a restaurant's name, as the user typed it, into places that
/// serve food in Israel (issue #651): the "Which restaurant is this?"
/// step after a menu is scanned, pasted or read from a website.
///
/// One call per explicit "Search places" action, never per keystroke
/// (the street search's rule, architecture.md D28): the text goes to an
/// outside service, so it leaves the device only when the user asked for
/// that. Nothing in this interface throws across its boundary: every
/// failure is a [RestaurantSearchFailed].
abstract interface class RestaurantSearchService {
  /// The places matching [query], best first.
  ///
  /// [language] is the UI language code (`en`, `he`) the addresses should
  /// be written in where the service has a choice. A query shorter than
  /// [placeSearchMinQueryLength] once trimmed finds nothing and sends no
  /// request. Never throws.
  Future<RestaurantSearchResult> search(
    String query, {
    required String language,
  });
}
