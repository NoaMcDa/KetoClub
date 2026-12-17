import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';

void main() {
  group('KnownPlace (issue #443)', () {
    const haifa = KnownPlace(
      id: 'haifa',
      nameEn: 'Haifa',
      nameHe: 'חיפה',
      latitude: 32.794,
      longitude: 34.9896,
    );

    test('nameFor gives the Hebrew name under Hebrew', () {
      // Assert
      expect(haifa.nameFor('he'), 'חיפה');
    });

    test('nameFor gives the English name under English and under any other '
        'language', () {
      // Assert
      expect(haifa.nameFor('en'), 'Haifa');
      expect(haifa.nameFor('fr'), 'Haifa');
    });

    test('two places with the same fields are equal and hash alike', () {
      // Arrange
      const same = KnownPlace(
        id: 'haifa',
        nameEn: 'Haifa',
        nameHe: 'חיפה',
        latitude: 32.794,
        longitude: 34.9896,
      );

      // Assert
      expect(same, equals(haifa));
      expect(same.hashCode, haifa.hashCode);
    });

    test('a place differing in any one field is not equal', () {
      // Arrange
      const others = <KnownPlace>[
        KnownPlace(
          id: 'other',
          nameEn: 'Haifa',
          nameHe: 'חיפה',
          latitude: 32.794,
          longitude: 34.9896,
        ),
        KnownPlace(
          id: 'haifa',
          nameEn: 'Other',
          nameHe: 'חיפה',
          latitude: 32.794,
          longitude: 34.9896,
        ),
        KnownPlace(
          id: 'haifa',
          nameEn: 'Haifa',
          nameHe: 'אחר',
          latitude: 32.794,
          longitude: 34.9896,
        ),
        KnownPlace(
          id: 'haifa',
          nameEn: 'Haifa',
          nameHe: 'חיפה',
          latitude: 31,
          longitude: 34.9896,
        ),
        KnownPlace(
          id: 'haifa',
          nameEn: 'Haifa',
          nameHe: 'חיפה',
          latitude: 32.794,
          longitude: 35,
        ),
      ];

      // Assert
      for (final other in others) {
        expect(other, isNot(equals(haifa)));
      }
    });

    test('toString names the place by its id', () {
      // Assert
      expect(haifa.toString(), 'KnownPlace(haifa)');
    });
  });

  group('StreetPlace (issue #449)', () {
    const herzl = StreetPlace(
      label: 'הרצל 10, תל אביב',
      city: 'תל אביב',
      latitude: 32.0625697,
      longitude: 34.7698648,
    );

    test('toJson stores the label and coordinates, never the city', () {
      // Assert
      expect(herzl.toJson(), <String, Object?>{
        'label': 'הרצל 10, תל אביב',
        'latitude': 32.0625697,
        'longitude': 34.7698648,
      });
    });

    test('tryFrom reads a search answer, city included, trimming text', () {
      // Act
      final read = StreetPlace.tryFrom(<String, Object?>{
        'label': '  Dizengoff, Tel Aviv ',
        'city': ' Tel Aviv ',
        'latitude': 32,
        'longitude': 34.77,
      });

      // Assert
      expect(read, isNotNull);
      expect(read!.label, 'Dizengoff, Tel Aviv');
      expect(read.city, 'Tel Aviv');
      expect(read.latitude, 32.0);
      expect(read.longitude, 34.77);
    });

    test('tryFrom reads a blank or non-string city as none', () {
      for (final city in <Object?>[null, '', '  ', 5]) {
        // Act
        final read = StreetPlace.tryFrom(<String, Object?>{
          'label': 'Herzl',
          'city': city,
          'latitude': 32.0,
          'longitude': 34.0,
        });

        // Assert
        expect(read!.city, isNull, reason: '$city');
      }
    });

    test('tryFrom rejects a missing or blank label and unusable '
        'coordinates', () {
      for (final json in <Map<String, Object?>>[
        <String, Object?>{'latitude': 32.0, 'longitude': 34.0},
        <String, Object?>{'label': ' ', 'latitude': 32.0, 'longitude': 34.0},
        <String, Object?>{'label': 3, 'latitude': 32.0, 'longitude': 34.0},
        <String, Object?>{'label': 'a', 'latitude': null, 'longitude': 34.0},
        <String, Object?>{'label': 'a', 'latitude': 32.0, 'longitude': '34'},
        <String, Object?>{
          'label': 'a',
          'latitude': double.nan,
          'longitude': 34.0,
        },
        <String, Object?>{
          'label': 'a',
          'latitude': 32.0,
          'longitude': double.infinity,
        },
        <String, Object?>{'label': 'a', 'latitude': -91.0, 'longitude': 34.0},
        <String, Object?>{'label': 'a', 'latitude': 32.0, 'longitude': 181.0},
      ]) {
        // Assert
        expect(StreetPlace.tryFrom(json), isNull, reason: '$json');
      }
    });

    test('two streets with the same fields are equal and hash alike, and '
        'toString does not reveal where', () {
      // Arrange
      const same = StreetPlace(
        label: 'הרצל 10, תל אביב',
        city: 'תל אביב',
        latitude: 32.0625697,
        longitude: 34.7698648,
      );
      const other = StreetPlace(
        label: 'הרצל 10, תל אביב',
        latitude: 32.0625697,
        longitude: 34.7698648,
      );

      // Assert
      expect(same, equals(herzl));
      expect(same.hashCode, herzl.hashCode);
      expect(other, isNot(equals(herzl)));
      expect(herzl.toString(), isNot(contains('הרצל')));
      expect(herzl.toString(), isNot(contains('32')));
    });
  });

  group('RestaurantPlace (issue #651)', () {
    const vitrina = RestaurantPlace(
      id: 'osm:node/42',
      name: 'Vitrina',
      address: 'Herzl 10, Tel Aviv',
      city: 'Tel Aviv',
      latitude: 32.0625,
      longitude: 34.7698,
    );
    const herzl = StreetPlace(
      label: 'Herzl 10, Tel Aviv',
      city: 'Tel Aviv',
      latitude: 32.0625,
      longitude: 34.7698,
    );

    test('toJson then tryFrom round-trips every field', () {
      expect(RestaurantPlace.tryFrom(vitrina.toJson()), vitrina);
      expect(
        RestaurantPlace.tryFrom(vitrina.toJson()).hashCode,
        vitrina.hashCode,
      );
    });

    test('toJson leaves out an unknown address and city', () {
      // Arrange
      const bare = RestaurantPlace(
        id: 'osm:way/7',
        name: 'Bare',
        latitude: 31.7,
        longitude: 35.2,
      );

      // Act
      final json = bare.toJson();

      // Assert
      expect(json.keys, isNot(contains('address')));
      expect(json.keys, isNot(contains('city')));
      expect(RestaurantPlace.tryFrom(json), bare);
    });

    test('tryFrom refuses a blank id or name and a bad coordinate', () {
      final good = vitrina.toJson();
      expect(RestaurantPlace.tryFrom({...good, 'id': '  '}), isNull);
      expect(RestaurantPlace.tryFrom({...good, 'name': 3}), isNull);
      expect(RestaurantPlace.tryFrom({...good, 'latitude': 'x'}), isNull);
      expect(
        RestaurantPlace.tryFrom({...good, 'longitude': double.nan}),
        isNull,
      );
      expect(RestaurantPlace.tryFrom({...good, 'latitude': 91}), isNull);
      expect(RestaurantPlace.tryFrom({...good, 'longitude': 181}), isNull);
    });

    test('tryFrom trims and reads a blank address or city as none', () {
      final place = RestaurantPlace.tryFrom({
        ...vitrina.toJson(),
        'name': ' Vitrina ',
        'address': ' ',
        'city': 7,
      });
      expect(place!.name, 'Vitrina');
      expect(place.address, isNull);
      expect(place.city, isNull);
    });

    test('storeKey keys the store by the place', () {
      expect(vitrina.storeKey, 'place/osm:node/42');
      expect(vitrina.isByHand, isFalse);
    });

    test('canGoOnMap holds inside the Israel box only, and for an id the '
        'store keeps', () {
      expect(vitrina.canGoOnMap, isTrue);
      RestaurantPlace at(double lat, double lon, {String id = 'osm:node/1'}) =>
          RestaurantPlace(id: id, name: 'X', latitude: lat, longitude: lon);
      expect(at(29.4, 34.2).canGoOnMap, isTrue);
      expect(at(33.4, 35.9).canGoOnMap, isTrue);
      expect(at(29.39, 34.5).canGoOnMap, isFalse);
      expect(at(32, 36).canGoOnMap, isFalse);
      // A swapped pair lies outside the box.
      expect(at(34.77, 32.06).canGoOnMap, isFalse);
      expect(at(32, 34.8, id: 'x' * 201).canGoOnMap, isFalse);
    });

    test('byHand names the place, takes the street as its address and '
        'derives an id from the coordinates and the name', () {
      // Act
      final place = RestaurantPlace.byHand(
        name: '  Corner   Café ',
        street: herzl,
      );

      // Assert
      expect(place.name, 'Corner Café');
      expect(place.address, 'Herzl 10, Tel Aviv');
      expect(place.city, 'Tel Aviv');
      expect(place.latitude, herzl.latitude);
      expect(place.longitude, herzl.longitude);
      expect(place.isByHand, isTrue);
      expect(place.id, startsWith('hand:32.06250,34.76980:'));
      expect(place.id, matches(RegExp(r'^hand:[0-9.,]+:[0-9a-f]{8}$')));
    });

    test('two people adding the same name at the same street share one id, '
        'whatever its case and spacing; another name does not', () {
      final a = RestaurantPlace.byHand(name: 'Corner Café', street: herzl);
      final b = RestaurantPlace.byHand(name: ' corner  café', street: herzl);
      final c = RestaurantPlace.byHand(name: 'Other', street: herzl);
      expect(a.id, b.id);
      expect(a.id, isNot(c.id));
    });

    test('nameKey compares names as two spellings of one', () {
      expect(RestaurantPlace.nameKey(' Café\tNoam '), 'café noam');
    });

    test('toString never names the place', () {
      expect(vitrina.toString(), isNot(contains('Vitrina')));
      expect(vitrina.toString(), isNot(contains('Herzl')));
    });
  });

  group('isPlaceRef (issue #722)', () {
    test('a scan or website menu keyed by its place is one', () {
      // Arrange
      const refs = [
        VenueRef(source: MenuSource.scan, platformId: 'place/osm:node/42'),
        VenueRef(source: MenuSource.website, platformId: 'place/overture:ab'),
        VenueRef(
          source: MenuSource.scan,
          platformId: 'place/hand:32.10000,34.80000:0000abcd',
        ),
      ];

      // Assert
      for (final ref in refs) {
        expect(isPlaceRef(ref), isTrue, reason: ref.platformId);
      }
    });

    test("a scan's fingerprint, a website's address and a platform's id "
        'are not', () {
      // Arrange
      const refs = [
        VenueRef(source: MenuSource.scan, platformId: 'ab12cd'),
        VenueRef(
          source: MenuSource.website,
          platformId: 'https://cafe.co.il/place/menu',
        ),
        VenueRef(source: MenuSource.wolt, platformId: 'place/osm:node/42'),
        VenueRef(source: MenuSource.tenbis, platformId: '123'),
      ];

      // Assert
      for (final ref in refs) {
        expect(isPlaceRef(ref), isFalse, reason: ref.platformId);
      }
    });
  });
}
