// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D15, D18, D32,
// D33; issues #506, #557): nothing on the device reads a photograph, and a
// KetoClub server with no Tesseract cannot read one either (D33), so the
// Scan tab says reading photographs and PDFs is not available yet — and
// pasting a menu's text still works.
//
// A build with no backend shows the sentence in place of the pickers, sends
// nothing, and classifies a pasted menu with the real rule engine. A build
// with a backend offers the pickers, sends the pages to `POST /v1/scan`
// once, and shows the same sentence when the server answers 503
// `notConfigured`, with the pages kept and no Retry: trying again cannot
// help until the server has Tesseract.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/di.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/rules_reason_banner.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Analyse-pages button on the Scan tab.
Finder get _analysePages =>
    find.widgetWithText(FilledButton, _en.scanScreenAnalysePages);

/// The Analyse button of the paste mode.
Finder get _analyseText => find.widgetWithText(FilledButton, _en.scanAnalyse);

/// Any Retry, of any button (#587).
Finder get _retry => find.text(_en.actionRetry);

/// The pasted menu: a dish the rule engine places as it is, and one it
/// places with a change, in Hebrew, a language an engine answers (D40).
const String _pasted =
    'סטייק בחמאת עשבים 42 ₪\n'
    'סינטה עם צ׳יפס 45 NIS';

/// Gives the surface a phone-tall viewport, so a lazy `ListView` builds
/// every card (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Scan not available flow (D32)', () {
    testWidgets(
      'with no backend, the pages mode says reading photographs is not '
      'available yet and offers no picker, and a pasted menu is classified '
      'by the rules with nothing sent',
      (tester) async {
        // Setup: a build with no backend, wired as `di.dart` wires it:
        // the router in front of a backend client with no URL, which
        // answers notConfigured without any I/O, and the real rule engine.
        _useTallSurface(tester);
        final requests = <http.Request>[];
        final fakes = FakeAppDependencies();
        await fakes.settingsStore.write(
          const AppSettings(disclosureSeen: true),
        );
        fakes.classifierOverride = menuClassifierFor(
          backendBase: null,
          client: MockClient((request) async {
            requests.add(request);
            return http.Response('unexpected', 599);
          }),
          installIdStore: FlowFakeInstallIdStore(),
          heuristic: HeuristicMenuClassifier(clock: fakes.clock),
          connectivity: fakes.connectivity,
        );
        await pumpApp(tester, fakes);

        // Act: open the Scan tab's pages mode.
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePages));

        // Assert: the sentence, and nothing to pick pages with.
        expect(find.text(_en.scanScreenPhotosNotAvailable), findsOneWidget);
        expect(find.text(_en.scanScreenActionTakePhoto), findsNothing);
        expect(find.text(_en.scanScreenActionChoosePhotos), findsNothing);
        expect(find.text(_en.scanScreenActionChoosePdf), findsNothing);
        expect(_analysePages, findsNothing);
        expect(fakes.pagePicker.calls, isEmpty);
        expect(fakes.scannedClassifier.calls, isEmpty);

        // Act: paste the menu's text instead, as the sentence suggests.
        await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
        await enterText(tester, _pasted);
        await tapAndSettle(tester, _analyseText);

        // Assert: the rule engine's verdicts, saying why no model was
        // asked, and no request of any kind left the device.
        expect(find.byType(DishCard), findsNWidgets(2));
        expect(find.text('סטייק בחמאת עשבים'), findsOneWidget);
        expect(find.text('סינטה עם צ׳יפס'), findsOneWidget);
        expect(find.byType(RulesReasonBanner), findsOneWidget);
        expect(find.text(_en.analysisNotConfigured), findsOneWidget);
        expect(requests, isEmpty);
      },
    );

    testWidgets(
      'with a backend that cannot read pages yet, the pages are sent once, '
      'the same sentence shows, the pages are kept and there is no Retry',
      (tester) async {
        // Setup: the real scan path over a server answering 503
        // notConfigured, as one with no Tesseract does (D33, #506).
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        final server = FlowScanServer();
        wireScanServer(fakes, server);
        fakes.pagePicker.images = [
          ScannedPage(mimeType: ScannedPage.png, bytes: whitePngBytes),
          ScannedPage(mimeType: ScannedPage.png, bytes: blackPngBytes),
        ];
        await pumpApp(tester, fakes);
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePages));

        // Assert: a build with a backend offers the pickers, and says
        // nothing is unavailable before it has asked.
        expect(find.text(_en.scanScreenPhotosNotAvailable), findsNothing);
        expect(find.text(_en.scanScreenActionChoosePhotos), findsOneWidget);

        // Act: choose the photos and analyse them.
        await tapAndSettle(tester, find.text(_en.scanScreenActionChoosePhotos));
        await tapAndSettle(tester, _analysePages);

        // Assert: one request, to KetoClub's server, with both pages.
        expect(server.requests, hasLength(1));
        expect(server.requests.single.pages, hasLength(2));

        // Assert: the sentence, the pages still listed, no menu opened,
        // and no Retry to send them again.
        expect(find.text(_en.scanScreenPhotosNotAvailable), findsOneWidget);
        expect(find.text(_en.scanScreenPageCount(2, 6)), findsOneWidget);
        expect(find.byType(DishCard), findsNothing);
        expect(_retry, findsNothing);

        // Act: the notice's own way out, pasting the text (#587).
        await tapAndSettle(
          tester,
          find.descendant(
            of: find.byType(AppNotice),
            matching: find.text(_en.scanScreenModePaste),
          ),
        );

        // Assert: the paste mode is open.
        expect(_analyseText, findsOneWidget);
      },
    );
  });
}
