import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/venue.dart';

Map<String, Object?> _pin({
  Object? id = 'place_123',
  Object? name = 'גריל',
  Object? lat = 32.08,
  Object? lng = 34.78,
  Object? score = 7.5,
  Object? green = 12,
  Object? source = 'scan',
}) => <String, Object?>{
  'id': id,
  'name': name,
  'lat': lat,
  'lng': lng,
  'score': score,
  'green': green,
  'source': source,
};

void main() {
  group('PinSource (D48)', () {
    test('reads every wire name, and nothing else', () {
      // Act and assert
      for (final source in PinSource.values) {
        expect(PinSource.tryParse(source.name), source);
      }
      expect(PinSource.tryParse('wolt'), isNull);
    });

    test('files a scan, a paste and a PDF as scans, and the rest as '
        'websites', () {
      // Act and assert
      expect(PinSource.scan.menuSource, MenuSource.scan);
      expect(PinSource.paste.menuSource, MenuSource.scan);
      expect(PinSource.pdf.menuSource, MenuSource.scan);
      expect(PinSource.website.menuSource, MenuSource.website);
      expect(PinSource.seed.menuSource, MenuSource.website);
    });
  });

  group('TilePin.tryFrom (D48)', () {
    test("reads the contract's example pin", () {
      // Act
      final pin = TilePin.tryFrom(_pin());

      // Assert
      expect(
        pin,
        const TilePin(
          id: 'place_123',
          name: 'גריל',
          latitude: 32.08,
          longitude: 34.78,
          score: 7.5,
          green: 12,
          source: PinSource.scan,
        ),
      );
    });

    test('a null score reads as none', () {
      // Act and assert
      expect(TilePin.tryFrom(_pin(score: null))!.score, isNull);
    });

    test('tolerates what the map can do without', () {
      // Act
      final pin = TilePin.tryFrom(
        _pin(name: '  ', score: 11, green: -1, source: 'carrier-pigeon'),
      )!;

      // Assert
      expect(pin.name, isNull);
      expect(pin.score, isNull);
      expect(pin.green, 0);
      expect(pin.source, PinSource.scan);
    });

    test('trims a name and reads whole coordinates', () {
      // Act
      final pin = TilePin.tryFrom(_pin(name: ' Grill ', lat: 32, lng: 35))!;

      // Assert
      expect(pin.name, 'Grill');
      expect(pin.latitude, 32.0);
      expect(pin.longitude, 35.0);
    });

    test('refuses a pin with no id or coordinates', () {
      // Act and assert
      expect(TilePin.tryFrom('pin'), isNull);
      expect(TilePin.tryFrom(_pin(id: null)), isNull);
      expect(TilePin.tryFrom(_pin(id: ' ')), isNull);
      expect(TilePin.tryFrom(_pin(lat: '32')), isNull);
      expect(TilePin.tryFrom(_pin(lng: null)), isNull);
      expect(TilePin.tryFrom(_pin(lat: 91)), isNull);
      expect(TilePin.tryFrom(_pin(lng: -181)), isNull);
      expect(TilePin.tryFrom(_pin(lat: double.nan)), isNull);
    });

    test('becomes a restaurant addressed by its source and id', () {
      // Arrange
      final pin = TilePin.tryFrom(_pin(source: 'seed'))!;

      // Act
      final restaurant = pin.toRestaurant();

      // Assert
      expect(
        restaurant.ref,
        const VenueRef(source: MenuSource.website, platformId: 'place/123'),
      );
      expect(restaurant.name, 'גריל');
      expect(restaurant.score, 7.5);
      expect(restaurant.counts, isNull);
      expect(restaurant.greenCount, 12);
      expect(restaurant.dishCount, isNull);
      expect(restaurant.lastSeenAt, isNull);
    });

    test('reads a place pin back as its stored menu key', () {
      // Act
      final ref = refOfPin('place_osm:node%2F123', PinSource.pdf);

      // Assert
      expect(
        ref,
        const VenueRef(
          source: MenuSource.scan,
          platformId: 'place/osm:node/123',
        ),
      );
    });

    test('reads any other pin back with its own source and key', () {
      // Act
      final ref = refOfPin('ref_website_https%3A%2F%2Fa.co.il', PinSource.pdf);

      // Assert
      expect(
        ref,
        const VenueRef(
          source: MenuSource.website,
          platformId: 'https://a.co.il',
        ),
      );
    });

    test('keeps an id it cannot read back as it is', () {
      for (final id in <String>[
        'place_h_abc',
        'ref_scan_h_abc',
        'ref_nosuch_x',
        'ref_scan_',
        'place_%E0%A4',
        'place_%zz',
        'other',
      ]) {
        expect(
          refOfPin(id, PinSource.website),
          VenueRef(source: MenuSource.website, platformId: id),
          reason: id,
        );
      }
    });

    test('an unscored pin becomes a restaurant with no green count', () {
      // Act
      final restaurant = TilePin.tryFrom(_pin(score: null))!.toRestaurant();

      // Assert
      expect(restaurant.pinGreenCount, isNull);
      expect(restaurant.greenCount, 0);
    });

    test('compares by its fields', () {
      // Arrange
      final a = TilePin.tryFrom(_pin())!;
      final b = TilePin.tryFrom(_pin())!;
      final c = TilePin.tryFrom(_pin(green: 1))!;

      // Act and assert
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a.toString(), contains('place_123'));
    });
  });

  group('PinTile.tryFrom (D48)', () {
    test('reads the cell and its pins, skipping one that does not read', () {
      // Act
      final tile = PinTile.tryFrom(<String, Object?>{
        'cell': 'sv8wr',
        'pins': [_pin(), _pin(id: null), 'junk'],
      })!;

      // Assert
      expect(tile.cell, 'sv8wr');
      expect(tile.pins, hasLength(1));
    });

    test('an empty cell has no pins', () {
      // Act
      final tile = PinTile.tryFrom(<String, Object?>{
        'cell': 'sv8wr',
        'pins': <Object?>[],
      });

      // Assert
      expect(tile, const PinTile(cell: 'sv8wr', pins: []));
      expect(tile.hashCode, const PinTile(cell: 'sv8wr', pins: []).hashCode);
      expect(tile.toString(), 'PinTile(sv8wr, 0 pins)');
    });

    test('refuses another shape', () {
      // Act and assert
      expect(PinTile.tryFrom(null), isNull);
      expect(PinTile.tryFrom(<String, Object?>{'cell': 'sv8wr'}), isNull);
      expect(PinTile.tryFrom(<String, Object?>{'pins': <Object?>[]}), isNull);
    });
  });

  group('MapCluster and ClusterTile (D48)', () {
    Map<String, Object?> cluster({
      Object? cell = 'sv8wr',
      Object? count = 14,
      Object? lat = 32.08,
      Object? lng = 34.78,
    }) => <String, Object?>{
      'cell': cell,
      'count': count,
      'lat': lat,
      'lng': lng,
    };

    test("reads the contract's example", () {
      // Act
      final tile = ClusterTile.tryFrom(<String, Object?>{
        'cell': 'sv8w',
        'clusters': [cluster()],
      });

      // Assert
      expect(
        tile,
        const ClusterTile(
          cell: 'sv8w',
          clusters: [
            MapCluster(
              cell: 'sv8wr',
              count: 14,
              latitude: 32.08,
              longitude: 34.78,
            ),
          ],
        ),
      );
      expect(tile!.toString(), 'ClusterTile(sv8w, 1 clusters)');
      expect(tile.clusters.single.toString(), 'MapCluster(sv8wr, 14)');
    });

    test('skips a cluster that does not read', () {
      // Act
      final tile = ClusterTile.tryFrom(<String, Object?>{
        'cell': 'sv8w',
        'clusters': [
          cluster(cell: ''),
          cluster(count: 0),
          cluster(count: 1.5),
          cluster(lat: null),
          cluster(lng: 200),
          cluster(lat: double.infinity),
          'junk',
          cluster(cell: 'sv8wx', count: 1),
        ],
      })!;

      // Assert
      expect(tile.clusters.map((c) => c.cell), ['sv8wx']);
    });

    test('refuses another shape', () {
      // Act and assert
      expect(ClusterTile.tryFrom('x'), isNull);
      expect(ClusterTile.tryFrom(<String, Object?>{'cell': 'sv8w'}), isNull);
    });

    test('compares by its fields', () {
      // Arrange
      final a = MapCluster.tryFrom(cluster())!;
      final b = MapCluster.tryFrom(cluster())!;
      final tileA = ClusterTile(cell: 'sv8w', clusters: [a]);
      final tileB = ClusterTile(cell: 'sv8w', clusters: [b]);

      // Act and assert
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(tileA, tileB);
      expect(tileA.hashCode, tileB.hashCode);
    });
  });
}
