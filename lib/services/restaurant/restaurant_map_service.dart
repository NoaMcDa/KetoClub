import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';

/// The most restaurants one area request asks for: the backend's own
/// ceiling (`RESTAURANTS_MAX_LIMIT`).
const int restaurantsPageLimit = 200;

/// Why the map's restaurants, or one of them, could not be read (issue
/// #653). Every reason is distinct (architecture.md §10), and each has its
/// own copy on the map.
enum RestaurantMapFailureReason {
  /// This build has no KetoClub backend: there is no store of restaurants
  /// to ask, and nothing was sent.
  notConfigured,

  /// The request did not complete within the client's timeout.
  timeout,

  /// The backend could not be reached at all: a socket, DNS or TLS failure
  /// before any HTTP status came back, or a backend without the route (its
  /// `RESTAURANTS_ENABLED` off, or older than it).
  backendUnreachable,

  /// The backend answered 429: this install asked too often this minute.
  rateLimited,

  /// The backend holds no such restaurant on the map (404
  /// `restaurantNotFound`): removed, or never given coordinates.
  notFound,

  /// The backend answered something this client cannot read: another
  /// status, a refused request (400, 422) or a body of another shape.
  badResponse,
}

/// What a [RestaurantMapService.inArea] call came to.
@immutable
sealed class RestaurantsResult {
  /// Subclasses only.
  const new();
}

/// The area's restaurants, best score first, possibly none.
@immutable
final class RestaurantsFound extends RestaurantsResult {
  /// Creates a page of [restaurants]; [nextOffset] asks for the next one,
  /// null on the last.
  const new(this.restaurants, {this.nextOffset});

  /// The restaurants of this page.
  final List<Restaurant> restaurants;

  /// The `offset` of the next page, or null when this is the last.
  final int? nextOffset;

  @override
  bool operator ==(Object other) =>
      other is RestaurantsFound &&
      listEquals(other.restaurants, restaurants) &&
      other.nextOffset == nextOffset;

  @override
  int get hashCode => Object.hash(Object.hashAll(restaurants), nextOffset);

  @override
  String toString() =>
      'RestaurantsFound(${restaurants.length}, next: $nextOffset)';
}

/// One restaurant with its stored menu and analysis.
@immutable
final class RestaurantRead extends RestaurantResult {
  /// Creates the result carrying [detail].
  const new(this.detail);

  /// The restaurant, its menu and its analysis.
  final RestaurantDetail detail;

  @override
  bool operator ==(Object other) =>
      other is RestaurantRead && other.detail == detail;

  @override
  int get hashCode => detail.hashCode;
}

/// What a [RestaurantMapService.read] call came to.
@immutable
sealed class RestaurantResult {
  /// Subclasses only.
  const new();
}

/// Either call failed, for [reason]. Answers both sealed results, so one
/// failure type serves the area and the single restaurant alike.
@immutable
final class RestaurantMapFailed implements RestaurantsResult, RestaurantResult {
  /// Creates a failure for [reason]; [statusCode] is the HTTP status
  /// behind it when there was one, for diagnosis, never for the user.
  const new(this.reason, {this.statusCode});

  /// Why the call failed.
  final RestaurantMapFailureReason reason;

  /// The HTTP status code behind [reason], when there is one.
  final int? statusCode;

  @override
  bool operator ==(Object other) =>
      other is RestaurantMapFailed &&
      other.reason == reason &&
      other.statusCode == statusCode;

  @override
  int get hashCode => Object.hash(reason, statusCode);

  @override
  String toString() => 'RestaurantMapFailed(${reason.name})';
}

/// The restaurants on the map (issue #653): the menus people scanned,
/// pasted or read from a website that KetoClub's backend keeps with
/// coordinates (the backend's restaurants route, #652).
///
/// Interface only: `di.dart` is the only file that constructs a concrete
/// implementation. Nothing here throws across the boundary; every failure
/// is a [RestaurantMapFailed]. Reading costs nothing: the score and counts
/// come from the stored analysis, and no menu is classified to answer.
abstract interface class RestaurantMapService {
  /// Whether this build has a store of restaurants to ask. False means
  /// every call answers [RestaurantMapFailureReason.notConfigured] with no
  /// I/O.
  bool get isConfigured;

  /// One page of the restaurants inside [area], best score first: at most
  /// [limit] (1 to [restaurantsPageLimit]) from [offset]. Never throws.
  Future<RestaurantsResult> inArea(
    MapArea area, {
    int limit = restaurantsPageLimit,
    int offset = 0,
  });

  /// The restaurant [ref] names, with its stored menu and analysis. Never
  /// throws.
  Future<RestaurantResult> read(VenueRef ref);
}

/// A [RestaurantMapService] for a build with no backend: never configured,
/// and every call answers [RestaurantMapFailureReason.notConfigured] with
/// no I/O.
final class NoRestaurantMapService implements RestaurantMapService {
  /// Creates the service.
  const new();

  static const RestaurantMapFailed _none = RestaurantMapFailed(
    RestaurantMapFailureReason.notConfigured,
  );

  @override
  bool get isConfigured => false;

  @override
  Future<RestaurantsResult> inArea(
    MapArea area, {
    int limit = restaurantsPageLimit,
    int offset = 0,
  }) async => _none;

  @override
  Future<RestaurantResult> read(VenueRef ref) async => _none;
}
