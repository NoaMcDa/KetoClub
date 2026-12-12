// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D25; issue
// #331, D39): a phone built with a KetoClub backend reads Wolt's list and
// menus itself, and asks the backend only to classify. A Discovery card
// opens a menu read straight from Wolt, classified once by the server's
// classify route, and uploaded to nothing: a Wolt menu never goes to the
// shared menu store (D39). The Recent tab then lists the visit. The server
// answers with Keton (issues #527, #528; D32), which the app shows as
// Keton's, and no request goes anywhere but the backend and Wolt. A fresh
// install asks nothing first: using the app accepts the terms, so its
// first menu goes to the backend, and turning analysis off in Settings
// keeps every later menu and its analysis off the backend (issues #530,
// #604; D42).
//
// Everything from the HTTP client up is real and wired through `di.dart`'s
// own selectors by `wireBackendBuild`; only the network is scripted, by
// `FlowBackendNetwork`, which records every request so the flow can say
// where each one went.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/rules_reason_banner.dart';
import 'package:ketoclub/widgets/status_badge.dart';
import 'package:ketoclub/widgets/venue_card.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The one venue Wolt's nearby page lists.
const Venue _venue = Venue(
  ref: VenueRef(source: MenuSource.wolt, platformId: 'ember-vine'),
  name: 'Ember & Vine',
  city: 'Tel Aviv',
);

/// The one dish on the venue's menu.
const String _dishName = 'Grilled Salmon';

/// The venue's menu, fetched at the flow clock's time so the cache counts
/// it fresh; like every Wolt menu it names no venue.
final Menu _menu = Menu(
  venueRef: _venue.ref,
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'item-1',
          name: _dishName,
          // Hebrew, so the menu is in a language an engine answers (D40).
          description: 'ברוטב חמאת לימון',
          price: 89,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// A fresh phone build with a backend over [network], located, with
/// analysis on (the D16 default, D42).
Future<FakeAppDependencies> _setUp(
  WidgetTester tester,
  FlowBackendNetwork network,
) async {
  final fakes = FakeAppDependencies();
  fakes.locationService.result = const LocationFound(
    latitude: 32.0809,
    longitude: 34.7806,
    accuracyMetres: 20,
  );
  wireBackendBuild(fakes, network.client);
  await pumpApp(tester, fakes);
  return fakes;
}

/// The card for [_venue].
Finder get _card => find.widgetWithText(VenueCard, _venue.name);

/// Locates, so the nearby list arrives.
Future<void> _locate(WidgetTester tester) async {
  await tapAndSettle(tester, find.byTooltip(_en.discoveryUseLocation));
  await tester.ensureVisible(_card);
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Backend classify flow (D25)', () {
    testWidgets(
      'a card opens a menu read from Wolt on the device and classified '
      'once by the backend with Keton: the Keton chip, no rules banner, '
      'nothing uploaded, and Recent lists the visit (issues #331, #527, '
      'D39)',
      (tester) async {
        // Setup
        final network = FlowBackendNetwork(
          menu: _menu,
          venues: const <Venue>[_venue],
        );
        final fakes = await _setUp(tester, network);

        // Act: locate, then open the card.
        await _locate(tester);
        await tapAndSettle(tester, _card);

        // Assert: Wolt listed the venue and served its menu to the
        // device; the backend was asked once, to classify it.
        const assortment =
            '/consumer-api/consumer-assortment/v1/venues/slug/ember-vine/'
            'assortment';
        expect(network.pathsTo(flowWoltHost), <String>[
          '/v1/pages/restaurants',
          assortment,
        ]);
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(network.strayHosts, isEmpty);

        // Assert: the dish carries a verdict, and the chip names Keton and
        // its version from the stamp, with no rules banner.
        expect(find.text(_dishName), findsOneWidget);
        expect(find.byType(StatusBadge), findsOneWidget);
        expect(find.text('Keton'), findsOneWidget);
        expect(find.text(' 0.4'), findsOneWidget);
        expect(find.text(_en.engineChipRules), findsNothing);
        // The banner renders nothing for a model result.
        expect(
          find.descendant(
            of: find.byType(RulesReasonBanner),
            matching: find.byType(Text),
          ),
          findsNothing,
        );

        // Assert: a Wolt menu is never uploaded to the shared store (D39).
        await tester.pumpAndSettle();
        expect(fakes.menuStoreClient.uploads, isEmpty);

        // Act: back to Explore, then to Recent.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapAndSettle(tester, navDestination(_en.navSaved));

        // Assert: the visit is listed under the card's name, with its
        // dish count and the score the server's analysis earned.
        expect(find.text(_venue.name), findsOneWidget);
        expect(find.text(_en.savedEntryDishCount(1)), findsOneWidget);
        expect(find.byType(KetoScoreBadge), findsOneWidget);
      },
    );

    testWidgets(
      'a fresh install shows no banner and sends its first menu for '
      'analysis unasked; after analysis is turned off in Settings, the '
      'menu opened again reaches no backend route (issues #530, #604, #641)',
      (tester) async {
        // Setup: a fresh install of a phone build with a backend.
        final network = FlowBackendNetwork(
          menu: _menu,
          venues: const <Venue>[_venue],
        );
        final fakes = await _setUp(tester, network);

        // Assert: Explore asks nothing about analysis.
        expect(find.byType(AppNotice), findsNothing);
        expect(find.text(_en.settingsConsentTitle), findsNothing);

        // Act: locate, then open the card.
        await _locate(tester);
        await tapAndSettle(tester, _card);

        // Assert: the menu went to the backend's classify route once,
        // with no prompt on the way.
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(find.text('Keton'), findsOneWidget);

        // Act: back to Explore, then untick analysis in Settings.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapAndSettle(tester, navDestination(_en.navSettings));
        final accept = find.text(_en.settingsConsentAccept);
        await tester.ensureVisible(accept);
        await tapAndSettle(tester, accept);

        // Assert: stored off, and the switch says what it did.
        final stored = await fakes.settingsStore.read();
        expect(stored.estimationConsentGiven, isFalse);
        expect(find.text(_en.consentTurnedOff), findsOneWidget);

        // Act: back to Explore and open the same card again.
        await tapAndSettle(tester, navDestination(_en.navExplore));
        await tester.ensureVisible(_card);
        await tester.pumpAndSettle();
        await tapAndSettle(tester, _card);

        // Assert: the Keton analysis already stored on the device is shown
        // again, since showing it sends nothing (#641); the backend was
        // asked nothing more and nothing was uploaded.
        expect(find.text(_dishName), findsOneWidget);
        expect(find.byType(StatusBadge), findsOneWidget);
        expect(find.text('Keton'), findsOneWidget);
        expect(find.text(_en.analysisConsentWithheld), findsNothing);
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(network.strayHosts, isEmpty);
        expect(fakes.menuStoreClient.uploads, isEmpty);
      },
    );
  });
}
