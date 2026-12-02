// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D18, D25;
// issue #546): a phone built with a KetoClub backend turns a menu pasted
// into the Scan tab into a menu Keton, the trained dish classifier,
// placed. The text is parsed on the device (`TextMenuSource`), kept in the
// cache, and the menu screen sends it to the backend's `POST /v1/classify`,
// which answers with Keton's verdicts and engine stamp. Keton gives no
// net-carb estimate, so no dish shows a carb chip, and nothing reaches
// Google.
//
// Everything from the HTTP client up is real and wired through `di.dart`'s
// own selectors by `wireBackendBuild`; only the network is scripted, by
// `FlowBackendNetwork`, which stamps Keton's engine on its analysis.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/widgets/net_carbs_chip.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The pasted menu: two dishes under one heading, each with a price.
const String _pasted =
    'Mains:\n'
    'Grilled Salmon 89 ₪\n'
    'Beef Burger in a bun 72 ₪';

/// The first dish's name as `TextMenuSource` reads it: the line without
/// its price.
const String _salmonName = 'Grilled Salmon';

/// The second dish's name as `TextMenuSource` reads it.
const String _burgerName = 'Beef Burger in a bun';

/// Keton's engine, as the server stamps it.
const ModelEngine _keton = FlowBackendNetwork.ketonEngine;

/// Keton's verdicts for the pasted dishes, keyed by the ids
/// `TextMenuSource` gives them (`p1`, `p2`): the salmon green, the burger
/// yellow with its waiter script. No estimate on either.
List<AnalysedDish> _ketonDishes() => <AnalysedDish>[
  AnalysedDish(
    dishId: 'p1',
    name: _salmonName,
    verdict: DishVerdict.orderAsIs,
    why: ketonWhyEn['G1']!,
    ruleCode: 'G1',
  ),
  AnalysedDish(
    dishId: 'p2',
    name: _burgerName,
    verdict: DishVerdict.modifiable,
    why: ketonWhyEn['Y2']!,
    modification: ketonWaiterLinesEn['in_bread'],
    ruleCode: 'Y2',
  ),
];

/// The Wolt menu [FlowBackendNetwork] requires; this journey never reads
/// it, since a pasted menu reaches the backend only through classify.
final Menu _unusedWoltMenu = Menu(
  venueRef: const VenueRef(source: MenuSource.wolt, platformId: 'unused'),
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[],
);

/// The Analyse button on the Scan tab.
Finder get _analyse => find.widgetWithText(FilledButton, _en.scanAnalyse);

/// Gives the surface a phone-tall viewport, so the lazy dish list builds
/// both cards (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Keton scan paste flow (issue #546)', () {
    testWidgets(
      "a menu pasted into the Scan tab is shown with Keton's verdicts and "
      'the Keton engine chip, classified by the backend, with no carb '
      'estimate and nothing sent to Google',
      (tester) async {
        // Setup: a phone build with a backend whose classify route answers
        // with Keton; the disclosure seen and AI analysis on (D16).
        _useTallSurface(tester);
        final network = FlowBackendNetwork(
          menu: _unusedWoltMenu,
          engine: FlowBackendNetwork.ketonEngine,
          analysedDishes: _ketonDishes(),
        );
        final fakes = FakeAppDependencies();
        await fakes.settingsStore.write(
          const AppSettings(disclosureSeen: true),
        );
        wireBackendBuild(fakes, network.client);
        await pumpApp(tester, fakes);

        // Act: open the Scan tab, choose Paste text, paste, and analyse.
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
        await enterText(tester, _pasted);
        await tapAndSettle(tester, _analyse);

        // Assert: the device parsed the text and the backend classified it
        // once, through classify; nothing else was asked, nothing went to
        // Google.
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(network.pathsTo(flowGeminiHost), isEmpty);
        final posted = jsonDecode(network.requests.single.body) as Map;
        final postedMenu = Menu.tryFrom(
          (posted['menu']! as Map).cast<String, Object?>(),
        )!;
        expect(postedMenu.venueRef.source, MenuSource.scan);
        expect(
          [for (final dish in postedMenu.allDishes) dish.id],
          <String>['p1', 'p2'],
        );

        // Assert: both dishes carry the verdicts the stub gave.
        expect(find.text(_salmonName), findsOneWidget);
        expect(find.text(_burgerName), findsOneWidget);
        expect(find.byType(StatusBadge), findsNWidgets(2));
        expect(
          tester.widget<StatusBadge>(verdictBadgeOf(_salmonName)).verdict,
          DishVerdict.orderAsIs,
        );
        expect(
          find.descendant(
            of: verdictBadgeOf(_salmonName),
            matching: find.text(_en.verdictOrderAsIs.toUpperCase()),
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<StatusBadge>(verdictBadgeOf(_burgerName)).verdict,
          DishVerdict.modifiable,
        );
        expect(
          find.descendant(
            of: verdictBadgeOf(_burgerName),
            matching: find.text(_en.verdictModifiable.toUpperCase()),
          ),
          findsOneWidget,
        );

        // Assert: the engine chip reads Keton with its version, as
        // `EngineChip` renders a model engine, and no AI or Rules label.
        expectModelEngineChip(_en, _keton);

        // Assert: Keton gives no estimate, so no carb chip is shown.
        expect(find.byType(NetCarbsChip, skipOffstage: false), findsNothing);
      },
    );
  });
}
