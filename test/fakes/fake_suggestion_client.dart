import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';

/// One suggestion as the fake records it.
typedef SentSuggestion = ({
  SuggestionKind kind,
  Map<String, Object?> content,
  VenueRef? restaurant,
});

/// A [SuggestionClient] that records every suggestion, keeps it as the
/// person's own (pending), and answers [shown] for every restaurant.
final class FakeSuggestionClient implements SuggestionClient {
  /// A configured client; [isConfigured] false answers like a build with
  /// no backend.
  new({this.isConfigured = true});

  @override
  bool isConfigured;

  /// When set, [submit] answers this failure instead of keeping it.
  SuggestionFailed<MySuggestion>? submitFailure;

  /// When set, [mine] answers this failure.
  SuggestionFailureReason? mineFailure;

  /// What [shownFor] answers.
  RestaurantSuggestions shown = RestaurantSuggestions.none;

  /// The suggestions sent, in order.
  final List<SentSuggestion> sent = <SentSuggestion>[];

  /// The person's own suggestions, newest first.
  final List<MySuggestion> own = <MySuggestion>[];

  /// The restaurants [shownFor] was asked about, in order.
  final List<VenueRef> reads = <VenueRef>[];

  @override
  Future<SuggestionResult<MySuggestion>> submit({
    required SuggestionKind kind,
    required Map<String, Object?> content,
    VenueRef? restaurant,
  }) async {
    if (!isConfigured) {
      return const SuggestionFailed(SuggestionFailureReason.notConfigured);
    }
    sent.add((kind: kind, content: content, restaurant: restaurant));
    final failure = submitFailure;
    if (failure != null) return failure;
    final made = MySuggestion(
      id: 'suggestion-${sent.length}',
      kind: kind,
      status: ContributionStatus.pending,
      restaurant: restaurant,
      content: content,
      createdAt: DateTime.utc(2026, 12, 16, 9),
    );
    own.insert(0, made);
    return SuggestionDone(made);
  }

  @override
  Future<SuggestionResult<List<MySuggestion>>> mine() async {
    if (!isConfigured) {
      return const SuggestionFailed(SuggestionFailureReason.notConfigured);
    }
    final failure = mineFailure;
    if (failure != null) return SuggestionFailed(failure);
    return SuggestionDone(List<MySuggestion>.of(own));
  }

  @override
  Future<SuggestionResult<RestaurantSuggestions>> shownFor(
    VenueRef restaurant,
  ) async {
    if (!isConfigured) {
      return const SuggestionFailed(SuggestionFailureReason.notConfigured);
    }
    reads.add(restaurant);
    return SuggestionDone(shown);
  }
}
