// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §6.2, §11, §18.4;
// issues #102, #167): "consent withheld → rules with the reason". With no
// user credential left on the device, the only thing standing between a
// menu and Komeet's server is the user's consent in Settings. Without it
// the real `RoutingMenuClassifier` must answer with the real heuristic,
// stamped `consentWithheld`, and never ask the server — so no dish
// text leaves the device.
//
// D16 (issue #167) flipped the default: consent is on for a fresh install.
// D42 (issue #604) removed the banner that announced it: using the app
// accepts the terms of use (Settings → About), so nothing asks first. This
// flow seeds `estimationConsentGiven: false` explicitly on the fake store,
// so it exercises the same "no consent" path an install that already
// refused reaches — no reliance on the default.
//
// Like `offline_analysis_flow_test.dart`, this wires the real router over a
// real `HeuristicMenuClassifier`, a faked server `MenuClassifier`, and a
// faked `Connectivity`, through `FakeAppDependencies.classifierOverride`.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/widgets/engine_chip.dart';
import 'package:ketoclub/widgets/rules_reason_banner.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The restaurant website the user pastes (D19). Until D61 it was a
/// Wolt link, which no device reads any more.
///
/// The fake repository stands for a menu already on the device: without the
/// consent a new website is not read at all (D73,
/// `website_paste_flow_test.dart`).
const String _siteUrl = 'https://consent-withheld-venue.example';

/// The [VenueRef] [_siteUrl] resolves to, and the key the fakes below
/// are stubbed under.
const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: _siteUrl,
);

/// A plain grilled protein — confirmed elsewhere
/// (`test/services/classifier/heuristic_menu_classifier_test.dart`) to
/// classify `orderAsIs` under the real rule vocabulary, so this flow can
/// assert a genuine verdict came out of the real heuristic.
const String _dishName = 'Grilled Salmon';

/// A [Menu] for [_ref] containing one dish named [_dishName].
Menu _menu() => Menu(
  venueRef: _ref,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: const [
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: [
        Dish(
          id: 'd1',
          name: _dishName,
          // Hebrew, so the menu is in a language an engine answers (D40).
          description: 'סלמון על הגריל',
          price: 44,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// A [MenuClassifier] standing in for Komeet's server. It records every
/// call; this flow asserts it is never called at all.
final class _FakeServerClassifier implements MenuClassifier {
  /// Every menu this fake was asked to classify, in call order.
  final List<Menu> calls = <Menu>[];

  @override
  Future<MenuAnalysis> classify(
    Menu menu, {
    ClassificationOptions options = const ClassificationOptions(),
  }) async {
    calls.add(menu);
    return MenuAnalysed(
      dishes: const <AnalysedDish>[],
      unclassified: const <String>[],
      engine: const ModelEngine(
        model: 'unscripted/should-not-be-called',
        version: '0.4',
      ),
      analysedAt: DateTime.utc(2026),
    );
  }
}

/// A [Connectivity] that reports online and counts how often it is asked.
final class _CountingConnectivity implements Connectivity {
  /// How many times [isOnline] was asked.
  int callCount = 0;

  @override
  Future<bool> isOnline() async {
    callCount++;
    return true;
  }
}

/// Builds the fakes for one journey, wiring the real router over the real
/// heuristic, [server] and [connectivity]. Seeds
/// `estimationConsentGiven: false` on the fake settings store so the
/// journey starts from an explicit refusal, independent of the D16
/// default (issue #167).
Future<FakeAppDependencies> _fakesWith(
  _FakeServerClassifier server,
  _CountingConnectivity connectivity,
) async {
  final fakes = FakeAppDependencies();
  fakes.repository.stub(_ref, MenuFetched(menu: _menu()));
  fakes.classifierOverride = RoutingMenuClassifier(
    server,
    HeuristicMenuClassifier(clock: fakes.clock),
    connectivity,
  );
  await fakes.settingsStore.write(
    // D16 flipped the AppSettings default to true; seed a stored false so
    // this flow's journey starts from a refusal: one that predates D16, or
    // one made with the Settings switch or an older build's banner.
    const AppSettings(estimationConsentGiven: false),
  );
  return fakes;
}

/// Asserts the menu is on screen as a rules result stamped
/// `consentWithheld`, and that nothing was sent anywhere.
void _expectConsentWithheldRulesResult(
  _FakeServerClassifier server,
  _CountingConnectivity connectivity,
) {
  expect(server.calls, isEmpty);
  expect(connectivity.callCount, equals(0));
  expect(find.byType(EngineChip), findsNothing);
  expect(find.text(_en.engineChipRules), findsNothing);
  expect(find.text(_dishName), findsOneWidget);
  expect(find.byType(StatusBadge), findsOneWidget);
  // The full sentence stands alone: the "Rules" chip is dropped on the
  // menu screen (issue #236).
  expect(find.byType(RulesReasonBanner), findsOneWidget);
  expect(find.text(_en.analysisConsentWithheld), findsOneWidget);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Consent withheld flow', () {
    testWidgets(
      'with a stored refusal, pasting a website link shows a rules result '
      'stamped consentWithheld and never asks the server',
      (tester) async {
        // Setup: an install that has already refused consent.
        final server = _FakeServerClassifier();
        final connectivity = _CountingConnectivity();
        final fakes = await _fakesWith(server, connectivity);
        await pumpAppOnExplore(tester, fakes);

        // Act: paste the website link and open it.
        await enterText(tester, _siteUrl);
        await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));

        // Assert
        _expectConsentWithheldRulesResult(server, connectivity);
      },
    );

    testWidgets(
      'consent unticked in Settings then re-unticked from a ticked state '
      'still ends withheld: the menu opened afterwards is a rules result '
      'stamped consentWithheld (D16, issue #167)',
      (tester) async {
        // Setup: a fresh install where consent starts on (D16), then the
        // user unticks it in Settings.
        final server = _FakeServerClassifier();
        final connectivity = _CountingConnectivity();
        final fakes = await _fakesWith(server, connectivity);
        // Overwrite the seeded refusal with a fresh install's defaults:
        // consent on (D16, D42).
        await fakes.settingsStore.write(const AppSettings());
        await pumpAppOnExplore(tester, fakes);

        // Act: untick the consent checkbox in Settings.
        await tapAndSettle(tester, navDestination(_en.navSettings));
        final accept = find.text(_en.settingsConsentAccept);
        await tester.ensureVisible(accept);
        await tapAndSettle(tester, accept);

        // Sanity: the checkbox is now unticked, and says so (issue #604).
        final checkbox = tester.widget<CheckboxListTile>(
          find.byType(CheckboxListTile),
        );
        expect(checkbox.value, isFalse);
        expect(find.text(_en.consentTurnedOffOnDevice), findsOneWidget);

        // Act: back to Explore, paste the website link and open it.
        await backToExplore(tester);
        await enterText(tester, _siteUrl);
        await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));

        // Assert
        _expectConsentWithheldRulesResult(server, connectivity);
      },
    );

    testWidgets(
      'a fresh install (D16, D42, issue #604) shows no banner on Explore, '
      'and its first menu is classified through the server with no prompt',
      (tester) async {
        // Setup: a fresh install, consent on by default. No seeding on the
        // settings store: the flow exercises exactly the first-launch
        // state.
        final server = _FakeServerClassifier();
        final connectivity = _CountingConnectivity();
        final fakes = FakeAppDependencies();
        fakes.repository.stub(_ref, MenuFetched(menu: _menu()));
        fakes.classifierOverride = RoutingMenuClassifier(
          server,
          HeuristicMenuClassifier(clock: fakes.clock),
          connectivity,
        );
        await pumpAppOnExplore(tester, fakes);

        // Assert: nothing asks about analysis.
        expect(find.text(_en.settingsConsentTitle), findsNothing);
        expect(find.text(_en.settingsConsentAccept), findsNothing);

        // Act: paste the website link and open it.
        await enterText(tester, _siteUrl);
        await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));

        // Assert: the server classifier WAS called (consent is on by
        // default), so this flow is not withheld.
        expect(server.calls, hasLength(1));
        expect(server.calls.single.venueRef, equals(_ref));
      },
    );
  });
}
