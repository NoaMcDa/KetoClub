import 'dart:async';

import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/dish_confirmation_client.dart';
import 'package:ketoclub/utils/dish_identity.dart';

/// A [DishConfirmationClient] for tests (issue #656), counting in memory
/// as the backend does.
///
/// With nothing scripted, a configured fake keeps one count per stored
/// menu: a [confirm] counts the dish once, a second [confirm] of the same
/// dish is a repeat that counts nothing, and a [read] answers what was
/// counted (seed it with [seed]). An unconfigured one (set [isConfigured]
/// to false) answers [DishConfirmationFailureReason.notConfigured] with no
/// record of a count. Set [readFailure] or [confirmFailure] to make every
/// later call of that kind fail. Every call is recorded before [gate] is
/// awaited.
final class FakeDishConfirmationClient implements DishConfirmationClient {
  /// Creates a fake, configured unless [isConfigured] is false.
  new({this.isConfigured = true});

  @override
  bool isConfigured;

  /// When non-null, every call waits for this completer's future before it
  /// answers.
  Completer<void>? gate;

  /// When non-null, every later [read] fails for this reason.
  DishConfirmationFailureReason? readFailure;

  /// When non-null, every later [confirm] fails for this reason.
  DishConfirmationFailureReason? confirmFailure;

  /// Every [read], in call order.
  final List<VenueRef> reads = <VenueRef>[];

  /// Every [confirm], in call order.
  final List<({VenueRef restaurant, String category, String dishName})>
  confirms = <({VenueRef restaurant, String category, String dishName})>[];

  final Map<VenueRef, DishConfirmations> _counts =
      <VenueRef, DishConfirmations>{};
  final Set<(VenueRef, String)> _confirmed = <(VenueRef, String)>{};

  /// Makes [restaurant]'s counts [confirmations], as if other diners had
  /// shared them.
  void seed(VenueRef restaurant, DishConfirmations confirmations) {
    _counts[restaurant] = confirmations;
  }

  /// The counts held for [restaurant] now.
  DishConfirmations countsOf(VenueRef restaurant) =>
      _counts[restaurant] ?? DishConfirmations.none;

  @override
  Future<DishConfirmationsResult> read(VenueRef restaurant) async {
    reads.add(restaurant);
    final pending = gate;
    if (pending != null) await pending.future;
    if (!isConfigured) {
      return const DishConfirmationsFailed(
        DishConfirmationFailureReason.notConfigured,
      );
    }
    final failure = readFailure;
    if (failure != null) return DishConfirmationsFailed(failure);
    return DishConfirmationsRead(countsOf(restaurant));
  }

  @override
  Future<DishConfirmResult> confirm(
    VenueRef restaurant, {
    required String category,
    required String dishName,
  }) async {
    confirms.add((
      restaurant: restaurant,
      category: category,
      dishName: dishName,
    ));
    final pending = gate;
    if (pending != null) await pending.future;
    if (!isConfigured) {
      return const DishConfirmFailed(
        DishConfirmationFailureReason.notConfigured,
      );
    }
    final failure = confirmFailure;
    if (failure != null) return DishConfirmFailed(failure);
    final before = countsOf(restaurant);
    final identity = dishIdentity(category, dishName);
    if (!_confirmed.add((restaurant, identity))) {
      return DishConfirmed(
        counted: false,
        dishDiners: before.dinersFor(category, dishName),
        restaurantDiners: before.diners,
      );
    }
    final firstHere = !_confirmed.any(
      (entry) => entry.$1 == restaurant && entry.$2 != identity,
    );
    final after = before.withDish(
      category,
      dishName,
      dishDiners: before.dinersFor(category, dishName) + 1,
      restaurantDiners: before.diners + (firstHere ? 1 : 0),
    );
    _counts[restaurant] = after;
    return DishConfirmed(
      counted: true,
      dishDiners: after.dinersFor(category, dishName),
      restaurantDiners: after.diners,
    );
  }
}
