/// The web map's projection, pure: where a latitude falls between the
/// Equator and the poles of the square every map tile is cut from.
library;

import 'dart:math' as math;

/// The width of the whole world at zoom 0, in logical pixels; it doubles
/// with each zoom.
const double mercatorWorldSize = 256;

/// [latitude], in degrees, as a share of the world's height from its
/// middle, up to a half to the north.
double mercatorY(double latitude) {
  final radians = latitude * math.pi / 180;
  return math.log(math.tan(math.pi / 4 + radians / 2)) / (2 * math.pi);
}

/// The latitude, in degrees, that [y] of [mercatorY] stands for.
double mercatorLatitude(double y) =>
    (2 * math.atan(math.exp(y * 2 * math.pi)) - math.pi / 2) * 180 / math.pi;

/// How far apart two points given in degrees are drawn at [zoom], in
/// logical pixels.
double mercatorDistance(
  double lat1,
  double lon1,
  double lat2,
  double lon2, {
  required double zoom,
}) {
  final dx = (lon2 - lon1) / 360;
  final dy = mercatorY(lat2) - mercatorY(lat1);
  return math.sqrt(dx * dx + dy * dy) * mercatorWorldSize * math.pow(2, zoom);
}
