// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md D40; issue #579):
// pasting a menu written in English. KetoClub reads Hebrew menus only for
// now, so the real `RoutingMenuClassifier` answers it with the
// `unsupportedLanguage` notice before any engine runs: the menu is shown
// with no verdict, score or waiter line, nothing is sent to the server
// and nothing goes to the shared menu store. A Hebrew menu that prints
// some dish names in English is analysed as before, and so is the English
// menu in a Hebrew UI: the UI language plays no part.
//
// Like `consent_withheld_flow_test.dart`, this wires the real router over
// a real `HeuristicMenuClassifier`, a faked server `MenuClassifier` and a
// faked `Connectivity`, through `FakeAppDependencies.classifierOverride`.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/status_badge.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings, for the journey run in a Hebrew UI.
final AppLocalizations _he = AppLocalizationsHe();

/// An English menu: three dishes, all in Latin script.
const String _englishMenu =
    'Herb butter steak 42\n'
    'Grilled salmon with greens 58\n'
    'Caesar salad 39';

/// A Hebrew menu that names one of its three dishes in English.
const String _hebrewMenu =
    'סטייק בחמאת עשבים 42\n'
    'Caesar salad 39\n'
    'סלמון על הגריל 58';

/// A [MenuClassifier] standing in for KetoClub's server: it records every
/// menu it is asked about and places every dish green.
final class _FakeServer implements MenuClassifier {
  /// Every menu this fake was asked to classify, in call order.
  final List<Menu> calls = <Menu>[];

  @override
  Future<MenuAnalysis> classify(
    Menu menu, {
    ClassificationOptions options = const ClassificationOptions(),
  }) async {
    calls.add(menu);
    return MenuAnalysed(
      dishes: <AnalysedDish>[
        for (final dish in menu.allDishes)
          AnalysedDish(
            dishId: dish.id,
            name: dish.name,
            verdict: DishVerdict.orderAsIs,
            why: 'Placed by the fake server.',
          ),
      ],
      unclassified: const <String>[],
      engine: const ModelEngine(model: 'keton', version: '0.4'),
      analysedAt: DateTime.utc(2026),
      options: options.snapshot,
    );
  }
}

/// A [Connectivity] that is always online.
final class _Online implements Connectivity {
  @override
  Future<bool> isOnline() async => true;
}

/// The fakes for one journey: the real router over [server], the real
/// rule engine and a device that is online, with consent given.
Future<FakeAppDependencies> _fakesWith(
  _FakeServer server, {
  String? languageTag,
}) async {
  final fakes = FakeAppDependencies();
  fakes.classifierOverride = RoutingMenuClassifier(
    server,
    HeuristicMenuClassifier(clock: fakes.clock),
    _Online(),
  );
  await fakes.settingsStore.write(
    AppSettings(
      // Consent is on (the D16 default), so only the language stops the
      // English menu.
      languageTag: languageTag,
    ),
  );
  return fakes;
}

/// Gives the surface a phone-tall viewport, so the lazy dish list builds
/// every card; reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Opens the Scan tab's paste mode, pastes [text] and taps Analyse.
Future<void> _paste(
  WidgetTester tester,
  AppLocalizations l10n,
  String text,
) async {
  await tapAndSettle(tester, navDestination(l10n.navScan));
  await tapAndSettle(tester, find.text(l10n.scanScreenModePaste));
  await enterText(tester, text);
  await tapAndSettle(
    tester,
    find.widgetWithText(FilledButton, l10n.scanAnalyse),
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Paste an English menu flow (D40)', () {
    testWidgets(
      'an English menu shows the notice and its dishes, with no verdict, '
      'no score, nothing sent and nothing uploaded',
      (tester) async {
        // Setup
        _useTallSurface(tester);
        final server = _FakeServer();
        final fakes = await _fakesWith(server);
        await pumpApp(tester, fakes);

        // Act
        await _paste(tester, _en, _englishMenu);

        // Assert: the notice, and the dishes unjudged.
        expect(find.text(_en.analysisUnsupportedLanguage), findsOneWidget);
        expect(find.text('Herb butter steak'), findsOneWidget);
        expect(find.byType(StatusBadge), findsNothing);
        expect(find.byType(VerdictCounterTiles), findsNothing);
        // The badge is there, and draws nothing with no score.
        expect(
          find.descendant(
            of: find.byType(KetoScoreBadge),
            matching: find.byType(Text),
          ),
          findsNothing,
        );
        expect(find.text(_en.actionRetry), findsNothing);

        // Assert: no engine ran, and nothing left the device.
        expect(server.calls, isEmpty);
        expect(fakes.menuStoreClient.uploads, isEmpty);
      },
    );

    testWidgets(
      'a Hebrew menu with an English dish name is analysed as before',
      (tester) async {
        // Setup
        _useTallSurface(tester);
        final server = _FakeServer();
        final fakes = await _fakesWith(server);
        await pumpApp(tester, fakes);

        // Act
        await _paste(tester, _en, _hebrewMenu);

        // Assert
        expect(find.text(_en.analysisUnsupportedLanguage), findsNothing);
        expect(server.calls, hasLength(1));
        expect(find.byType(VerdictCounterTiles), findsOneWidget);
        expect(find.byType(StatusBadge), findsWidgets);
        expect(find.text('Caesar salad'), findsOneWidget);
      },
    );

    testWidgets('the English menu in a Hebrew UI gets the Hebrew notice', (
      tester,
    ) async {
      // Setup: the UI language is Hebrew; the menu is still English.
      _useTallSurface(tester);
      final server = _FakeServer();
      final fakes = await _fakesWith(server, languageTag: 'he');
      await pumpApp(tester, fakes);

      // Act
      await _paste(tester, _he, _englishMenu);

      // Assert
      expect(find.text(_he.analysisUnsupportedLanguage), findsOneWidget);
      expect(find.byType(StatusBadge), findsNothing);
      expect(server.calls, isEmpty);
    });
  });
}
