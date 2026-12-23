import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';

/// A `RestaurantSummary` as the backend sends it, with [overrides] on
/// top; a null override removes the key.
Map<String, Object?> _summary([Map<String, Object?> overrides = const {}]) {
  final json = <String, Object?>{
    'source': 'scan',
    'platform_id': 'abc123',
    'name': 'Example grill',
    'city': 'Tel Aviv',
    'address': 'Dizengoff 1',
    'place_id': 'ChIJ123',
    'latitude': 32.08,
    'longitude': 34.78,
    'score': 8.6,
    'counts': <String, Object?>{
      'green': 9,
      'yellow': 14,
      'hidden_carb_yellow': 2,
      'red': 21,
    },
    'dish_count': 50,
    'last_seen_at': '2026-12-01T10:00:00Z',
  };
  for (final entry in overrides.entries) {
    if (entry.value == null) {
      json.remove(entry.key);
    } else {
      json[entry.key] = entry.value;
    }
  }
  return json;
}

/// A menu for `scan/abc123` with one dish.
Menu _menu() => Menu(
  venueRef: const VenueRef(source: MenuSource.scan, platformId: 'abc123'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'mains',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: 'Steak',
          description: 'With salad',
          price: 98,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// An analysis of [_menu], as the backend serves it: no options.
MenuAnalysed _analysis() => MenuAnalysed(
  dishes: const <AnalysedDish>[
    AnalysedDish(
      dishId: 'd1',
      name: 'Steak',
      verdict: DishVerdict.orderAsIs,
      why: 'Protein.',
    ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '1'),
  analysedAt: DateTime.utc(2026, 12),
  schemaVersion: MenuAnalysed.currentSchemaVersion,
);

/// [value] through a JSON round trip, as `jsonDecode` would hand it over.
Map<String, Object?> _wire(Map<String, Object?> value) =>
    jsonDecode(jsonEncode(value)) as Map<String, Object?>;

void main() {
  group('MapArea', () {
    test('writes west,south,east,north to six decimals', () {
      // Arrange
      const area = MapArea(
        west: 34.7,
        south: 32.0512345678,
        east: 34.9,
        north: 32.2,
      );

      // Act
      final bbox = area.bboxParameter;

      // Assert
      expect(bbox, '34.700000,32.051235,34.900000,32.200000');
    });

    test('clamps edges beyond the world', () {
      // Arrange
      const area = MapArea(west: -200, south: -95, east: 200, north: 95);

      // Act
      final bbox = area.bboxParameter;

      // Assert
      expect(bbox, '-180.000000,-90.000000,180.000000,90.000000');
    });

    test('contains a point inside and on its edges, not outside', () {
      // Arrange
      const area = MapArea(west: 34, south: 32, east: 35, north: 33);

      // Act and assert
      expect(area.contains(32.5, 34.5), isTrue);
      expect(area.contains(32, 34), isTrue);
      expect(area.contains(33.1, 34.5), isFalse);
      expect(area.contains(32.5, 35.1), isFalse);
    });

    test('compares by its edges', () {
      // Arrange
      const a = MapArea(west: 1, south: 2, east: 3, north: 4);
      const b = MapArea(west: 1, south: 2, east: 3, north: 4);
      const c = MapArea(west: 1, south: 2, east: 3, north: 5);

      // Act and assert
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a.toString(), contains('1.000000'));
    });
  });

  group('RestaurantCounts.tryFrom', () {
    test('reads the four counts', () {
      // Act
      final counts = RestaurantCounts.tryFrom(const <String, Object?>{
        'green': 1,
        'yellow': 2,
        'hidden_carb_yellow': 1,
        'red': 3,
      });

      // Assert
      expect(
        counts,
        const RestaurantCounts(
          green: 1,
          yellow: 2,
          hiddenCarbYellow: 1,
          red: 3,
        ),
      );
      expect(counts.toString(), contains('1'));
    });

    for (final (label, json) in <(String, Map<String, Object?>)>[
      ('a missing count', {'green': 1, 'yellow': 2, 'red': 3}),
      (
        'a fractional count',
        {'green': 1.5, 'yellow': 2, 'hidden_carb_yellow': 0, 'red': 3},
      ),
      (
        'a negative count',
        {'green': -1, 'yellow': 2, 'hidden_carb_yellow': 0, 'red': 3},
      ),
      (
        'more hidden-carb dishes than yellow ones',
        {'green': 1, 'yellow': 2, 'hidden_carb_yellow': 3, 'red': 3},
      ),
    ]) {
      test('answers null for $label', () {
        // Act and assert
        expect(RestaurantCounts.tryFrom(json), isNull);
      });
    }
  });

  group('Restaurant.tryFrom', () {
    test('reads every field of a summary', () {
      // Act
      final restaurant = Restaurant.tryFrom(_wire(_summary()));

      // Assert
      expect(restaurant, isNotNull);
      restaurant!;
      expect(
        restaurant.ref,
        const VenueRef(source: MenuSource.scan, platformId: 'abc123'),
      );
      expect(restaurant.name, 'Example grill');
      expect(restaurant.city, 'Tel Aviv');
      expect(restaurant.address, 'Dizengoff 1');
      expect(restaurant.placeId, 'ChIJ123');
      expect(restaurant.latitude, 32.08);
      expect(restaurant.longitude, 34.78);
      expect(restaurant.score, 8.6);
      expect(restaurant.counts?.green, 9);
      expect(restaurant.counts?.hiddenCarbYellow, 2);
      expect(restaurant.dishCount, 50);
      expect(restaurant.lastSeenAt, DateTime.utc(2026, 12, 1, 10));
      expect(restaurant, Restaurant.tryFrom(_wire(_summary())));
      expect(restaurant.hashCode, Restaurant.tryFrom(_summary())!.hashCode);
      expect(restaurant.toString(), contains('scan'));
      expect(restaurant.greenCount, 9);
      expect(restaurant.pinGreenCount, isNull);
    });

    test("a map tile's pin counts its green dishes alone (D48)", () {
      // Arrange
      const pin = Restaurant(
        ref: VenueRef(source: MenuSource.scan, platformId: 'place_1'),
        latitude: 32.08,
        longitude: 34.78,
        score: 7.5,
        pinGreenCount: 4,
      );
      const bare = Restaurant(
        ref: VenueRef(source: MenuSource.scan, platformId: 'place_2'),
        latitude: 32.08,
        longitude: 34.78,
      );

      // Act and assert
      expect(pin.greenCount, 4);
      expect(pin.counts, isNull);
      expect(
        pin,
        isNot(
          const Restaurant(
            ref: VenueRef(source: MenuSource.scan, platformId: 'place_1'),
            latitude: 32.08,
            longitude: 34.78,
            score: 7.5,
            pinGreenCount: 5,
          ),
        ),
      );
      expect(bare.greenCount, 0);
    });

    test('reads whole-number coordinates and a whole score', () {
      // Act
      final restaurant = Restaurant.tryFrom(
        _summary(const {'latitude': 32, 'longitude': 34, 'score': 7}),
      );

      // Assert
      expect(restaurant?.latitude, 32.0);
      expect(restaurant?.score, 7.0);
    });

    test('reads blank and missing text fields as null, trimming the rest', () {
      // Act
      final restaurant = Restaurant.tryFrom(
        _summary(const {'name': '  Grill  ', 'city': '   ', 'address': 4}),
      );
      final bare = Restaurant.tryFrom(
        _summary(const {'name': null, 'place_id': null}),
      );

      // Assert
      expect(restaurant?.name, 'Grill');
      expect(restaurant?.city, isNull);
      expect(restaurant?.address, isNull);
      expect(bare?.name, isNull);
      expect(bare?.placeId, isNull);
    });

    for (final (label, overrides) in <(String, Map<String, Object?>)>[
      ('a score above 10', {'score': 10.5}),
      ('a negative score', {'score': -1}),
      ('a score with no counts', {'counts': null}),
      ('counts with no score', {'score': null}),
      (
        'counts that do not read',
        {
          'counts': <String, Object?>{'green': 1},
        },
      ),
    ]) {
      test('drops both score and counts for $label', () {
        // Act
        final restaurant = Restaurant.tryFrom(_summary(overrides));

        // Assert
        expect(restaurant, isNotNull);
        expect(restaurant?.score, isNull);
        expect(restaurant?.counts, isNull);
      });
    }

    for (final (label, overrides) in <(String, Map<String, Object?>)>[
      ('no source', {'source': null}),
      ('a source this build does not know', {'source': 'tabit2'}),
      ('a blank platform id', {'platform_id': ''}),
      ('no latitude', {'latitude': null}),
      ('a latitude beyond the pole', {'latitude': 91}),
      ('a longitude beyond the date line', {'longitude': -181}),
      ('a text longitude', {'longitude': '34.7'}),
      ('a negative dish count', {'dish_count': -1}),
      ('no time', {'last_seen_at': null}),
      ('a time that does not parse', {'last_seen_at': 'yesterday'}),
    ]) {
      test('answers null for $label', () {
        // Act and assert
        expect(Restaurant.tryFrom(_summary(overrides)), isNull);
      });
    }
  });

  group('RestaurantDetail.tryFrom', () {
    test('reads the summary, the stored menu and its analysis', () {
      // Arrange
      final json = _wire(<String, Object?>{
        ..._summary(),
        'menu': _menu().toJson(),
        'analysis': _analysis().toJson()..remove('options'),
      });

      // Act
      final detail = RestaurantDetail.tryFrom(json);

      // Assert
      expect(detail, isNotNull);
      expect(detail?.restaurant.name, 'Example grill');
      expect(detail?.menu, _menu());
      expect(detail?.analysis?.dishes.single.verdict, DishVerdict.orderAsIs);
      expect(detail, RestaurantDetail.tryFrom(json));
      expect(detail.hashCode, RestaurantDetail.tryFrom(json).hashCode);
    });

    test('a menu that does not read leaves menu and analysis null', () {
      // Arrange
      final json = _wire(<String, Object?>{
        ..._summary(),
        'menu': <String, Object?>{'categories': 'none'},
        'analysis': _analysis().toJson(),
      });

      // Act
      final detail = RestaurantDetail.tryFrom(json);

      // Assert
      expect(detail?.restaurant, isNotNull);
      expect(detail?.menu, isNull);
      expect(detail?.analysis, isNull);
    });

    test('an analysis that does not read leaves only it null', () {
      // Arrange
      final json = _wire(<String, Object?>{
        ..._summary(),
        'menu': _menu().toJson(),
        'analysis': <String, Object?>{'dishes': 3},
      });

      // Act
      final detail = RestaurantDetail.tryFrom(json);

      // Assert
      expect(detail?.menu, isNotNull);
      expect(detail?.analysis, isNull);
    });

    test('answers null when the summary part does not read', () {
      // Act and assert
      expect(
        RestaurantDetail.tryFrom(_summary(const {'platform_id': null})),
        isNull,
      );
    });
  });

  group('RestaurantDetail.menuAs (issue #736)', () {
    const pinRef = VenueRef(
      source: MenuSource.scan,
      platformId: 'place/osm:node/42',
    );

    RestaurantDetail detail(Menu? menu) => RestaurantDetail(
      restaurant: Restaurant.tryFrom(_summary())!,
      menu: menu,
      analysis: null,
    );

    test('keeps the stored menu under the reference it was opened by, with '
        'its dishes, currency, name and the time it was read', () {
      // Act
      final kept = detail(_menu()).menuAs(pinRef);

      // Assert
      expect(kept?.venueRef, pinRef);
      expect(kept?.categories, _menu().categories);
      expect(kept?.currency, _menu().currency);
      expect(kept?.fetchedAt, _menu().fetchedAt);
      expect(kept?.venueName, _menu().venueName);
    });

    test('answers the stored menu itself when it already has that '
        'reference', () {
      // Act and assert
      expect(detail(_menu()).menuAs(_menu().venueRef), _menu());
    });

    test('answers null when there is no stored menu this build reads', () {
      // Act and assert
      expect(detail(null).menuAs(pinRef), isNull);
    });
  });
}
