// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §6.2, §18.4; issue
// #568, D23): the journey of a photographed menu whose first reading is
// replaced by the server's better one. A photo is read, its first dishes
// show at once under one quiet line, the user names the scan, the better
// reading arrives and the dishes change in place under a notice, and the
// Recent tab lists the scan once, under the user's name for it.
//
// The real scan path and the real status client run over a scripted
// `POST /v1/scan` and `GET /v1/scan/improvements/{id}`, as in
// `scan_photo_flow_test.dart`. The status is asked for after 20 real
// seconds: the integration binding's timers are real, so this flow waits
// once, for one check.
//
// The quiet line's orbit repeats while the reading is made, so this flow
// pumps single frames until the line is gone, then settles (CLAUDE.md's
// D29 trap).

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/widgets/dish_card.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Gives the surface a phone-tall viewport, so a lazy `ListView` builds
/// every card (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Pumps single frames, [steps] of [step] each: the loader never settles.
Future<void> _pumpFrames(
  WidgetTester tester, {
  int steps = 10,
  Duration step = const Duration(milliseconds: 100),
}) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(step);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Scan improved flow', () {
    testWidgets(
      'the first reading shows at once, the better one replaces it, and '
      'Recent lists the scan once under its name',
      (tester) async {
        // Setup: one dish at once, a better reading of three queued behind.
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        final server = FlowScanServer()
          ..enqueueRead(1, improvementId: 'job-568')
          ..enqueueImprovedRead(3);
        wireScanServer(fakes, server);
        fakes.pagePicker.images = [
          ScannedPage(mimeType: ScannedPage.png, bytes: whitePngBytes),
        ];
        await pumpApp(tester, fakes);

        // Act: photograph the page and analyse it.
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePages));
        await tapAndSettle(tester, find.text(_en.scanScreenActionChoosePhotos));
        await tester.tap(
          find.widgetWithText(FilledButton, _en.scanScreenAnalysePages),
        );
        await _pumpFrames(tester);

        // Assert: the first reading at once, under the quiet line.
        expect(find.byType(DishCard), findsOneWidget);
        // In the card; the header is named by the one dish too (#609).
        expect(
          find.descendant(
            of: find.byType(DishCard),
            matching: find.text(scannedReplyDishNames[0]),
          ),
          findsOneWidget,
        );
        expect(find.text(_en.scanImprovingLine), findsOneWidget);
        expect(find.text(_en.scanImprovedNotice), findsNothing);

        // Act: name the scan while the better reading is made.
        await tester.tap(find.byTooltip(_en.actionMoreMenuOptions));
        await _pumpFrames(tester, steps: 5);
        await tester.tap(find.text(_en.menuRenameAction));
        await _pumpFrames(tester, steps: 5);
        await tester.enterText(
          find.byKey(const ValueKey('menuRenameName')),
          'Café Noam',
        );
        await tester.enterText(
          find.byKey(const ValueKey('menuRenameCity')),
          'Haifa',
        );
        await tester.tap(find.byKey(const ValueKey('menuRenameSave')));
        await _pumpFrames(tester, steps: 5);
        expect(find.text('Café Noam'), findsOneWidget);

        // Act: the first check, 20 s after the menu opened.
        await tester.pump(const Duration(seconds: 21));
        await _pumpFrames(tester);
        await tester.pumpAndSettle();

        // Assert: the dishes changed in place, the line went, one notice.
        expect(server.improvementChecks, <String>['job-568']);
        expect(find.text(_en.scanImprovingLine), findsNothing);
        expect(find.text(_en.scanImprovedNotice), findsOneWidget);
        expect(find.byType(DishCard), findsNWidgets(3));
        for (final name in scannedReplyDishNames.take(3)) {
          expect(find.text(name), findsOneWidget);
        }
        expect(find.text('Café Noam'), findsOneWidget);

        // Act: back to the Scan tab, then to Recent.
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapAndSettle(tester, navDestination(_en.navSaved));

        // Assert: one row for the scan, under the user's name and city.
        expect(find.text('Café Noam'), findsOneWidget);
        expect(
          find.textContaining(_en.sourceWithCity(_en.sourceScanned, 'Haifa')),
          findsOneWidget,
        );
        expect(await fakes.visitHistory.entries(), hasLength(1));

        // Assert: nothing more is asked once the reading is done.
        expect(server.improvementChecks, hasLength(1));
      },
    );
  });
}
