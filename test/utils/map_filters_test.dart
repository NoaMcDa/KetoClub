import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/map_filters.dart';

import '../fakes/fake_restaurant_map_service.dart';

void main() {
  group('MapFilters (issue #654)', () {
    test('none passes every restaurant, scored or not', () {
      // Arrange
      final scored = sampleRestaurant('a');
      final unscored = sampleRestaurant('b', score: null);

      // Act and assert
      expect(MapFilters.none.isEmpty, isTrue);
      expect(MapFilters.none.passes(scored), isTrue);
      expect(MapFilters.none.passes(unscored), isTrue);
    });

    test('a score floor reads the score as it is printed', () {
      // Arrange
      const filters = MapFilters(minScore: 7);

      // Act and assert: 6.96 prints as 7.0, so it is not hidden by 7+.
      expect(filters.passes(sampleRestaurant('a', score: 6.96)), isTrue);
      expect(filters.passes(sampleRestaurant('b', score: 6.94)), isFalse);
      expect(filters.passes(sampleRestaurant('c', score: null)), isFalse);
    });

    test('order-as-is keeps only a place with a green dish', () {
      // Arrange
      const filters = MapFilters(orderAsIsOnly: true);

      // Act and assert
      expect(filters.passes(sampleRestaurant('a')), isTrue);
      expect(filters.passes(sampleRestaurant('b', green: 0)), isFalse);
      expect(filters.passes(sampleRestaurant('c', score: null)), isFalse);
    });

    test('a source keeps only menus from it', () {
      // Arrange
      const filters = MapFilters(source: MenuSource.website);

      // Act and assert
      expect(
        filters.passes(sampleRestaurant('a', source: MenuSource.website)),
        isTrue,
      );
      expect(filters.passes(sampleRestaurant('b')), isFalse);
    });

    test('a radius measures from the point, and needs one', () {
      // Arrange: about 1.1 km and 11 km north of the point.
      const filters = MapFilters(radiusKm: 2);
      const point = (latitude: 32.0, longitude: 34.8);
      final near = sampleRestaurant('a', latitude: 32.01, longitude: 34.8);
      final far = sampleRestaurant('b', latitude: 32.1, longitude: 34.8);

      // Act and assert
      expect(filters.passes(near, from: point), isTrue);
      expect(filters.passes(far, from: point), isFalse);
      expect(filters.passes(far), isTrue);
    });

    test('counts its active filters and drops each on its own', () {
      // Arrange
      const filters = MapFilters(
        minScore: 7,
        orderAsIsOnly: true,
        radiusKm: 5,
        source: MenuSource.scan,
      );

      // Act and assert
      expect(filters.activeCount, 4);
      expect(filters.withoutMinScore().minScore, isNull);
      expect(filters.withoutMinScore().activeCount, 3);
      expect(filters.withoutRadius().radiusKm, isNull);
      expect(filters.withoutRadius().source, MenuSource.scan);
      expect(filters.withoutSource().source, isNull);
      expect(filters.withoutSource().radiusKm, 5);
      expect(MapFilters.none.copyWith(minScore: 8).minScore, 8);
      expect(filters.copyWith(orderAsIsOnly: false).orderAsIsOnly, isFalse);
      expect(filters, filters.copyWith());
      expect(filters.hashCode, filters.copyWith().hashCode);
      expect(filters, isNot(MapFilters.none));
      expect(filters.toString(), contains('scan'));
    });
  });

  group('MapFilters by kind (issue #664)', () {
    test('none has every kind off, read as null or false', () {
      for (final kind in MapFilterKind.values) {
        expect(MapFilters.none.isOn(kind), isFalse, reason: '$kind');
      }
      expect(MapFilters.none.valueOf(MapFilterKind.orderAsIs), isFalse);
      expect(MapFilters.none.valueOf(MapFilterKind.source), isNull);
    });

    test('each kind reads its own filter', () {
      const filters = MapFilters(
        minScore: 7,
        orderAsIsOnly: true,
        radiusKm: 2,
        source: MenuSource.website,
        fitsMeOnly: true,
        minFit: 60,
      );

      expect(filters.valueOf(MapFilterKind.fitsMe), isTrue);
      expect(filters.valueOf(MapFilterKind.minFit), 60);
      expect(filters.valueOf(MapFilterKind.minScore), 7);
      expect(filters.valueOf(MapFilterKind.radius), 2);
      expect(filters.valueOf(MapFilterKind.orderAsIs), isTrue);
      expect(filters.valueOf(MapFilterKind.source), MenuSource.website);
      for (final kind in MapFilterKind.values) {
        expect(filters.isOn(kind), isTrue, reason: '$kind');
      }
    });
  });

  group('MapFilters by preferences (D64)', () {
    const dairyFree = <DietProfile>{DietProfile.dairyFree};
    const keto = <DietProfile>{DietProfile.keto};
    // 6 of 10 dishes suit a dairy-free choice; none suits vegan.
    final fitting = sampleRestaurant(
      'a',
      fit: fitOf({DietProfile.dairyFree}, suitable: 6, notSuitable: 4),
    );
    final none = sampleRestaurant(
      'b',
      fit: fitOf({DietProfile.dairyFree}, suitable: 0, notSuitable: 4),
    );
    final unknown = sampleRestaurant('c');

    test('fits me keeps places with a dish that suits, and hides the rest', () {
      const filters = MapFilters(fitsMeOnly: true);

      expect(filters.passes(fitting, preferences: dairyFree), isTrue);
      expect(filters.passes(none, preferences: dairyFree), isFalse);
      expect(filters.passes(unknown, preferences: dairyFree), isFalse);
    });

    test('a lowest share is read as the pin shows it', () {
      expect(
        const MapFilters(minFit: 60).passes(fitting, preferences: dairyFree),
        isTrue,
      );
      expect(
        const MapFilters(minFit: 80).passes(fitting, preferences: dairyFree),
        isFalse,
      );
      expect(
        const MapFilters(minFit: 40).passes(unknown, preferences: dairyFree),
        isFalse,
      );
    });

    test('places nobody checked are kept when asked for, and only beside '
        'a filter about what suits the person (issue #780)', () {
      const filters = MapFilters(fitsMeOnly: true, showUnchecked: true);

      expect(filters.passes(unknown, preferences: dairyFree), isTrue);
      expect(filters.passes(fitting, preferences: dairyFree), isTrue);
      expect(filters.passes(none, preferences: dairyFree), isFalse);
      expect(filters, isNot(const MapFilters(fitsMeOnly: true)));
      expect(filters.activeCount, 1);
      expect(filters.withoutRadius().showUnchecked, isTrue);
      expect(filters.suitedTo(dairyFree), filters);
      expect(filters.suitedTo(keto), MapFilters.none);
      expect(filters.copyWith(fitsMeOnly: false), MapFilters.none);
    });

    test('suitedTo keeps only the filters that apply', () {
      const every = MapFilters(
        minScore: 7,
        orderAsIsOnly: true,
        radiusKm: 2,
        source: MenuSource.scan,
        fitsMeOnly: true,
        minFit: 40,
      );

      expect(
        every.suitedTo(dairyFree),
        const MapFilters(
          radiusKm: 2,
          source: MenuSource.scan,
          fitsMeOnly: true,
          minFit: 40,
        ),
      );
      expect(
        every.suitedTo(keto),
        const MapFilters(
          minScore: 7,
          orderAsIsOnly: true,
          radiusKm: 2,
          source: MenuSource.scan,
        ),
      );
    });

    test('turning one off leaves the others on', () {
      const filters = MapFilters(radiusKm: 2, fitsMeOnly: true, minFit: 40);

      expect(
        filters.withoutMinFit(),
        const MapFilters(radiusKm: 2, fitsMeOnly: true),
      );
      expect(
        filters.withoutRadius(),
        const MapFilters(fitsMeOnly: true, minFit: 40),
      );
      expect(filters.withoutSource(), filters);
      expect(filters.withoutMinScore(), filters);
      expect(filters.activeCount, 3);
    });

    test('a share falls in the band the mockup draws it in', () {
      expect(ScoreBand.ofFit(72), ScoreBand.high);
      expect(ScoreBand.ofFit(60), ScoreBand.high);
      expect(ScoreBand.ofFit(55), ScoreBand.middle);
      expect(ScoreBand.ofFit(40), ScoreBand.middle);
      expect(ScoreBand.ofFit(22), ScoreBand.low);
      expect(ScoreBand.ofFit(null), ScoreBand.none);
    });
  });

  group('ScoreBand.of', () {
    for (final (score, band) in <(double?, ScoreBand)>[
      (null, ScoreBand.none),
      (9.5, ScoreBand.high),
      (7, ScoreBand.high),
      (6.96, ScoreBand.high),
      (6.9, ScoreBand.middle),
      (4, ScoreBand.middle),
      (3.9, ScoreBand.low),
      (0, ScoreBand.low),
    ]) {
      test('$score is ${band.name}', () {
        // Act and assert
        expect(ScoreBand.of(score), band);
      });
    }
  });
}
