import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/geo.dart';

/// The lowest keto scores the map's filter offers (issue #654): "5+",
/// "7+" and "8+", beside "any score".
const List<int> mapScoreFloors = <int>[5, 7, 8];

/// The lowest shares of dishes that fit the person the map's filter
/// offers in place of [mapScoreFloors] when they chose any preference but
/// keto alone (D64), in percent, beside "any".
const List<int> mapFitFloors = <int>[40, 60, 80];

/// The distances the map's filter offers, in kilometres (issue #654): the
/// same steps as Explore's distance filter (D26), beside "any distance".
const List<int> mapRadiiKm = <int>[1, 2, 5, 10];

/// The sources the map's filter can keep: the two the shared menu store
/// holds since D39.
const List<MenuSource> mapSources = <MenuSource>[
  MenuSource.scan,
  MenuSource.website,
];

/// A point on the map, in degrees.
typedef MapPoint = ({double latitude, double longitude});

/// The map's filters, one per choice on its sheet (issue #654), so a gate
/// can name which of them Premium adds (issue #664, `premiumMapFilters`).
enum MapFilterKind {
  /// A lowest keto score ([MapFilters.minScore]).
  minScore,

  /// A distance from the chosen point ([MapFilters.radiusKm]).
  radius,

  /// Only restaurants with dishes to order as they are
  /// ([MapFilters.orderAsIsOnly]).
  orderAsIs,

  /// One source ([MapFilters.source]).
  source,

  /// Only restaurants with dishes that suit the chosen preferences
  /// ([MapFilters.fitsMeOnly]).
  fitsMe,

  /// A lowest share of dishes that suit them ([MapFilters.minFit]).
  minFit,
}

/// What the map shows of its restaurants (issue #654): a lowest keto
/// score, only those with dishes to order as they are, a distance from
/// the chosen point, and one source. The default shows every restaurant.
///
/// Under preferences other than keto alone (D64) the keto score and
/// "as they are" give way to [fitsMeOnly] and [minFit], which read the
/// chosen preferences; [suitedTo] keeps only the ones that apply.
///
/// Applied on the device to the restaurants the area answered, so the
/// map's pins, its list and the count on the filter sheet's button always
/// agree, and a change shows at once with no request.
@immutable
final class MapFilters {
  /// Creates filters; with no arguments, none is on. [showUnchecked]
  /// holds only beside a filter about what suits the person: with none on,
  /// every restaurant shows anyway.
  const new({
    this.minScore,
    this.orderAsIsOnly = false,
    this.radiusKm,
    this.source,
    this.fitsMeOnly = false,
    this.minFit,
    bool showUnchecked = false,
  }) : showUnchecked = showUnchecked && (fitsMeOnly || minFit != null);

  /// No filter on: every restaurant shows.
  static const MapFilters none = MapFilters();

  /// The lowest keto score shown, one of [mapScoreFloors], or null for
  /// any score. A restaurant with no score is hidden while it is set.
  final int? minScore;

  /// Whether only restaurants with at least one food dish to order as it
  /// is show.
  final bool orderAsIsOnly;

  /// How far from the chosen point a restaurant may be, one of
  /// [mapRadiiKm], or null for any distance. Ignored with no point.
  final int? radiusKm;

  /// The one source shown, one of [mapSources], or null for every source.
  final MenuSource? source;

  /// Whether only restaurants with at least one dish that suits the chosen
  /// preferences show (D64). One whose dishes nobody has judged by them is
  /// hidden while it is set, unless [showUnchecked].
  final bool fitsMeOnly;

  /// The lowest share of dishes that suit the chosen preferences, one of
  /// [mapFitFloors], or null for any. One whose dishes nobody has judged
  /// by them is hidden while it is set, unless [showUnchecked].
  final int? minFit;

  /// Whether [fitsMeOnly] and [minFit] keep the restaurants whose dishes
  /// nobody has judged by the preferences (issue #780): asked for on the
  /// map, which says how many they hide. Not a filter of its own, so it is
  /// not counted.
  final bool showUnchecked;

  /// How many filters are on.
  int get activeCount =>
      (minScore == null ? 0 : 1) +
      (orderAsIsOnly ? 1 : 0) +
      (radiusKm == null ? 0 : 1) +
      (source == null ? 0 : 1) +
      (fitsMeOnly ? 1 : 0) +
      (minFit == null ? 0 : 1);

  /// Whether no filter is on.
  bool get isEmpty => activeCount == 0;

  /// The value [kind] holds here: null (or false, for a yes-or-no filter)
  /// when it is off.
  Object? valueOf(MapFilterKind kind) => switch (kind) {
    MapFilterKind.minScore => minScore,
    MapFilterKind.radius => radiusKm,
    MapFilterKind.orderAsIs => orderAsIsOnly,
    MapFilterKind.source => source,
    MapFilterKind.fitsMe => fitsMeOnly,
    MapFilterKind.minFit => minFit,
  };

  /// Whether [kind] is on here.
  bool isOn(MapFilterKind kind) {
    final value = valueOf(kind);
    return value != null && value != false;
  }

  /// Whether [restaurant] shows under these filters, measuring distance
  /// from [from] (the chosen point; with none, distance is not filtered)
  /// and what suits the person by [preferences].
  bool passes(
    Restaurant restaurant, {
    MapPoint? from,
    Set<DietProfile> preferences = const <DietProfile>{DietProfile.keto},
  }) {
    final fitFloor = minFit;
    if (fitsMeOnly || fitFloor != null) {
      final fit = restaurant.fit?.countsFor(preferences);
      if (fit == null) {
        if (!showUnchecked) return false;
      } else {
        if (fit.suitable == 0) return false;
        if (fitFloor != null && (fit.percent ?? 0) < fitFloor) return false;
      }
    }
    final floor = minScore;
    if (floor != null) {
      final score = restaurant.score;
      // The score as it is printed, so a "7.0" pin is never hidden by 7+.
      if (score == null || double.parse(score.toStringAsFixed(1)) < floor) {
        return false;
      }
    }
    if (orderAsIsOnly && restaurant.greenCount == 0) return false;
    final kept = source;
    if (kept != null && restaurant.ref.source != kept) return false;
    final radius = radiusKm;
    if (radius != null && from != null) {
      final km = distanceKm(
        from.latitude,
        from.longitude,
        restaurant.latitude,
        restaurant.longitude,
      );
      if (km > radius) return false;
    }
    return true;
  }

  /// A copy with the given filters replaced. A null argument keeps the
  /// current value; use [withoutMinScore], [withoutRadius],
  /// [withoutSource] or [withoutMinFit] to turn one off.
  MapFilters copyWith({
    int? minScore,
    bool? orderAsIsOnly,
    int? radiusKm,
    MenuSource? source,
    bool? fitsMeOnly,
    int? minFit,
    bool? showUnchecked,
  }) => MapFilters(
    minScore: minScore ?? this.minScore,
    orderAsIsOnly: orderAsIsOnly ?? this.orderAsIsOnly,
    radiusKm: radiusKm ?? this.radiusKm,
    source: source ?? this.source,
    fitsMeOnly: fitsMeOnly ?? this.fitsMeOnly,
    minFit: minFit ?? this.minFit,
    showUnchecked: showUnchecked ?? this.showUnchecked,
  );

  /// A copy with any score shown.
  MapFilters withoutMinScore() => MapFilters(
    orderAsIsOnly: orderAsIsOnly,
    radiusKm: radiusKm,
    source: source,
    fitsMeOnly: fitsMeOnly,
    minFit: minFit,
    showUnchecked: showUnchecked,
  );

  /// A copy with any distance shown.
  MapFilters withoutRadius() => MapFilters(
    minScore: minScore,
    orderAsIsOnly: orderAsIsOnly,
    source: source,
    fitsMeOnly: fitsMeOnly,
    minFit: minFit,
    showUnchecked: showUnchecked,
  );

  /// A copy with every source shown.
  MapFilters withoutSource() => MapFilters(
    minScore: minScore,
    orderAsIsOnly: orderAsIsOnly,
    radiusKm: radiusKm,
    fitsMeOnly: fitsMeOnly,
    minFit: minFit,
    showUnchecked: showUnchecked,
  );

  /// A copy with any share of suitable dishes shown.
  MapFilters withoutMinFit() => MapFilters(
    minScore: minScore,
    orderAsIsOnly: orderAsIsOnly,
    radiusKm: radiusKm,
    source: source,
    fitsMeOnly: fitsMeOnly,
    showUnchecked: showUnchecked,
  );

  /// A copy with only the filters that apply under [preferences]: the keto
  /// ones for keto alone, the ones about what suits the person for any
  /// other choice. The distance and the source always apply.
  MapFilters suitedTo(Set<DietProfile> preferences) =>
      needsDishFacts(preferences)
      ? MapFilters(
          radiusKm: radiusKm,
          source: source,
          fitsMeOnly: fitsMeOnly,
          minFit: minFit,
          showUnchecked: showUnchecked,
        )
      : MapFilters(
          minScore: minScore,
          orderAsIsOnly: orderAsIsOnly,
          radiusKm: radiusKm,
          source: source,
        );

  @override
  bool operator ==(Object other) =>
      other is MapFilters &&
      other.minScore == minScore &&
      other.orderAsIsOnly == orderAsIsOnly &&
      other.radiusKm == radiusKm &&
      other.source == source &&
      other.fitsMeOnly == fitsMeOnly &&
      other.minFit == minFit &&
      other.showUnchecked == showUnchecked;

  @override
  int get hashCode => Object.hash(
    minScore,
    orderAsIsOnly,
    radiusKm,
    source,
    fitsMeOnly,
    minFit,
    showUnchecked,
  );

  @override
  String toString() =>
      'MapFilters(score: $minScore, asIs: $orderAsIsOnly, '
      'km: $radiusKm, source: ${source?.name}, '
      'fitsMe: $fitsMeOnly, fit: $minFit, '
      'unchecked: $showUnchecked)';
}

/// The score band a pin is drawn in (issue #653): the bands the keto
/// score badge tones by (`ketoScoreGreenFloor`, `ketoScoreAmberFloor`),
/// with a band of its own for a restaurant with no score.
enum ScoreBand {
  /// 7 and up: drawn green.
  high,

  /// 4 up to 7: drawn amber.
  middle,

  /// Below 4: drawn red.
  low,

  /// No score: drawn neutral.
  none;

  /// The band of a restaurant whose dishes suit the person by [percent]
  /// (D64), or [none] with no answer.
  static ScoreBand ofFit(int? percent) => switch (percent) {
    null => ScoreBand.none,
    >= dietFitGreenFloor => ScoreBand.high,
    >= dietFitAmberFloor => ScoreBand.middle,
    _ => ScoreBand.low,
  };

  /// The band [score] falls in, read as it is printed (one decimal).
  static ScoreBand of(double? score) {
    if (score == null) return ScoreBand.none;
    final shown = double.parse(score.toStringAsFixed(1));
    if (shown >= 7) return ScoreBand.high;
    if (shown >= 4) return ScoreBand.middle;
    return ScoreBand.low;
  }
}
