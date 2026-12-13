import 'package:ketoclub/services/storage/support_offer_store.dart';

/// A [SupportOfferStore] held in memory, starting as a fresh install:
/// the offer not yet made.
final class FakeSupportOfferStore implements SupportOfferStore {
  /// Whether the offer has been made; set it to start as an install that
  /// already saw it.
  bool made = false;

  /// How many times [markOffered] was called.
  int markCallCount = 0;

  @override
  Future<bool> offered() async => made;

  @override
  Future<void> markOffered() async {
    markCallCount++;
    made = true;
  }
}
