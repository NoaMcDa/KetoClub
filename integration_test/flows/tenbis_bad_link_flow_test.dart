// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §10, D25; issue
// #693): a 10bis link whose id is not a number names no restaurant. Opening
// it says the link is wrong — the not-found copy, with no Retry — rather
// than that KetoClub's server could not be reached, and asks no one.
//
// The menu chain is real and wired by `di.dart`'s own selector
// (`menuAdaptersFor`): the backend's adapter first, the 10bis adapter
// through the backend's proxy second. Only the network is scripted, and it
// answers every request with the 422 a backend gives an invalid id.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/di.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/screens/venue_search_screen.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/tenbis/tenbis_adapter.dart';
import 'package:ketoclub/services/storage/settings_store.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('10bis bad link flow (#693)', () {
    testWidgets(
      'a non-numeric 10bis id shows the not-found copy with no Retry and '
      'sends no request',
      (tester) async {
        // Setup: a build with a backend, AI analysis on, every request
        // refused as an invalid id.
        final requests = <http.Request>[];
        final client = MockClient((request) async {
          requests.add(request);
          return http.Response('{"detail": []}', 422);
        });
        final fakes = FakeAppDependencies();
        await fakes.settingsStore.write(
          const AppSettings(disclosureSeen: true),
        );
        Future<ClassificationOptions> readOptions() async =>
            ClassificationOptions.fromSettings(
              await fakes.settingsStore.read(),
            );
        fakes.repositoryOverride = CachedMenuRepository(
          adapters: menuAdaptersFor(
            backendBase: backendBaseUrl(flowBackendUrl),
            client: client,
            installIdStore: FlowFakeInstallIdStore(),
            readOptions: readOptions,
            direct: <PlatformMenuAdapter>[
              TenBisAdapter(
                client: client,
                clock: fakes.clock,
                proxyBase: Uri.parse(flowBackendUrl),
                runsInBrowser: false,
              ),
            ],
          ),
          cache: FlowMemoryMenuCache(),
          clock: fakes.clock,
        );
        await pumpApp(tester, fakes);

        // Act: the deep link a mistyped or truncated 10bis link opens.
        Navigator.of(tester.element(find.byType(VenueSearchScreen)))
            .pushNamed('/venue/tenbis/abc');
        await tester.pumpAndSettle();

        // Assert: the link is wrong, not the server; nothing to retry.
        expect(find.text(_en.fetchFailedNotFound('10bis')), findsOneWidget);
        expect(find.text(_en.fetchFailedBackendUnreachable), findsNothing);
        expect(find.text(_en.actionRetry), findsNothing);
        expect(requests, isEmpty);
      },
    );
  });
}
