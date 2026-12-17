// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4 and D62): what
// the user sees when the shared store does not put a menu on the map at
// once. A menu for a restaurant that already has one waits for KetoClub's
// review, and the app says the current menu stays until it is approved;
// with nobody signed in nothing is shared and the menu stays on the device.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';
import 'package:ketoclub/widgets/dish_card.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// A pasted menu in Hebrew, a language an engine answers (D40).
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

/// The widget keyed [key].
Finder _key(String key) => find.byKey(ValueKey(key));

/// Gives the surface a phone-tall viewport; reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Pastes [_pasted], opens its menu and puts it on the map at [_vitrina].
Future<void> _shareAtVitrina(WidgetTester tester) async {
  await tapAndSettle(tester, navDestination(_en.navScan));
  await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
  await enterText(tester, _pasted);
  await tapAndSettle(
    tester,
    find.widgetWithText(FilledButton, _en.scanAnalyse),
  );
  expect(find.byType(DishCard), findsNWidgets(2));
  await tapAndSettle(tester, find.text(_en.namePlaceCardAction));
  await tester.enterText(_key('namePlaceName'), 'Vitrina');
  await tester.pump();
  await tapAndSettle(tester, _key('namePlaceSearch'));
  await tapAndSettle(tester, _key('namePlaceResult-osm:node/42'));
  await tapAndSettle(tester, _key('namePlaceSubmit'));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Store trust flow (D62)', () {
    testWidgets('a menu for a restaurant already on the map waits for '
        'review, and the app says so', (tester) async {
      // Setup
      _useTallSurface(tester);
      final fakes = FakeAppDependencies();
      fakes.restaurantSearchService.result = const RestaurantPlacesFound(
        <RestaurantPlace>[_vitrina],
      );
      fakes.menuStoreClient.result = const MenuQueuedForReview();
      await pumpApp(tester, fakes);

      // Act
      await _shareAtVitrina(tester);

      // Assert: sent once, and the menu says it waits for review.
      expect(fakes.menuStoreClient.uploads, hasLength(1));
      expect(
        find.text(_en.namePlaceDoneSentForReview('Vitrina')),
        findsOneWidget,
      );
      expect(find.text(_en.namePlaceDoneShared('Vitrina')), findsNothing);
    });

    testWidgets('signed out, the menu is named and stays on the device', (
      tester,
    ) async {
      // Setup
      _useTallSurface(tester);
      final fakes = FakeAppDependencies();
      fakes.restaurantSearchService.result = const RestaurantPlacesFound(
        <RestaurantPlace>[_vitrina],
      );
      fakes.menuStoreClient.result = const MenuStoreFailed(
        reason: MenuStoreFailureReason.signedOut,
      );
      await pumpApp(tester, fakes);

      // Act
      await _shareAtVitrina(tester);

      // Assert: the step closed and the menu says how to share it.
      expect(_key('namePlaceSubmit'), findsNothing);
      expect(
        find.text(_en.namePlaceDoneKeptSignedOut('Vitrina')),
        findsOneWidget,
      );
    });
  });
}
