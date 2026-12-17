import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/dish_confirmation_client.dart';
import 'package:ketoclub/state/dish_confirmation_controller.dart';

import '../fakes/fake_dish_confirmation_client.dart';
import '../fakes/fake_settings_store.dart';

/// A restaurant the person picked, inside the map's area.
const RestaurantPlace _place = RestaurantPlace(
  id: 'osm:node/42',
  name: 'Inventa',
  latitude: 32.0625,
  longitude: 34.7698,
);

/// A pasted menu's own reference.
const VenueRef _pasted = VenueRef(source: MenuSource.scan, platformId: 'ab12');

/// The store's key for [_place]'s scanned menu.
const VenueRef _placeKey = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/osm:node/42',
);

DishRow _row(String category, String name) => DishRow(
  dish: Dish(
    id: name,
    name: name,
    description: '',
    price: 0,
    options: const <DishOption>[],
  ),
  category: category,
);

void main() {
  group('confirmationTarget (issue #656)', () {
    test("a pin's menu is counted under its own key", () {
      expect(confirmationTarget(_placeKey), _placeKey);
    });

    test('a menu named after a place and shared is counted under the '
        "place's key, in the menu's own source", () {
      expect(
        confirmationTarget(_pasted, place: _place, placeShared: true),
        _placeKey,
      );
      expect(
        confirmationTarget(
          const VenueRef(
            source: MenuSource.website,
            platformId: 'https://cafe.example/',
          ),
          place: _place,
          placeShared: true,
        ),
        const VenueRef(
          source: MenuSource.website,
          platformId: 'place/osm:node/42',
        ),
      );
    });

    test('a menu kept to the person, not on the map, or from a delivery '
        'platform has none', () {
      const abroad = RestaurantPlace(
        id: 'osm:node/7',
        name: 'Abroad',
        latitude: 48.85,
        longitude: 2.35,
      );
      expect(confirmationTarget(null), isNull);
      expect(confirmationTarget(_pasted), isNull);
      expect(confirmationTarget(_pasted, place: _place), isNull);
      expect(
        confirmationTarget(_pasted, place: abroad, placeShared: true),
        isNull,
      );
      expect(
        confirmationTarget(
          const VenueRef(source: MenuSource.wolt, platformId: 'place/x'),
        ),
        isNull,
      );
      expect(
        confirmationTarget(
          const VenueRef(source: MenuSource.tenbis, platformId: '1'),
          place: _place,
          placeShared: true,
        ),
        isNull,
      );
    });
  });

  group('DishConfirmationController (issue #656)', () {
    test('reads the counts of the menu it follows once', () async {
      // Arrange
      final client = FakeDishConfirmationClient()
        ..seed(
          _placeKey,
          const DishConfirmations(
            diners: 2,
            dishes: <String, int>{'grill\nentrecote': 2},
          ),
        );
      final controller = DishConfirmationController(client);
      var notified = 0;
      controller.addListener(() => notified++);

      // Act
      await controller.follow(_placeKey);
      await controller.follow(_placeKey);

      // Assert
      expect(client.reads, [_placeKey]);
      expect(controller.target, _placeKey);
      expect(controller.canConfirm, isTrue);
      expect(controller.restaurantDiners, 2);
      expect(controller.dinersFor(_row('Grill', 'Entrecote')), 2);
      expect(controller.dinersFor(_row('Grill', 'Burger')), 0);
      expect(notified, 2);
    });

    test(
      'no target, or no backend, reads nothing and offers nothing',
      () async {
        // Arrange
        final unconfigured = FakeDishConfirmationClient(isConfigured: false);
        final noBackend = DishConfirmationController(unconfigured);
        final configured = FakeDishConfirmationClient();
        final noTarget = DishConfirmationController(configured);

        // Act
        await noBackend.follow(_placeKey);
        await noTarget.follow(null);

        // Assert
        expect(unconfigured.reads, isEmpty);
        expect(configured.reads, isEmpty);
        expect(noBackend.canConfirm, isFalse);
        expect(noTarget.canConfirm, isFalse);
        expect(
          await noTarget.confirm(_row('Grill', 'Steak')),
          const DishConfirmFailed(DishConfirmationFailureReason.notConfigured),
        );
        expect(configured.confirms, isEmpty);
      },
    );

    test('a read that fails leaves the counts at 0', () async {
      // Arrange
      final client = FakeDishConfirmationClient()
        ..seed(_placeKey, const DishConfirmations(diners: 4))
        ..readFailure = DishConfirmationFailureReason.timeout;
      final controller = DishConfirmationController(client);

      // Act
      await controller.follow(_placeKey);

      // Assert
      expect(controller.restaurantDiners, 0);
      expect(controller.canConfirm, isTrue);
    });

    test('a confirmation moves the counts to the answer, and a repeat '
        'says it counted nothing', () async {
      // Arrange
      final client = FakeDishConfirmationClient();
      final controller = DishConfirmationController(client);
      await controller.follow(_placeKey);
      final row = _row('Grill', 'Entrecote');

      // Act
      final first = await controller.confirm(row);
      final again = await controller.confirm(row);

      // Assert
      expect(
        first,
        const DishConfirmed(counted: true, dishDiners: 1, restaurantDiners: 1),
      );
      expect(
        again,
        const DishConfirmed(counted: false, dishDiners: 1, restaurantDiners: 1),
      );
      expect(controller.dinersFor(row), 1);
      expect(controller.restaurantDiners, 1);
      expect(client.confirms.first, (
        restaurant: _placeKey,
        category: 'Grill',
        dishName: 'Entrecote',
      ));
    });

    test('a failed confirmation changes no count', () async {
      // Arrange
      final client = FakeDishConfirmationClient()
        ..confirmFailure = DishConfirmationFailureReason.dishNotFound;
      final controller = DishConfirmationController(client);
      await controller.follow(_placeKey);

      // Act
      final result = await controller.confirm(_row('Grill', 'Steak'));

      // Assert
      expect(
        result,
        const DishConfirmFailed(DishConfirmationFailureReason.dishNotFound),
      );
      expect(controller.restaurantDiners, 0);
    });

    test('an answer for a menu no longer followed is dropped', () async {
      // Arrange
      final client = FakeDishConfirmationClient()
        ..seed(_placeKey, const DishConfirmations(diners: 3))
        ..gate = Completer<void>();
      final controller = DishConfirmationController(client);

      // Act
      final reading = controller.follow(_placeKey);
      final switching = controller.follow(null);
      client.gate!.complete();
      await reading;
      await switching;

      // Assert
      expect(controller.target, isNull);
      expect(controller.restaurantDiners, 0);
    });

    test('an answer after dispose is dropped without notifying', () async {
      // Arrange
      final client = FakeDishConfirmationClient()
        ..seed(_placeKey, const DishConfirmations(diners: 3))
        ..gate = Completer<void>();
      final controller = DishConfirmationController(client);
      var notified = 0;
      controller.addListener(() => notified++);
      final reading = controller.follow(_placeKey);
      final confirming = controller.confirm(_row('Grill', 'Steak'));

      // Act
      controller.dispose();
      client.gate!.complete();
      await reading;
      final result = await confirming;

      // Assert
      expect(notified, 1);
      expect(result, isA<DishConfirmed>());
    });
  });
  group('DishConfirmationController share switch (D54)', () {
    test('starts on, then remembers the last choice', () async {
      // Arrange
      final settings = FakeSettingsStore();
      final controller = DishConfirmationController(
        FakeDishConfirmationClient(),
        settings,
      );

      // Act / Assert
      expect(await controller.shareByDefault(), isTrue);
      await controller.rememberShare(false);
      expect(await controller.shareByDefault(), isFalse);
      expect((await settings.read()).shareConfirmations, isFalse);
      await controller.rememberShare(true);
      expect(await controller.shareByDefault(), isTrue);
    });

    test('with no settings store it starts on and remembers nothing', () async {
      // Arrange
      final controller = DishConfirmationController(
        FakeDishConfirmationClient(),
      );

      // Act
      await controller.rememberShare(false);

      // Assert
      expect(await controller.shareByDefault(), isTrue);
    });
  });
}
