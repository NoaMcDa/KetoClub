// Flow test (FLOW_TEST_CONVENTIONS.md; issue #722, architecture.md D44,
// D46, D48): a diner opens a seeded restaurant's menu from its map pin.
// The menu is the restaurant's, already named and placed: it is called by
// the name the store keeps, says it came from the restaurant's website,
// never shows its `place/…` store key, and never asks "Which restaurant
// is this?". The Recent list then names it the same way.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/utils/geohash.dart';
import 'package:ketoclub/widgets/map_cluster_bubble.dart';
import 'package:ketoclub/widgets/map_pin.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The restaurant's name as the store keeps it.
const String _stored = 'Example grill';

/// A restaurant KetoClub seeded from its own website (D49), as the tiles
/// route answers its pin: keyed by an Overture place.
const TilePin _pin = TilePin(
  id: 'place_overture%3A0b5e1c',
  name: _stored,
  latitude: 32.075,
  longitude: 34.78,
  score: 8.6,
  green: 1,
  source: PinSource.seed,
);

/// The address the map opens the pin's menu by: its place's store key.
const VenueRef _pinRef = VenueRef(
  source: MenuSource.website,
  platformId: 'place/overture:0b5e1c',
);

/// The bubble counting the pin's cell.
const MapCluster _bubble = MapCluster(
  cell: 'sv8wr',
  count: 1,
  latitude: 32.075,
  longitude: 34.78,
);

/// The one dish on the stored menu.
const String _dishName = 'סטייק אנטריקוט';

/// The stored menu as the restaurant read answers it: sent with the
/// website's own address and, like every website menu the server reads,
/// with no name of its own.
Menu _storedMenu(VenueRef ref) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'mains',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: _dishName,
          description: 'על הגריל',
          price: 98,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// The restaurant as the restaurants route's one-restaurant read answers.
RestaurantDetail _detail() => RestaurantDetail(
  restaurant: Restaurant(
    ref: _pinRef,
    name: _stored,
    latitude: _pin.latitude,
    longitude: _pin.longitude,
    score: 8.6,
    dishCount: 1,
    lastSeenAt: DateTime.utc(2026, 12),
  ),
  menu: _storedMenu(
    const VenueRef(
      source: MenuSource.website,
      platformId: 'https://example-grill.co.il/menu',
    ),
  ),
  analysis: MenuAnalysed(
    dishes: const <AnalysedDish>[
      AnalysedDish(
        dishId: 'd1',
        name: _dishName,
        verdict: DishVerdict.orderAsIs,
        why: 'Protein from the grill.',
      ),
    ],
    unclassified: const <String>[],
    engine: const ModelEngine(model: 'keton', version: '1'),
    analysedAt: DateTime.utc(2026, 12),
    schemaVersion: MenuAnalysed.currentSchemaVersion,
  ),
);

/// A [MapTileService] over the one pin and its bubble. Kept in this file:
/// a flow's imports must be same-directory or `package:`.
final class _FlowFakeMapTileService implements MapTileService {
  @override
  bool get isConfigured => true;

  @override
  Future<PinTileResult> pins(String cell) async => PinTileRead(
    PinTile(
      cell: cell,
      pins: [if (geohashEncode(_pin.latitude, _pin.longitude, 5) == cell) _pin],
    ),
  );

  @override
  Future<ClusterTileResult> clusters(String cell) async => ClusterTileRead(
    ClusterTile(
      cell: cell,
      clusters: [if (_bubble.cell.startsWith(cell)) _bubble],
    ),
  );
}

/// Lets a camera move rest and its read arrive.
Future<void> _rest(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map pin menu name flow', () {
    testWidgets(
      "user opens a seeded restaurant's menu from its pin and sees it named "
      'by its stored name, never by its place key or asked which restaurant '
      'it is',
      (tester) async {
        // Setup: the store holds the restaurant; the device repository
        // serves what the map put in its cache, as the real one serves a
        // fresh cached website menu.
        final service = FlowFakeRestaurantMapService(
          restaurants: const <Restaurant>[],
          details: <VenueRef, RestaurantDetail>{_pinRef: _detail()},
        );
        final fakes = FakeAppDependencies()
          ..backendConfigured = true
          ..restaurantMapService = service
          ..mapTileService = _FlowFakeMapTileService();
        fakes.repository.stub(
          _pinRef,
          MenuFetched(menu: _storedMenu(_pinRef), fromCache: true),
        );
        await pumpApp(tester, fakes);
        await _rest(tester);

        // Act: zoom in by the bubble, tap the pin, open its menu.
        await tester.tap(
          find.descendant(
            of: find.byType(MapClusterBubble),
            matching: find.text('${_bubble.count}'),
          ),
        );
        await _rest(tester);
        await tapAndSettle(
          tester,
          find.descendant(of: find.byType(MapPin), matching: find.text('8.6')),
        );
        await tapAndSettle(
          tester,
          find.descendant(
            of: find.byKey(ValueKey<String>('mapCard:${_pinRef.cacheKey}')),
            matching: find.text(_en.mapOpenMenu),
          ),
        );

        // Assert: the stored menu, under the stored name, from the
        // restaurant's website; no key and no naming step.
        expect(find.byType(MenuScreen), findsOneWidget);
        expect(service.reads, [_pinRef]);
        expect(find.text(_dishName), findsWidgets);
        expect(
          tester.widget<Text>(find.byKey(menuHeaderTitleKey)).data,
          _stored,
        );
        expect(find.textContaining(_en.sourceWebsite), findsOneWidget);
        expect(find.textContaining('place/'), findsNothing);
        expect(find.text(_en.namePlaceTitle), findsNothing);
        expect(find.text(_en.namePlaceCardAction), findsNothing);

        // Act: back to the map (the menu route is pushed over it), then to
        // the Recent list.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapAndSettle(tester, navDestination(_en.navSaved));
        final recent = find.text(_en.myPlacesChipRecent);
        if (recent.evaluate().isNotEmpty) await tapAndSettle(tester, recent);

        // Assert: the visit is listed under the same name.
        expect(find.text(_stored), findsOneWidget);
        expect(find.textContaining('place/'), findsNothing);
        expect(fakes.menuStoreClient.uploads, isEmpty);
      },
    );
  });
}
