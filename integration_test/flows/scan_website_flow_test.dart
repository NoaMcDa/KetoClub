// Flow test (FLOW_TEST_CONVENTIONS.md; architecture.md D19; issues #598,
// #623): the Scan tab's Website mode. The user types a restaurant's
// address there and its menu opens, classified; a site that could not be
// reached is a titled page saying so, and its "Back to Scan" returns to
// the Scan tab with the address still typed.
//
// The menu repository is the harness's scripted fake, answering the
// website's menu, or the failure the backend's website route gives a site
// that did not answer (502 `upstreamStatus`, `websiteUnreachable`); the
// classifier is the harness's all-green fake.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// What the user types: a bare domain, as one is usually written.
const String _typed = 'cafe-noir.example';

/// The reference [_typed] resolves to.
const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: 'https://cafe-noir.example',
);

/// The menu the site serves: two unpriced dishes.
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
          name: 'Grilled salmon',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
        Dish(
          id: 'd2',
          name: 'Caesar salad',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// Opens the Scan tab's Website mode and types [_typed] there.
Future<void> _typeAddress(WidgetTester tester) async {
  await tapAndSettle(tester, navDestination(_en.navScan));
  await tapAndSettle(tester, find.text(_en.scanScreenModeWebsite));
  await enterText(tester, _typed);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Scan tab website mode', () {
    testWidgets("a restaurant's address opens its classified menu", (
      tester,
    ) async {
      // Setup
      final fakes = FakeAppDependencies();
      fakes.repository.stub(_ref, MenuFetched(menu: _menu()));
      await pumpApp(tester, fakes);

      // Act
      await _typeAddress(tester);
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, _en.scanWebsiteOpen),
      );

      // Assert: the menu, named by its host, with its verdicts.
      expect(find.byType(VerdictCounterTiles), findsOneWidget);
      expect(find.text('Grilled salmon'), findsWidgets);
      expect(find.text('cafe-noir.example'), findsWidgets);
    });

    testWidgets('a site that could not be reached says so and leads back '
        'to the Scan tab by name, the address kept', (tester) async {
      // Setup
      final fakes = FakeAppDependencies();
      fakes.repository.stub(
        _ref,
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.websiteUnreachable,
          statusCode: 502,
        ),
      );
      await pumpApp(tester, fakes);

      // Act
      await _typeAddress(tester);
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();

      // Assert: a titled page; retry, or back to the tab it came from,
      // named once (issue #623), never to Explore.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text(_en.websiteUnreachableTitle),
        ),
        findsOneWidget,
      );
      expect(
        find.text(_en.websiteUnreachable('cafe-noir.example')),
        findsOneWidget,
      );
      expect(find.text(_en.actionRetry), findsOneWidget);
      expect(find.text(_en.actionCopyLink), findsOneWidget);
      expect(find.text(_en.actionBackToExplore), findsNothing);
      expect(find.text(_en.actionOpenScan), findsNothing);

      // Act
      await tapAndSettle(tester, find.text(_en.actionBackToScan));

      // Assert: back on the Scan tab's Website mode, the address there.
      expect(find.text(_en.scanTitle), findsOneWidget);
      expect(find.text(_en.scanWebsiteIntro), findsOneWidget);
      expect(find.text(_typed), findsOneWidget);
    });
  });
}
