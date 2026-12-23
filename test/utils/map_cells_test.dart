import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/utils/map_cells.dart';

/// A street in Tel Aviv, inside one 5-character cell.
const MapArea _street = MapArea(
  west: 34.781,
  south: 32.071,
  east: 34.782,
  north: 32.072,
);

/// About 13 by 26 km round Tel Aviv: a phone at zoom 12, more than a dozen
/// 5-character cells.
const MapArea _city = MapArea(
  west: 34.7,
  south: 31.95,
  east: 34.84,
  north: 32.2,
);

/// All of Israel.
const MapArea _country = MapArea(
  west: 34.2,
  south: 29.4,
  east: 35.9,
  north: 33.4,
);

void main() {
  group('MapCellPlan.of (D48)', () {
    test('zoomed in on a street reads one cell of pins', () {
      // Act
      final plan = MapCellPlan.of(_street, zoom: 16);

      // Assert
      expect(
        plan,
        const MapCellPlan(clusters: false, cells: ['sv8wr'], truncated: false),
      );
    });

    test('with no zoom reads pins, as zoomed in', () {
      // Act and assert
      expect(MapCellPlan.of(_street).clusters, isFalse);
    });

    test('at zoom 11 and below reads count bubbles', () {
      // Act
      final plan = MapCellPlan.of(_street, zoom: mapClusterMaxZoom);

      // Assert
      expect(plan.clusters, isTrue);
      expect(plan.cells, ['sv8w']);
      expect(plan.truncated, isFalse);
    });

    test('zoomed in on more than a dozen pin cells reads bubbles', () {
      // Act
      final plan = MapCellPlan.of(_city, zoom: 12);

      // Assert
      expect(plan.clusters, isTrue);
      expect(plan.cells.length, lessThanOrEqualTo(mapMaxCells));
      expect(plan.truncated, isFalse);
    });

    test('the whole country reads the dozen bubbles cells nearest the '
        'middle', () {
      // Act
      final plan = MapCellPlan.of(_country, zoom: 7);

      // Assert
      expect(plan.clusters, isTrue);
      expect(plan.cells, hasLength(mapMaxCells));
      expect(plan.truncated, isTrue);
    });

    test('never asks for more than a dozen cells', () {
      for (final zoom in <double?>[null, 3, 7, 11, 11.5, 12, 14, 18]) {
        for (final area in [_street, _city, _country]) {
          // Act and assert
          expect(
            MapCellPlan.of(area, zoom: zoom).cells.length,
            lessThanOrEqualTo(mapMaxCells),
          );
        }
      }
    });
  });

  group('MapCellPlan', () {
    test('sameCellsAs ignores order but not kind', () {
      // Arrange
      const a = MapCellPlan(
        clusters: false,
        cells: ['sv8wr', 'sv8wx'],
        truncated: false,
      );
      const b = MapCellPlan(
        clusters: false,
        cells: ['sv8wx', 'sv8wr'],
        truncated: true,
      );
      const c = MapCellPlan(
        clusters: true,
        cells: ['sv8wr', 'sv8wx'],
        truncated: false,
      );

      // Act and assert
      expect(a.sameCellsAs(b), isTrue);
      expect(a.sameCellsAs(c), isFalse);
      expect(a.sameCellsAs(null), isFalse);
    });

    test('compares by its fields', () {
      // Arrange
      const a = MapCellPlan(clusters: true, cells: ['sv8w'], truncated: true);
      const b = MapCellPlan(clusters: true, cells: ['sv8w'], truncated: true);

      // Act and assert
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.toString(), 'MapCellPlan(clusters, [sv8w], truncated)');
      expect(
        const MapCellPlan(
          clusters: false,
          cells: [],
          truncated: false,
        ).toString(),
        'MapCellPlan(pins, [])',
      );
    });
  });

  group('closeUpOf (issue #782)', () {
    // What a phone shows round Tel Aviv at zoom 11.
    const phone = MapArea(west: 34.64, south: 31.87, east: 34.92, north: 32.29);

    test('goes close enough for pins, and keeps both neighbours', () {
      // Act
      final closeUp = closeUpOf(
        const [
          MapCluster(
            cell: 'sv8wr',
            count: 5,
            latitude: 32.0755,
            longitude: 34.773,
          ),
          MapCluster(
            cell: 'sv8wx',
            count: 2,
            latitude: 32.0877,
            longitude: 34.78,
          ),
        ],
        area: phone,
        zoom: 11,
      );

      // Assert
      final (:viewpoint, :area) = closeUp;
      expect(viewpoint.zoom, greaterThan(mapClusterMaxZoom));
      expect(MapCellPlan.of(area, zoom: viewpoint.zoom).clusters, isFalse);
      expect(area.contains(32.0755, 34.773), isTrue);
      expect(area.contains(32.0877, 34.78), isTrue);
    });

    test('goes to the fullest of two towns it cannot hold together', () {
      // Act
      final closeUp = closeUpOf(
        const [
          MapCluster(cell: 'sv8wr', count: 5, latitude: 32.07, longitude: 34.7),
          MapCluster(cell: 'svb2m', count: 9, latitude: 32.8, longitude: 35),
        ],
        area: const MapArea(west: 34.2, south: 29.4, east: 35.9, north: 33.4),
        zoom: 7.4,
      );

      // Assert
      expect(closeUp.viewpoint.centre, (latitude: 32.8, longitude: 35.0));
      expect(closeUp.area.contains(32.07, 34.7), isFalse);
      expect(
        MapCellPlan.of(closeUp.area, zoom: closeUp.viewpoint.zoom).clusters,
        isFalse,
      );
    });
  });
}
