// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md D112; issue #932): a
// diner sends photographs of a menu to a slow server and looks at the map
// while it reads. The scan goes on. When it ends nobody is taken off the map,
// and the menu, or why there is none, is there on the way back to the Scan
// tab. Photographs that were not sent are still there too.
//
// The real scan path runs; only `POST /v1/scan` at the far end is scripted
// (`FlowScanServer`), and held until the flow lets it answer.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/screens/scan_screen.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Opens the app, and chooses one photograph on the Scan tab.
Future<void> _choosePhoto(WidgetTester tester, FlowScanServer server) async {
  final fakes = FakeAppDependencies();
  wireScanServer(fakes, server);
  fakes.pagePicker.images = [
    ScannedPage(mimeType: ScannedPage.png, bytes: whitePngBytes),
  ];
  await pumpApp(tester, fakes);
  await tapAndSettle(tester, navDestination(_en.navScan));
  await tapAndSettle(tester, find.text(_en.scanScreenActionChoosePhotos));
}

/// Pumps single frames for [tab] to come in: a loader never settles.
Future<void> _goTo(WidgetTester tester, String tab) async {
  await tester.tap(navDestination(tab));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Sends the photograph to a server that does not answer yet, and leaves for
/// the map.
Future<void> _analyseAndLeave(WidgetTester tester) async {
  final analyse = find.text(_en.scanScreenAnalysePages);
  await tester.ensureVisible(analyse);
  await tester.pumpAndSettle();
  await tester.tap(analyse);
  await tester.pump();
  await _goTo(tester, _en.mapNavLabel);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Leaving the Scan tab flow (#932)', () {
    testWidgets('photographs that were not sent are there on return', (
      tester,
    ) async {
      // Setup
      await _choosePhoto(tester, FlowScanServer());

      // Act
      await tapAndSettle(tester, navDestination(_en.mapNavLabel));
      await tapAndSettle(tester, navDestination(_en.navScan));

      // Assert
      expect(find.text(_en.scanScreenPageCount(1, 6)), findsOneWidget);
    });

    testWidgets('a scan that ends while the map is open leaves the person '
        'there, and its menu opens on return', (tester) async {
      // Setup
      final answer = Completer<void>();
      final server = FlowScanServer()
        ..gate = answer.future
        ..enqueueRead(2);
      await _choosePhoto(tester, server);
      await _analyseAndLeave(tester);

      // Act: back while it still reads, then away again.
      await _goTo(tester, _en.navScan);
      expect(find.text(_en.menuProgressAnalysing), findsOneWidget);
      await _goTo(tester, _en.mapNavLabel);

      // Act: the server answers.
      answer.complete();
      await tester.pumpAndSettle();

      // Assert: still on the map.
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(MenuScreen), findsNothing);

      // Act
      await tapAndSettle(tester, navDestination(_en.navScan));

      // Assert: the menu, from the one request.
      expect(find.byType(MenuScreen), findsOneWidget);
      expect(find.text(scannedReplyDishNames[0]), findsWidgets);
      expect(server.requests, hasLength(1));

      // Act: back to the tab, and to another restaurant later.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ScanScreen), findsOneWidget);
      await tapAndSettle(tester, navDestination(_en.mapNavLabel));
      await tapAndSettle(tester, navDestination(_en.navScan));

      // Assert: the menu does not open twice, and its pages are gone.
      expect(find.byType(MenuScreen), findsNothing);
      expect(find.text(_en.scanScreenPageCount(1, 6)), findsNothing);
    });

    testWidgets('a scan that fails while the map is open says why on return, '
        'with the photograph', (tester) async {
      // Setup
      final answer = Completer<void>();
      final server = FlowScanServer()
        ..gate = answer.future
        ..enqueueFailure('timeout', 504);
      await _choosePhoto(tester, server);
      await _analyseAndLeave(tester);

      // Act
      answer.complete();
      await tester.pumpAndSettle();
      await tapAndSettle(tester, navDestination(_en.navScan));

      // Assert
      expect(find.text(_en.scanScreenFailureTimeout), findsOneWidget);
      expect(find.text(_en.scanScreenPageCount(1, 6)), findsOneWidget);
      expect(find.byType(MenuScreen), findsNothing);
    });
  });
}
