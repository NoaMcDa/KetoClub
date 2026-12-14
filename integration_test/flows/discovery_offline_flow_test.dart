// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §10; issue #700):
// the device goes offline after Explore opened, a "Use my location" search
// fails, and the screen says so once — the offline banner comes up beside
// the offline failure, never "KetoClub's server could not be reached".

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/services/location/location_service.dart';
import 'package:ketoclub/services/venue/venue_search_service.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Discovery offline flow', () {
    testWidgets(
      'going offline mid-session shows the offline banner and the offline '
      'failure on the next search',
      (tester) async {
        // Setup: online at launch, with a position to search around.
        final fakes = FakeAppDependencies();
        fakes.locationService.result = const LocationFound(
          latitude: 32.0809,
          longitude: 34.7806,
          accuracyMetres: 20,
        );
        await pumpApp(tester, fakes);

        // Assert: no banner while online.
        expect(find.text(_en.offlineBannerMessage), findsNothing);

        // Act: the network drops, and the search fails for it.
        fakes.connectivity.online = false;
        fakes.venueSearchService.result = const VenueSearchFailed(
          VenueSearchFailureReason.offline,
        );
        await tapAndSettle(tester, find.byTooltip(_en.discoveryUseLocation));

        // Assert: one offline story, and no blame on the server. The
        // failure sits in the list below the header; bring it into view
        // as a user scrolls to it.
        expect(find.text(_en.offlineBannerMessage), findsOneWidget);
        await tester.ensureVisible(
          find.text(_en.venueSearchFailedOffline, skipOffstage: false),
        );
        await tester.pumpAndSettle();
        expect(find.text(_en.venueSearchFailedOffline), findsOneWidget);
        expect(
          find.text(_en.venueSearchFailedBackendUnreachable),
          findsNothing,
        );

        // Act: back online, and the retry finds nothing wrong.
        fakes.connectivity.online = true;
        fakes.venueSearchService.result = const VenuesFound([]);
        await tapAndSettle(tester, find.text(_en.actionRetry));

        // Assert: the banner clears with the failure.
        expect(
          find.text(_en.offlineBannerMessage, skipOffstage: false),
          findsNothing,
        );
        expect(
          find.text(_en.venueSearchFailedOffline, skipOffstage: false),
          findsNothing,
        );
      },
    );
  });
}
