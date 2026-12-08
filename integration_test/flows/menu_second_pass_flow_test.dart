// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D38): the
// journey of a long menu whose dishes past the server's limit are judged
// in a background second pass. The menu opens at once with the verdicts
// the first answer carried, under one quiet line; 20 s later the status
// route answers with every dish judged, the verdicts change in place under
// a notice, and nothing more is asked.
//
// The repository answers the pasted venue with the menu, its first
// analysis and the job id, as the backend adapter does; the status client
// is scripted. The integration binding's timers are real, so this flow
// waits once, 20 s, for one check. The quiet line's orbit repeats while
// the job runs, so this flow pumps single frames until the line is gone,
// then settles (CLAUDE.md's D29 trap).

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

/// The reason the first answer gave the dishes past the limit.
const String _rulesReason = 'Judged by the rules for now.';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Two invented dishes; the server's limit is pretended to fall before
/// both.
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

/// An analysis of [_menu] giving every dish [verdict].
MenuAnalysed _analysis(DishVerdict verdict, String why) => MenuAnalysed(
  dishes: <AnalysedDish>[
    for (final dish in _menu.allDishes)
      AnalysedDish(
        dishId: dish.id,
        name: dish.name,
        verdict: verdict,
        why: why,
        modification: verdict == DishVerdict.modifiable
            ? 'Ask for it without the side.'
            : null,
      ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '0.4'),
  analysedAt: DateTime.utc(2026, 12, 8),
  schemaVersion: MenuAnalysed.currentSchemaVersion,
);

/// A status client answering every check with every dish judged, and
/// recording the ids it was asked about.
final class _JudgedClient implements ScanImprovementClient {
  final List<String> asked = <String>[];

  @override
  Future<ScanImprovementStatus> check(String id) async {
    asked.add(id);
    return ScanImprovementImproved(
      menu: _menu,
      analysis: _analysis(DishVerdict.orderAsIs, 'Meat and vegetables.'),
    );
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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Menu second pass flow', () {
    testWidgets('a long menu opens at once, then every dish is judged and '
        'the verdicts change in place', (tester) async {
      // Setup: the first answer judged the dishes by the rules and named
      // a job for the rest.
      _useTallSurface(tester);
      final client = _JudgedClient();
      final fakes = FakeAppDependencies()..scanImprovementClient = client;
      fakes.repository.stub(
        _ref,
        MenuFetched(
          menu: _menu,
          analysis: _analysis(DishVerdict.modifiable, _rulesReason),
          dishesJob: _jobId,
        ),
      );
      await pumpApp(tester, fakes);

      // Act: paste the link and open the venue.
      await enterText(tester, _siteUrl);
      await tester.tap(find.byTooltip(_en.venueSearchOpenLink));
      await _pumpFrames(tester);

      // Assert: the first verdicts at once, under the quiet line.
      expect(find.byType(DishCard), findsNWidgets(2));
      expect(find.text(_rulesReason), findsNWidgets(2));
      expect(find.text(_en.menuImprovingLine), findsOneWidget);
      expect(find.text(_en.scanImprovingLine), findsNothing);
      expect(find.text(_en.menuImprovedNotice), findsNothing);
      expect(client.asked, isEmpty);

      // Act: the first check, 20 s after the menu opened.
      await tester.pump(const Duration(seconds: 21));
      await _pumpFrames(tester);
      await tester.pumpAndSettle();

      // Assert: the verdicts changed in place, the line went, one notice.
      expect(client.asked, <String>[_jobId]);
      expect(find.text(_en.menuImprovingLine), findsNothing);
      expect(find.text(_en.menuImprovedNotice), findsOneWidget);
      expect(find.byType(DishCard), findsNWidgets(2));
      expect(find.text(_rulesReason), findsNothing);
      expect(find.text('Invented grill plate'), findsOneWidget);

      // Assert: nothing more is asked once every dish is judged.
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(client.asked, hasLength(1));
    });
  });
}
