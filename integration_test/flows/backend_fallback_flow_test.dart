// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §6.2, §10, §18.4,
// D11, D25, D32, D61; issue #331): the backend is an accelerator, never a
// dependency. A phone built with a KetoClub backend that cannot be reached
// still reads a pasted menu on the device and classifies it there by the
// rule engine, whose banner says the server — not the user's connection —
// is the problem. There is no other engine to try: nothing on the device
// calls a language model (D32), so no request goes anywhere but the
// backend. (The menu came from Wolt until D61, which stopped every device
// reading Wolt; a pasted menu is the one the device still reads itself.)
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
import 'package:ketoclub/widgets/rules_reason_banner.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The pasted menu: one plain grilled protein with its price, in Hebrew, a
/// language an engine answers (D40), which the real rule engine places
/// order-as-is.
const String _pasted = 'עיקריות:\nסלמון על הגריל 89 ₪';

/// The dish's name as `TextMenuSource` reads it.
const String _dishName = 'סלמון על הגריל';

/// The menu [FlowBackendNetwork] requires for its website route, which
/// this journey never reaches.
final Menu _unusedSiteMenu = Menu(
  venueRef: const VenueRef(
    source: MenuSource.website,
    platformId: 'https://unused.example',
  ),
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[],
);

/// A fresh phone build with an unreachable backend over [network], AI
/// analysis on (the D16 default, D42).
Future<void> _setUp(WidgetTester tester, FlowBackendNetwork network) async {
  final fakes = FakeAppDependencies();
  wireBackendBuild(fakes, network.client);
  await pumpApp(tester, fakes);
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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Backend fallback flow (D11, D25)', () {
    testWidgets(
      'with the backend unreachable, a pasted menu is placed by the rules '
      'and the banner says the server could not be reached',
      (tester) async {
        // Setup
        final network = FlowBackendNetwork(
          menu: _unusedSiteMenu,
          backendReachable: false,
        );
        await _setUp(tester, network);

        // Act
        await _paste(tester);

        // Assert: the backend was tried for the analysis only; nothing was
        // sent anywhere else (D32, D61).
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(network.strayHosts, isEmpty);

        // Assert: the real rule engine's verdict, stamped with the
        // server-unreachable reason — never the device-offline one.
        expect(find.text(_dishName), findsWidgets);
        expect(find.byType(StatusBadge), findsOneWidget);
        expect(find.byType(RulesReasonBanner), findsOneWidget);
        expect(find.text(_en.analysisBackendUnreachable), findsOneWidget);
        expect(find.text(_en.analysisOffline), findsNothing);
      },
    );
  });
}
