import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/services/place/photon/photon_restaurant_mapper.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';

/// `name`, a fixture under `test/fixtures/photon/`, decoded.
Object? _fixture(String name) =>
    jsonDecode(File('test/fixtures/photon/$name').readAsStringSync());

/// One Photon feature with `properties` at `lon`, `lat`.
Map<String, Object?> _feature(
  Map<String, Object?> properties, {
  Object? coordinates = const <Object?>[34.77, 32.06],
}) => <String, Object?>{
  'type': 'Feature',
  'properties': <String, Object?>{
    'osm_type': 'N',
    'osm_id': 1,
    'osm_key': 'amenity',
    'osm_value': 'restaurant',
    'countrycode': 'IL',
    'name': 'Example',
    ...properties,
  },
  'geometry': <String, Object?>{'type': 'Point', 'coordinates': coordinates},
};

/// A reply holding [features].
Map<String, Object?> _reply(List<Object?> features) => <String, Object?>{
  'type': 'FeatureCollection',
  'features': features,
};

void main() {
  group('PhotonRestaurantMapper (issue #651)', () {
    test('maps the synthetic reply: eating places in Israel, merged and '
        'addressed', () {
      // Act
      final places = PhotonRestaurantMapper.map(
        _fixture('photon_restaurants_synthetic.json'),
      )!;

      // Assert
      expect(places.map((p) => p.id), <String>[
        'osm:node/1001',
        'osm:node/1003',
        'osm:node/1005',
        'osm:relation/1006',
        'osm:node/1009',
      ]);
      expect(places[0].name, 'Example Grill');
      expect(places[0].address, 'דוגמה 12, תל אביב');
      expect(places[0].city, 'תל אביב');
      expect(places[0].latitude, 32.0701);
      expect(places[0].longitude, 34.7701);
      expect(places[1].name, 'Example Grill, the port branch');
      expect(places[2].address, 'הראשי 48, הרצליה פיתוח');
      expect(places[2].city, 'הרצליה פיתוח');
      expect(places[3].address, 'חיפה');
      expect(places[4].address, isNull);
      expect(places[4].city, isNull);
    });

    test('maps the two real restaurants of the recorded street reply', () {
      // Act
      final places = PhotonRestaurantMapper.map(
        _fixture('photon_herzl_tel_aviv_default.json'),
      )!;

      // Assert
      expect(places.map((p) => p.name), <String>[
        'Donkey Fresh Mex',
        'PokeShop',
      ]);
      expect(places.first.id, 'osm:node/4989545303');
      expect(places.first.address, 'הרצל 10, תל אביב');
    });

    test('is null for a reply that is not one', () {
      expect(PhotonRestaurantMapper.map(null), isNull);
      expect(PhotonRestaurantMapper.map(<Object?>[]), isNull);
      expect(PhotonRestaurantMapper.map(<String, Object?>{}), isNull);
      expect(
        PhotonRestaurantMapper.map(<String, Object?>{'features': 'x'}),
        isNull,
      );
    });

    test('drops a feature that breaks a rule, and keeps the rest', () {
      // Arrange
      final reply = _reply(<Object?>[
        'not a feature',
        <String, Object?>{'properties': 1, 'geometry': <String, Object?>{}},
        _feature(<String, Object?>{'osm_key': 'shop'}),
        _feature(<String, Object?>{'osm_value': 'school'}),
        _feature(<String, Object?>{'countrycode': 'PS', 'osm_id': 2}),
        _feature(<String, Object?>{'countrycode': null, 'osm_id': 3}),
        _feature(<String, Object?>{'name': '  ', 'osm_id': 4}),
        _feature(<String, Object?>{'osm_type': 'X', 'osm_id': 5}),
        _feature(<String, Object?>{'osm_id': -1}),
        _feature(<String, Object?>{'osm_id': '6'}),
        _feature(<String, Object?>{'osm_id': 7}, coordinates: <Object?>[1]),
        _feature(<String, Object?>{'osm_id': 8}, coordinates: 'x'),
        _feature(
          <String, Object?>{'osm_id': 9},
          coordinates: <Object?>[double.nan, 32],
        ),
        _feature(
          <String, Object?>{'osm_id': 10},
          coordinates: <Object?>['34', 32],
        ),
        <String, Object?>{
          'properties': <String, Object?>{},
          'geometry': 'point',
        },
        _feature(<String, Object?>{'countrycode': 'il', 'osm_id': 11}),
      ]);

      // Act
      final places = PhotonRestaurantMapper.map(reply)!;

      // Assert
      expect(places.map((p) => p.id), <String>['osm:node/11']);
    });

    test('an address drops a blank number, and a street with no letter', () {
      // Arrange
      final reply = _reply(<Object?>[
        _feature(<String, Object?>{
          'osm_id': 1,
          'name': 'A',
          'street': 'Herzl',
          'housenumber': ' ',
          'city': 'Haifa',
        }),
        _feature(<String, Object?>{
          'osm_id': 2,
          'name': 'B',
          'street': '1240',
          'housenumber': '5',
        }),
        _feature(<String, Object?>{
          'osm_id': 3,
          'name': 'C',
          'street': 'Herzl',
          'housenumber': '5',
        }),
      ]);

      // Act
      final places = PhotonRestaurantMapper.map(reply)!;

      // Assert
      expect(places.map((p) => p.address), <String?>[
        'Herzl, Haifa',
        null,
        'Herzl 5',
      ]);
    });

    test('keeps two places of one name apart when they are far apart, and '
        'merges the same id', () {
      // Arrange
      final reply = _reply(<Object?>[
        _feature(<String, Object?>{'osm_id': 1, 'name': 'Same'}),
        _feature(<String, Object?>{'osm_id': 1, 'name': 'Other'}),
        _feature(
          <String, Object?>{'osm_id': 2, 'name': ' same '},
          coordinates: <Object?>[34.7705, 32.0605],
        ),
        _feature(
          <String, Object?>{'osm_id': 3, 'name': 'Same'},
          coordinates: <Object?>[34.80, 32.06],
        ),
      ]);

      // Act
      final places = PhotonRestaurantMapper.map(reply)!;

      // Assert
      expect(places.map((p) => p.id), <String>['osm:node/1', 'osm:node/3']);
    });

    test('answers at most restaurantSearchMaxResults places', () {
      // Arrange
      final reply = _reply(<Object?>[
        for (var i = 1; i <= 20; i++)
          _feature(
            <String, Object?>{'osm_id': i, 'name': 'Place $i'},
            coordinates: <Object?>[34.7 + i / 100, 32.0],
          ),
      ]);

      // Act
      final places = PhotonRestaurantMapper.map(reply)!;

      // Assert
      expect(places, hasLength(restaurantSearchMaxResults));
      expect(places, everyElement(isA<RestaurantPlace>()));
    });

    test('every food value is kept', () {
      // Arrange
      final values = PhotonRestaurantMapper.eatingPlaceValues.toList();
      final reply = _reply(<Object?>[
        for (final (i, value) in values.indexed)
          _feature(<String, Object?>{
            'osm_id': i + 1,
            'osm_value': value,
            'name': 'Place $i',
          }),
      ]);

      // Act
      final places = PhotonRestaurantMapper.map(reply)!;

      // Assert
      expect(places, hasLength(values.length));
    });
  });
}
