// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D25; issue
// #331, D39): a phone built with a KetoClub backend reads Wolt's list and
// menus itself, and asks the backend only to classify. A Discovery card
// opens a menu read straight from Wolt, classified once by the server's
// classify route, and uploaded to nothing: a Wolt menu never goes to the
// shared menu store (D39). The Recent tab then lists the visit. The server
// answers with Keton (issues #527, #528; D32), which the app shows as
// Keton's, and no request goes anywhere but the backend and Wolt. On first
// launch the consent banner says what this build sends, and "Turn off"
// keeps every menu and its analysis off the backend (issue #530).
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
import 'package:ketoclub/services/storage/settings_store.dart';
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

/// A phone build with a backend over [network], located, with the
/// disclosure already seen and AI analysis on (the D16 default).
Future<FakeAppDependencies> _setUp(
  WidgetTester tester,
  FlowBackendNetwork network,
) async {
  final fakes = FakeAppDependencies();
  await fakes.settingsStore.write(const AppSettings(disclosureSeen: true));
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
      'on first launch the banner shows the with-a-backend text, and after '
      'Turn off no menu or classify request reaches the backend '
      '(issues #530, D32)',
      (tester) async {
        // Setup: a fresh install of a phone build with a backend, so the
        // first-launch disclosure is still to be seen.
        final network = FlowBackendNetwork(
          menu: _menu,
          venues: const <Venue>[_venue],
        );
        final fakes = FakeAppDependencies();
        fakes.locationService.result = const LocationFound(
          latitude: 32.0809,
          longitude: 34.7806,
          accuracyMetres: 20,
        );
        wireBackendBuild(fakes, network.client);
        await pumpApp(tester, fakes);

        // Assert: the banner says what a build with a backend sends, not
        // the on-device text.
        expect(find.text(_en.consentDisclosureShort), findsOneWidget);
        expect(find.text(_en.consentDisclosureShortOnDevice), findsNothing);

        // Act: turn AI analysis off from the banner.
        await tapAndSettle(tester, find.text(_en.consentDisclosureTurnOff));

        // Assert: the banner is gone and consent is stored off.
        expect(find.text(_en.consentDisclosureShort), findsNothing);
        final stored = await fakes.settingsStore.read();
        expect(stored.estimationConsentGiven, isFalse);
        expect(stored.disclosureSeen, isTrue);

        // Act: locate, then open the card.
        await _locate(tester);
        await tapAndSettle(tester, _card);

        // Assert: the menu opened, classified on the device by the rules,
        // which say consent was withheld; the backend was never asked at
        // all, and nothing else was asked.
        expect(find.text(_dishName), findsOneWidget);
        expect(find.byType(StatusBadge), findsOneWidget);
        expect(find.text(_en.analysisConsentWithheld), findsOneWidget);
        expect(network.pathsTo(flowBackendHost), isEmpty);
        expect(network.strayHosts, isEmpty);
        expect(fakes.menuStoreClient.uploads, isEmpty);
      },
    );
  });
}
