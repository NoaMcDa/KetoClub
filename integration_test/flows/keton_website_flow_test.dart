// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D19, D25;
// issue #547): a phone built with a KetoClub backend opens a restaurant
// website link pasted on Explore, and its menu arrives from the backend's
// `POST /v1/website-menu` already placed by Keton, the trained dish
// classifier, in one request: the server read the site, so the device
// neither fetches the site nor classifies the menu again. Keton gives no
// net-carb estimate, so no dish shows a carb chip, and nothing reaches
// Google.
//
// Everything from the HTTP client up is real and wired through `di.dart`'s
// own selectors by `wireBackendBuild`; only the network is scripted, by
// `FlowBackendNetwork`, which stamps Keton's engine on its analysis.

import 'dart:convert';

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

/// The restaurant homepage the user pastes.
const String _homepage = 'https://cafe-noir.example/';

/// The normalised URL the resolver stores, which the backend is asked for.
const String _site = 'https://cafe-noir.example';

/// Keton's engine, as the server stamps it.
const ModelEngine _keton = FlowBackendNetwork.ketonEngine;

/// A dish read from the site's JSON-LD: Keton places it green.
const Dish _salmon = Dish(
  id: 'j1',
  name: 'Grilled salmon',
  // Hebrew, so the menu is in a language an engine answers (D40).
  description: 'ברוטב חמאת לימון',
  price: 0,
  options: <DishOption>[],
);

/// A dish read from the site's JSON-LD: Keton places it red.
const Dish _penne = Dish(
  id: 'j2',
  name: 'Penne arrabbiata',
  description: 'פנה ברוטב עגבניות חריף',
  price: 0,
  options: <DishOption>[],
);

/// The site's menu as the server read it: no prices, no option groups.
final Menu _menu = Menu(
  venueRef: const VenueRef(source: MenuSource.website, platformId: _site),
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[
    MenuCategory(id: 'c1', name: 'Mains', dishes: <Dish>[_salmon, _penne]),
  ],
);

/// Keton's verdicts for [_menu]: no estimate on either dish.
List<AnalysedDish> _ketonDishes() => <AnalysedDish>[
  AnalysedDish(
    dishId: _salmon.id,
    name: _salmon.name,
    verdict: DishVerdict.orderAsIs,
    why: ketonWhyEn['G1']!,
    ruleCode: 'G1',
  ),
  AnalysedDish(
    dishId: _penne.id,
    name: _penne.name,
    verdict: DishVerdict.nonKeto,
    why: ketonNamedWhyEn['carb_body']!.replaceAll('{words}', 'penne'),
    ruleCode: 'R1',
  ),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Keton website flow (issue #547)', () {
    testWidgets(
      "a restaurant website link opens a menu shown with Keton's verdicts "
      'and the Keton engine chip, read and classified by the backend, with '
      'no carb estimate and nothing sent to Google',
      (tester) async {
        // Setup: a phone build with a backend whose website route answers
        // the site's menu with Keton's analysis; the disclosure seen and AI
        // analysis on (D16), so the backend is asked first.
        final network = FlowBackendNetwork(
          menu: _menu,
          analysedDishes: _ketonDishes(),
        );
        final fakes = FakeAppDependencies();
        await fakes.settingsStore.write(
          const AppSettings(disclosureSeen: true),
        );
        wireBackendBuild(fakes, network.client);
        await pumpApp(tester, fakes);

        // Act: paste the homepage on Explore and open it.
        await enterText(tester, _homepage);
        await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));

        // Assert: the backend was asked once, for the site's menu with its
        // analysis; it was never asked to classify, the device fetched no
        // page itself, and nothing went to Google.
        expect(network.pathsTo(flowBackendHost), <String>['/v1/website-menu']);
        final asked = network.requests.singleWhere(
          (r) => r.url.path == '/v1/website-menu',
        );
        expect((jsonDecode(asked.body) as Map)['url'], _site);
        expect(network.requests, hasLength(1));
        expect(network.strayHosts, isEmpty);
        expect(fakes.scannedClassifier.calls, isEmpty);

        // Assert: the menu is shown under the site's host, each dish with
        // the verdict the stub gave.
        expect(find.textContaining('cafe-noir.example'), findsWidgets);
        expect(find.text(_salmon.name), findsOneWidget);
        expect(find.text(_penne.name, skipOffstage: false), findsOneWidget);
        expect(find.byType(StatusBadge, skipOffstage: false), findsNWidgets(2));
        expect(
          tester.widget<StatusBadge>(verdictBadgeOf(_salmon.name)).verdict,
          DishVerdict.orderAsIs,
        );
        expect(
          find.descendant(
            of: verdictBadgeOf(_salmon.name),
            matching: find.text(
              _en.verdictOrderAsIs.toUpperCase(),
              skipOffstage: false,
            ),
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<StatusBadge>(verdictBadgeOf(_penne.name)).verdict,
          DishVerdict.nonKeto,
        );
        expect(
          find.descendant(
            of: verdictBadgeOf(_penne.name),
            matching: find.text(
              _en.verdictNonKeto.toUpperCase(),
              skipOffstage: false,
            ),
          ),
          findsOneWidget,
        );

        // Assert: the engine chip reads Keton with its version, as
        // `EngineChip` renders a model engine, and no AI or Rules label.
        expectModelEngineChip(_en, _keton);

        // Assert: Keton gives no estimate, so no carb chip is shown.
        expect(find.byType(NetCarbsChip, skipOffstage: false), findsNothing);

        // Assert: the analysis came with the fetch, so nothing is uploaded
        // to the shared menu store (D24, D25).
        expect(fakes.menuStoreClient.uploads, isEmpty);
      },
    );
  });
}
