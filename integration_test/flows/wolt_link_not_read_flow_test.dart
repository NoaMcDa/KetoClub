// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §10, D61; issues
// #606, #695): KetoClub reads no Wolt menu on any platform (D61). A pasted
// Wolt link opens a titled page that says so, naming the restaurant by its
// slug in words, never the raw slug, and nothing is classified. A Wolt menu
// this device read before D61 still opens from its cache: while fresh it is
// shown as it was, named by its slug in words in the menu header and in
// Explore's Continue row (#695); once stale it is still shown, with a line
// saying KetoClub no longer opens Wolt menus.
//
// Until D61 this file was `pasted_wolt_name_flow_test.dart`, whose pasted
// link was read from Wolt. The menu repository is the real
// `CachedMenuRepository` over the adapters `di.dart` registers for Wolt and
// 10bis, which send nothing: they are given no HTTP client at all.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/widgets/content_direction.dart';

import 'flow_support.dart';

/// The Wolt venue page the user pastes.
const String _woltUrl =
    'https://wolt.com/en/isr/herzliya/restaurant/bon-bon-hertzliya';

/// The [VenueRef] [_woltUrl] resolves to.
const VenueRef _ref = VenueRef(
  source: MenuSource.wolt,
  platformId: 'bon-bon-hertzliya',
);

/// What the venue reads as with no name known.
const String _name = 'Bon Bon Hertzliya';

/// The one dish on the menu read before D61.
const String _dishName = 'Herb Butter Steak';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The menu as Wolt served it before D61, read at [fetchedAt]. It names no
/// venue, as no Wolt payload does.
Menu _menu(DateTime fetchedAt) => Menu(
  venueRef: _ref,
  currency: 'ILS',
  fetchedAt: fetchedAt,
  categories: const [
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: [
        Dish(
          id: 'steak',
          name: _dishName,
          description: '',
          price: 42,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// Fakes over the Wolt and 10bis adapters every build registers (D61),
/// with [cached] in the menu cache when given, and a classifier that
/// places the steak order-as-is.
Future<FakeAppDependencies> _wired({Menu? cached}) async {
  final fakes = FakeAppDependencies();
  final cache = FlowMemoryMenuCache();
  if (cached != null) await cache.write(CachedMenu(menu: cached));
  wireUnreadPlatforms(fakes, cache: cache);
  fakes.classifier.respondWith(
    MenuAnalysed(
      dishes: const [
        AnalysedDish(
          dishId: 'steak',
          name: _dishName,
          verdict: DishVerdict.orderAsIs,
          why: 'Protein and butter, no starch.',
        ),
      ],
      unclassified: const <String>[],
      engine: const RulesEngine(
        reason: MenuAnalysisFailureReason.notConfigured,
      ),
      analysedAt: DateTime.utc(2026),
    ),
  );
  return fakes;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Wolt link not read (D61)', () {
    testWidgets('a pasted Wolt link opens the not-read page naming the '
        'restaurant in words, and nothing is classified', (tester) async {
      // Setup: nothing cached.
      final fakes = await _wired();
      await pumpAppOnExplore(tester, fakes);

      // Act
      await openLinkOnExplore(tester, _woltUrl);

      // Assert
      expect(find.text(_en.fetchFailedPlatformNotReadTitle), findsWidgets);
      expect(find.text(_en.fetchFailedPlatformNotRead('Wolt')), findsOneWidget);
      expect(find.text(_name), findsOneWidget);
      expect(find.text(_ref.platformId), findsNothing);
      expect(find.text(_dishName), findsNothing);
      expect(find.text(_en.actionRetry), findsNothing);
      expect(fakes.classifier.calls, isEmpty);
    });

    testWidgets('a Wolt menu read before, still fresh, opens from the cache '
        'named by its slug in words, and so does the Continue row (#695)', (
      tester,
    ) async {
      // Setup: the menu cached at the flow clock's time, so it is fresh.
      final fakes = await _wired(cached: _menu(FlowFakeClock().now()));
      await pumpAppOnExplore(tester, fakes);

      // Act: paste the link and open it.
      await openLinkOnExplore(tester, _woltUrl);

      // Assert: the cached dish, under the venue's name in words, and no
      // line about Wolt.
      expect(find.text(_dishName), findsOneWidget);
      expect(find.text(_name), findsOneWidget);
      expect(find.text(_ref.platformId), findsNothing);
      expect(find.text(_en.fetchFailedPlatformNotRead('Wolt')), findsNothing);

      // Act: back, and open Explore afresh from the map so its
      // "Continue with…" row is read again.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapAndSettle(tester, navDestination(_en.navSettings));
      await backToExplore(tester);

      // Assert: the Continue row reads the same name.
      expect(
        find.text(
          _en.venueSearchContinueWith(isolateContent(_name, TextDirection.ltr)),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          _en.venueSearchContinueWith(
            isolateContent(_ref.platformId, TextDirection.ltr),
          ),
        ),
        findsNothing,
      );
    });

    testWidgets('a stale Wolt menu read before still opens from the cache, '
        'with a line saying KetoClub does not open Wolt menus', (tester) async {
      // Setup: the menu cached two days before the flow clock's time.
      final fakes = await _wired(
        cached: _menu(FlowFakeClock().now().subtract(const Duration(days: 2))),
      );
      await pumpAppOnExplore(tester, fakes);

      // Act
      await openLinkOnExplore(tester, _woltUrl);

      // Assert: the cached dish is shown, not the not-read page, and the
      // stale line names why it was not read again.
      expect(find.text(_dishName), findsOneWidget);
      expect(find.text(_en.fetchFailedPlatformNotReadTitle), findsNothing);
      expect(find.text(_en.fetchFailedPlatformNotRead('Wolt')), findsOneWidget);
    });
  });
}
