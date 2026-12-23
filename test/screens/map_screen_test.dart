// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/services/restaurant/restaurant_map_service.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/utils/restaurant_route.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/map_filters_sheet.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';
import 'package:ketoclub/widgets/suggest_sheet.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_account_client.dart';
import '../fakes/fake_account_hint_store.dart';
import '../fakes/fake_auth_service.dart';
import '../fakes/fake_location_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_restaurant_map_service.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_suggestion_client.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));
final AppLocalizations _he = lookupAppLocalizations(const Locale('he'));

/// Three restaurants far enough apart that their pins never overlap in
/// the map's first view of the whole country: Tel Aviv, Haifa and
/// Jerusalem.
List<Restaurant> _restaurants() => <Restaurant>[
  sampleRestaurant('grill', name: 'Example grill', score: 8.6),
  sampleRestaurant(
    'pasta',
    name: 'Pasta place',
    score: 3.4,
    green: 0,
    city: 'Haifa',
    latitude: 32.8,
    longitude: 35,
  ),
  sampleRestaurant(
    'sushi',
    name: 'Sushi bar',
    score: 6.4,
    city: 'Jerusalem',
    latitude: 31.77,
    longitude: 35.21,
    source: MenuSource.website,
  ),
];

/// Everything one pumped map screen uses.
final class _Harness {
  new({required this.service, this.location});

  final FakeRestaurantMapService service;
  final FakeLocationService? location;
  final FakeMenuRepository repository = FakeMenuRepository();
  final List<String> pushed = <String>[];
  final List<Object?> arguments = <Object?>[];
  late final RestaurantMapController controller = RestaurantMapController(
    service,
    FakeSettingsStore(),
    location ?? FakeLocationService(),
    repository,
    debounce: Duration.zero,
  );
}

/// Pumps a [MapScreen] over a real controller and [service], recording
/// every pushed route.
Future<_Harness> _pump(
  WidgetTester tester, {
  FakeRestaurantMapService? service,
  FakeLocationService? location,
  Locale locale = const Locale('en'),
  Size size = const Size(420, 900),
  SuggestionClient suggestionClient = const NoSuggestionClient(),
  AccountController? account,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = _Harness(
    service: service ?? FakeRestaurantMapService(restaurants: _restaurants()),
    location: location,
  );
  addTearDown(harness.controller.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<RestaurantMapController>.value(
          value: harness.controller,
        ),
        ChangeNotifierProvider<AccountController>.value(
          value:
              account ??
              AccountController(
                auth: FakeAuthService(),
                client: FakeAccountClient(),
                hints: FakeAccountHintStore(),
              ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: MapScreen(tiles: null, suggestionClient: suggestionClient),
        onGenerateRoute: (settings) {
          harness.pushed.add(settings.name ?? '');
          harness.arguments.add(settings.arguments);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => Scaffold(body: Text('page ${settings.name}')),
          );
        },
      ),
    ),
  );
  // The first frame reports the area; the read answers after it.
  await _settle(tester);
  return harness;
}

/// Lets the map report its area and the read answer: a few frames, each
/// a millisecond apart, never `pumpAndSettle` (a loader may be showing).
Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

Finder _pin(String text) =>
    find.descendant(of: find.byType(MapPin), matching: find.text(text));

void main() {
  group('Suggest a restaurant (issue #662)', () {
    testWidgets('is not offered by a build with no backend', (tester) async {
      await _pump(tester, size: const Size(420, 2000));
      await tester.tap(find.text(_en.mapShowList));
      await tester.pump();

      expect(find.byKey(mapSuggestRestaurantKey), findsNothing);
    });

    testWidgets('signed in, sends a new restaurant from the List', (
      tester,
    ) async {
      // Arrange
      final suggestions = FakeSuggestionClient();
      final account = AccountController(
        auth: FakeAuthService(),
        client: FakeAccountClient(),
        hints: FakeAccountHintStore(),
      );
      await account.signIn(SignInProvider.google);
      await _pump(
        tester,
        size: const Size(420, 2000),
        suggestionClient: suggestions,
        account: account,
      );
      await tester.tap(find.text(_en.mapShowList));
      await tester.pump();

      // Act
      await tester.tap(find.byKey(mapSuggestRestaurantKey));
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byKey(suggestNameKey), 'Cafe Keto');
      await tester.enterText(find.byKey(suggestCityKey), 'Haifa');
      await tester.tap(find.byKey(suggestSendKey));
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 400));

      // Assert
      final sent = suggestions.sent.single;
      expect(sent.kind, SuggestionKind.newRestaurant);
      expect(sent.restaurant, isNull);
      expect(sent.content['name'], 'Cafe Keto');
      expect(sent.content['city'], 'Haifa');
      expect(find.text(_en.suggestSent), findsOneWidget);
    });
  });

  group('MapScreen (issue #653)', () {
    testWidgets('with no backend says so, and offers a scan and Explore', (
      tester,
    ) async {
      // Arrange
      final harness = await _pump(
        tester,
        service: FakeRestaurantMapService(isConfigured: false),
      );

      // Assert
      expect(find.text(_en.mapNoBackendTitle), findsOneWidget);
      expect(find.byType(MapPin), findsNothing);
      expect(harness.service.areaCalls, isEmpty);

      // Act
      await tester.tap(find.text(_en.mapScanAction));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.pushed, contains('/scan'));
    });

    testWidgets('the no-backend card links to Explore', (tester) async {
      // Arrange
      final harness = await _pump(
        tester,
        service: FakeRestaurantMapService(isConfigured: false),
      );

      // Act
      await tester.tap(find.text(_en.mapExploreLink));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.pushed, [exploreRoutePath]);
    });

    testWidgets('shows a pin per restaurant, with its score', (tester) async {
      // Arrange
      final harness = await _pump(tester);

      // Assert
      expect(harness.service.areaCalls, hasLength(1));
      expect(find.byType(MapPin), findsNWidgets(3));
      expect(_pin('8.6'), findsOneWidget);
      expect(_pin('3.4'), findsOneWidget);
      expect(_pin('6.4'), findsOneWidget);
      expect(
        find.bySemanticsLabel(_en.mapPinSemantic('Example grill', '8.6')),
        findsOneWidget,
      );
    });

    testWidgets('a tapped pin shows its card, and close hides it', (
      tester,
    ) async {
      // Arrange
      await _pump(tester);

      // Act
      await tester.tap(_pin('8.6'));
      await tester.pump();

      // Assert
      expect(find.byType(RestaurantCard), findsOneWidget);
      expect(find.text('Example grill'), findsOneWidget);
      expect(find.text(_en.mapOpenMenu), findsOneWidget);
      expect(find.text('6'), findsWidgets);

      // Act
      await tester.tap(find.byTooltip(_en.mapCloseCard));
      await tester.pump();

      // Assert
      expect(find.byType(RestaurantCard), findsNothing);
    });

    testWidgets('Open the menu keeps the stored menu and opens it', (
      tester,
    ) async {
      // Arrange
      final harness = await _pump(tester);
      final grill = harness.service.restaurants.first;
      harness.service.details[grill.ref] = RestaurantDetail(
        restaurant: grill,
        menu: Menu(
          venueRef: grill.ref,
          currency: 'ILS',
          fetchedAt: DateTime.utc(2026, 12),
          categories: const <MenuCategory>[],
        ),
        analysis: null,
      );
      await tester.tap(_pin('8.6'));
      await tester.pump();

      // Act
      await tester.tap(find.text(_en.mapOpenMenu));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.pushed, [venueRoutePath(grill.ref)]);
      expect(await harness.repository.cached(grill.ref), isNotNull);
    });

    testWidgets('a menu that cannot be read says why', (tester) async {
      // Arrange
      await _pump(tester);
      await tester.tap(_pin('8.6'));
      await tester.pump();

      // Act
      await tester.tap(find.text(_en.mapOpenMenu));
      await tester.pump();
      await tester.pump();

      // Assert
      expect(
        find.text(_en.mapOpenMenuFailed(_en.mapFailureNotFound)),
        findsOneWidget,
      );
      // Asking again for a menu that is gone would change nothing.
      expect(find.byType(SnackBarAction), findsNothing);
    });

    testWidgets('an unreachable server is said without emptying the map, and '
        'Retry opens the menu (issue #788)', (tester) async {
      // Arrange
      final harness = await _pump(tester);
      harness.service.readFailure = const RestaurantMapFailed(
        RestaurantMapFailureReason.backendUnreachable,
      );
      await tester.tap(_pin('8.6'));
      await tester.pump();

      // Act
      await tester.tap(find.text(_en.mapOpenMenu));
      await tester.pumpAndSettle();

      // Assert: the pins are there, so nothing says they are not.
      expect(
        find.text(_en.mapOpenMenuFailed(_en.mapReadFailureUnreachable)),
        findsOneWidget,
      );
      expect(_en.mapReadFailureUnreachable, isNot(contains('map')));
      expect(find.byType(MapPin), findsWidgets);

      // Act
      final grill = _restaurants().first;
      harness.service.details[grill.ref] = RestaurantDetail(
        restaurant: grill,
        menu: Menu(
          venueRef: grill.ref,
          currency: 'ILS',
          fetchedAt: DateTime.utc(2026, 12),
          categories: const <MenuCategory>[],
        ),
        analysis: null,
      );
      await tester.tap(find.text(_en.actionRetry));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.pushed, [venueRoutePath(grill.ref)]);
    });

    testWidgets('About this place opens the restaurant page', (tester) async {
      // Arrange
      final harness = await _pump(tester);
      await tester.tap(_pin('8.6'));
      await tester.pump();

      // Act
      await tester.tap(find.text(_en.mapAboutPlace));
      await tester.pumpAndSettle();

      // Assert
      final grill = harness.service.restaurants.first;
      expect(harness.pushed, [restaurantRoutePath(grill.ref)]);
      expect(harness.arguments.single, grill);
    });

    testWidgets('List shows the same restaurants, and Map goes back', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, size: const Size(420, 2000));

      // Act
      await tester.tap(find.text(_en.mapShowList));
      await tester.pump();

      // Assert
      expect(find.byType(MapPin), findsNothing);
      expect(find.byType(RestaurantCard), findsNWidgets(3));
      expect(find.text('Pasta place'), findsOneWidget);
      expect(find.text(_en.mapExploreLink), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.mapShowMap));
      await tester.pump();
      await tester.pump();

      // Assert
      expect(find.byType(MapPin), findsNWidgets(3));
    });

    testWidgets('the search field keeps its rounded surface', (tester) async {
      // Act
      await _pump(tester);

      // Assert: the theme's fill is square, and drew over the corners.
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration!.filled, isFalse);
    });

    testWidgets('the search narrows the pins by name', (tester) async {
      // Arrange
      await _pump(tester);

      // Act
      await tester.enterText(find.byType(TextField), 'sushi');
      await tester.pump();

      // Assert
      expect(find.byType(MapPin), findsOneWidget);
      expect(_pin('6.4'), findsOneWidget);

      // Act
      await tester.tap(find.byTooltip(_en.mapSearchClear));
      await tester.pump();

      // Assert
      expect(find.byType(MapPin), findsNWidgets(3));
    });

    testWidgets('a failed read says why, and Try again reads again', (
      tester,
    ) async {
      // Arrange
      final service = FakeRestaurantMapService(restaurants: _restaurants())
        ..queueArea(
          const RestaurantMapFailed(
            RestaurantMapFailureReason.backendUnreachable,
          ),
        );
      await _pump(tester, service: service);

      // Assert
      expect(find.text(_en.mapFailureUnreachable), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.actionRetry));
      await tester.pump();
      await tester.pump();

      // Assert
      expect(find.text(_en.mapFailureUnreachable), findsNothing);
      expect(find.byType(MapPin), findsNWidgets(3));
    });

    testWidgets('an empty area invites the first scan', (tester) async {
      // Arrange
      await _pump(tester, service: FakeRestaurantMapService());

      // Assert
      expect(find.text(_en.mapEmptyArea), findsOneWidget);
    });

    testWidgets('a refused location says so', (tester) async {
      // Arrange
      await _pump(
        tester,
        location: FakeLocationService(
          result: const LocationDenied(permanently: false),
        ),
      );

      // Act
      await tester.tap(find.byTooltip(_en.mapCentreOnMe));
      await tester.pump();
      await tester.pump();

      // Assert
      expect(find.text(_en.mapLocationDenied), findsOneWidget);
    });
  });

  group('MapScreen filters (issue #654)', () {
    testWidgets('a score floor from the sheet hides lower pins, and its '
        'chip removes it', (tester) async {
      // Arrange
      await _pump(tester);

      // Act
      await tester.tap(find.text(_en.mapFiltersButton));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(MapFiltersSheet), findsOneWidget);
      expect(find.text(_en.mapFiltersApply(3)), findsOneWidget);
      expect(find.text(_en.mapFiltersDistanceNeedsPlace), findsOneWidget);

      // Act
      await tester.tap(find.bySemanticsLabel(_en.mapFiltersScoreSemantic(7)));
      await tester.pump();

      // Assert: the button counts what the draft would show.
      expect(find.text(_en.mapFiltersApply(1)), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.mapFiltersApply(1)));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(MapPin), findsOneWidget);
      expect(find.text(_en.mapChipScore(7)), findsOneWidget);
      expect(find.text(_en.mapFiltersButtonCount(1)), findsOneWidget);

      // Act: the chip row scrolls sideways on a phone.
      final remove = find.byTooltip(_en.mapChipRemove(_en.mapChipScore(7)));
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pump();

      // Assert
      expect(find.byType(MapPin), findsNWidgets(3));
      expect(find.text(_en.mapChipScore(7)), findsNothing);
    });

    testWidgets('order-as-is and a source combine', (tester) async {
      // Arrange
      await _pump(tester);
      await tester.tap(find.text(_en.mapFiltersButton));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text(_en.mapFiltersOrderAsIs));
      await tester.pump();
      await tester.tap(find.text(_en.mapSourceWebsite));
      await tester.pump();
      await tester.tap(find.text(_en.mapFiltersApply(1)));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(MapPin), findsOneWidget);
      expect(_pin('6.4'), findsOneWidget);
      expect(find.text(_en.mapFiltersButtonCount(2)), findsOneWidget);
    });

    testWidgets('filters that hide everything offer a reset', (tester) async {
      // Arrange
      final harness = await _pump(tester);
      harness.controller.setFilters(
        const MapFilters(minScore: 8, source: MenuSource.website),
      );
      await tester.pump();

      // Assert
      expect(find.text(_en.mapNoMatches), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.mapResetFilters));
      await tester.pump();

      // Assert
      expect(find.byType(MapPin), findsNWidgets(3));
    });

    testWidgets('Reset in the sheet clears the draft', (tester) async {
      // Arrange
      final harness = await _pump(tester);
      harness.controller.setFilters(const MapFilters(minScore: 8));
      await tester.pump();
      await tester.tap(find.text(_en.mapFiltersButtonCount(1)));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text(_en.mapFiltersReset));
      await tester.pump();
      await tester.tap(find.text(_en.mapFiltersApply(3)));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.controller.filters, MapFilters.none);
    });
  });

  group('MapScreen layout', () {
    testWidgets('in Hebrew the page reads right to left, the map does not', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, locale: const Locale('he'));

      // Assert
      expect(find.text(_he.mapFiltersButton), findsOneWidget);
      expect(find.byType(MapPin), findsNWidgets(3));
      final searchDirection = Directionality.of(
        tester.element(find.byType(TextField)),
      );
      expect(searchDirection, TextDirection.rtl);
      final pinDirection = Directionality.of(
        tester.element(find.byType(MapPin).first),
      );
      expect(pinDirection, TextDirection.rtl);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wide window keeps the list beside the map', (tester) async {
      // Arrange
      await _pump(tester, size: const Size(1280, 2000));

      // Assert
      expect(find.byType(MapPin), findsNWidgets(3));
      expect(find.byType(RestaurantCard), findsNWidgets(3));
      expect(find.text(_en.mapShowList), findsNothing);
    });

    /// Sixteen restaurants round Tel Aviv: more cards than one screenful,
    /// and pins beside the list in the map's first view.
    List<Restaurant> sixteen() => <Restaurant>[
      for (var i = 0; i < 16; i++)
        sampleRestaurant(
          'r$i',
          name: 'Grill $i',
          score: 8,
          latitude: 32.05 + 0.3 * (i ~/ 4),
          longitude: 34.8 + 0.3 * (i % 4),
        ),
    ];

    /// Presses Tab and says what now has the keyboard focus: `card 3`,
    /// `pin`, `map` or the control's own text or tooltip.
    Future<String> tab(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      final node = primaryFocus!;
      final context = node.context!;
      if (node.debugLabel == 'FlutterMap') return 'map';
      if (context.findAncestorWidgetOfExactType<MapPin>() != null) return 'pin';
      final card = context.findAncestorWidgetOfExactType<RestaurantCard>();
      if (card != null) return 'card ${card.restaurant.name}';
      final button = context.findAncestorWidgetOfExactType<IconButton>();
      if (button != null) return button.tooltip ?? 'button';
      final within = find.descendant(
        of: find.byElementPredicate((element) => element == context),
        matching: find.byType(Text),
      );
      return within.evaluate().isEmpty
          ? 'other'
          : tester.widget<Text>(within.first).data ?? 'other';
    }

    testWidgets('beside the map, Tab goes through the whole list before the '
        'map, and no stop repeats (issue #703)', (tester) async {
      // Arrange
      await _pump(
        tester,
        service: FakeRestaurantMapService(restaurants: sixteen()),
        size: const Size(1280, 800),
      );
      await tester.tap(find.byType(TextField));
      await _settle(tester);

      // Act: the two links, two stops a card, then into the map.
      final list = <String>[for (var i = 0; i < 1 + 32; i++) await tab(tester)];
      final nodes = <FocusNode>[];
      final pane = <String>[];
      while (pane.length < 30 && !pane.contains(_en.mapCentreOnMe)) {
        pane.add(await tab(tester));
        nodes.add(primaryFocus!);
      }

      // Assert
      expect(list.first, _en.mapExploreLink);
      expect(list.skip(1), [
        for (var i = 0; i < 16; i++) ...['card Grill $i', 'card Grill $i'],
      ]);
      expect(pane, contains('pin'));
      expect(pane.last, _en.mapCentreOnMe);
      expect(pane.any((stop) => stop.startsWith('card')), isFalse);
      expect(nodes.toSet(), hasLength(nodes.length));
    });

    testWidgets('on a phone the List is walked as it was', (tester) async {
      // Arrange
      final harness = await _pump(
        tester,
        service: FakeRestaurantMapService(restaurants: sixteen()),
        size: const Size(390, 844),
      );
      harness.controller.setView(MapView.list);
      await _settle(tester);
      await tester.tap(find.byType(TextField));
      await _settle(tester);

      // Act
      final stops = <String>[for (var i = 0; i < 10; i++) await tab(tester)];

      // Assert
      expect(stops, [
        _en.mapFiltersButton,
        _en.discoveryChooseLocation,
        _en.mapShowMap,
        _en.mapExploreLink,
        for (var i = 0; i < 3; i++) ...['card Grill $i', 'card Grill $i'],
      ]);
    });
  });
}
