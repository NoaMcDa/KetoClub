// Flow test (FLOW_TEST_CONVENTIONS.md; architecture.md D39; issues #574,
// #575, #606, #607): Explore in a web browser, which lists no restaurants.
// The user lands on Explore, reads the two ways a browser reads a menu and
// reaches the Scan tab from it; a Wolt or a 10bis link pasted there opens a
// titled page that says a browser cannot open those menus, naming no phone
// app (#604), names the restaurant when the link does, copies the link and
// goes back to Explore.
//
// The venue search is the harness's fake told it cannot run here, as the
// real Wolt search says in a browser. The menu repository is a real
// `CachedMenuRepository` over the real Wolt and 10bis adapters built for a
// browser, which answer `blockedByBrowser` and send nothing: the client
// below fails the test if they ever do. The clipboard is the platform
// channel's, answered here so the flow reads what was copied.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/tenbis/tenbis_adapter.dart';
import 'package:ketoclub/services/menu/wolt/wolt_adapter.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Fakes wired as a browser: no venue search, and Wolt and 10bis adapters
/// that refuse to send anything. [sent] collects any request that leaks.
FakeAppDependencies _browser(List<Uri> sent) {
  final client = MockClient((request) async {
    sent.add(request.url);
    return http.Response('', 500);
  });
  final fakes = FakeAppDependencies();
  fakes.venueSearchService.isAvailable = false;
  fakes.repositoryOverride = CachedMenuRepository(
    adapters: [
      WoltMenuAdapter(client: client, clock: fakes.clock, runsInBrowser: true),
      TenBisAdapter(client: client, clock: fakes.clock, runsInBrowser: true),
    ],
    cache: FlowForgetfulMenuCache(),
    clock: fakes.clock,
  );
  return fakes;
}

/// Scrolls [target] into view, clear of the bottom navigation on a short
/// window, then taps it.
Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tapAndSettle(tester, target);
}

/// Pastes [link] into Explore's field and submits it from the keyboard.
Future<void> _paste(WidgetTester tester, String link) async {
  await enterText(tester, link);
  await tester.testTextInput.receiveAction(TextInputAction.go);
  await tester.pumpAndSettle();
}

/// Answers the platform's clipboard writes into the returned list until
/// the test ends.
List<String> _recordClipboard() {
  final copied = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final data = call.arguments as Map<Object?, Object?>;
          copied.add(data['text']! as String);
        }
        return null;
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return copied;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Explore in a web browser', () {
    testWidgets('lands on the two ways a browser reads a menu and reaches '
        'the Scan tab from one', (tester) async {
      // Setup
      final sent = <Uri>[];
      final fakes = _browser(sent);
      await pumpAppOnExplore(tester, fakes);

      // Assert: the line, the two ways in, and none of the list's
      // promises.
      expect(find.text(_en.discoveryWebBody), findsOneWidget);
      expect(find.text(_en.discoveryWebWebsiteTitle), findsOneWidget);
      expect(find.text(_en.discoveryWebScanTitle), findsOneWidget);
      expect(find.text(_en.discoveryEmptyBody), findsNothing);
      expect(find.byTooltip(_en.discoveryUseLocation), findsNothing);
      expect(find.byTooltip(_en.discoveryChooseLocation), findsNothing);
      expect(find.text(_en.venueSearchLabelWeb), findsOneWidget);

      // Act: a name typed and submitted searches nothing.
      await _paste(tester, 'pizza');

      // Assert
      expect(find.text(_en.venueSearchInvalidWeb), findsOneWidget);
      expect(fakes.venueSearchService.byNameCalls, isEmpty);
      expect(fakes.venueSearchService.nearbyCalls, isEmpty);

      // Act: the scan card's way to the Scan tab.
      await _tapVisible(
        tester,
        find.widgetWithText(FilledButton, _en.actionOpenScan),
      );

      // Assert: the Scan tab, its paste mode one tap away.
      expect(find.text(_en.scanTitle), findsOneWidget);
      expect(find.text(_en.scanScreenModePaste), findsOneWidget);
      expect(find.text(_en.scanScreenModeWebsite), findsOneWidget);
      expect(sent, isEmpty);
    });

    testWidgets('a pasted Wolt link opens a titled page naming the '
        'restaurant, copies the link and goes back to Explore', (tester) async {
      // Setup
      final sent = <Uri>[];
      final copied = _recordClipboard();
      await pumpAppOnExplore(tester, _browser(sent));
      const link = 'https://wolt.com/he/isr/tel-aviv/restaurant/some-venue';

      // Act
      await _paste(tester, link);

      // Assert: titled in the bar, the restaurant named from the link,
      // plain about the browser, no retry and no Settings.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text(_en.fetchFailedBlockedByBrowserTitle),
        ),
        findsOneWidget,
      );
      expect(find.text('Some Venue'), findsOneWidget);
      expect(find.text('some-venue'), findsNothing);
      expect(
        find.text(_en.fetchFailedBlockedByBrowser('Wolt')),
        findsOneWidget,
      );
      expect(find.text(_en.actionRetry), findsNothing);
      expect(find.byTooltip(_en.actionOpenSettings), findsNothing);

      // Act
      await _tapVisible(tester, find.text(_en.actionCopyLink));

      // Assert
      expect(copied, <String>[link]);
      expect(find.text(_en.linkCopied), findsOneWidget);

      // Act
      await _tapVisible(tester, find.text(_en.actionBackToExplore));

      // Assert: Explore, its field empty for the next address (issue
      // #624).
      expect(find.text(_en.discoveryWebWebsiteTitle), findsOneWidget);
      expect(find.text(_en.fetchFailedBlockedByBrowserTitle), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(find.byTooltip(_en.venueSearchOpenLink), findsNothing);
      expect(sent, isEmpty);
    });

    testWidgets('a pasted 10bis link opens the same page, whose way out is '
        'the Scan tab', (tester) async {
      // Setup
      final sent = <Uri>[];
      await pumpAppOnExplore(tester, _browser(sent));

      // Act
      await _paste(
        tester,
        'https://www.10bis.co.il/next/restaurants/menu/delivery/38716/x',
      );

      // Assert
      expect(find.text(_en.fetchFailedBlockedByBrowserTitle), findsOneWidget);
      expect(
        find.text(_en.fetchFailedBlockedByBrowser('10bis')),
        findsOneWidget,
      );
      expect(find.text(_en.actionBackToExplore), findsOneWidget);

      // Act
      await _tapVisible(tester, find.text(_en.actionOpenScan));

      // Assert
      expect(find.text(_en.scanTitle), findsOneWidget);
      expect(sent, isEmpty);
    });
  });
}
