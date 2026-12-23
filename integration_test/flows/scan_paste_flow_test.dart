// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #83,
// D18): the journey of pasting a menu's text on the Scan tab and seeing it
// classified like any other venue — with no price anywhere. A paste that is
// one word is no menu, and one that is a website's address opens that
// site's menu (issue #580).

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/widgets/category_chips.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/rules_reason_banner.dart';
import 'package:ketoclub/widgets/status_badge.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The pasted menu: two dishes, each with a price the app must never show.
const String _pasted =
    'Herb butter steak 42 ₪\n'
    'Sirloin with fries 45 NIS';

/// A pasted menu whose headings carry no colon, the second one straight
/// after a priced dish (issue #576).
const String _withHeadings =
    'מנות ראשונות\n'
    'חומוס עם פיתה 32\n'
    'סלט ירוק 28\n'
    'עיקריות\n'
    'שניצל 58';

/// A restaurant's menu page, pasted on the Scan tab (issue #580), and the
/// form the website reader stores it under.
const String _siteMenu = 'https://cafe-noir.example/menu';

/// The menu Komeet's server reads at [_siteMenu] (D73).
final Menu _siteDishes = Menu(
  venueRef: const VenueRef(source: MenuSource.website, platformId: _siteMenu),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'עיקריות',
      dishes: <Dish>[
        for (final (index, name) in [
          'סלמון על הגריל',
          'סטייק אנטריקוט',
          'סלט ירוק עם גבינה',
        ].indexed)
          Dish(
            id: 'p${index + 1}',
            name: name,
            description: '',
            price: 0,
            options: const <DishOption>[],
          ),
      ],
    ),
  ],
);

/// The Analyse button on the Scan tab.
Finder get _analyse => find.widgetWithText(FilledButton, _en.scanAnalyse);

/// The verdicts the faked classifier answers with, keyed by the dish ids
/// `TextMenuSource` assigns (`p1`, `p2`).
MenuAnalysed _analysis() => MenuAnalysed(
  dishes: const [
    AnalysedDish(
      dishId: 'p1',
      name: 'Herb butter steak',
      verdict: DishVerdict.orderAsIs,
      why: 'Protein and butter, no starch.',
    ),
    AnalysedDish(
      dishId: 'p2',
      name: 'Sirloin with fries',
      verdict: DishVerdict.modifiable,
      why: 'The steak is keto-safe; the fries are not.',
      modification: 'Ask for a green salad instead of fries.',
    ),
  ],
  unclassified: const <String>[],
  engine: const RulesEngine(reason: MenuAnalysisFailureReason.notConfigured),
  analysedAt: DateTime.utc(2026),
);

/// Gives the surface a phone-tall viewport, so a lazy `ListView` builds
/// both dish cards (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Scan paste flow', () {
    testWidgets(
      'user pastes a menu, taps Analyse and sees verdicts with no price',
      (tester) async {
        // Setup: the real controller, parser and route over in-memory
        // fakes; only the classifier's answer is scripted.
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        fakes.classifier.respondWith(_analysis());
        await pumpApp(tester, fakes);

        // Act: open the Scan tab, choose Paste text, paste, and analyse.
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
        expect(tester.widget<FilledButton>(_analyse).onPressed, isNull);
        await enterText(tester, _pasted);
        await tapAndSettle(tester, _analyse);

        // Assert: the classified menu is shown, one badge per dish and
        // the rules notice only an analysis brings.
        expect(find.byType(VerdictCounterTiles), findsOneWidget);
        expect(find.byType(RulesReasonBanner), findsOneWidget);
        expect(find.byType(DishCard), findsNWidgets(2));
        expect(find.byType(StatusBadge), findsWidgets);
        expect(find.text('Herb butter steak'), findsOneWidget);
        expect(find.text('Sirloin with fries'), findsOneWidget);
        // Named by its first dishes, labelled a paste (issue #609).
        expect(
          find.text('Herb butter steak, Sirloin with fries'),
          findsOneWidget,
        );
        expect(find.textContaining('${_en.sourcePasted} · '), findsOneWidget);

        // Assert: a scan's price never renders, and never reached the
        // classifier either.
        expect(find.textContaining('₪'), findsNothing);
        expect(find.textContaining('NIS'), findsNothing);
        final asked = fakes.classifier.calls.single;
        expect(asked.venueRef.platformId, isNotEmpty);
        for (final dish in asked.allDishes) {
          expect(dish.name, isNot(contains('₪')));
          expect(dish.name, isNot(contains('NIS')));
        }
      },
    );

    testWidgets('a pasted menu with section headings shows each section as '
        'a chip, and no heading as a dish (#576)', (tester) async {
      // Setup: the all-green classifier, so every dish gets a card.
      _useTallSurface(tester);
      final fakes = FakeAppDependencies();
      await pumpApp(tester, fakes);

      // Act: paste a Hebrew menu whose second heading follows a priced
      // dish, and analyse it.
      await tapAndSettle(tester, navDestination(_en.navScan));
      await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
      await enterText(tester, _withHeadings);
      await tapAndSettle(tester, _analyse);

      // Assert: two section chips, three dishes, and neither heading on a
      // dish card or in a dish's text.
      for (final heading in <String>['מנות ראשונות', 'עיקריות']) {
        expect(
          find.descendant(
            of: find.byType(CategoryChips),
            matching: find.text(heading),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(DishCard),
            matching: find.textContaining(heading),
          ),
          findsNothing,
        );
      }
      expect(find.byType(DishCard), findsNWidgets(3));
      final asked = fakes.classifier.calls.single;
      expect(
        [for (final category in asked.categories) category.name],
        ['מנות ראשונות', 'עיקריות'],
      );
      expect(
        [for (final dish in asked.allDishes) dish.description],
        ['', '', ''],
      );
    });

    testWidgets('one pasted word is no menu: the Scan tab says so and opens '
        'nothing (#580)', (tester) async {
      // Setup
      final fakes = FakeAppDependencies();
      await pumpApp(tester, fakes);
      await tapAndSettle(tester, navDestination(_en.navScan));
      await tapAndSettle(tester, find.text(_en.scanScreenModePaste));

      // Act
      await enterText(tester, 'hello');
      await tapAndSettle(tester, _analyse);

      // Assert: still on the Scan tab, nothing classified.
      expect(find.text(_en.scanEmptyPaste), findsOneWidget);
      expect(find.byType(DishCard), findsNothing);
      expect(fakes.classifier.calls, isEmpty);
    });

    testWidgets("a pasted website address opens that site's menu, not a "
        'one-dish menu of the address (#580)', (tester) async {
      // Setup: a build whose server reads the site.
      _useTallSurface(tester);
      final fakes = FakeAppDependencies();
      wireBackendBuild(fakes, FlowBackendNetwork(menu: _siteDishes).client);
      await pumpApp(tester, fakes);
      await tapAndSettle(tester, navDestination(_en.navScan));
      await tapAndSettle(tester, find.text(_en.scanScreenModePaste));

      // Act: paste the address; the button offers the site's menu.
      await enterText(tester, _siteMenu);
      expect(find.text(_en.scanPasteLinkNotice), findsOneWidget);
      expect(_analyse, findsNothing);
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, _en.scanPasteOpenSite),
      );

      // Assert: the site's dishes, classified; the address is no dish.
      expect(find.byType(VerdictCounterTiles), findsOneWidget);
      expect(find.text('סלמון על הגריל'), findsOneWidget);
      expect(find.text('סטייק אנטריקוט'), findsOneWidget);
      expect(find.byType(DishCard), findsNWidgets(3));
      expect(find.text(_siteMenu), findsNothing);
    });

    testWidgets('the same text pasted twice opens the same saved entry', (
      tester,
    ) async {
      // Setup
      _useTallSurface(tester);
      final fakes = FakeAppDependencies();
      fakes.classifier.respondWith(_analysis());
      await pumpApp(tester, fakes);
      await tapAndSettle(tester, navDestination(_en.navScan));
      await tapAndSettle(tester, find.text(_en.scanScreenModePaste));

      // Act: paste and analyse, go back, paste and analyse once more.
      await enterText(tester, _pasted);
      await tapAndSettle(tester, _analyse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapAndSettle(tester, _analyse);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Assert: Saved holds one pasted menu, not two, titled by its first
      // dishes (issue #591).
      await tapAndSettle(tester, navDestination(_en.navSaved));
      expect(
        find.text('Herb butter steak, Sirloin with fries'),
        findsOneWidget,
      );
      expect(find.text(_en.savedEntryDishCount(2)), findsOneWidget);
      expect(find.textContaining('₪'), findsNothing);
    });
  });
}
