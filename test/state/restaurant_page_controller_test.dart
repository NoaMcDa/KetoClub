import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/state/restaurant_page_controller.dart';

import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_restaurant_map_service.dart';

void main() {
  group('RestaurantPageController (issue #661)', () {
    late FakeRestaurantMapService service;
    late FakeMenuRepository repository;
    late RestaurantPageController controller;
    final grill = sampleRestaurant('a', name: 'Example grill');
    final detail = RestaurantDetail(
      restaurant: grill,
      menu: Menu(
        venueRef: grill.ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026, 12),
        categories: const <MenuCategory>[],
      ),
      analysis: null,
    );

    setUp(() {
      service = FakeRestaurantMapService();
      repository = FakeMenuRepository();
      controller = RestaurantPageController(service, repository);
    });

    tearDown(() => controller.dispose());

    test('loads the restaurant, loading while it waits', () async {
      // Arrange
      service.details[grill.ref] = detail;
      final gate = Completer<void>();
      service.gate = gate.future;

      // Act
      final loading = controller.load(grill.ref);

      // Assert
      expect(controller.isLoading, isTrue);
      expect(controller.ref, grill.ref);
      gate.complete();
      await loading;
      expect(controller.isLoading, isFalse);
      expect(controller.detail, detail);
      expect(controller.failure, isNull);
    });

    test('a failed read keeps its reason, and retry reads again', () async {
      // Act
      await controller.load(grill.ref);

      // Assert
      expect(controller.failure, RestaurantMapFailureReason.notFound);
      final unavailable = await controller.prepareMenu();
      expect(
        (unavailable as MenuUnavailable).reason,
        RestaurantMapFailureReason.notFound,
      );

      // Act
      service.details[grill.ref] = detail;
      await controller.retry();

      // Assert
      expect(controller.detail, detail);
      expect(service.reads, hasLength(2));
    });

    test('retry before any load does nothing', () async {
      // Act
      await controller.retry();

      // Assert
      expect(service.reads, isEmpty);
    });

    test('a load overtaken by another is dropped', () async {
      // Arrange
      final other = sampleRestaurant('b');
      service.details[grill.ref] = detail;
      final gate = Completer<void>();
      service.gate = gate.future;
      final first = controller.load(other.ref);
      service.gate = null;

      // Act
      await controller.load(grill.ref);
      gate.complete();
      await first;

      // Assert
      expect(controller.ref, grill.ref);
      expect(controller.detail, detail);
      expect(controller.failure, isNull);
    });

    test('prepareMenu keeps the stored menu in the cache', () async {
      // Arrange
      service.details[grill.ref] = detail;
      await controller.load(grill.ref);

      // Act
      final result = await controller.prepareMenu();

      // Assert
      expect(result, isA<MenuReady>());
      expect((await repository.cached(grill.ref))?.menu, detail.menu);
    });

    test('prepareMenu with nothing loaded is unavailable', () async {
      // Act
      final result = await controller.prepareMenu();

      // Assert
      expect(
        (result as MenuUnavailable).reason,
        RestaurantMapFailureReason.badResponse,
      );
    });
  });
}
