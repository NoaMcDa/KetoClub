/// Distances between points on the Earth, for the restaurant map's
/// distances and filter (issue #653; first written for the nearby venue
/// search of `phase2_discovery_research.md` §5, issue #39, gone with D61).
///
/// Pure functions only. Distance is deliberately not a field on a
/// restaurant: it depends on where the user is, so it is computed from the
/// map's position when shown, and a loaded list stays valid when the user
/// moves.
library;

import 'dart:math' as math;

import 'package:intl/intl.dart';

/// The Earth's mean radius in kilometres (IUGG), the radius the haversine
/// formula below assumes.
const double earthRadiusKm = 6371.0088;

/// The walking speed [walkingMinutes] assumes, in km/h — a common figure
/// for an unhurried adult pace.
const double walkingSpeedKmh = 5;

/// The great-circle distance in kilometres between two points given in
/// degrees, by the haversine formula.
///
/// Accurate to well under 1% at city scale, which is all a "nearest
/// first" list needs; the Earth's flattening is ignored.
double distanceKm(double lat1, double lon1, double lat2, double lon2) {
  final dLat = _radians(lat2 - lat1);
  final dLon = _radians(lon2 - lon1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(_radians(lat1)) *
          math.cos(_radians(lat2)) *
          math.pow(math.sin(dLon / 2), 2);
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return earthRadiusKm * c;
}

/// How many whole minutes walking [km] takes at [walkingSpeedKmh],
/// rounded up so a venue 10 metres away is still "1 min", never "0 min".
///
/// The fallback for a card whose platform gave no delivery estimate of
/// its own (`phase2_discovery_research.md` §5); a caller must label it as
/// walking time. A negative distance is treated as zero.
int walkingMinutes(double km) {
  if (km <= 0) return 0;
  return (km / walkingSpeedKmh * 60).ceil();
}

/// The unit a [DistanceLabel] is expressed in.
enum DistanceUnit {
  /// Whole metres, rounded to the nearest ten: used under one kilometre.
  metres,

  /// Kilometres to one decimal place: used from one kilometre up.
  kilometres,
}

/// A distance ready to show: the locale-formatted `value` and the
/// `unit` whose ARB template (`venueCardDistanceMetres` or
/// `venueCardDistanceKm`) wraps it.
typedef DistanceLabel = ({DistanceUnit unit, String value});

/// How [km] reads on a restaurant card (issue #230): metres under one
/// kilometre ("350"), kilometres to one decimal from there ("1.2"), the
/// number written with [locale]'s digits and decimal separator.
///
/// Metres are rounded to the nearest ten, never to zero, since a few
/// metres of GPS noise is not worth showing; a distance that rounds up
/// to 1000 m is shown as kilometres, so "1000 m" never appears. A
/// negative or non-finite distance is treated as zero.
DistanceLabel formatDistance(double km, {required String locale}) {
  final safeKm = km.isFinite && km > 0 ? km : 0.0;
  final metres = math.max(10, (safeKm * 100).round() * 10);
  if (metres < 1000) {
    return (
      unit: DistanceUnit.metres,
      value: NumberFormat.decimalPatternDigits(
        locale: locale,
        decimalDigits: 0,
      ).format(metres),
    );
  }
  return (
    unit: DistanceUnit.kilometres,
    value: NumberFormat.decimalPatternDigits(
      locale: locale,
      decimalDigits: 1,
    ).format(safeKm),
  );
}

double _radians(double degrees) => degrees * math.pi / 180;
