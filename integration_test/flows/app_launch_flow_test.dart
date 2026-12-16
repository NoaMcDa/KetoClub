// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4): the real
// build launches to the restaurant map (issue #653), and Explore, the
// venue search screen, is one link away. This is the one flow through the
// real composition root (`di.dart`), so it asserts what those screens
// show, not only the app's name.
//
// Explore is the same on every platform since D61 (it was the browser's
// alone under D39, issue #574, while a phone listed Wolt's venues): CI
// drives this flow in Chrome and `flutter test -d flutter-tester` runs it
// as a phone would, and both see the same screen.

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

      // It lists no restaurant on any platform (D61): it says so and
      // gives the two ways a menu is read, and its field takes a
      // restaurant's website, not a name, with no place to look around.
      expect(find.text(_en.discoveryWebBody), findsOneWidget);
      expect(find.text(_en.discoveryWebWebsiteTitle), findsOneWidget);
      expect(find.text(_en.discoveryWebScanTitle), findsOneWidget);
      expect(find.text(_en.venueSearchLabelWeb), findsOneWidget);
      expect(find.text(_en.venueSearchHintWeb), findsOneWidget);
      expect(find.text(_en.venueSearchLabel), findsNothing);
      expect(find.byTooltip(_en.discoveryChooseLocation), findsNothing);
    });
  });
}
