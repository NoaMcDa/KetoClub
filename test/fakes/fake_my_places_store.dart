import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';

/// A [MyPlacesStore] backed by an in-memory map keyed by
/// [VenueRef.cacheKey] (issue #655).
final class FakeMyPlacesStore implements MyPlacesStore {
  final Map<String, PlaceMemory> _memories = <String, PlaceMemory>{};

  /// Every memory passed to [write], in call order.
  final List<PlaceMemory> writeCalls = <PlaceMemory>[];

  /// How many times [clear] has been called.
  int clearCallCount = 0;

  /// Puts [memory] in the store as if it had been written. Records no
  /// call.
  void seed(PlaceMemory memory) => _memories[memory.ref.cacheKey] = memory;

  @override
  Future<PlaceMemory?> read(VenueRef ref) async => _memories[ref.cacheKey];

  @override
  Future<List<PlaceMemory>> entries() async =>
      List<PlaceMemory>.of(_memories.values);

  @override
  Future<void> write(PlaceMemory memory) async {
    writeCalls.add(memory);
    if (memory.isEmpty) {
      _memories.remove(memory.ref.cacheKey);
    } else {
      _memories[memory.ref.cacheKey] = memory;
    }
  }

  @override
  Future<void> update(
    VenueRef ref,
    PlaceMemory Function(PlaceMemory memory) change,
  ) => write(change(_memories[ref.cacheKey] ?? PlaceMemory(ref: ref)));

  @override
  Future<void> clear() async {
    clearCallCount++;
    _memories.clear();
  }
}
