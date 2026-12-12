import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/state/name_place_controller.dart';

import '../fakes/fake_menu_store_client.dart';
import '../fakes/fake_place_search_service.dart';
import '../fakes/fake_restaurant_search_service.dart';

const RestaurantPlace _grill = RestaurantPlace(
  id: 'osm:node/1001',
  name: 'Example Grill',
  address: 'Example Street 12, Tel Aviv',
  city: 'Tel Aviv',
  latitude: 32.07,
  longitude: 34.77,
);

const RestaurantPlace _port = RestaurantPlace(
  id: 'osm:node/1003',
  name: 'Example Grill, the port branch',
  latitude: 32.09,
  longitude: 34.77,
);

const StreetPlace _street = StreetPlace(
  label: 'Herzl 10, Tel Aviv',
  city: 'Tel Aviv',
  latitude: 32.0625,
  longitude: 34.7698,
);

/// One call the namer received.
typedef _Named = ({RestaurantPlace place, bool share});

void main() {
  group('NamePlaceController (issue #651)', () {
    late FakeRestaurantSearchService restaurants;
    late FakePlaceSearchService streets;
    late FakeMenuStoreClient store;
    late List<_Named> named;
    late PlaceNamingOutcome answer;

    NamePlaceController build({
      bool canShare = true,
      bool withStreets = true,
      RestaurantPlace? initialPlace,
      bool initialShared = true,
    }) => NamePlaceController(
      services: NamePlaceServices(
        restaurantSearch: restaurants,
        streetSearch: withStreets ? streets : null,
        menuStore: store,
      ),
      source: MenuSource.scan,
      namer: (place, {required share}) async {
        named.add((place: place, share: share));
        return answer;
      },
      canShare: canShare,
      initialPlace: initialPlace,
      initialShared: initialShared,
    );

    setUp(() {
      restaurants = FakeRestaurantSearchService();
      streets = FakePlaceSearchService();
      store = FakeMenuStoreClient();
      named = <_Named>[];
      answer = const PlaceNamedAndShared(created: true);
    });

    test('starts idle, searching, with nothing chosen and sharing on', () {
      final controller = build();
      expect(controller.mode, NamePlaceMode.search);
      expect(controller.searchStatus, NamePlaceSearchStatus.idle);
      expect(controller.chosen, isNull);
      expect(controller.canSubmit, isFalse);
      expect(controller.share, isTrue);
      expect(controller.canAddByHand, isTrue);
      expect(controller.existing, ExistingMenuStatus.unknown);
      expect(restaurants.calls, isEmpty);
    });

    test('a menu that cannot be shared starts and stays unticked', () {
      // Arrange
      final controller = build(canShare: false);

      // Act
      controller.setShare(share: true);

      // Assert
      expect(controller.share, isFalse);
    });

    test('searches only when asked, in the given language, and lists what '
        'it found', () async {
      // Arrange
      restaurants.queueFound(<RestaurantPlace>[_grill, _port]);
      final controller = build();
      final gate = Completer<void>();
      restaurants.gate = gate.future;

      // Act
      final searching = controller.searchRestaurants(
        ' Example grill ',
        language: 'he',
      );

      // Assert: in flight.
      expect(controller.searchStatus, NamePlaceSearchStatus.searching);
      expect(controller.searchedQuery, 'Example grill');
      gate.complete();
      await searching;
      expect(restaurants.calls.single.language, 'he');
      expect(controller.searchStatus, NamePlaceSearchStatus.done);
      expect(controller.results, <RestaurantPlace>[_grill, _port]);
      expect(controller.chosen, isNull);
    });

    test('a failed search says why', () async {
      // Arrange
      restaurants.queueFailed(PlaceSearchFailureReason.rateLimited);
      final controller = build();

      // Act
      await controller.searchRestaurants('grill', language: 'en');

      // Assert
      expect(controller.searchStatus, NamePlaceSearchStatus.failed);
      expect(controller.searchFailure, PlaceSearchFailureReason.rateLimited);
    });

    test('an earlier search answering last does not replace a later '
        'one', () async {
      // Arrange
      restaurants
        ..queueFound(<RestaurantPlace>[_grill])
        ..queueFound(<RestaurantPlace>[_port]);
      final controller = build();
      final first = Completer<void>();
      restaurants.gate = first.future;
      final slow = controller.searchRestaurants('grill', language: 'en');
      restaurants.gate = null;

      // Act
      await controller.searchRestaurants('port', language: 'en');
      first.complete();
      await slow;

      // Assert
      expect(controller.searchedQuery, 'port');
      expect(controller.results, isNotEmpty);
      expect(restaurants.calls, hasLength(2));
    });

    test('picking a place asks the map about it and says it has a menu, '
        'from when', () async {
      // Arrange
      store.lookupResult = StoredMenuFound(lastSeenAt: DateTime.utc(2026, 3));
      final gate = Completer<void>();
      store.lookupGate = gate;
      final controller = build();

      // Act
      controller.select(_grill);

      // Assert
      expect(controller.chosen, _grill);
      expect(controller.canSubmit, isTrue);
      expect(controller.existing, ExistingMenuStatus.checking);
      gate.complete();
      await pumpEventQueue();
      expect(controller.existing, ExistingMenuStatus.onMap);
      expect(controller.existingSince, DateTime.utc(2026, 3));
      expect(store.lookups.single.source, MenuSource.scan);
      expect(store.lookups.single.place, _grill);
    });

    test('a place with no menu on the map, or a check that cannot answer, '
        'shows no note', () async {
      // Arrange
      final controller = build();

      // Act / Assert
      controller.select(_grill);
      await pumpEventQueue();
      expect(controller.existing, ExistingMenuStatus.notOnMap);
      store.lookupResult = const StoredMenuLookupFailed(
        reason: MenuStoreFailureReason.timeout,
      );
      controller.select(_port);
      await pumpEventQueue();
      expect(controller.existing, ExistingMenuStatus.unknown);
    });

    test('an answer about a place no longer picked is dropped', () async {
      // Arrange
      store.lookupResult = StoredMenuFound(lastSeenAt: DateTime.utc(2026));
      final gate = Completer<void>();
      store.lookupGate = gate;
      final controller = build();
      controller.select(_grill);

      // Act
      store.lookupGate = null;
      store.lookupResult = const StoredMenuAbsent();
      controller.select(_port);
      await pumpEventQueue();
      gate.complete();
      await pumpEventQueue();

      // Assert
      expect(controller.existing, ExistingMenuStatus.notOnMap);
    });

    test('no lookup without a configured store, or for a place off the '
        'map', () async {
      // Arrange
      store.isConfigured = false;
      final controller = build();

      // Act
      controller.select(_grill);
      store.isConfigured = true;
      controller.select(
        const RestaurantPlace(
          id: 'osm:node/9',
          name: 'Abroad',
          latitude: 48.85,
          longitude: 2.35,
        ),
      );
      await pumpEventQueue();

      // Assert
      expect(store.lookups, isEmpty);
      expect(controller.existing, ExistingMenuStatus.unknown);
    });

    test('a new search clears the picked place', () async {
      // Arrange
      final controller = build()..select(_grill);

      // Act
      await controller.searchRestaurants('other', language: 'en');

      // Assert
      expect(controller.selected, isNull);
      expect(controller.chosen, isNull);
    });

    test('by hand: the typed name at a picked street is the place, and it '
        'is checked against the map', () async {
      // Arrange
      streets.queueFound(<StreetPlace>[_street]);
      final controller = build()..select(_grill);

      // Act
      controller.startByHand(name: ' Corner Café ');
      await controller.searchStreets('Herzl 10', language: 'he');

      // Assert: no place until a street is picked.
      expect(controller.mode, NamePlaceMode.byHand);
      expect(controller.handName, 'Corner Café');
      expect(controller.streetStatus, NamePlaceSearchStatus.done);
      expect(controller.streets, <StreetPlace>[_street]);
      expect(controller.chosen, isNull);
      expect(streets.calls.single.language, 'he');

      // Act
      controller.selectStreet(_street);
      await pumpEventQueue();

      // Assert
      final chosen = controller.chosen!;
      expect(chosen.isByHand, isTrue);
      expect(chosen.name, 'Corner Café');
      expect(chosen.address, _street.label);
      expect(store.lookups.last.place, chosen);
      expect(controller.existing, ExistingMenuStatus.notOnMap);
    });

    test('by hand: renaming forgets the map check and sends nothing', () async {
      // Arrange
      streets.queueFound(<StreetPlace>[_street]);
      final controller = build()..startByHand(name: 'Corner');
      await controller.searchStreets('Herzl', language: 'en');
      controller.selectStreet(_street);
      await pumpEventQueue();
      final lookups = store.lookups.length;

      // Act
      controller
        ..setHandName('Corner Café')
        ..setHandName('Corner Café');

      // Assert
      expect(controller.existing, ExistingMenuStatus.unknown);
      expect(store.lookups, hasLength(lookups));
      expect(controller.chosen!.name, 'Corner Café');

      // Act: a blank name chooses nothing.
      controller.setHandName('  ');
      expect(controller.chosen, isNull);
    });

    test('by hand: a failed street search says why, and back to the list '
        'forgets the street', () async {
      // Arrange
      streets.queueFailed(PlaceSearchFailureReason.offline);
      final controller = build()..startByHand(name: 'Corner');

      // Act
      await controller.searchStreets('Herzl', language: 'en');

      // Assert
      expect(controller.streetStatus, NamePlaceSearchStatus.failed);
      expect(controller.streetFailure, PlaceSearchFailureReason.offline);

      // Act
      controller.backToSearch();
      controller.backToSearch();

      // Assert
      expect(controller.mode, NamePlaceMode.search);
      expect(controller.selectedStreet, isNull);
    });

    test('without a street search there is no by hand', () async {
      // Arrange
      final controller = build(withStreets: false);

      // Act
      controller.startByHand(name: 'Corner');
      await controller.searchStreets('Herzl', language: 'en');

      // Assert
      expect(controller.canAddByHand, isFalse);
      expect(controller.mode, NamePlaceMode.search);
      expect(controller.streetStatus, NamePlaceSearchStatus.idle);
    });

    test('a street is picked only by hand', () {
      final controller = build()..selectStreet(_street);
      expect(controller.selectedStreet, isNull);
    });

    test('submit names the chosen place with the tick, and returns the '
        'answer', () async {
      // Arrange
      final controller = build()
        ..select(_grill)
        ..setShare(share: false);

      // Act
      final outcome = await controller.submit();

      // Assert
      expect(outcome, answer);
      expect(named.single.place, _grill);
      expect(named.single.share, isFalse);
      expect(controller.isSubmitting, isFalse);
    });

    test('submit with nothing chosen does nothing', () async {
      expect(await build().submit(), isNull);
      expect(named, isEmpty);
    });

    test('a failed share stays on the step with its reason, and a later '
        'submit clears it', () async {
      // Arrange
      answer = const PlaceShareFailed(MenuStoreFailureReason.timeout);
      final controller = build()..select(_grill);

      // Act
      await controller.submit();

      // Assert
      expect(controller.shareFailure, MenuStoreFailureReason.timeout);

      // Act
      answer = const PlaceNamedAndShared(created: false);
      final second = controller.submit();
      expect(controller.isSubmitting, isTrue);
      expect(controller.canSubmit, isFalse);
      await second;

      // Assert
      expect(controller.shareFailure, isNull);
    });

    test('the place the menu already has is shown picked, with its '
        'share', () {
      final controller = build(initialPlace: _grill, initialShared: false);
      expect(controller.selected, _grill);
      expect(controller.chosen, _grill);
      expect(controller.share, isFalse);
    });

    test('nothing lands on a disposed controller', () async {
      // Arrange
      final gate = Completer<void>();
      restaurants.gate = gate.future;
      final controller = build();
      final searching = controller.searchRestaurants('grill', language: 'en');

      // Act
      controller.dispose();
      gate.complete();
      await searching;

      // Assert
      expect(controller.searchStatus, NamePlaceSearchStatus.searching);
    });
  });

  group('PlaceNamingOutcome', () {
    test('values compare by their fields and say what they are', () {
      const kept = PlaceNamedOnDevice(PlaceKeptReason.consentOff);
      const shared = PlaceNamedAndShared(created: true);
      const failed = PlaceShareFailed(MenuStoreFailureReason.rejected);
      expect(kept, const PlaceNamedOnDevice(PlaceKeptReason.consentOff));
      expect(kept.hashCode, isNot(shared.hashCode));
      expect(shared, const PlaceNamedAndShared(created: true));
      expect(failed, const PlaceShareFailed(MenuStoreFailureReason.rejected));
      expect(failed.hashCode, isNot(kept.hashCode));
      expect(kept.toString(), contains('consentOff'));
      expect(shared.toString(), contains('true'));
      expect(failed.toString(), contains('rejected'));
    });
  });
}
