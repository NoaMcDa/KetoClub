// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #651):
// the journey of naming the restaurant a pasted menu came from. The menu
// opens with a "Which restaurant is this?" card; the step searches only on
// an explicit tap (D28), the user picks a place, or adds one by hand from a
// name and a street, and puts the menu on the map. The shared store gets
// the menu keyed by the place, with its coordinates, address and id, and
// the Recent tab names the menu after the place.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';
import 'package:ketoclub/widgets/dish_card.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// A pasted menu in Hebrew, a language an engine answers (D40), so it can
/// be shared.
const String _pasted =
    'סטייק בחמאת עשבים 42\n'
    'סלט ירוק עם טונה 38';

/// The place the restaurant search finds.
const RestaurantPlace _vitrina = RestaurantPlace(
  id: 'osm:node/42',
  name: 'Vitrina',
  address: 'Herzl 10, Tel Aviv',
  city: 'Tel Aviv',
  latitude: 32.0625,
  longitude: 34.7698,
);

/// The street a place added by hand stands on.
const StreetPlace _herzl = StreetPlace(
  label: 'Herzl Street, Tel Aviv',
  latitude: 32.06,
  longitude: 34.77,
);

/// The Analyse button on the Scan tab.
Finder get _analyse => find.widgetWithText(FilledButton, _en.scanAnalyse);

/// The widget keyed [key].
Finder _key(String key) => find.byKey(ValueKey(key));

/// Gives the surface a phone-tall viewport, so a lazy `ListView` builds
/// everything (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Pastes [_pasted] on the Scan tab and opens its menu.
Future<void> _pasteMenu(WidgetTester tester) async {
  await tapAndSettle(tester, navDestination(_en.navScan));
  await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
  await enterText(tester, _pasted);
  await tapAndSettle(tester, _analyse);
  expect(find.byType(DishCard), findsNWidgets(2));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Name the restaurant flow', () {
    testWidgets(
      'user pastes a menu, finds its restaurant and puts it on the map',
      (tester) async {
        // Setup
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        fakes.restaurantSearchService.result = const RestaurantPlacesFound(
          <RestaurantPlace>[_vitrina],
        );
        await pumpApp(tester, fakes);
        await _pasteMenu(tester);

        // Assert: the menu asks, and nothing was shared yet.
        expect(_key('namePlaceCard'), findsOneWidget);
        expect(fakes.menuStoreClient.uploads, isEmpty);

        // Act: open the step and type a name.
        await tapAndSettle(tester, find.text(_en.namePlaceCardAction));
        expect(find.text(_en.namePlaceTitle), findsOneWidget);
        await tester.enterText(_key('namePlaceName'), 'Vitrina');
        await tester.pump();

        // Assert: typing sent nothing (D28).
        expect(fakes.restaurantSearchService.calls, isEmpty);

        // Act: search, pick the place and put the menu on the map.
        await tapAndSettle(tester, _key('namePlaceSearch'));
        await tapAndSettle(tester, _key('namePlaceResult-osm:node/42'));
        await tapAndSettle(tester, _key('namePlaceSubmit'));

        // Assert: back on the menu, which says where it is.
        expect(fakes.restaurantSearchService.calls, ['Vitrina']);
        expect(find.text(_en.namePlaceDoneShared('Vitrina')), findsOneWidget);
        expect(
          find.text(_en.namePlaceCardShared('Vitrina, Herzl 10, Tel Aviv')),
          findsOneWidget,
        );

        // Assert: the store has the menu at the place.
        final body = fakes.menuStoreClient.uploads.single.toJson();
        expect(body['source'], 'scan');
        expect(body['platform_id'], 'place/osm:node/42');
        expect(body['venue_name'], 'Vitrina');
        expect(body['latitude'], 32.0625);
        expect(body['longitude'], 34.7698);
        expect(body['address'], 'Herzl 10, Tel Aviv');
        expect(body['place_id'], 'osm:node/42');

        // Act: back to the Scan tab, then to Recent.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapAndSettle(tester, navDestination(_en.navSaved));

        // Assert: the row is named after the place.
        expect(find.text('Vitrina'), findsOneWidget);
      },
    );

    testWidgets('user adds a restaurant by hand from its name and street', (
      tester,
    ) async {
      // Setup
      _useTallSurface(tester);
      final fakes = FakeAppDependencies();
      fakes.placeSearchService.result = const PlacesFound(<StreetPlace>[
        _herzl,
      ]);
      await pumpApp(tester, fakes);
      await _pasteMenu(tester);

      // Act: the search finds nothing, so add the place by hand.
      await tapAndSettle(tester, find.text(_en.namePlaceCardAction));
      await tester.enterText(_key('namePlaceName'), 'Cafe Noa');
      await tester.pump();
      await tapAndSettle(tester, _key('namePlaceSearch'));
      expect(find.text(_en.namePlaceNoMatch('Cafe Noa')), findsOneWidget);
      await tapAndSettle(tester, _key('namePlaceAddByHand'));
      await tester.enterText(_key('namePlaceStreet'), 'Herzl');
      await tester.pump();
      expect(fakes.placeSearchService.calls, isEmpty);
      await tapAndSettle(tester, _key('namePlaceStreetSearch'));
      await tapAndSettle(tester, _key('namePlaceStreet-0'));
      await tapAndSettle(tester, _key('namePlaceSubmit'));

      // Assert: shared at the street, under a place id made by hand.
      expect(fakes.placeSearchService.calls, ['Herzl']);
      expect(find.text(_en.namePlaceDoneShared('Cafe Noa')), findsOneWidget);
      final body = fakes.menuStoreClient.uploads.single.toJson();
      final placeId = body['place_id']! as String;
      expect(placeId, startsWith(RestaurantPlace.byHandIdPrefix));
      expect(body['platform_id'], 'place/$placeId');
      expect(body['venue_name'], 'Cafe Noa');
      expect(body['latitude'], 32.06);
      expect(body['address'], 'Herzl Street, Tel Aviv');
    });
  });
}
