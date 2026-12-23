// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D19, D73;
// issues #181, #825): a restaurant's own homepage, pasted on Explore. Only
// Komeet's server reads a website: the app asks it once and shows the menu
// it answers, and never sends a request to the restaurant's site. When the
// server cannot be asked or cannot answer, the page says which it is and
// offers "Paste or scan a menu" first, in English and in Hebrew.
//
// Everything from the HTTP client up is real and wired by
// `wireBackendBuild`; only the network is scripted, by
// `FlowBackendNetwork`, which records every request.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew ones.
final AppLocalizations _he = AppLocalizationsHe();

/// The restaurant homepage the user pastes.
const String _homepage = 'https://cafe-noir.example/';

/// The host the failure pages name.
const String _host = 'cafe-noir.example';

/// The menu Komeet's server reads from the site.
final Menu _menu = Menu(
  venueRef: const VenueRef(
    source: MenuSource.website,
    platformId: 'https://cafe-noir.example',
  ),
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: 'p1',
          name: 'סלמון על הגריל',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// Opens the app over [network] with [settings], built for [backendUrl],
/// and opens [_homepage] from Explore.
Future<void> _openHomepage(
  WidgetTester tester,
  FlowBackendNetwork network, {
  AppSettings settings = const AppSettings(),
  String backendUrl = flowBackendUrl,
}) async {
  final fakes = FakeAppDependencies();
  await fakes.settingsStore.write(settings);
  wireBackendBuild(fakes, network.client, backendUrl: backendUrl);
  await pumpAppOnExplore(tester, fakes);
  await enterText(tester, _homepage);
  final l10n = settings.languageTag == 'he' ? _he : _en;
  await tapAndSettle(tester, find.byTooltip(l10n.venueSearchOpenLink));
}

/// Asserts the failure page reads [title] and [message], with "Paste or
/// scan a menu" its one filled action.
void _expectPasteFirst(AppLocalizations l10n, String title, String message) {
  expect(
    find.descendant(of: find.byType(AppBar), matching: find.text(title)),
    findsOneWidget,
  );
  expect(find.text(message), findsOneWidget);
  expect(
    find.widgetWithText(FilledButton, l10n.actionOpenScan),
    findsOneWidget,
  );
  expect(find.byType(FilledButton), findsOneWidget);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('website paste flow', () {
    testWidgets("the server reads the site in one request, and the site's "
        'menu shows under its host with no price', (tester) async {
      // Setup
      final network = FlowBackendNetwork(menu: _menu);

      // Act
      await _openHomepage(tester, network);

      // Assert
      expect(network.pathsTo(flowBackendHost), <String>['/v1/website-menu']);
      expect(network.strayHosts, isEmpty);
      expect(find.byType(VerdictCounterTiles), findsOneWidget);
      expect(find.textContaining(_host), findsWidgets);
      expect(find.text('סלמון על הגריל'), findsOneWidget);
      expect(find.textContaining('₪'), findsNothing);
    });

    for (final (l10n, locale) in [(_en, 'en'), (_he, 'he')]) {
      testWidgets('a server that cannot be reached: the page says so and '
          'offers pasting first, and the site is never asked, in $locale', (
        tester,
      ) async {
        // Setup
        final network = FlowBackendNetwork(
          menu: _menu,
          backendReachable: false,
        );

        // Act
        await _openHomepage(
          tester,
          network,
          settings: AppSettings(languageTag: locale),
        );

        // Assert
        _expectPasteFirst(
          l10n,
          l10n.fetchFailedBackendUnreachableTitle,
          l10n.fetchFailedBackendUnreachable,
        );
        expect(
          find.widgetWithText(OutlinedButton, l10n.actionRetry),
          findsOneWidget,
        );
        expect(network.strayHosts, isEmpty);
      });

      testWidgets('a build with no server: nothing is sent and the page says '
          'why, in $locale', (tester) async {
        // Setup
        final network = FlowBackendNetwork(menu: _menu);

        // Act
        await _openHomepage(
          tester,
          network,
          settings: AppSettings(languageTag: locale),
          backendUrl: '',
        );

        // Assert
        _expectPasteFirst(
          l10n,
          l10n.websiteNoServerTitle,
          l10n.websiteNoServer(_host),
        );
        expect(find.text(l10n.actionRetry), findsNothing);
        expect(network.requests, isEmpty);
      });

      testWidgets('analysis turned off: nothing is sent and the page says '
          'why, in $locale', (tester) async {
        // Setup
        final network = FlowBackendNetwork(menu: _menu);

        // Act
        await _openHomepage(
          tester,
          network,
          settings: AppSettings(
            languageTag: locale,
            estimationConsentGiven: false,
          ),
        );

        // Assert
        _expectPasteFirst(
          l10n,
          l10n.websiteNoConsentTitle,
          l10n.websiteNoConsent(_host),
        );
        expect(network.requests, isEmpty);
      });
    }
  });
}
