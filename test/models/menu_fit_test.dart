import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/restaurant.dart';

/// The server's own tally and its counts for many choices of preferences,
/// written by `backend/tests/test_diet_fit.py`.
Map<String, Object?> _fixture() =>
    jsonDecode(File('test/fixtures/diet/menu_fit.json').readAsStringSync())
        as Map<String, Object?>;

void main() {
  group('MenuFit (D64)', () {
    test('lists the preferences in the order the server does', () {
      expect(
        _fixture()['profiles'],
        DietProfile.values.map((profile) => profile.wire),
      );
    });

    test('counts every choice as the server does', () {
      final fixture = _fixture();
      final fit = MenuFit.tryFrom(fixture['fit'])!;
      final choices = (fixture['choices']! as List<Object?>)
          .cast<Map<String, Object?>>();

      expect(choices, isNotEmpty);
      for (final choice in choices) {
        final profiles = <DietProfile>{
          for (final wire in choice['profiles']! as List<Object?>)
            DietProfile.tryParse(wire! as String)!,
        };
        final counts = fit.countsFor(profiles);
        expect(
          <int>[counts.suitable, counts.withChange, counts.notSuitable],
          choice['counts'],
          reason: '$profiles',
        );
      }
    });

    test('is none when it is of another version or does not read', () {
      Object? tally({Object? v = 2, Object? dishes = const {'8191': 2}}) =>
          <String, Object?>{'v': v, 'dishes': dishes};

      expect(MenuFit.tryFrom(tally()), isNotNull);
      for (final broken in <Object?>[
        null,
        'fit',
        tally(v: 1),
        tally(v: 3),
        tally(v: null),
        tally(dishes: null),
        tally(dishes: <String, Object?>{}),
        tally(dishes: <String, Object?>{'x': 1}),
        tally(dishes: <String, Object?>{'-1': 1}),
        tally(dishes: <String, Object?>{'67108864': 1}),
        tally(dishes: <String, Object?>{'1': 0}),
        tally(dishes: <String, Object?>{'1': 1.5}),
        tally(dishes: <String, Object?>{'1': 1, '2': 'two'}),
      ]) {
        expect(MenuFit.tryFrom(broken), isNull, reason: '$broken');
      }
    });

    test('the percentage is of the dishes judged, and none of none', () {
      expect(
        const FitCounts(suitable: 18, withChange: 9, notSuitable: 3).percent,
        60,
      );
      expect(
        const FitCounts(suitable: 0, withChange: 0, notSuitable: 0).percent,
        isNull,
      );
    });

    test('equal tallies and counts are equal', () {
      MenuFit read(Map<String, Object?> dishes) =>
          MenuFit.tryFrom(<String, Object?>{'v': 2, 'dishes': dishes})!;
      final one = read(<String, Object?>{'1': 2, '3': 4});
      final same = read(<String, Object?>{'3': 4, '1': 2});

      expect(one, same);
      expect(one.hashCode, same.hashCode);
      expect(one, isNot(read(<String, Object?>{'1': 2})));
      expect('$one', contains('MenuFit'));
      const counts = FitCounts(suitable: 1, withChange: 2, notSuitable: 3);
      // Not const, so equality is not identity.
      // ignore: prefer_const_constructors
      final equal = FitCounts(suitable: 1, withChange: 2, notSuitable: 3);
      expect(counts, equal);
      expect(counts.hashCode, equal.hashCode);
      expect('$counts', contains('1, 2, 3'));
    });
  });

  group('A restaurant carries its tally', () {
    const fit = <String, Object?>{
      'v': 2,
      'dishes': <String, Object?>{'16': 3},
    };

    test('from a map tile, through to the restaurant it makes', () {
      TilePin pin(Object? tally) => TilePin.tryFrom(<String, Object?>{
        'id': 'place_x',
        'lat': 32.0,
        'lng': 34.8,
        'source': 'scan',
        'fit': tally,
      })!;

      final restaurant = pin(fit).toRestaurant();
      expect(restaurant.fit!.countsFor({DietProfile.dairyFree}).suitable, 3);
      expect(pin(fit), pin(fit));
      expect(pin(fit), isNot(pin(null)));
      // A tally that does not read never costs the pin.
      expect(pin('broken').fit, isNull);
    });

    test('from the restaurants route', () {
      Restaurant read(Object? tally) => Restaurant.tryFrom(<String, Object?>{
        'source': 'scan',
        'platform_id': 'x',
        'latitude': 32.0,
        'longitude': 34.8,
        'dish_count': 3,
        'last_seen_at': '2026-12-22T00:00:00Z',
        'fit': tally,
      })!;

      expect(read(fit).fit, isNotNull);
      expect(read(fit), read(fit));
      expect(read(fit), isNot(read(null)));
    });
  });
}
