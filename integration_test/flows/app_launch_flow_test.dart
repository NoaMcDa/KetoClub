// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4): the real
// build launches to the restaurant map (issue #653), and Explore, the
// venue search screen, is one link away. This is the one flow through the
// real composition root (`di.dart`), so it asserts what those screens
// show, not only the app's name.
//
// What it shows depends on where the build runs (D39, issue #574), and the
// composition root decides that from `kIsWeb`, so this test does too: CI
// drives it in Chrome, where the screen lists no restaurant, and
// `flutter test -d flutter-tester` runs it as a phone would.

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/main.dart' as app;
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/venue_search_screen.dart';
import 'package:ketoclub/utils/constants.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('App launch flow', () {
    testWidgets('user opens the app on the map and opens Explore from it', (
      tester,
    ) async {
      // Setup: launch the app through its real composition root.
      app.main();
      await tester.pumpAndSettle();

      // Assert: the first screen is the map; with no backend define it
      // says it has no restaurants yet, and links to Explore.
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.text(_en.mapNoBackendTitle), findsOneWidget);

      // Act: open Explore from the map.
      await tester.tap(find.text(_en.mapExploreLink).first);
      await tester.pumpAndSettle();

      // Assert: the venue search screen, with its field built by the real
      // dependencies. There is no standing open button any more (#229): a
      // pasted link shows a suffix icon.
      final handle = tester.ensureSemantics();
      expect(find.bySemanticsLabel(appName), findsOneWidget);
      handle.dispose();
      expect(find.byType(VenueSearchScreen), findsOneWidget);
      expect(find.byTooltip(_en.venueSearchOpenLink), findsNothing);

      if (kIsWeb) {
        // A browser lists no restaurant (D39, #574): the screen says so
        // and gives the two ways a menu is read there, and its field takes
        // a restaurant's website, not a name.
        expect(find.text(_en.discoveryWebBody), findsOneWidget);
        expect(find.text(_en.discoveryWebWebsiteTitle), findsOneWidget);
        expect(find.text(_en.discoveryWebScanTitle), findsOneWidget);
        expect(find.text(_en.venueSearchLabelWeb), findsOneWidget);
        expect(find.text(_en.venueSearchHintWeb), findsOneWidget);
        expect(find.text(_en.venueSearchLabel), findsNothing);
        expect(find.byTooltip(_en.discoveryChooseLocation), findsNothing);
      } else {
        // A phone searches by name or takes a pasted link, and offers a
        // place to look around.
        expect(find.text(_en.venueSearchLabel), findsOneWidget);
        expect(find.text(_en.venueSearchHint), findsOneWidget);
        expect(find.text(_en.discoveryWebBody), findsNothing);
        expect(find.byTooltip(_en.discoveryChooseLocation), findsOneWidget);
      }
    });
  });
}
