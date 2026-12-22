import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/utils/map_clusters.dart';
import 'package:ketoclub/utils/mercator.dart';
import 'package:ketoclub/widgets/map_cluster_bubble.dart';

/// Two neighbouring cells of central Tel Aviv, about 21 pixels apart at
/// zoom 11: less than half a bubble.
const List<MapCluster> _neighbours = <MapCluster>[
  MapCluster(cell: 'sv8wx', count: 2, latitude: 32.0877, longitude: 34.78),
  MapCluster(cell: 'sv8wr', count: 5, latitude: 32.0755, longitude: 34.773),
];

List<MergedCluster> _merge(List<MapCluster> clusters, double zoom) =>
    mergeOverlapping(clusters, zoom: zoom, sizeOf: mapClusterSize);

void main() {
  group('mergeOverlapping (issue #784)', () {
    test('joins two bubbles that would cover each other', () {
      // Act
      final bubble = _merge(_neighbours, 11).single;

      // Assert
      expect(bubble.cluster.count, 7);
      expect(bubble.cluster.cell, 'sv8wr');
      expect(bubble.members, unorderedEquals(_neighbours));
      expect(
        bubble.cluster.latitude,
        closeTo((32.0755 * 5 + 32.0877 * 2) / 7, 1e-9),
      );
    });

    test('takes them apart again closer in', () {
      // Act
      final bubbles = _merge(_neighbours, 14);

      // Assert: each is its own cluster, untouched.
      expect(bubbles.map((b) => b.cluster), unorderedEquals(_neighbours));
    });

    test('leaves no overlap and loses no restaurant, over a whole city', () {
      // Arrange: a grid of touching cells with uneven counts.
      final city = <MapCluster>[
        for (var row = 0; row < 8; row++)
          for (var column = 0; column < 8; column++)
            MapCluster(
              cell: 'c$row$column',
              count: 1 + (row * 7 + column * 13) % 40,
              latitude: 31.9 + row * 0.044,
              longitude: 34.7 + column * 0.044,
            ),
      ];
      final total = city.fold<int>(0, (sum, c) => sum + c.count);

      for (final zoom in <double>[7, 9, 10, 10.6, 11]) {
        // Act
        final bubbles = _merge(city, zoom);

        // Assert
        expect(bubbles.fold<int>(0, (sum, b) => sum + b.cluster.count), total);
        expect(
          bubbles.expand((b) => b.members).toSet(),
          city.toSet(),
          reason: 'zoom $zoom',
        );
        for (final a in bubbles) {
          for (final b in bubbles) {
            if (identical(a, b)) continue;
            expect(
              mercatorDistance(
                a.cluster.latitude,
                a.cluster.longitude,
                b.cluster.latitude,
                b.cluster.longitude,
                zoom: zoom,
              ),
              greaterThan(
                (mapClusterSize(a.cluster.count) +
                        mapClusterSize(b.cluster.count)) /
                    2,
              ),
              reason: 'zoom $zoom',
            );
          }
        }
      }
    });

    test('joins the same way whatever order the cells arrive in', () {
      // Act
      final one = _merge(_neighbours, 11).single.cluster;
      final other = _merge(_neighbours.reversed.toList(), 11).single.cluster;

      // Assert
      expect(one, other);
    });
  });
}
