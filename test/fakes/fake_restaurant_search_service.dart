import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';

/// One call [FakeRestaurantSearchService.search] received.
typedef RestaurantSearchCall = ({String query, String language});

/// A scripted [RestaurantSearchService] for tests (issue #651).
///
/// With nothing queued, a search finds nothing: an empty
/// [RestaurantPlacesFound]. Queue results with [queueFound] or [queueFailed];
/// they are returned in order, and the last one then sticks. Every call
/// is recorded in [calls]. A query too short to send is recorded but
/// answers an empty list without consuming the queue, as the interface
/// promises.
class FakeRestaurantSearchService implements RestaurantSearchService {
  /// Creates a fake that finds nothing until scripted.
  new();

  final List<RestaurantSearchResult> _queue = <RestaurantSearchResult>[];

  RestaurantSearchResult _sticky = const RestaurantPlacesFound(
    <RestaurantPlace>[],
  );

  /// Every [search] call, in call order.
  final List<RestaurantSearchCall> calls = <RestaurantSearchCall>[];

  /// When non-null, every [search] waits for this future before it
  /// answers.
  Future<void>? gate;

  /// Queues a [RestaurantPlacesFound] carrying [places].
  void queueFound(List<RestaurantPlace> places) =>
      _queue.add(RestaurantPlacesFound(places));

  /// Queues a [RestaurantSearchFailed] for [reason].
  void queueFailed(PlaceSearchFailureReason reason) =>
      _queue.add(RestaurantSearchFailed(reason));

  @override
  Future<RestaurantSearchResult> search(
    String query, {
    required String language,
  }) async {
    calls.add((query: query, language: language));
    if (placeSearchQuery(query) == null) {
      return const RestaurantPlacesFound(<RestaurantPlace>[]);
    }
    final pending = gate;
    if (pending != null) await pending;
    if (_queue.isNotEmpty) _sticky = _queue.removeAt(0);
    return _sticky;
  }
}
