// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §10, D39; issue
// #693): a 10bis link whose id is not a number names no restaurant. Opening
// it says the link is wrong — the not-found copy, with no Retry — rather
// than that 10bis changed its format, and asks no one.
//
// The 10bis adapter is real, as a phone runs it (the backend reads no
// 10bis menu, D39). Only the network is scripted, and it refuses every
// request.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/screens/venue_search_screen.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/tenbis/tenbis_adapter.dart';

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
        // Setup: a phone, every request refused.
        final requests = <http.Request>[];
        final client = MockClient((request) async {
          requests.add(request);
          return http.Response('', 400);
        });
        final fakes = FakeAppDependencies();
        fakes.repositoryOverride = CachedMenuRepository(
          adapters: <PlatformMenuAdapter>[
            TenBisAdapter(
              client: client,
              clock: fakes.clock,
              runsInBrowser: false,
            ),
          ],
          cache: FlowMemoryMenuCache(),
          clock: fakes.clock,
        );
        await pumpAppOnExplore(tester, fakes);

        // Act: the deep link a mistyped or truncated 10bis link opens.
        Navigator.of(tester.element(find.byType(VenueSearchScreen)))
            .pushNamed('/venue/tenbis/abc');
        await tester.pumpAndSettle();

        // Assert: the link is wrong, not the server; nothing to retry.
        expect(find.text(_en.fetchFailedNotFound('10bis')), findsOneWidget);
        expect(find.text(_en.actionRetry), findsNothing);
        expect(requests, isEmpty);
      },
    );
  });
}
