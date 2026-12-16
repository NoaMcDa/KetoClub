// Flow test (FLOW_TEST_CONVENTIONS.md; architecture.md D39, D61; issues
// #574, #575, #606, #607): Explore, which lists no restaurants on any
// platform since D61. The user lands on Explore, reads the two ways
// KetoClub reads a menu and reaches the Scan tab from it; a Wolt link
// pasted there opens a titled page that says KetoClub does not open those
// menus, names the restaurant when the link does, copies the link and goes
// back to Explore. (Until D61 this was the browser's Explore alone, as
// `web_explore_flow_test.dart`; a phone listed Wolt's venues. The 10bis
// link's page is `tenbis_link_not_read_flow_test.dart`'s.)
//
// The menu repository is a real `CachedMenuRepository` over the adapters
// `di.dart` registers for Wolt and 10bis on every platform, which answer
// `platformNotRead` and send nothing: they are given no HTTP client at
// all. The clipboard is the platform channel's, answered here so the flow
// reads what was copied.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Fakes wired with the Wolt and 10bis adapters every build registers
/// (D61), which read nothing.
FakeAppDependencies _wired() {
  final fakes = FakeAppDependencies();
  wireUnreadPlatforms(fakes);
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

  group('Explore: the ways in (D61)', () {
    testWidgets('lands on the two ways KetoClub reads a menu and reaches '
        'the Scan tab from one', (tester) async {
      // Setup
      final fakes = _wired();
      await pumpAppOnExplore(tester, fakes);

      // Assert: the line, the two ways in, and no place to look around.
      expect(find.text(_en.discoveryWebBody), findsOneWidget);
      expect(find.text(_en.discoveryWebWebsiteTitle), findsOneWidget);
      expect(find.text(_en.discoveryWebScanTitle), findsOneWidget);
      expect(find.byTooltip(_en.discoveryChooseLocation), findsNothing);
      expect(find.text(_en.discoveryAroundYou), findsNothing);
      expect(find.text(_en.venueSearchLabelWeb), findsOneWidget);

      // Act: a name typed and submitted opens nothing.
      await _paste(tester, 'pizza');

      // Assert: the field asks for an address; no menu was opened.
      expect(find.text(_en.venueSearchInvalidWeb), findsOneWidget);
      expect(find.text(_en.fetchFailedPlatformNotReadTitle), findsNothing);

      // Act: the scan card's way to the Scan tab.
      await _tapVisible(
        tester,
        find.widgetWithText(FilledButton, _en.actionOpenScan),
      );

      // Assert: the Scan tab, its paste mode one tap away.
      expect(find.text(_en.scanTitle), findsOneWidget);
      expect(find.text(_en.scanScreenModePaste), findsOneWidget);
      expect(find.text(_en.scanScreenModeWebsite), findsOneWidget);
    });

    testWidgets('a pasted Wolt link opens a titled page naming the '
        'restaurant, copies the link and goes back to Explore', (tester) async {
      // Setup
      final copied = _recordClipboard();
      await pumpAppOnExplore(tester, _wired());
      const link = 'https://wolt.com/he/isr/tel-aviv/restaurant/some-venue';

      // Act
      await _paste(tester, link);

      // Assert: titled in the bar, the restaurant named from the link,
      // plain that KetoClub does not open it, naming no browser, with no
      // retry and no Settings.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text(_en.fetchFailedPlatformNotReadTitle),
        ),
        findsOneWidget,
      );
      expect(find.text('Some Venue'), findsOneWidget);
      expect(find.text('some-venue'), findsNothing);
      expect(find.text(_en.fetchFailedPlatformNotRead('Wolt')), findsOneWidget);
      expect(find.text(_en.fetchFailedBlockedByBrowserTitle), findsNothing);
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
      expect(find.text(_en.fetchFailedPlatformNotReadTitle), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(find.byTooltip(_en.venueSearchOpenLink), findsNothing);
    });
  });
}
