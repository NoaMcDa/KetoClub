// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D25, D32;
// D39; issue #557): the app depends on no language model. A Wolt link opens
// a menu the device reads from Wolt and Keton places on KetoClub's server,
// and every request the app makes goes to that server or to Wolt: none to
// a model's API, none to the removed `/v1/chat`, none carrying a key.
// Settings has no key section, and says what leaves the device in words
// that name no model provider, with a backend and without one.
//
// Everything from the HTTP client up is real and wired through `di.dart`'s
// own selectors by `wireBackendBuild`; only the network is scripted, by
// `FlowBackendNetwork`, which records every request.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Wolt venue page the user pastes.
const String _woltUrl =
    'https://wolt.com/en/isr/tel-aviv/restaurant/keton-kitchen';

/// The one dish on the menu.
const String _dishName = 'Grilled Salmon';

/// The venue's menu, fetched at the flow clock's time so the cache counts
/// it fresh.
final Menu _menu = Menu(
  venueRef: const VenueRef(
    source: MenuSource.wolt,
    platformId: 'keton-kitchen',
  ),
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'item-1',
          name: _dishName,
          // Hebrew, so the menu is in a language an engine answers (D40).
          description: 'ברוטב חמאת לימון',
          price: 89,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// Words no screen may show since D32: a model provider, or a key to one.
const List<String> _modelWords = <String>['Gemini', 'Google', 'API key'];

/// Opens Settings, expands "What leaves this device", and checks it holds
/// no key section and names no model provider, and that the disclosure
/// reads [body].
Future<void> _expectSettingsWithoutKey(WidgetTester tester, String body) async {
  await tapAndSettle(tester, navDestination(_en.navSettings));
  final disclosure = find.byKey(consentDisclosureKey);
  await tester.ensureVisible(disclosure);
  await tapAndSettle(tester, disclosure);

  // No field to type a key into, and no word of a model or its key.
  expect(
    find.descendant(
      of: find.byType(SettingsScreen),
      matching: find.byType(EditableText),
    ),
    findsNothing,
  );
  for (final word in _modelWords) {
    expect(find.textContaining(word), findsNothing, reason: word);
  }

  // The disclosure says what this build sends.
  expect(find.text(body), findsOneWidget);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('No language model flow (D32)', () {
    testWidgets(
      'a Wolt link opens a menu Keton placed on the server, and no request '
      'goes anywhere but the backend and Wolt, to /v1/chat, or with a key',
      (tester) async {
        // Setup: a build with a backend: the device reads the menu from
        // Wolt and the backend classifies it with Keton (D39).
        final network = FlowBackendNetwork(menu: _menu);
        final fakes = FakeAppDependencies();
        await fakes.settingsStore.write(
          const AppSettings(disclosureSeen: true),
        );
        wireBackendBuild(fakes, network.client);
        await pumpApp(tester, fakes);

        // Act: paste the link and open it.
        await enterText(tester, _woltUrl);
        await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));

        // Assert: the dish is placed, by Keton.
        expect(find.text(_dishName), findsOneWidget);
        expect(find.byType(StatusBadge), findsOneWidget);
        expect(find.text('Keton'), findsOneWidget);
        expect(find.text(' 0.4'), findsOneWidget);

        // Assert: the backend classified it; nothing else was asked, nothing
        // went to the removed chat route, and no request carried a key or
        // credentials of any kind — only the anonymous install id.
        expect(network.pathsTo(flowBackendHost), <String>['/v1/classify']);
        expect(network.pathsTo(flowWoltHost), hasLength(1));
        expect(network.strayHosts, isEmpty);
        for (final request in network.requests) {
          expect(request.url.path, isNot('/v1/chat'));
          final headers = request.headers.keys.map((h) => h.toLowerCase());
          expect(headers, isNot(contains('x-goog-api-key')));
          expect(headers, isNot(contains('authorization')));
          expect(request.url.queryParameters, isNot(contains('key')));
        }
      },
    );

    testWidgets(
      'Settings in a build with a backend has no key section and says the '
      'server analyses menus itself',
      (tester) async {
        // Setup
        final network = FlowBackendNetwork(menu: _menu);
        final fakes = FakeAppDependencies();
        await fakes.settingsStore.write(
          const AppSettings(disclosureSeen: true),
        );
        wireBackendBuild(fakes, network.client);
        await pumpApp(tester, fakes);

        // Act & Assert
        await _expectSettingsWithoutKey(tester, _en.settingsConsentBody);
      },
    );

    testWidgets(
      'Settings in a build with no backend has no key section and says '
      'every menu is analysed on the device',
      (tester) async {
        // Setup: the flows' default build, which has no backend.
        final fakes = FakeAppDependencies();
        await fakes.settingsStore.write(
          const AppSettings(disclosureSeen: true),
        );
        await pumpApp(tester, fakes);

        // Act & Assert
        await _expectSettingsWithoutKey(
          tester,
          _en.settingsConsentBodyOnDevice,
        );
      },
    );
  });
}
