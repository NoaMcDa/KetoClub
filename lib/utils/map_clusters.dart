import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/utils/mercator.dart';

/// One count bubble as it is drawn: a cell's own cluster, or several whose
/// bubbles would cover each other joined into one (issue #784).
@immutable
final class MergedCluster {
  /// Creates a bubble of [cluster] standing for [members].
  const new({required this.cluster, required this.members});

  /// What to draw: the members' total at their mean point, under the cell
  /// of the one holding the most.
  final MapCluster cluster;

  /// The clusters it stands for, one or more.
  final List<MapCluster> members;
}

/// The bubbles to draw for [clusters] at [zoom], such that none covers
/// another and every restaurant is counted once.
///
/// [sizeOf] is the side of a bubble for a count, in logical pixels, and
/// [gap] the least space between two. Bubbles closer than that are joined,
/// the fullest first, until none is; zooming in takes them
/// apart again.
List<MergedCluster> mergeOverlapping(
  Iterable<MapCluster> clusters, {
  required double zoom,
  required double Function(int count) sizeOf,
  double gap = 4,
}) {
  bool overlap(MapCluster a, MapCluster b) =>
      mercatorDistance(
        a.latitude,
        a.longitude,
        b.latitude,
        b.longitude,
        zoom: zoom,
      ) <
      (sizeOf(a.count) + sizeOf(b.count)) / 2 + gap;

  // Fullest first, and by cell among equals, so the same clusters always
  // join the same way whatever order they arrived in.
  final waiting = clusters.toList()
    ..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      return byCount != 0 ? byCount : a.cell.compareTo(b.cell);
    });
  final drawn = <MergedCluster>[];
  for (final next in waiting) {
    var bubble = MergedCluster(cluster: next, members: <MapCluster>[next]);
    // A joined bubble is larger and stands elsewhere, so it may now cover
    // one it did not: look again until it covers none.
    while (true) {
      final at = drawn.indexWhere(
        (other) => overlap(other.cluster, bubble.cluster),
      );
      if (at < 0) break;
      bubble = _join(drawn.removeAt(at), bubble);
    }
    drawn.add(bubble);
  }
  return List<MergedCluster>.unmodifiable(drawn);
}

MergedCluster _join(MergedCluster a, MergedCluster b) {
  final fuller = a.cluster.count >= b.cluster.count ? a.cluster : b.cluster;
  final count = a.cluster.count + b.cluster.count;
  double mean(double ofA, double ofB) =>
      (ofA * a.cluster.count + ofB * b.cluster.count) / count;
  return MergedCluster(
    cluster: MapCluster(
      cell: fuller.cell,
      count: count,
      latitude: mean(a.cluster.latitude, b.cluster.latitude),
      longitude: mean(a.cluster.longitude, b.cluster.longitude),
    ),
    members: List<MapCluster>.unmodifiable(<MapCluster>[
      ...a.members,
      ...b.members,
    ]),
  );
}
