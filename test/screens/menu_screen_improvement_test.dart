// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/services/classifier/scan_improvement_client.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/scan_improvement_watcher.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/utils/verdict_counts.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/status_badge.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_connectivity.dart';
import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_menu_sharer.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_screen_brightness.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

/// The first reading's reference.
const VenueRef _first = VenueRef(source: MenuSource.scan, platformId: 'aa11');

/// The better reading's reference.
const VenueRef _better = VenueRef(source: MenuSource.scan, platformId: 'bb22');

final DateTime _readAt = DateTime.utc(2026, 12, 7, 12);

/// A scan at [ref] with one invented dish per name in [names].
Menu _scan(VenueRef ref, List<String> names) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: _readAt,
  categories: <MenuCategory>[
    MenuCategory(
      id: 'scanned',
      name: 'Scanned',
      dishes: <Dish>[
        for (final (i, name) in names.indexed)
          Dish(
            id: 's$i',
            name: name,
            // Hebrew, so the scan is in a language an engine answers (D40).
            description: 'מנה מהתפריט',
            price: 0,
            options: const <DishOption>[],
          ),
      ],
    ),
  ],
);

MenuAnalysed _green(Menu menu) => MenuAnalysed(
  dishes: <AnalysedDish>[
    for (final dish in menu.allDishes)
      AnalysedDish(
        dishId: dish.id,
        name: dish.name,
        verdict: DishVerdict.orderAsIs,
        why: 'why',
      ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '0.4'),
  analysedAt: _readAt,
);

final Menu _firstMenu = _scan(_first, <String>['Stek grild']);
final Menu _betterMenu = _scan(_better, <String>['Grilled steak', 'Eggs']);

/// A client answering from [script] in turn, the last answer repeating.
final class _ScriptedClient implements ScanImprovementClient {
  new(this.script);

  final List<ScanImprovementStatus> script;
  int asked = 0;

  @override
  Future<ScanImprovementStatus> check(String id) async {
    asked++;
    return script[asked <= script.length ? asked - 1 : script.length - 1];
  }
}

const ScanImprovementStatus _running = ScanImprovementPending(
  running: true,
  pagesDone: 0,
  pagesTotal: 1,
);

/// Everything the screen is pumped over.
final class _Rig {
  /// [fetched] is what opening [_first] answers: by default the first
  /// reading, analysed, with no dishes job.
  new(
    List<ScanImprovementStatus> script, {
    bool withJob = true,
    MenuFetched? fetched,
  }) : client = _ScriptedClient(script) {
    repository.stub(
      _first,
      fetched ?? MenuFetched(menu: _firstMenu, analysis: _green(_firstMenu)),
    );
    if (withJob) {
      registry.putImprovement(
        _first,
        PendingImprovement(id: 'job-1', since: _readAt),
      );
    }
  }

  final _ScriptedClient client;
  final FakeMenuRepository repository = FakeMenuRepository();
  final FakeSettingsStore settings = FakeSettingsStore();
  final FakeVisitHistoryStore history = FakeVisitHistoryStore(
    FakeClock(_readAt),
  );
  final ScannedPagesRegistry registry = ScannedPagesRegistry();

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    bool reducedMotion = false,
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reducedMotion),
          child: child!,
        ),
        home: MultiProvider(
          providers: [
            ChangeNotifierProvider<MenuController>(
              create: (_) => MenuController(
                repository,
                FakeMenuClassifier(),
                settings,
                FakeNotesStore(),
                history,
              ),
            ),
            ChangeNotifierProvider<ScanImprovementWatcher>(
              create: (_) => ScanImprovementWatcher(
                client: client,
                clock: FakeClock(_readAt),
                settingsStore: settings,
                scannedPages: registry,
              ),
            ),
          ],
          child: MenuScreen(
            ref: _first,
            screenBrightness: FakeScreenBrightness(),
            connectivity: FakeConnectivity(),
            externalLinkOpener: FakeExternalLinkOpener(),
            menuSharer: FakeMenuSharer(),
            scannedPages: registry,
          ),
        ),
      ),
    );
    // The open runs after the first frame; a few frames let it land.
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
  }
}

/// The quiet line's strip.
Finder _line(String text) => find.widgetWithText(KetoLoaderStrip, text);

/// [name] on a dish card: a one-dish scan's header is named by that dish
/// too (issue #609).
Finder _inCard(String name) =>
    find.descendant(of: find.byType(DishCard), matching: find.text(name));

void main() {
  group('MenuScreen while a better reading is made (issue #568)', () {
    testWidgets('no job: no line, nothing asked, as before', (tester) async {
      // Arrange
      final rig = _Rig(<ScanImprovementStatus>[_running], withJob: false);

      // Act
      await rig.pump(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));

      // Assert
      expect(_inCard('Stek grild'), findsOneWidget);
      expect(_line(_en.scanImprovingLine), findsNothing);
      expect(rig.client.asked, 0);
    });

    testWidgets('the first reading shows at once, under one quiet line, and '
        'is replaced when the better one is done', (tester) async {
      // Arrange
      final rig = _Rig(<ScanImprovementStatus>[
        _running,
        ScanImprovementImproved(
          menu: _betterMenu,
          analysis: _green(_betterMenu),
        ),
      ]);
      final semantics = tester.ensureSemantics();

      // Act
      await rig.pump(tester);

      // Assert: the first dishes and the line, read as one status.
      expect(_inCard('Stek grild'), findsOneWidget);
      expect(_line(_en.scanImprovingLine), findsOneWidget);
      expect(find.text(_en.loadingTalkCarbs), findsNothing);
      expect(find.bySemanticsLabel(_en.scanImprovingLine), findsOneWidget);
      expect(find.text(_en.scanImprovedNotice), findsNothing);

      // Act: one check still running, then the better reading.
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(_line(_en.scanImprovingLine), findsOneWidget);
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      await tester.pumpAndSettle();

      // Assert
      expect(rig.client.asked, 2);
      expect(find.text('Stek grild'), findsNothing);
      expect(find.text('Grilled steak'), findsOneWidget);
      expect(find.text('Eggs'), findsOneWidget);
      expect(_line(_en.scanImprovingLine), findsNothing);
      // Said where the line was (#578), not as a notice of its own.
      expect(_line(_en.scanImprovedNotice), findsOneWidget);
      expect(find.byType(AppNotice), findsNothing);
      expect((await rig.history.entries()).single.ref, _better);
      semantics.dispose();
    });

    testWidgets('the first reading kept: the line goes, nothing else', (
      tester,
    ) async {
      // Arrange
      final rig = _Rig(<ScanImprovementStatus>[
        const ScanImprovementKeptFirst(),
      ]);

      // Act
      await rig.pump(tester);
      expect(_line(_en.scanImprovingLine), findsOneWidget);
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();

      // Assert
      expect(_line(_en.scanImprovingLine), findsNothing);
      expect(_inCard('Stek grild'), findsOneWidget);
      expect(find.text(_en.scanImprovedNotice), findsNothing);
    });

    testWidgets('reduced motion: the line shows and holds still', (
      tester,
    ) async {
      // Arrange
      final rig = _Rig(<ScanImprovementStatus>[_running]);

      // Act
      await rig.pump(tester, reducedMotion: true);
      // Nothing repeats under reduced motion, so the frames settle.
      await tester.pumpAndSettle();

      // Assert
      expect(_line(_en.scanImprovingLine), findsOneWidget);
      // Closing the screen leaves no timer behind.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
      expect(rig.client.asked, 0);
    });

    testWidgets('in Hebrew', (tester) async {
      // Arrange
      final rig = _Rig(<ScanImprovementStatus>[_running]);

      // Act
      await rig.pump(tester, locale: const Locale('he'));

      // Assert
      expect(_line(_he.scanImprovingLine), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('MenuScreen while the rest of a long menu is judged (#578, D38)', () {
    // Two invented dishes: Keton judged the first in the live answer, the
    // server's limit is pretended to fall before the second.
    final menu = _scan(_first, <String>['Grilled steak plate', 'Garden bowl']);
    const keton = ModelEngine(model: 'keton', version: '0.4');
    final first = MenuAnalysed(
      dishes: const <AnalysedDish>[
        AnalysedDish(
          dishId: 's0',
          name: 'Grilled steak plate',
          verdict: DishVerdict.modifiable,
          why: 'Comes with fries',
          modification: 'Ask for a salad instead of the fries.',
          confidence: 0.8,
        ),
        AnalysedDish(
          dishId: 's1',
          name: 'Garden bowl',
          verdict: DishVerdict.orderAsIs,
          why: 'Vegetables.',
        ),
      ],
      unclassified: const <String>[],
      engine: keton,
      analysedAt: _readAt,
      schemaVersion: MenuAnalysed.currentSchemaVersion,
    );
    final judged = MenuAnalysed(
      dishes: <AnalysedDish>[
        first.dishes[0],
        const AnalysedDish(
          dishId: 's1',
          name: 'Garden bowl',
          verdict: DishVerdict.nonKeto,
          why: 'Has rice',
          confidence: 0.9,
        ),
      ],
      unclassified: const <String>[],
      engine: keton,
      analysedAt: _readAt,
      schemaVersion: MenuAnalysed.currentSchemaVersion,
    );
    final fetched = MenuFetched(
      menu: menu,
      analysis: first,
      dishesJob: 'job-d',
    );

    /// The card of the dish named [name].
    Finder card(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(DishCard));

    /// Where the first dish card starts, and how tall the line is.
    (double, double) layout(WidgetTester tester) => (
      tester.getTopLeft(card('Grilled steak plate')).dy,
      tester.getSize(find.byType(KetoLoaderStrip)).height,
    );

    testWidgets('the rules verdicts are marked until Keton judges them, the '
        'first verdicts stay, and nothing moves at the swap', (tester) async {
      // Arrange
      final rig = _Rig(
        <ScanImprovementStatus>[
          _running,
          ScanImprovementImproved(menu: menu, analysis: judged),
        ],
        withJob: false,
        fetched: fetched,
      );

      // Act
      await rig.pump(tester);

      // Assert: the line, counting the one dish still checked, and the
      // mark on the rules' verdict only.
      expect(_line(_en.menuImprovingCount(1)), findsOneWidget);
      expect(
        find.descendant(
          of: card('Garden bowl'),
          matching: find.byType(ProvisionalBadge),
        ),
        findsOneWidget,
      );
      expect(find.byType(ProvisionalBadge), findsOneWidget);
      final before = layout(tester);

      // Act: one check still running, then every dish judged.
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(find.byType(ProvisionalBadge), findsOneWidget);
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      await tester.pumpAndSettle();

      // Assert: Keton's verdict in place, the first one kept, no mark, the
      // line saying so where it was, at the same height.
      expect(rig.client.asked, 2);
      expect(find.byType(ProvisionalBadge), findsNothing);
      expect(_line(_en.menuImprovingCount(1)), findsNothing);
      expect(_line(_en.menuImprovedNotice), findsOneWidget);
      expect(
        tester
            .widget<StatusBadge>(
              find.descendant(
                of: card('Garden bowl'),
                matching: find.byType(StatusBadge),
              ),
            )
            .verdict,
        DishVerdict.nonKeto,
      );
      expect(
        tester
            .widget<StatusBadge>(
              find.descendant(
                of: card('Grilled steak plate'),
                matching: find.byType(StatusBadge),
              ),
            )
            .verdict,
        DishVerdict.modifiable,
      );
      expect(layout(tester), before);
    });

    testWidgets('a job that ends without an answer says so in the same '
        'place, and the marks go', (tester) async {
      // Arrange
      final rig = _Rig(
        <ScanImprovementStatus>[const ScanImprovementJobFailed()],
        withJob: false,
        fetched: fetched,
      );
      await rig.pump(tester);
      final before = layout(tester);

      // Act
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();

      // Assert
      expect(_line(_en.menuImproveStoppedNotice), findsOneWidget);
      expect(find.byType(ProvisionalBadge), findsNothing);
      expect(
        tester
            .widget<StatusBadge>(
              find.descendant(
                of: card('Garden bowl'),
                matching: find.byType(StatusBadge),
              ),
            )
            .verdict,
        DishVerdict.orderAsIs,
      );
      expect(layout(tester), before);
    });

    testWidgets('a 140-dish menu: the tiles and the score count the first '
        '100 until Keton judges the rest, the line says 40 are still '
        'checked, then all 140 count (issue #605)', (tester) async {
      // Arrange: Keton judged the first 100 in turn (34 green, 33 yellow,
      // 33 red); the rules gave the 40 past the limit a quick red each,
      // and Keton's answer makes them green.
      final long = _scan(_first, <String>[
        for (var i = 0; i < 140; i++) 'מנה $i',
      ]);
      const turns = <DishVerdict>[
        DishVerdict.orderAsIs,
        DishVerdict.modifiable,
        DishVerdict.nonKeto,
      ];
      AnalysedDish verdictOf(Dish dish, DishVerdict verdict, double? sure) =>
          AnalysedDish(
            dishId: dish.id,
            name: dish.name,
            verdict: verdict,
            why: 'why',
            modification: verdict == DishVerdict.modifiable ? 'swap' : null,
            confidence: sure,
          );
      MenuAnalysed analysed(List<AnalysedDish> dishes) => MenuAnalysed(
        dishes: dishes,
        unclassified: const <String>[],
        engine: keton,
        analysedAt: _readAt,
        schemaVersion: MenuAnalysed.currentSchemaVersion,
      );
      final quick = analysed(<AnalysedDish>[
        for (final (i, dish) in long.allDishes.indexed)
          if (i < 100)
            verdictOf(dish, turns[i % 3], 0.8)
          else
            verdictOf(dish, DishVerdict.nonKeto, null),
      ]);
      final all = analysed(<AnalysedDish>[
        for (final (i, dish) in long.allDishes.indexed)
          if (i < 100)
            quick.dishes[i]
          else
            verdictOf(dish, DishVerdict.orderAsIs, 0.9),
      ]);
      final rig = _Rig(
        <ScanImprovementStatus>[
          _running,
          ScanImprovementImproved(menu: long, analysis: all),
        ],
        withJob: false,
        fetched: MenuFetched(menu: long, analysis: quick, dishesJob: 'job-605'),
      );
      (int, int, int) tiles() {
        final shown = tester.widget<VerdictCounterTiles>(
          find.byType(VerdictCounterTiles),
        );
        return (shown.greenCount, shown.yellowCount, shown.redCount);
      }

      double? score() =>
          tester.widget<KetoScoreBadge>(find.byType(KetoScoreBadge)).score;

      // Act
      await rig.pump(tester);

      // Assert: the first 100 only, and the line saying why.
      expect(tiles(), (34, 33, 33));
      expect(
        score(),
        const VerdictCounts(
          green: 34,
          yellow: 33,
          hiddenCarbYellow: 0,
          red: 33,
        ).score,
      );
      expect(_line(_en.menuImprovingCount(40)), findsOneWidget);

      // Act: one check still running.
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();

      // Assert: nothing counted yet.
      expect(tiles(), (34, 33, 33));

      // Act: every dish judged.
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      await tester.pumpAndSettle();

      // Assert: all 140 in the tiles and the score.
      expect(tiles(), (74, 33, 33));
      expect(score(), VerdictCounts.of(long, all).score);
      expect(_line(_en.menuImprovedNotice), findsOneWidget);
      expect(find.byType(ProvisionalBadge), findsNothing);
    });

    testWidgets('a job that ends without an answer counts the quick '
        'verdicts again (issue #605)', (tester) async {
      // Arrange
      final rig = _Rig(
        <ScanImprovementStatus>[const ScanImprovementJobFailed()],
        withJob: false,
        fetched: fetched,
      );
      await rig.pump(tester);
      VerdictCounterTiles tiles() =>
          tester.widget<VerdictCounterTiles>(find.byType(VerdictCounterTiles));
      expect((tiles().greenCount, tiles().yellowCount), (0, 1));

      // Act
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();

      // Assert: the rules' green counts now that nothing is checked.
      expect((tiles().greenCount, tiles().yellowCount), (1, 1));
    });

    testWidgets('in Hebrew, the mark reads as such', (tester) async {
      // Arrange
      final rig = _Rig(
        <ScanImprovementStatus>[_running],
        withJob: false,
        fetched: fetched,
      );

      // Act
      await rig.pump(tester, locale: const Locale('he'));

      // Assert
      expect(_line(_he.menuImprovingCount(1)), findsOneWidget);
      expect(find.text(_he.provisionalBadge.toUpperCase()), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
