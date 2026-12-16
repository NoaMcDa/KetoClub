// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §10, D39, D61;
// issues #46, #693): KetoClub reads no 10bis menu on any platform (D61). A
// 10bis link pasted on Explore opens a titled page that says KetoClub does
// not open 10bis menus, naming no browser, with no Retry, and whose way out
// is the Scan tab. A 10bis link whose id is not a number, which #693 once
// answered with the not-found copy, now meets the same page: nothing is
// read, so there is nothing to be wrong about.
//
// Until D61 this file was `tenbis_paste_flow_test.dart`, where a pasted
// 10bis link opened a classified menu, and `tenbis_bad_link_flow_test.dart`
// was its second case. The menu repository is the real
// `CachedMenuRepository` over the adapters `di.dart` registers for Wolt and
// 10bis, which send nothing: they are given no HTTP client at all.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/screens/venue_search_screen.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// A real 10bis restaurant URL shape (architecture.md §6.5): a
/// `restaurants` path segment followed, somewhere later, by the numeric
/// restaurant id.
const String _tenBisUrl =
    'https://www.10bis.co.il/next/restaurants/menu/delivery/654321/some-slug';

/// Asserts the page a 10bis reference opens: titled in the app bar, the
/// copy naming 10bis and no browser, and nothing to retry.
void _expectNotReadPage() {
  expect(
    find.descendant(
      of: find.byType(AppBar),
      matching: find.text(_en.fetchFailedPlatformNotReadTitle),
    ),
    findsOneWidget,
  );
  expect(find.text(_en.fetchFailedPlatformNotRead('10bis')), findsOneWidget);
  expect(find.text(_en.fetchFailedBlockedByBrowserTitle), findsNothing);
  expect(find.text(_en.fetchFailedNotFound('10bis')), findsNothing);
  expect(find.text(_en.actionRetry), findsNothing);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('10bis link not read (D61)', () {
    testWidgets('a pasted 10bis link opens the not-read page, whose way out '
        'is the Scan tab', (tester) async {
      // Setup
      final fakes = FakeAppDependencies();
      wireUnreadPlatforms(fakes);
      await pumpAppOnExplore(tester, fakes);

      // Act: paste the 10bis URL and open it.
      await openLinkOnExplore(tester, _tenBisUrl);

      // Assert: the page, and no menu was ever classified.
      _expectNotReadPage();
      expect(find.text(_en.actionBackToExplore), findsOneWidget);
      expect(fakes.classifier.calls, isEmpty);

      // Act
      final scan = find.text(_en.actionOpenScan);
      await tester.ensureVisible(scan);
      await tester.pumpAndSettle();
      await tapAndSettle(tester, scan);

      // Assert
      expect(find.text(_en.scanTitle), findsOneWidget);
    });

    testWidgets('a non-numeric 10bis id opens the same page with no Retry '
        '(#693)', (tester) async {
      // Setup
      final fakes = FakeAppDependencies();
      wireUnreadPlatforms(fakes);
      await pumpAppOnExplore(tester, fakes);

      // Act: the deep link a mistyped or truncated 10bis link opens.
      Navigator.of(tester.element(find.byType(VenueSearchScreen)))
          .pushNamed('/venue/tenbis/abc');
      await tester.pumpAndSettle();

      // Assert
      _expectNotReadPage();
      expect(fakes.classifier.calls, isEmpty);
    });
  });
}
