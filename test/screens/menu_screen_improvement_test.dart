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
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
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
  new(List<ScanImprovementStatus> script, {bool withJob = true})
    : client = _ScriptedClient(script) {
    repository.stub(
      _first,
      MenuFetched(menu: _firstMenu, analysis: _green(_firstMenu)),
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
      expect(find.text('Stek grild'), findsOneWidget);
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
      expect(find.text('Stek grild'), findsOneWidget);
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
      expect(
        find.widgetWithText(AppNotice, _en.scanImprovedNotice),
        findsOneWidget,
      );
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
      expect(find.text('Stek grild'), findsOneWidget);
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
}
