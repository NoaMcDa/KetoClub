// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D38): the
// journey of a long menu whose dishes past the server's limit are judged
// in a background second pass. The menu opens at once with the verdicts
// the first answer carried, under one quiet line saying how many dishes
// are still being checked; the verdicts the rules gave the dishes past
// the limit are marked as not final (#578) and counted in no tile (#605).
// 20 s later the status route answers with every dish judged: the marked
// verdicts change in place and join the tiles, the dish Keton had already
// judged keeps its verdict, the line says the menu was updated where it
// stood, nothing on screen moves, and nothing more is asked.
//
// The repository answers the pasted venue with the menu, its first
// analysis and the job id, as the backend adapter does; the status client
// is scripted. The integration binding's timers are real, so this flow
// waits once, 20 s, for one check. The quiet line's orbit repeats while
// the job runs, so this flow pumps single frames until the line is gone,
// then settles (CLAUDE.md's D29 trap).

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/scan_improvement_client.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/status_badge.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';

import 'flow_support.dart';

/// The restaurant website the user pastes: a website menu comes back from
/// the backend with its analysis and job, a Wolt menu no longer does (D39).
const String _siteUrl = 'https://long-menu.example';

/// The [VenueRef] [_siteUrl] resolves to.
const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: _siteUrl,
);

/// The job id the first answer named.
const String _jobId = 'job-d36';

/// The reason Keton gave the first dish in the live answer.
const String _ketonReason = 'Comes with fries.';

/// The reason the first answer gave the dish past the limit.
const String _rulesReason = 'Judged by the rules for now.';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Two invented dishes; the server's limit is pretended to fall between
/// them.
final Menu _menu = Menu(
  venueRef: _ref,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12, 8),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: 'Invented grill plate',
          // Hebrew, so the menu is in a language an engine answers (D40).
          description: 'צלחת גריל',
          price: 60,
          options: <DishOption>[],
        ),
        Dish(
          id: 'd2',
          name: 'Invented garden bowl',
          description: 'קערת ירקות',
          price: 45,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// Keton's verdict on the first dish, the same in both answers.
const AnalysedDish _grill = AnalysedDish(
  dishId: 'd1',
  name: 'Invented grill plate',
  verdict: DishVerdict.modifiable,
  why: _ketonReason,
  modification: 'Ask for a salad instead of the fries.',
  confidence: 0.8,
);

/// An analysis of [_menu]: [_grill], then [bowl].
MenuAnalysed _analysis(AnalysedDish bowl) => MenuAnalysed(
  dishes: <AnalysedDish>[_grill, bowl],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '0.4'),
  analysedAt: DateTime.utc(2026, 12, 8),
  schemaVersion: MenuAnalysed.currentSchemaVersion,
);

/// The first answer: the rules' verdict on the dish past the limit, with
/// no confidence.
final MenuAnalysed _firstAnswer = _analysis(
  const AnalysedDish(
    dishId: 'd2',
    name: 'Invented garden bowl',
    verdict: DishVerdict.modifiable,
    why: _rulesReason,
    modification: 'Ask for it without the side.',
  ),
);

/// Every dish judged: Keton's verdict on the dish past the limit.
final MenuAnalysed _judged = _analysis(
  const AnalysedDish(
    dishId: 'd2',
    name: 'Invented garden bowl',
    verdict: DishVerdict.orderAsIs,
    why: 'Meat and vegetables.',
    confidence: 0.9,
  ),
);

/// A status client answering every check with every dish judged, and
/// recording the ids it was asked about.
final class _JudgedClient implements ScanImprovementClient {
  final List<String> asked = <String>[];

  @override
  Future<ScanImprovementStatus> check(String id) async {
    asked.add(id);
    return ScanImprovementImproved(menu: _menu, analysis: _judged);
  }
}

/// Gives the surface a phone-tall viewport, so a lazy `ListView` builds
/// every card (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Pumps [steps] single frames of 100 ms: the loader never settles.
Future<void> _pumpFrames(WidgetTester tester, {int steps = 10}) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The card of the dish named [name].
Finder _card(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(DishCard));

/// The verdict the card of the dish named [name] shows.
DishVerdict _verdictOn(WidgetTester tester, String name) => tester
    .widget<StatusBadge>(
      find.descendant(of: _card(name), matching: find.byType(StatusBadge)),
    )
    .verdict;

/// The green, yellow and red counts the tiles show.
(int, int, int) _tiles(WidgetTester tester) {
  final tiles = tester.widget<VerdictCounterTiles>(
    find.byType(VerdictCounterTiles),
  );
  return (tiles.greenCount, tiles.yellowCount, tiles.redCount);
}

/// Where each dish card starts, and how tall the line above them is: what
/// a layout jump would change.
List<double> _layout(WidgetTester tester) => <double>[
  tester.getTopLeft(_card('Invented grill plate')).dy,
  tester.getTopLeft(_card('Invented garden bowl')).dy,
  tester.getSize(find.byType(KetoLoaderStrip)).height,
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Menu second pass flow', () {
    testWidgets('a long menu opens at once, the rules verdicts marked; then '
        'every dish is judged and only those change, in place', (tester) async {
      // Setup: the first answer judged the dish past the limit by the
      // rules and named a job for it.
      _useTallSurface(tester);
      final client = _JudgedClient();
      final fakes = FakeAppDependencies()..scanImprovementClient = client;
      fakes.repository.stub(
        _ref,
        MenuFetched(menu: _menu, analysis: _firstAnswer, dishesJob: _jobId),
      );
      await pumpAppOnExplore(tester, fakes);

      // Act: paste the link and open the venue.
      await enterText(tester, _siteUrl);
      await tester.tap(find.byTooltip(_en.venueSearchOpenLink));
      await _pumpFrames(tester);

      // Assert: the first verdicts at once, under the quiet line; the
      // rules' verdict marked as not final and in no tile, Keton's not.
      expect(find.byType(DishCard), findsNWidgets(2));
      expect(find.text(_rulesReason), findsOneWidget);
      expect(find.text(_ketonReason), findsOneWidget);
      expect(find.text(_en.menuImprovingCount(1)), findsOneWidget);
      expect(_tiles(tester), (0, 1, 0));
      expect(find.text(_en.scanImprovingLine), findsNothing);
      expect(find.text(_en.menuImprovedNotice), findsNothing);
      expect(
        find.descendant(
          of: _card('Invented garden bowl'),
          matching: find.byType(ProvisionalBadge),
        ),
        findsOneWidget,
      );
      expect(find.byType(ProvisionalBadge), findsOneWidget);
      expect(client.asked, isEmpty);
      final before = _layout(tester);

      // Act: the first check, 20 s after the menu opened.
      await tester.pump(const Duration(seconds: 21));
      await _pumpFrames(tester);
      await tester.pumpAndSettle();

      // Assert: the marked verdict changed in place, the other kept; the
      // line says so where it stood, and nothing on screen moved.
      expect(client.asked, <String>[_jobId]);
      expect(find.text(_en.menuImprovingCount(1)), findsNothing);
      expect(_tiles(tester), (1, 1, 0));
      expect(find.text(_en.menuImprovedNotice), findsOneWidget);
      expect(find.byType(DishCard), findsNWidgets(2));
      expect(find.byType(ProvisionalBadge), findsNothing);
      expect(find.text(_rulesReason), findsNothing);
      expect(find.text(_ketonReason), findsOneWidget);
      expect(
        _verdictOn(tester, 'Invented grill plate'),
        DishVerdict.modifiable,
      );
      expect(_verdictOn(tester, 'Invented garden bowl'), DishVerdict.orderAsIs);
      expect(_layout(tester), before);

      // Assert: nothing more is asked once every dish is judged.
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(client.asked, hasLength(1));
    });
  });
}
