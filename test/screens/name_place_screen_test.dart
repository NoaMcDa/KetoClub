// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/name_place_screen.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/state/name_place_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/failure_copy.dart';

import '../fakes/fake_menu_store_client.dart';
import '../fakes/fake_place_search_service.dart';
import '../fakes/fake_restaurant_search_service.dart';

const RestaurantPlace _vitrina = RestaurantPlace(
  id: 'osm:node/42',
  name: 'Vitrina',
  address: 'Herzl 10, Tel Aviv',
  city: 'Tel Aviv',
  latitude: 32.0625,
  longitude: 34.7698,
);

const RestaurantPlace _vitrinaJaffa = RestaurantPlace(
  id: 'osm:way/7',
  name: 'Vitrina Jaffa',
  address: 'Yefet 3, Tel Aviv',
  latitude: 32.05,
  longitude: 34.75,
);

const StreetPlace _herzl = StreetPlace(
  label: 'Herzl Street, Tel Aviv',
  latitude: 32.06,
  longitude: 34.77,
);

/// One call the step made to name the menu.
typedef _Named = ({RestaurantPlace place, bool share});

/// The fakes of one test, and what the step did with them.
final class _Harness {
  final FakeRestaurantSearchService restaurants = FakeRestaurantSearchService();
  final FakePlaceSearchService streets = FakePlaceSearchService();
  final FakeMenuStoreClient store = FakeMenuStoreClient();
  final List<_Named> named = <_Named>[];
  final List<PlaceNamingOutcome?> outcomes = <PlaceNamingOutcome?>[];

  /// What naming answers.
  PlaceNamingOutcome answer = const PlaceNamedAndShared(created: true);

  Future<PlaceNamingOutcome> namer(
    RestaurantPlace place, {
    required bool share,
  }) async {
    named.add((place: place, share: share));
    return answer;
  }
}

/// Pumps a page with one button that opens the step, and records what the
/// step closes with in the harness.
Future<void> _pump(
  WidgetTester tester,
  _Harness harness, {
  Locale locale = const Locale('en'),
  bool canShare = true,
  bool byHand = true,
  RestaurantPlace? initialPlace,
}) async {
  // Tall enough that the whole step is built and on screen.
  tester.view
    ..physicalSize = const Size(800, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => harness.outcomes.add(
              await showNamePlaceScreen(
                context,
                services: NamePlaceServices(
                  restaurantSearch: harness.restaurants,
                  menuStore: harness.store,
                  streetSearch: byHand ? harness.streets : null,
                ),
                namer: harness.namer,
                source: MenuSource.scan,
                dishCount: 12,
                canShare: canShare,
                initialPlace: initialPlace,
              ),
            ),
            child: const SizedBox(width: 40, height: 40),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byType(TextButton));
  await tester.pumpAndSettle();
}

/// The localised strings of the open step.
AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(NamePlaceScreen)))!;

/// Types [text] into the field keyed [key].
Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(ValueKey(key)), text);
  await tester.pump();
}

/// Taps the widget keyed [key], scrolling it into view first.
Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// The step's submit button.
FilledButton _submit(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(const ValueKey('namePlaceSubmit')));

void main() {
  group('NamePlaceScreen (issue #651)', () {
    testWidgets('opens on its title, the name field and a disabled '
        'button', (tester) async {
      // Arrange
      final harness = _Harness();

      // Act
      await _pump(tester, harness);
      final l10n = _l10n(tester);

      // Assert
      expect(find.text(l10n.namePlaceTitle), findsOneWidget);
      expect(find.text(l10n.namePlaceIntro(12)), findsOneWidget);
      expect(find.byKey(const ValueKey('namePlaceName')), findsOneWidget);
      expect(find.byKey(const ValueKey('namePlaceSearch')), findsNothing);
      expect(_submit(tester).onPressed, isNull);
    });

    testWidgets('typing sends nothing; the search runs on its explicit '
        'action (D28)', (tester) async {
      // Arrange
      final harness = _Harness()..restaurants.queueFound([_vitrina]);
      await _pump(tester, harness);

      // Act
      await _type(tester, 'namePlaceName', 'Vitrina');

      // Assert: an action, and no request yet.
      expect(harness.restaurants.calls, isEmpty);
      expect(
        find.text(_l10n(tester).namePlaceSearchAction('Vitrina')),
        findsOneWidget,
      );

      // Act
      await _tapKey(tester, 'namePlaceSearch');

      // Assert
      expect(harness.restaurants.calls.single.query, 'Vitrina');
      expect(harness.restaurants.calls.single.language, 'en');
      expect(find.text('Vitrina'), findsWidgets);
      expect(find.text('Herzl 10, Tel Aviv'), findsOneWidget);
      expect(find.byKey(const ValueKey('namePlaceSearch')), findsNothing);
    });

    testWidgets('the keyboard search key runs the search too', (tester) async {
      // Arrange
      final harness = _Harness()..restaurants.queueFound([_vitrina]);
      await _pump(tester, harness);
      await _type(tester, 'namePlaceName', 'Vitrina');

      // Act
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      // Assert
      expect(harness.restaurants.calls, hasLength(1));
    });

    testWidgets('picking a place checks the map and shares it on submit', (
      tester,
    ) async {
      // Arrange
      final harness = _Harness()
        ..restaurants.queueFound([_vitrina, _vitrinaJaffa]);
      await _pump(tester, harness);
      await _type(tester, 'namePlaceName', 'Vitrina');
      await _tapKey(tester, 'namePlaceSearch');

      // Act
      await _tapKey(tester, 'namePlaceResult-osm:way/7');

      // Assert
      expect(harness.store.lookups.single.place, _vitrinaJaffa);
      expect(harness.store.lookups.single.source, MenuSource.scan);
      expect(_submit(tester).onPressed, isNotNull);
      expect(find.text(_l10n(tester).namePlaceSubmitShare), findsOneWidget);

      // Act
      await _tapKey(tester, 'namePlaceSubmit');

      // Assert: the step closes with what naming came to.
      expect(harness.named.single, (place: _vitrinaJaffa, share: true));
      expect(harness.outcomes.single, const PlaceNamedAndShared(created: true));
      expect(find.byType(NamePlaceScreen), findsNothing);
    });

    testWidgets('says when the place already has a menu on the map', (
      tester,
    ) async {
      // Arrange
      final harness = _Harness()..restaurants.queueFound([_vitrina]);
      harness.store.lookupResult = StoredMenuFound(
        lastSeenAt: DateTime.utc(2026, 11, 3),
      );
      await _pump(tester, harness);
      await _type(tester, 'namePlaceName', 'Vitrina');
      await _tapKey(tester, 'namePlaceSearch');

      // Act
      await _tapKey(tester, 'namePlaceResult-osm:node/42');

      // Assert
      expect(find.byKey(const ValueKey('namePlaceOnMapNote')), findsOneWidget);
      expect(find.textContaining('November 2026'), findsOneWidget);
    });

    testWidgets('unticking the share keeps the menu on the device', (
      tester,
    ) async {
      // Arrange
      final harness = _Harness()
        ..restaurants.queueFound([_vitrina])
        ..answer = const PlaceNamedOnDevice(PlaceKeptReason.notShared);
      await _pump(tester, harness);
      await _type(tester, 'namePlaceName', 'Vitrina');
      await _tapKey(tester, 'namePlaceSearch');
      await _tapKey(tester, 'namePlaceResult-osm:node/42');

      // Act
      await _tapKey(tester, 'namePlaceShare');

      // Assert
      expect(find.text(_l10n(tester).namePlaceSubmitKeep), findsOneWidget);

      // Act
      await _tapKey(tester, 'namePlaceSubmit');

      // Assert
      expect(harness.named.single.share, isFalse);
      expect(
        harness.outcomes.single,
        const PlaceNamedOnDevice(PlaceKeptReason.notShared),
      );
    });

    testWidgets('a failed share stays on the step and says why', (
      tester,
    ) async {
      // Arrange
      final harness = _Harness()
        ..restaurants.queueFound([_vitrina])
        ..answer = const PlaceShareFailed(MenuStoreFailureReason.timeout);
      await _pump(tester, harness);
      await _type(tester, 'namePlaceName', 'Vitrina');
      await _tapKey(tester, 'namePlaceSearch');
      await _tapKey(tester, 'namePlaceResult-osm:node/42');

      // Act
      await _tapKey(tester, 'namePlaceSubmit');

      // Assert
      final l10n = _l10n(tester);
      expect(find.byType(NamePlaceScreen), findsOneWidget);
      expect(
        find.text(
          placeShareFailureMessage(MenuStoreFailureReason.timeout, l10n),
        ),
        findsOneWidget,
      );
      expect(harness.outcomes, isEmpty);
    });

    testWidgets('a failed search says why and offers a retry', (tester) async {
      // Arrange
      final harness = _Harness()
        ..restaurants.queueFailed(PlaceSearchFailureReason.offline)
        ..restaurants.queueFound([_vitrina]);
      await _pump(tester, harness);
      await _type(tester, 'namePlaceName', 'Vitrina');

      // Act
      await _tapKey(tester, 'namePlaceSearch');

      // Assert
      final l10n = _l10n(tester);
      expect(
        find.text(
          restaurantSearchFailureMessage(
            PlaceSearchFailureReason.offline,
            l10n,
          ),
        ),
        findsOneWidget,
      );

      // Act
      await tester.tap(find.text(l10n.actionRetry));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.restaurants.calls, hasLength(2));
      expect(find.text('Herzl 10, Tel Aviv'), findsOneWidget);
    });

    testWidgets('an empty answer names what was searched for', (tester) async {
      // Arrange
      final harness = _Harness();
      await _pump(tester, harness);
      await _type(tester, 'namePlaceName', 'Nowhere');

      // Act
      await _tapKey(tester, 'namePlaceSearch');

      // Assert
      expect(
        find.text(_l10n(tester).namePlaceNoMatch('Nowhere')),
        findsOneWidget,
      );
      expect(find.text(_l10n(tester).namePlaceNotListedTip), findsNothing);
    });

    for (final locale in AppLocalizations.supportedLocales) {
      testWidgets('an empty answer in $locale suggests the English name and '
          'the city', (tester) async {
        // Arrange
        final harness = _Harness();
        await _pump(tester, harness, locale: locale);
        await _type(tester, 'namePlaceName', 'Nowhere');

        // Act
        await _tapKey(tester, 'namePlaceSearch');

        // Assert
        final hebrew = locale.languageCode == 'he';
        expect(
          find.textContaining(hebrew ? 'באנגלית' : 'in English'),
          findsOneWidget,
        );
        expect(
          find.textContaining(hebrew ? 'את העיר' : 'the city'),
          findsOneWidget,
        );
      });
    }

    testWidgets('places that match come with a tip for when none is right', (
      tester,
    ) async {
      // Arrange
      final harness = _Harness()..restaurants.queueFound([_vitrina]);
      await _pump(tester, harness);
      expect(find.text(_l10n(tester).namePlaceNotListedTip), findsNothing);
      await _type(tester, 'namePlaceName', 'Vitrina');

      // Act
      await _tapKey(tester, 'namePlaceSearch');

      // Assert
      expect(find.text(_l10n(tester).namePlaceNotListedTip), findsOneWidget);
    });

    testWidgets('adds a place by hand from a name and a street', (
      tester,
    ) async {
      // Arrange
      final harness = _Harness()..streets.queueFound([_herzl]);
      await _pump(tester, harness);
      await _type(tester, 'namePlaceName', 'Cafe Noa');

      // Act
      await _tapKey(tester, 'namePlaceAddByHand');

      // Assert: the name carries over; typing a street sends nothing.
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('namePlaceHandName')))
            .controller!
            .text,
        'Cafe Noa',
      );
      await _type(tester, 'namePlaceStreet', 'Herzl');
      expect(harness.streets.calls, isEmpty);

      // Act
      await _tapKey(tester, 'namePlaceStreetSearch');
      await _tapKey(tester, 'namePlaceStreet-0');
      await _tapKey(tester, 'namePlaceSubmit');

      // Assert
      expect(harness.streets.calls.single.query, 'Herzl');
      final named = harness.named.single.place;
      expect(named, RestaurantPlace.byHand(name: 'Cafe Noa', street: _herzl));
      expect(named.isByHand, isTrue);
      expect(named.address, _herzl.label);
    });

    testWidgets('back to the list leaves adding by hand', (tester) async {
      // Arrange
      final harness = _Harness();
      await _pump(tester, harness);
      await _tapKey(tester, 'namePlaceAddByHand');

      // Act
      await _tapKey(tester, 'namePlaceBackToList');

      // Assert
      expect(find.byKey(const ValueKey('namePlaceName')), findsOneWidget);
      expect(find.byKey(const ValueKey('namePlaceStreet')), findsNothing);
    });

    testWidgets('with no street search there is no "add by hand"', (
      tester,
    ) async {
      // Arrange
      final harness = _Harness();

      // Act
      await _pump(tester, harness, byHand: false);

      // Assert
      expect(find.byKey(const ValueKey('namePlaceAddByHand')), findsNothing);
    });

    testWidgets('a menu that cannot be shared says so and keeps it '
        'private', (tester) async {
      // Arrange
      final harness = _Harness();

      // Act
      await _pump(tester, harness, canShare: false);

      // Assert
      final l10n = _l10n(tester);
      final tick = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('namePlaceShare')),
      );
      expect(tick.value, isFalse);
      expect(tick.onChanged, isNull);
      expect(find.text(l10n.namePlaceShareUnavailable), findsOneWidget);
      // The introduction does not promise the map either (#785).
      expect(find.text(l10n.namePlaceIntroKept(12)), findsOneWidget);
      expect(find.text(l10n.namePlaceIntro(12)), findsNothing);
    });

    for (final locale in const [Locale('en'), Locale('he')]) {
      testWidgets('says over the button what is missing until a place is '
          'picked (#793), in $locale', (tester) async {
        // Arrange
        final harness = _Harness()
          ..streets.queueFound([_herzl])
          ..restaurants.queueFound([_vitrina]);
        await _pump(tester, harness, locale: locale);
        final l10n = _l10n(tester);
        String? missing() {
          final line = find.byKey(const ValueKey('namePlaceMissing'));
          if (line.evaluate().isEmpty) return null;
          return tester.widget<Text>(line).data;
        }

        // Assert: a typed name is not a picked place.
        expect(missing(), l10n.namePlaceMissingPlace);
        await _type(tester, 'namePlaceName', 'Vitrina');
        expect(missing(), l10n.namePlaceMissingPlace);

        // Act and assert: by hand, first the name, then the street.
        await _type(tester, 'namePlaceName', '');
        await _tapKey(tester, 'namePlaceAddByHand');
        expect(missing(), l10n.namePlaceMissingName);
        await _type(tester, 'namePlaceHandName', 'Vitrina');
        await _type(tester, 'namePlaceStreet', 'Herzl 10');
        expect(missing(), l10n.namePlaceMissingStreet);
        expect(_submit(tester).onPressed, isNull);
        await _tapKey(tester, 'namePlaceStreetSearch');
        expect(missing(), l10n.namePlaceMissingStreet);
        await _tapKey(tester, 'namePlaceStreet-0');
        expect(missing(), isNull);
        expect(_submit(tester).onPressed, isNotNull);

        // Act and assert: back in the list, picking a place is enough.
        await _tapKey(tester, 'namePlaceBackToList');
        expect(missing(), l10n.namePlaceMissingPlace);
        await _type(tester, 'namePlaceName', 'Vitrina');
        await _tapKey(tester, 'namePlaceSearch');
        await _tapKey(tester, 'namePlaceResult-osm:node/42');
        expect(missing(), isNull);
      });
    }

    testWidgets('opens with the place the menu already has', (tester) async {
      // Arrange
      final harness = _Harness();

      // Act
      await _pump(tester, harness, initialPlace: _vitrina);

      // Assert
      expect(
        find.byKey(const ValueKey('namePlaceResult-osm:node/42')),
        findsOneWidget,
      );
      expect(_submit(tester).onPressed, isNotNull);
    });

    testWidgets('reads right to left in Hebrew and searches in Hebrew', (
      tester,
    ) async {
      // Arrange
      final harness = _Harness()
        ..restaurants.queueFound([
          const RestaurantPlace(
            id: 'osm:node/9',
            name: 'ויטרינה',
            address: 'הרצל 10, תל אביב',
            latitude: 32.06,
            longitude: 34.77,
          ),
        ]);
      await _pump(tester, harness, locale: const Locale('he'));
      final l10n = _l10n(tester);

      // Act
      await _type(tester, 'namePlaceName', 'ויטרינה');
      await _tapKey(tester, 'namePlaceSearch');

      // Assert
      expect(find.text(l10n.namePlaceTitle), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.text(l10n.namePlaceTitle))),
        TextDirection.rtl,
      );
      expect(harness.restaurants.calls.single.language, 'he');
      expect(find.text('הרצל 10, תל אביב'), findsOneWidget);
    });

    testWidgets('the back button closes with nothing', (tester) async {
      // Arrange
      final harness = _Harness();
      await _pump(tester, harness);

      // Act
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // Assert
      expect(harness.outcomes, [null]);
      expect(harness.named, isEmpty);
    });
  });
}
