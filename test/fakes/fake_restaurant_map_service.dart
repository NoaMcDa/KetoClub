import 'dart:async';

import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';

/// One call [FakeRestaurantMapService.inArea] received.
typedef RestaurantAreaCall = ({MapArea area, int limit, int offset});

/// A scripted [RestaurantMapService] for tests (issue #653).
///
/// An area answers the queued results in order ([queueArea]), and once
/// they are spent the [restaurants] inside the area, in one page. A read
/// answers [details] for its reference, else [readFailure]. Every call is
/// recorded. [gate], when set, holds every answer until it completes.
class FakeRestaurantMapService implements RestaurantMapService {
  /// Creates a fake holding [restaurants], configured unless
  /// [isConfigured] is false.
  new({this.restaurants = const <Restaurant>[], this.isConfigured = true});

  @override
  final bool isConfigured;

  /// What an area answers once the queue is spent, filtered by the area.
  List<Restaurant> restaurants;

  /// What a read answers, by reference.
  final Map<VenueRef, RestaurantDetail> details = {};

  /// What a read answers for a reference not in [details].
  RestaurantMapFailed readFailure = const RestaurantMapFailed(
    RestaurantMapFailureReason.notFound,
  );

  final List<RestaurantsResult> _queue = <RestaurantsResult>[];

  /// Every area call, in order.
  final List<RestaurantAreaCall> areaCalls = <RestaurantAreaCall>[];

  /// Every read, in order.
  final List<VenueRef> reads = <VenueRef>[];

  /// When non-null, every call waits for it before answering.
  Future<void>? gate;

  /// Queues [result] for the next area call.
  void queueArea(RestaurantsResult result) => _queue.add(result);

  @override
  Future<RestaurantsResult> inArea(
    MapArea area, {
    int limit = restaurantsPageLimit,
    int offset = 0,
  }) async {
    areaCalls.add((area: area, limit: limit, offset: offset));
    await gate;
    if (_queue.isNotEmpty) return _queue.removeAt(0);
    return RestaurantsFound([
      for (final restaurant in restaurants)
        if (area.contains(restaurant.latitude, restaurant.longitude))
          restaurant,
    ]);
  }

  @override
  Future<RestaurantResult> read(VenueRef ref) async {
    reads.add(ref);
    await gate;
    final detail = details[ref];
    return detail == null ? readFailure : RestaurantRead(detail);
  }
}

/// A restaurant for tests: `scan/<id>`, at [latitude] and [longitude],
/// scored [score] (with counts) unless [score] is null.
Restaurant sampleRestaurant(
  String id, {
  String? name,
  String? city = 'Tel Aviv',
  String? address,
  double latitude = 32.08,
  double longitude = 34.78,
  double? score = 7.5,
  int green = 6,
  int yellow = 3,
  int red = 1,
  int dishCount = 12,
  MenuSource source = MenuSource.scan,
  MenuFit? fit,
}) => Restaurant(
  ref: VenueRef(source: source, platformId: id),
  name: name ?? 'Place $id',
  city: city,
  address: address,
  latitude: latitude,
  longitude: longitude,
  score: score,
  counts: score == null
      ? null
      : RestaurantCounts(
          green: green,
          yellow: yellow,
          hiddenCarbYellow: 0,
          red: red,
        ),
  dishCount: dishCount,
  lastSeenAt: DateTime.utc(2026, 12),
  fit: fit,
);

/// A tally of a menu whose dishes suit, need a change for, and do not suit
/// every one of [profiles] in the given numbers; no other preference is
/// said to suit any dish.
MenuFit fitOf(
  Set<DietProfile> profiles, {
  required int suitable,
  int withChange = 0,
  int notSuitable = 0,
}) {
  var bits = 0;
  for (final profile in profiles) {
    bits |= 1 << profile.index;
  }
  return MenuFit.tryFrom(<String, Object?>{
    'v': MenuFit.version,
    'dishes': <String, Object?>{
      if (suitable > 0) '$bits': suitable,
      if (withChange > 0) '0': withChange,
      if (notSuitable > 0) '${bits << DietProfile.values.length}': notSuitable,
    },
  })!;
}
