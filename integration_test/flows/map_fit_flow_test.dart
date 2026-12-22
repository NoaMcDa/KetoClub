// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; D64): the map
// for someone who eats dairy-free. Each pin shows the share of that place's
// dishes that fit them, "Fits me" hides the place with nothing to eat, and
// a pin's card says what was counted. In Settings they go back to keto, and
// the same pins show the keto score again.

import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/services/restaurant/map_tile_service.dart';
import 'package:ketoclub/utils/geohash.dart';
import 'package:ketoclub/widgets/map_pin.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Two pins as the server's tiles route sends them: 6 of the grill's 10
/// dishes suit a dairy-free choice (bit 4), and none of the pizzeria's 5.
final List<TilePin> _pins = <TilePin>[
  for (final json in <Map<String, Object?>>[
    {
      'id': 'place_grill',
      'name': 'Example grill',
      'lat': 32.075,
      'lng': 34.78,
      'score': 8.6,
      'green': 6,
      'source': 'scan',
      'fit': {
        'v': 1,
        'dishes': {'16': 6, '0': 3, '131072': 1},
      },
    },
    {
      'id': 'place_pizza',
      'name': 'Example pizzeria',
      'lat': 32.08,
      'lng': 34.785,
      'score': 1.2,
      'green': 0,
      'source': 'website',
      'fit': {
        'v': 1,
        'dishes': {'131072': 5},
      },
    },
  ])
    TilePin.tryFrom(json)!,
];

/// A [MapTileService] over [_pins]. Kept in this file: a flow's imports
/// must be same-directory or `package:`.
final class _FlowFakeMapTileService implements MapTileService {
  @override
  bool get isConfigured => true;

  @override
  Future<PinTileResult> pins(String cell) async => PinTileRead(
    PinTile(
      cell: cell,
      pins: <TilePin>[
        for (final pin in _pins)
          if (geohashEncode(pin.latitude, pin.longitude, 5) == cell) pin,
      ],
    ),
  );

  @override
  Future<ClusterTileResult> clusters(String cell) async =>
      ClusterTileRead(ClusterTile(cell: cell, clusters: const <MapCluster>[]));
}

Finder _pin(String text) =>
    find.descendant(of: find.byType(MapPin), matching: find.text(text));

Future<void> _reachAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tapAndSettle(tester, finder);
}

/// Lets the map rest past its debounce, and what it then reads arrive.
Future<void> _restOnMap(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map by preferences flow (D64)', () {
    testWidgets('A dairy-free person sees where they can eat, and keto brings '
        'the keto score back', (tester) async {
      // Setup: a phone-sized window, where a tapped pin's card is the only
      // one on screen (from [mapSidePanelBreakpoint] up, the List is beside
      // the map and shows the same counts).
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Someone who chose dairy-free before, looking round a street, close
      // enough for pins.
      final fakes = FakeAppDependencies()
        ..dietPreferencesEnabled = true
        ..mapTileService = _FlowFakeMapTileService();

      await fakes.settingsStore.update(
        (latest) => latest.copyWith(
          dietProfiles: const <DietProfile>{DietProfile.dairyFree},
          discoveryStreet: const StreetPlace(
            label: 'Example street',
            latitude: 32.0775,
            longitude: 34.7825,
          ),
        ),
      );

      // Step 1: The app opens on the map, round that street.
      await pumpApp(tester, fakes);
      await _restOnMap(tester);

      // Step 2: The pins say how much of each menu fits.
      expect(_pin('60%'), findsOneWidget);
      expect(_pin('0%'), findsOneWidget);
      expect(_pin('8.6'), findsNothing);

      // Step 3: "Fits me" hides the place with nothing to eat.
      await tapAndSettle(tester, find.text(_en.mapFitsMe));
      expect(find.byType(MapPin), findsOneWidget);

      // Step 4: The card says what was counted, and for what.
      await tapAndSettle(tester, _pin('60%'));
      expect(find.text(_en.mapFitCounts(6, 3)), findsOneWidget);
      expect(
        find.text(_en.mapFitCountedFor(_en.dietProfileDairyFree)),
        findsOneWidget,
      );

      // Step 5: Back to keto in Settings, and the map is as it always was.
      await tapAndSettle(tester, find.text(_en.navSettings));
      await _reachAndTap(tester, find.text(_en.settingsDietChange));
      for (final profile in [DietProfile.dairyFree, DietProfile.keto]) {
        await _reachAndTap(tester, find.byKey(dietProfileRowKey(profile)));
      }
      await _reachAndTap(tester, find.byKey(dietPreferencesDoneKey));
      await tapAndSettle(tester, find.text(_en.mapNavLabel));
      await _restOnMap(tester);
      expect(_pin('8.6'), findsOneWidget);
      expect(_pin('1.2'), findsOneWidget);
      expect(find.text(_en.mapFitsMe), findsNothing);
    });
  });
}
