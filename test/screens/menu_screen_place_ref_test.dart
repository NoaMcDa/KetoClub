// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/name_place_controller.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/failure_copy.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_connectivity.dart';
import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_menu_sharer.dart';
import '../fakes/fake_menu_store_client.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_restaurant_search_service.dart';
import '../fakes/fake_screen_brightness.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

final AppLocalizations _en = AppLocalizationsEn();

/// A seeded website menu as a map pin opens it: by its place (D46, D48).
const VenueRef _pinRef = VenueRef(
  source: MenuSource.website,
  platformId: 'place/overture:0b5e1c',
);

/// A scan as a map pin opens it, by an OpenStreetMap place.
const VenueRef _pinScanRef = VenueRef(
  source: MenuSource.scan,
  platformId: 'place/osm:node/42',
);

/// The restaurant's name as the store keeps it, which its pin shows.
const String _stored = 'Example grill';

final DateTime _now = DateTime.utc(2026, 12, 16, 12);

/// A Hebrew menu of [count] dishes at [ref], with no name of its own, as
/// a stored website menu arrives (the server never names one).
Menu _menu(VenueRef ref, {int count = 1}) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: _now,
  categories: <MenuCategory>[
    MenuCategory(
      id: 'c',
      name: 'Mains',
      dishes: <Dish>[
        for (var i = 0; i < count; i++)
          Dish(
            id: 'd$i',
            name: 'Steak $i',
            description: 'סטייק על הגריל',
            price: 0,
            options: const <DishOption>[],
          ),
      ],
    ),
  ],
);

/// Everything the screen is pumped over.
final class _Rig {
  final FakeMenuRepository repository = FakeMenuRepository();
  final FakeVisitHistoryStore history = FakeVisitHistoryStore(FakeClock(_now));
  final FakeMenuStoreClient store = FakeMenuStoreClient();
  final FakeMenuSharer sharer = FakeMenuSharer();
  final FakeExternalLinkOpener links = FakeExternalLinkOpener();

  Future<void> pump(
    WidgetTester tester, {
    VenueRef ref = _pinRef,
    VenueOpenHint? hint = const VenueOpenHint(name: _stored),
    int dishes = 1,
    MenuFetchResult? result,
  }) async {
    repository.stub(
      ref,
      result ?? MenuFetched(menu: _menu(ref, count: dishes)),
    );
    tester.view
      ..physicalSize = const Size(400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: ChangeNotifierProvider<MenuController>(
          create: (_) => MenuController(
            repository,
            FakeMenuClassifier(),
            FakeSettingsStore(),
            FakeNotesStore(),
            history,
            store,
          ),
          child: MenuScreen(
            ref: ref,
            hint: hint,
            screenBrightness: FakeScreenBrightness(),
            connectivity: FakeConnectivity(),
            externalLinkOpener: links,
            menuSharer: sharer,
            namePlaceServices: NamePlaceServices(
              restaurantSearch: FakeRestaurantSearchService(),
              menuStore: store,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

/// The menu header's title (issue #609).
String? _headerTitle(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(menuHeaderTitleKey)).data;

/// Every text on screen that shows a store key.
Finder get _anyStoreKey => find.textContaining('place/');

Finder get _namePlaceCard => find.byKey(const ValueKey('namePlaceCard'));

void main() {
  group('A menu opened from a map pin (issue #722)', () {
    testWidgets('is named by the stored name in its header, with no store '
        'key anywhere', (tester) async {
      // Arrange
      final rig = _Rig();

      // Act
      await rig.pump(tester);

      // Assert: the name, and "Restaurant website" for where it came from.
      expect(_headerTitle(tester), _stored);
      expect(find.textContaining(_en.sourceWebsite), findsOneWidget);
      expect(_anyStoreKey, findsNothing);
    });

    testWidgets('never asks which restaurant it is', (tester) async {
      // Arrange
      final rig = _Rig();

      // Act
      await rig.pump(tester);

      // Assert
      expect(_namePlaceCard, findsNothing);
      expect(find.text(_en.namePlaceTitle), findsNothing);
      expect(find.text(_en.namePlaceCardAction), findsNothing);
    });

    testWidgets('offers no "open on" link to a page its key is not', (
      tester,
    ) async {
      // Arrange
      final rig = _Rig();

      // Act
      await rig.pump(tester);

      // Assert
      expect(find.byIcon(Icons.open_in_new), findsNothing);
      expect(rig.links.openCalls, isEmpty);
    });

    testWidgets('names the restaurant in the app bar once the header '
        'scrolls under it', (tester) async {
      // Arrange: far taller than the window.
      final rig = _Rig();
      await rig.pump(tester, dishes: 40);
      final inAppBar = find.descendant(
        of: find.byType(AppBar),
        matching: find.text(_stored),
      );
      expect(inAppBar, findsNothing);

      // Act
      await tester.drag(find.byType(ListView).first, const Offset(0, -700));
      await tester.pumpAndSettle();

      // Assert
      expect(inAppBar, findsOneWidget);
      expect(_anyStoreKey, findsNothing);
    });

    testWidgets('shares its dishes under the stored name', (tester) async {
      // Arrange
      final rig = _Rig();
      await rig.pump(tester);

      // Act
      await tester.tap(find.byTooltip(_en.actionMoreMenuOptions));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.actionShareMenu));
      await tester.pumpAndSettle();

      // Assert
      final text = rig.sharer.shareCalls.single.text;
      expect(text, startsWith(_stored));
      expect(text, isNot(contains('place/')));
    });

    testWidgets('records the visit under the stored name for Recent', (
      tester,
    ) async {
      // Arrange
      final rig = _Rig();

      // Act
      await rig.pump(tester);

      // Assert
      final visit = await rig.history.read(_pinRef);
      expect(visit?.name, _stored);
      expect(rig.store.uploads, isEmpty);
    });

    testWidgets('reopened with no name passed, is named as the visit '
        'remembers it', (tester) async {
      // Arrange: a reload or a deep link carries no hint.
      final rig = _Rig();
      rig.history.seed(
        VisitEntry(
          ref: _pinScanRef,
          name: _stored,
          firstOpenedAt: _now,
          lastOpenedAt: _now,
          openCount: 1,
        ),
      );

      // Act
      await rig.pump(tester, ref: _pinScanRef, hint: null);

      // Assert
      expect(_headerTitle(tester), _stored);
      expect(_namePlaceCard, findsNothing);
      expect(_anyStoreKey, findsNothing);
    });

    testWidgets('named by nothing at all, is an unnamed restaurant, never '
        'its key', (tester) async {
      // Arrange
      final rig = _Rig();

      // Act
      await rig.pump(tester, hint: null);

      // Assert
      expect(_headerTitle(tester), _en.mapUnnamedRestaurant);
      expect(_anyStoreKey, findsNothing);
    });
  });

  group('A map pin menu opened from a shared link (issue #738)', () {
    for (final ref in <VenueRef>[_pinRef, _pinScanRef]) {
      testWidgets('a ${ref.source.name} pin menu read from the store with no '
          "hint is named by the store's name, in the header and Recent", (
        tester,
      ) async {
        // Arrange
        final rig = _Rig();

        // Act
        await rig.pump(
          tester,
          ref: ref,
          hint: null,
          result: MenuFetched(menu: _menu(ref), storedName: _stored),
        );

        // Assert
        expect(_headerTitle(tester), _stored);
        expect(find.text(_en.mapUnnamedRestaurant), findsNothing);
        expect((await rig.history.read(ref))?.name, _stored);
        expect(_anyStoreKey, findsNothing);
      });
    }
  });

  group('A map pin menu read again from the store (issue #736)', () {
    for (final ref in <VenueRef>[_pinRef, _pinScanRef]) {
      testWidgets('a ${ref.source.name} pin menu offers Refresh, which reads '
          'it again', (tester) async {
        // Arrange
        final rig = _Rig();
        await rig.pump(tester, ref: ref);
        final refresh = find.byTooltip(_en.actionRefreshMenu);
        expect(refresh, findsOneWidget);

        // Act
        await tester.tap(refresh);
        await tester.pumpAndSettle();

        // Assert
        expect(rig.repository.loadCalls, [
          (ref: ref, forceRefresh: false),
          (ref: ref, forceRefresh: true),
        ]);
      });
    }

    testWidgets("a scan of the user's own still offers no Refresh: nothing "
        'holds another copy', (tester) async {
      // Arrange
      final rig = _Rig();

      // Act
      await rig.pump(
        tester,
        ref: const VenueRef(source: MenuSource.scan, platformId: 'ab12cd'),
        hint: null,
      );

      // Assert
      expect(find.byTooltip(_en.actionRefreshMenu), findsNothing);
    });

    for (final ref in <VenueRef>[_pinRef, _pinScanRef]) {
      testWidgets('a kept ${ref.source.name} pin menu the store could not '
          'give again says when it was kept and why', (tester) async {
        // Arrange
        final rig = _Rig();

        // Act
        await rig.pump(
          tester,
          ref: ref,
          result: MenuFetched(
            menu: _menu(ref),
            fromCache: true,
            staleReason: MenuFetchFailureReason.placeMenuNotFound,
          ),
        );

        // Assert: the menu, the time it was kept, and the store's reason.
        expect(find.text('Steak 0'), findsOneWidget);
        expect(
          find.textContaining(_en.cachedFrom('\u0000').split('\u0000').first),
          findsOneWidget,
        );
        expect(find.text(_en.fetchFailedPlaceMenuNotFound), findsOneWidget);
        expect(_anyStoreKey, findsNothing);
      });
    }

    const pages = <(MenuFetchFailureReason, String)>[
      (MenuFetchFailureReason.placeMenuNotFound, 'no menu in the store'),
      (MenuFetchFailureReason.placeMenuNoServer, 'no store in this build'),
      (MenuFetchFailureReason.placeMenuUnreadable, 'a menu it cannot read'),
    ];
    for (final (reason, what) in pages) {
      testWidgets('with nothing kept and $what, its page says so in its own '
          'words, with no Try again', (tester) async {
        // Arrange
        final rig = _Rig();

        // Act
        await rig.pump(
          tester,
          ref: _pinScanRef,
          result: MenuFetchFailed(reason: reason),
        );

        // Assert
        expect(find.text(fetchFailureTitle(reason, _en)), findsWidgets);
        expect(find.text(fetchFailureMessage(reason, _en)), findsOneWidget);
        expect(find.text(_en.actionRetry), findsNothing);
        expect(find.text(_en.actionOpenScan), findsOneWidget);
        expect(find.text(_stored), findsOneWidget);
        expect(_anyStoreKey, findsNothing);
      });
    }
  });
}
