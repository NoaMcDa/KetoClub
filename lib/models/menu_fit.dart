import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/diet_profile.dart';

/// How many of a menu's food dishes suit a person's preferences, need a
/// change or a question, and do not suit (D64): the three counts of the
/// menu screen's tiles.
@immutable
final class FitCounts {
  /// Creates the counts.
  const new({
    required this.suitable,
    required this.withChange,
    required this.notSuitable,
  });

  /// Dishes that suit as they are.
  final int suitable;

  /// Dishes that suit after a change or a question.
  final int withChange;

  /// Dishes that do not suit.
  final int notSuitable;

  /// Every dish judged.
  int get total => suitable + withChange + notSuitable;

  /// [suitable] out of [total] in whole percent, or null with no dish: the
  /// menu screen's "fit you" number.
  int? get percent => total == 0 ? null : (suitable * 100 / total).round();

  @override
  bool operator ==(Object other) =>
      other is FitCounts &&
      other.suitable == suitable &&
      other.withChange == withChange &&
      other.notSuitable == notSuitable;

  @override
  int get hashCode => Object.hash(suitable, withChange, notSuitable);

  @override
  String toString() => 'FitCounts($suitable, $withChange, $notSuitable)';
}

/// What every preference says of a restaurant's dishes, small enough for a
/// map pin (D64): how many dishes got each combination of answers. Made on
/// KetoClub's server (`backend/app/facts/fit.py`, whose docstring has the
/// encoding), so the phone can count a restaurant under any choice of
/// preferences with no request. A menu judged on this device has one of
/// its own ([tally]).
@immutable
final class MenuFit {
  const new _(this._dishes);

  /// Reads `{"v": 1, "dishes": {"<answers>": count}}`, or null when it is
  /// of another [version] or anything in it does not read: a wrong number
  /// on a pin is worse than none. Never throws.
  static MenuFit? tryFrom(Object? json) {
    if (json is! Map<String, Object?> || json['v'] != version) return null;
    final raw = json['dishes'];
    if (raw is! Map<String, Object?> || raw.isEmpty) return null;
    final dishes = <int, int>{};
    for (final MapEntry(:key, :value) in raw.entries) {
      final answers = _digits.hasMatch(key) ? int.tryParse(key) : null;
      if (answers == null || answers >= 1 << 2 * _bits) return null;
      if (value is! int || value <= 0) return null;
      dishes[answers] = value;
    }
    return MenuFit._(Map<int, int>.unmodifiable(dishes));
  }

  /// The tally of a menu judged on this device: one entry per food dish,
  /// the preferences it suits as it is and those it does not suit. Null
  /// with no dish to count, as the server sends none then.
  static MenuFit? tally(
    Iterable<({Set<DietProfile> suits, Set<DietProfile> refuses})> dishes,
  ) {
    final counts = <int, int>{};
    for (final (:suits, :refuses) in dishes) {
      var answers = 0;
      for (final profile in suits) {
        answers |= 1 << profile.index;
      }
      for (final profile in refuses) {
        answers |= 1 << _bits + profile.index;
      }
      counts[answers] = (counts[answers] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    return MenuFit._(Map<int, int>.unmodifiable(counts));
  }

  /// The rules and the order of [DietProfile] this build reads a tally by:
  /// `FIT_VERSION` in `backend/app/facts/fit.py`. Change both together.
  static const int version = 1;

  static final RegExp _digits = RegExp(r'^[0-9]+$');

  /// One bit for each preference: suits as it is; above those, one each
  /// for "does not suit".
  static final int _bits = DietProfile.values.length;

  final Map<int, int> _dishes;

  /// The counts under [profiles] together: a dish gets the worst answer of
  /// the preferences that count, and a goal counts only when nothing else
  /// is chosen (`combinedDietVerdict`).
  FitCounts countsFor(Set<DietProfile> profiles) {
    final counting = profiles.difference(goalDietProfiles);
    var needed = 0;
    for (final profile in counting.isEmpty ? profiles : counting) {
      needed |= 1 << profile.index;
    }
    var suitable = 0;
    var withChange = 0;
    var notSuitable = 0;
    for (final MapEntry(key: answers, value: count) in _dishes.entries) {
      if (answers >> _bits & needed != 0) {
        notSuitable += count;
      } else if (answers & needed == needed) {
        suitable += count;
      } else {
        withChange += count;
      }
    }
    return FitCounts(
      suitable: suitable,
      withChange: withChange,
      notSuitable: notSuitable,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MenuFit && mapEquals(other._dishes, _dishes);

  @override
  int get hashCode => Object.hashAllUnordered(<int>[
    for (final MapEntry(:key, :value) in _dishes.entries)
      Object.hash(key, value),
  ]);

  @override
  String toString() => 'MenuFit($_dishes)';
}
