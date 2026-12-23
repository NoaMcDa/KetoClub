// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D25; issue
// #331, D39, D61): a phone built with a KetoClub backend reads a pasted
// menu itself and asks the backend only to classify it. The menu is
// classified once by the server's classify route, and the Recent tab then
// lists the visit. The server answers with Keton (issues #527, #528; D32),
// which the app shows as Keton's, and no request goes anywhere but the
// backend. A fresh install asks nothing first: using the app accepts the
// terms, so its first menu goes to the backend, and turning analysis off in
// Settings keeps every later menu and its analysis off the backend (issues
// #530, #604; D42).
//
// These cases opened a Wolt menu from an Explore card until D61, which
// removed both the card and the device's reading of Wolt; a pasted menu is
// the one that still reaches the classify route.
//
// Everything from the HTTP client up is real and wired through `di.dart`'s
// own selectors by `wireBackendBuild`; only the network is scripted, by
// `FlowBackendNetwork`, which records every request so the flow can say
// where each one went.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/rules_reason_banner.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The one dish on the pasted menu, in Hebrew, a language an engine
/// answers (D40), with its price.
const String _pasted = 'עיקריות:\nסלמון על הגריל 89 ₪';

/// The dish's name as `TextMenuSource` reads it: the line without its
/// price.
const String _dishName = 'סלמון על הגריל';

/// The menu [FlowBackendNetwork] requires for its website route, which
/// this journey never asks.
final Menu _unusedSiteMenu = Menu(
  venueRef: const VenueRef(
    source: MenuSource.website,
    platformId: 'https://unused.example',
  ),
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[],
);

/// A fresh phone build with a backend over [network], with analysis on
/// (the D16 default, D42).
Future<FakeAppDependencies> _setUp(
  WidgetTester tester,
  FlowBackendNetwork network,
) async {
  final fakes = FakeAppDependencies();
  wireBackendBuild(fakes, network.client);
  await pumpApp(tester, fakes);
  return fakes;
}

/// Pastes [_pasted] on the Scan tab and analyses it.
Future<void> _paste(WidgetTester tester) async {
  await tapAndSettle(tester, navDestination(_en.navScan));
  await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
  await enterText(tester, _pasted);
  await tapAndSettle(
    tester,
    find.widgetWithText(FilledButton, _en.scanAnalyse),
  );
}

/// The Recent entry of the pasted menu, by its dish count.
Finder get _recentEntry => find.text(_en.savedEntryDishCount(1));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Backend classify flow (D25)', () {
    testWidgets(
      'a pasted menu is read on the device and classified once by the '
      'backend with Keton: the Keton chip, no rules banner, and Recent '
      'lists the visit (issues #331, #527, D39, D61)',
      (tester) async {
        // Setup
        final network = FlowBackendNetwork(menu: _unusedSiteMenu);
        await _setUp(tester, network);

        // Act
        await _paste(tester);

        // Assert: the backend was asked once, to classify the menu the
        // device read from the text.
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(network.strayHosts, isEmpty);

        // Assert: the dish carries a verdict, and the chip names Keton and
        // its version from the stamp, with no rules banner.
        expect(find.text(_dishName), findsWidgets);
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

        // Act: back to the Scan tab, then to Recent.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapAndSettle(tester, navDestination(_en.navSaved));

        // Assert: the visit is listed with its dish count and the score
        // the server's analysis earned.
        expect(_recentEntry, findsOneWidget);
        expect(find.byType(KetoScoreBadge), findsOneWidget);
      },
    );

    testWidgets(
      'a fresh install shows no banner and sends its first menu for '
      'analysis unasked; after analysis is turned off in Settings, the '
      'menu opened again reaches no backend route (issues #530, #604, #641)',
      (tester) async {
        // Setup: a fresh install of a phone build with a backend.
        final network = FlowBackendNetwork(menu: _unusedSiteMenu);
        final fakes = await _setUp(tester, network);
        await openExplore(tester);

        // Assert: Explore asks nothing about analysis.
        expect(find.byType(AppNotice), findsNothing);
        expect(find.text(_en.settingsConsentTitle), findsNothing);

        // Act
        await _paste(tester);

        // Assert: the menu went to the backend's classify route once,
        // with no prompt on the way.
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(find.text('Keton'), findsOneWidget);

        // Act: back, then untick analysis in Settings.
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

        // Act: open the same menu again from Recent.
        await tapAndSettle(tester, navDestination(_en.navSaved));
        await tapAndSettle(tester, _recentEntry);

        // Assert: the Keton analysis already stored on the device is shown
        // again, since showing it sends nothing (#641); the backend was
        // asked nothing more.
        expect(find.text(_dishName), findsWidgets);
        expect(find.byType(StatusBadge), findsOneWidget);
        expect(find.text('Keton'), findsOneWidget);
        expect(find.text(_en.analysisConsentWithheld), findsNothing);
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(network.strayHosts, isEmpty);
      },
    );
  });
}
