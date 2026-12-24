// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §10, §18.4; issue
// #84, D15, D32): the scan request to Komeet's server drops, and the Scan
// tab says so in its own scan copy (there is no rules fallback for a
// photograph), keeps the pages, and Retry sends them again.
//
// Connectivity reports online, so the failure keeps the name the call gave
// it: a server that could not be reached. It comes through the real
// `BackendScannedMenuClassifier`, exactly as a dropped connection
// mid-request would. Only `POST /v1/scan` is scripted (`FlowScanServer`).

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/scan_failure_copy.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Analyse-pages button on the Scan tab.
Finder get _analysePages =>
    find.widgetWithText(FilledButton, _en.scanScreenAnalysePages);

/// The one primary button, once a retry can help (#587).
Finder get _retry => find.widgetWithText(FilledButton, _en.actionRetry);

/// Gives the surface a phone-tall viewport, so a lazy `ListView` builds
/// every card (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// The scan copy for a server that could not be reached, computed by the
/// app's own function.
String get _unreachableCopy =>
    scanFailureMessage(MenuAnalysisFailureReason.backendUnreachable, _en);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Scan photo failure flow', () {
    testWidgets(
      'a dropped request keeps the pages and Retry sends them again',
      (tester) async {
        // Setup: the request drops twice, then the server reads the pages.
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        final server = FlowScanServer()
          ..enqueueUnreachable()
          ..enqueueUnreachable();
        wireScanServer(fakes, server);
        fakes.pagePicker.images = [
          ScannedPage(mimeType: ScannedPage.png, bytes: whitePngBytes),
          ScannedPage(mimeType: ScannedPage.png, bytes: blackPngBytes),
        ];
        await pumpApp(tester, fakes);
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePages));
        await tapAndSettle(tester, find.text(_en.scanScreenActionChoosePhotos));
        expect(_retry, findsNothing);

        // Act: analyse the pages; the request fails.
        await tapAndSettle(tester, _analysePages);

        // Assert: the scan copy, not the rules-fallback copy, with the
        // pages still listed and no menu opened.
        expect(server.requests, hasLength(1));
        expect(find.text(_unreachableCopy), findsOneWidget);
        expect(_unreachableCopy, _en.scanScreenFailureBackendUnreachable);
        expect(find.text(_en.analysisBackendUnreachable), findsNothing);
        expect(find.text(_en.scanScreenPageCount(2, 6)), findsOneWidget);
        expect(find.text(_en.scanScreenPageLabel(1)), findsOneWidget);
        expect(find.text(_en.scanScreenPageLabel(2)), findsOneWidget);
        expect(find.byType(DishCard), findsNothing);
        // One primary button, now reading Try again (#587).
        expect(_retry, findsOneWidget);
        expect(_analysePages, findsNothing);
        expect(find.text(_en.actionRetry), findsOneWidget);

        // Act: Retry while the request still drops.
        await tapAndSettle(tester, _retry);

        // Assert: the same two pages were sent again, and the same copy
        // and pages are still there.
        expect(server.requests, hasLength(2));
        final pages = server.requests[1].pages;
        expect(pages, hasLength(2));
        expect(pages[0].bytes, orderedEquals(whitePngBytes));
        expect(pages[1].bytes, orderedEquals(blackPngBytes));
        expect(find.text(_unreachableCopy), findsOneWidget);
        expect(find.text(_en.scanScreenPageCount(2, 6)), findsOneWidget);

        // Act: the connection is back; Retry once more.
        server.enqueueRead(2);
        await tapAndSettle(tester, _retry);

        // Assert: the menu opens with the transcribed dishes.
        expect(server.requests, hasLength(3));
        expect(find.byType(DishCard), findsNWidgets(2));
        expect(find.text(scannedReplyDishNames[0]), findsOneWidget);
        expect(find.text(scannedReplyDishNames[1]), findsOneWidget);
        expect(find.text(_en.scannedMenuViewPages), findsOneWidget);
      },
    );
  });
}
