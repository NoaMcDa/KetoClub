// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issues #48,
// #313): open a venue's menu, find it listed on the Recent tab, and reopen
// it from there — the "works offline" promise, driven end to end through
// the real UI rather than by asserting on FlowFakeMenuRepository directly —
// and find a menu still listed after its cached copy has gone, reopening it
// online.

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/widgets/engine_chip.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';

import 'flow_support.dart';

/// The restaurant website the user pastes (D19). Until D61 it was a
/// Wolt link, which no device reads any more.
const String _siteUrl = 'https://vitrina-lilinblum.example';

/// The [VenueRef] [_siteUrl] resolves to, and the key the fakes below
/// are stubbed under.
const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: _siteUrl,
);

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The fixed part of the "Opened {age}" label: the age depends on how long
/// ago the fixed flow clock was, so a test matches the prefix only.
String get _openedPrefix => _en.savedOpenedAgo('\u0000').split('\u0000').first;

/// The one dish of every menu here: Hebrew, a language the engines answer,
/// since an English menu gets no verdicts and its Recent row no score
/// (D40, issue #610).
const String _steak = 'סטייק בחמאת עשבים';

/// A named, single-dish menu for [_ref], fetched at [fetchedAt].
Menu _vitrinaMenu(DateTime fetchedAt) => Menu(
  venueRef: _ref,
  currency: 'ILS',
  fetchedAt: fetchedAt,
  venueName: 'Vitrina',
  categories: const [
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: [
        Dish(
          id: 'green',
          name: _steak,
          description: '',
          price: 42,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Saved tab flow', () {
    testWidgets(
      'user opens a venue, finds it on Saved, and reopens it from there',
      (tester) async {
        // Setup: a repository and classifier scripted to answer the pasted
        // link's venue with a named, single-dish menu.
        final fixtureMenu = Menu(
          venueRef: _ref,
          currency: 'ILS',
          fetchedAt: DateTime.utc(2026),
          venueName: 'Vitrina',
          categories: const [
            MenuCategory(
              id: 'c1',
              name: 'Mains',
              dishes: [
                Dish(
                  id: 'green',
                  name: _steak,
                  description: '',
                  price: 42,
                  options: <DishOption>[],
                ),
              ],
            ),
          ],
        );
        final analysis = MenuAnalysed(
          dishes: const [
            AnalysedDish(
              dishId: 'green',
              name: _steak,
              verdict: DishVerdict.orderAsIs,
              why: 'Protein and butter, no starch.',
            ),
          ],
          unclassified: const <String>[],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: DateTime.utc(2026),
        );
        final fakes = FakeAppDependencies();
        fakes.repository.stub(_ref, MenuFetched(menu: fixtureMenu));
        fakes.classifier.respondWith(analysis);
        await pumpAppOnExplore(tester, fakes);

        // Act: paste the link and open the venue.
        await enterText(tester, _siteUrl);
        await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));

        // Assert: the menu opened.
        expect(find.text(_steak), findsOneWidget);

        // Act: back to Explore (the venue route is pushed on top of the
        // Explore tab's own route, not a tab root itself, so a plain pop
        // returns to it — `app.dart`'s own doc comment on this route),
        // then to Saved via the bottom nav.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapAndSettle(tester, navDestination(_en.navSaved));

        // Assert: the just-opened venue is listed, named, with its dish
        // count and the engine that analysed it.
        expect(find.text('Vitrina'), findsOneWidget);
        expect(find.text(_en.savedEntryDishCount(1)), findsOneWidget);
        expect(find.byType(EngineChip), findsOneWidget);

        // Assert: the row carries the same score and counts the Explore
        // card would (one green dish scores 10.0).
        expect(find.byType(KetoScoreBadge), findsOneWidget);
        expect(find.text('10.0'), findsOneWidget);
        // The menu tiles' three counts, by their names (issue #591).
        expect(
          find.text(_en.tileSemanticLabel(_en.tileGreenLabel, 1)),
          findsOneWidget,
        );
        expect(
          find.text(_en.tileSemanticLabel(_en.tileYellowLabel, 0)),
          findsOneWidget,
        );

        // Act: tap it to reopen the same menu.
        await tapAndSettle(tester, find.text('Vitrina'));

        // Assert: the same dish is shown again — served from cache, the
        // way it would be offline too.
        expect(find.text(_steak), findsOneWidget);
      },
    );

    testWidgets(
      'user sees when a saved menu expires, keeps it, and lets it go again',
      (tester) async {
        // Setup: a menu fetched 19 hours ago, so 5 of its 24 hours remain.
        final fixtureMenu = Menu(
          venueRef: _ref,
          currency: 'ILS',
          fetchedAt: DateTime.now().subtract(const Duration(hours: 19)),
          venueName: 'Vitrina',
          categories: const [
            MenuCategory(
              id: 'c1',
              name: 'Mains',
              dishes: [
                Dish(
                  id: 'green',
                  name: _steak,
                  description: '',
                  price: 42,
                  options: <DishOption>[],
                ),
              ],
            ),
          ],
        );
        final fakes = FakeAppDependencies();
        fakes.repository.stub(_ref, MenuFetched(menu: fixtureMenu));
        // The Recent list is the visit history (issue #313); seeded here
        // so this flow does not depend on how the menu screen records it.
        fakes.visitHistory.seed(
          VisitEntry(
            ref: _ref,
            name: 'Vitrina',
            firstOpenedAt: DateTime.utc(2026),
            lastOpenedAt: DateTime.utc(2026),
            openCount: 1,
          ),
        );
        await pumpAppOnExplore(tester, fakes);

        // Act: open the venue, come back, and visit Recent.
        await enterText(tester, _siteUrl);
        await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapAndSettle(tester, navDestination(_en.navSaved));

        // Assert: the row says how long it has left.
        expect(find.text(_en.savedExpiresHours(5)), findsOneWidget);

        // Act: keep it.
        // A labelled button now, not a bare pin (issue #591).
        await tapAndSettle(tester, find.text(_en.savedKeep));

        // Assert: the countdown is replaced by the kept note.
        expect(find.text(_en.savedKept), findsOneWidget);
        expect(find.text(_en.savedExpiresHours(5)), findsNothing);

        // Act: stop keeping it.
        await tapAndSettle(tester, find.text(_en.savedUnkeep));

        // Assert: the countdown is back.
        expect(find.text(_en.savedKept), findsNothing);
        expect(find.text(_en.savedExpiresHours(5)), findsOneWidget);
      },
    );
    testWidgets(
      'user finds a menu opened earlier on Recent after its cached copy '
      'has gone, and reopens it online (issue #313)',
      (tester) async {
        // Setup: a menu opened earlier — recorded in the visit history with
        // its snapshot, and cached — whose platform still serves it.
        final menu = _vitrinaMenu(DateTime.utc(2026));
        final fakes = FakeAppDependencies();
        fakes.repository
          ..stub(_ref, MenuFetched(menu: menu))
          ..seedCache(CachedMenu(menu: menu));
        fakes.visitHistory.seed(
          VisitEntry(
            ref: _ref,
            name: 'Vitrina',
            city: 'Tel Aviv',
            firstOpenedAt: DateTime.utc(2026),
            lastOpenedAt: DateTime.utc(2026),
            openCount: 1,
            dishCount: 1,
            score: 10,
            greenCount: 1,
            yellowCount: 0,
          ),
        );
        await pumpAppOnExplore(tester, fakes);

        // Act: visit Recent.
        await tapAndSettle(tester, navDestination(_en.navSaved));

        // Assert: listed, with its city and when it was last opened.
        expect(find.text('Vitrina'), findsOneWidget);
        expect(find.textContaining(_openedPrefix), findsOneWidget);
        expect(
          find.textContaining(
            _en.sourceWithCity('vitrina-lilinblum.example', 'Tel Aviv'),
          ),
          findsOneWidget,
        );
        expect(find.text(_en.savedNotOnDevice), findsNothing);

        // Act: the cached copy goes (expired and swept, or cleared), and
        // the user comes back to Recent.
        await fakes.repository.clearCache();
        await backToExplore(tester);
        await tapAndSettle(tester, navDestination(_en.navSaved));

        // Assert: still listed from the history, with its last score, and
        // saying it opens online.
        expect(find.text('Vitrina'), findsOneWidget);
        expect(find.text(_en.savedNotOnDevice), findsOneWidget);
        expect(find.text('10.0'), findsOneWidget);
        expect(
          find.text(_en.tileSemanticLabel(_en.tileGreenLabel, 1)),
          findsOneWidget,
        );

        // Act: tap it.
        await tapAndSettle(tester, find.text('Vitrina'));

        // Assert: the menu loads again from the platform.
        expect(find.text(_steak), findsOneWidget);

        // Act: back, and round to Recent again.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await backToExplore(tester);
        await tapAndSettle(tester, navDestination(_en.navSaved));

        // Assert: the load cached it again, so it is on this device once
        // more.
        expect(find.text('Vitrina'), findsOneWidget);
        expect(find.text(_en.savedNotOnDevice), findsNothing);
      },
    );
  });
}
