// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D22, D33;
// issue #565): the journey of photographing two menu pages on the Scan tab
// when the second photograph is too small to read well. The server still
// answers the dishes of both pages, names page 2 in `tooSmallPages`, and the
// menu screen says so with one action that takes the user back to the Scan
// tab, where both pages are still waiting to be retaken, the small one
// marked (#588). A lone photo too small to give any dish is the server's
// 422 `tooSmall`, which the Scan tab says in its own words; a page nothing
// was read from is named, and taking it again marks it too. A page nothing
// could be read from and a notice open no menu and say what to do (D111).
//
// The real scan path runs — `di.dart`'s `scannedClassifierFor`, the router
// and `BackendScannedMenuClassifier`; only `POST /v1/scan` at the far end is
// scripted (`FlowScanServer.enqueueMenu`).

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/utils/text_normaliser.dart';
import 'package:ketoclub/widgets/dish_card.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// A dish as the server's reader returns it: no price, and its page.
Dish _dish(String id, String name, String description, int page) => Dish(
  id: id,
  name: name,
  description: description,
  price: 0,
  options: const <DishOption>[],
  page: page,
);

/// The menu the server read: one dish from each page, addressed by its
/// fingerprint as the server's reader addresses a scan.
Menu _readMenu() {
  final categories = <MenuCategory>[
    MenuCategory(
      id: 'scanned-1',
      name: 'Mains',
      dishes: [
        _dish('t1', 'Grilled salmon', 'Lemon butter, green beans', 1),
        _dish('t2', 'Smash burger', 'Brioche bun, fries', 2),
      ],
    ),
  ];
  final fetchedAt = FlowFakeClock().now();
  final provisional = Menu(
    venueRef: const VenueRef(source: MenuSource.scan, platformId: 'pending'),
    currency: 'ILS',
    fetchedAt: fetchedAt,
    categories: categories,
  );
  final fingerprint = TextNormaliser.menuFingerprint(provisional);
  return Menu(
    venueRef: VenueRef(
      source: MenuSource.scan,
      platformId: fingerprint.toRadixString(16).padLeft(8, '0'),
    ),
    currency: 'ILS',
    fetchedAt: fetchedAt,
    categories: categories,
  );
}

/// Keton's verdicts on [_readMenu]'s dishes.
const List<AnalysedDish> _verdicts = <AnalysedDish>[
  AnalysedDish(
    dishId: 't1',
    name: 'Grilled salmon',
    verdict: DishVerdict.orderAsIs,
    why: 'Nothing in the dish text points to carbs.',
  ),
  AnalysedDish(
    dishId: 't2',
    name: 'Smash burger',
    verdict: DishVerdict.modifiable,
    why: 'The bun and the fries are carbs.',
    modification: 'Ask for it without the bun and swap the fries for salad.',
  ),
];

/// Gives the surface a phone-tall viewport, so the lazy list builds every
/// card (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('A scan with a page too small to read well (#565)', () {
    testWidgets(
      "shows the notice, still lists every page's dishes, and goes back to "
      'the Scan tab to retake the page',
      (tester) async {
        // Setup: a server that reads both pages but finds page 2 too small.
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        final server = FlowScanServer()
          ..enqueueMenu(
            _readMenu(),
            _verdicts,
            extra: const <String, Object?>{
              'tooSmallPages': <int>[2],
            },
          );
        wireScanServer(fakes, server);
        await pumpApp(tester, fakes);

        // Act: photograph two pages and analyse them.
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePages));
        fakes.pagePicker.photos = [
          ScannedPage(mimeType: ScannedPage.png, bytes: whitePngBytes),
        ];
        await tapAndSettle(tester, find.text(_en.scanScreenActionTakePhoto));
        fakes.pagePicker.photos = [
          ScannedPage(mimeType: ScannedPage.png, bytes: blackPngBytes),
        ];
        await tapAndSettle(tester, find.text(_en.scanScreenActionTakePhoto));
        await tapAndSettle(
          tester,
          find.widgetWithText(FilledButton, _en.scanScreenAnalysePages),
        );

        // Assert: one request, and the notice naming page 2.
        expect(server.requests, hasLength(1));
        expect(find.text(_en.scannedMenuPagesTooSmall(1, '2')), findsOneWidget);

        // Assert: the dishes of both pages are still listed.
        expect(find.byType(DishCard), findsNWidgets(2));
        expect(find.text('Grilled salmon'), findsOneWidget);
        expect(find.text('Smash burger'), findsOneWidget);

        // Act: take the page again.
        await tapAndSettle(tester, find.text(_en.scannedMenuRetakeAction));

        // Assert: back on the Scan tab, both pages still there to retake,
        // and page 2, the one to take again, marked (#588).
        expect(find.text(_en.scanScreenPageCount(2, 6)), findsOneWidget);
        expect(find.text(_en.scannedMenuPagesTooSmall(1, '2')), findsNothing);
        expect(find.text(_en.scanScreenPageMarkTooSmall), findsOneWidget);
        final mark = tester.getTopLeft(
          find.text(_en.scanScreenPageMarkTooSmall),
        );
        expect(
          mark.dy,
          greaterThan(
            tester.getTopLeft(find.text(_en.scanScreenPageLabel(2))).dy,
          ),
        );
      },
    );

    testWidgets(
      'a lone photo too small to read says so on the Scan tab and marks it '
      '(#588)',
      (tester) async {
        // Setup: the server's 422 for a photo too small to read any dish.
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        final server = FlowScanServer()
          ..enqueueFailure(
            'tooSmall',
            422,
            extra: const <String, Object?>{
              'tooSmallPages': <int>[1],
            },
          );
        wireScanServer(fakes, server);
        await pumpApp(tester, fakes);

        // Act: photograph one page and analyse it.
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePages));
        fakes.pagePicker.photos = [
          ScannedPage(mimeType: ScannedPage.png, bytes: whitePngBytes),
        ];
        await tapAndSettle(tester, find.text(_en.scanScreenActionTakePhoto));
        await tapAndSettle(
          tester,
          find.widgetWithText(FilledButton, _en.scanScreenAnalysePages),
        );

        // Assert: the advice to take it again, not "no dishes", said once
        // (#627: the one page's row does not repeat the notice), and no
        // menu opened.
        expect(server.requests, hasLength(1));
        expect(find.text(_en.scanScreenFailureTooSmall(1)), findsOneWidget);
        expect(find.text(_en.scanScreenFailureNoDishesFound), findsNothing);
        expect(find.text(_en.scanScreenPageMarkTooSmall), findsNothing);
        expect(find.byType(DishCard), findsNothing);
        expect(find.text(_en.actionRetry), findsNothing);
      },
    );

    testWidgets(
      'a page nothing was read from is named, the dishes of the pages read '
      'are listed, and Take again marks it on the Scan tab (#588)',
      (tester) async {
        // Setup: a server that read page 1 and nothing from page 2.
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        final menu = _readMenu();
        final pageOne = Menu(
          venueRef: menu.venueRef,
          currency: menu.currency,
          fetchedAt: menu.fetchedAt,
          categories: <MenuCategory>[
            MenuCategory(
              id: 'scanned-1',
              name: 'Mains',
              dishes: menu.categories.single.dishes.sublist(0, 1),
            ),
          ],
        );
        final server = FlowScanServer()
          ..enqueueMenu(
            pageOne,
            _verdicts.sublist(0, 1),
            extra: const <String, Object?>{
              'unreadPages': <int>[2],
            },
          );
        wireScanServer(fakes, server);
        await pumpApp(tester, fakes);

        // Act: photograph two pages and analyse them.
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePages));
        for (final bytes in [whitePngBytes, blackPngBytes]) {
          fakes.pagePicker.photos = [
            ScannedPage(mimeType: ScannedPage.png, bytes: bytes),
          ];
          await tapAndSettle(tester, find.text(_en.scanScreenActionTakePhoto));
        }
        await tapAndSettle(
          tester,
          find.widgetWithText(FilledButton, _en.scanScreenAnalysePages),
        );

        // Assert: the unread page named, and page 1's dish.
        expect(find.text(_en.scannedMenuPagesUnread(1, '2')), findsOneWidget);
        expect(find.byType(DishCard), findsOneWidget);
        // In the card; the header is named by the one dish too (#609).
        expect(
          find.descendant(
            of: find.byType(DishCard),
            matching: find.text('Grilled salmon'),
          ),
          findsOneWidget,
        );

        // Act: take it again.
        await tapAndSettle(tester, find.text(_en.scannedMenuRetakeAction));

        // Assert: back on the Scan tab with page 2 marked.
        expect(find.text(_en.scanScreenPageCount(2, 6)), findsOneWidget);
        expect(find.text(_en.scanScreenPageMarkUnread), findsOneWidget);
      },
    );

    for (final (name, extra, message) in <(String, bool, String)>[
      (
        'a page nothing could be read from',
        false,
        _en.scanScreenFailureNoText(1),
      ),
      ('a notice', true, _en.scanScreenFailureNotAMenu(1)),
    ]) {
      testWidgets(
        '$name opens no menu and says how to take it again, and the new photo '
        'opens the menu (D111)',
        (tester) async {
          // Setup: the server's 422, then its reading of a better photo.
          _useTallSurface(tester);
          final fakes = FakeAppDependencies();
          final server = FlowScanServer()
            ..enqueueFailure(
              extra ? 'noDishesFound' : 'noText',
              422,
              extra: <String, Object?>{if (extra) 'notAMenu': true},
            )
            ..enqueueMenu(_readMenu(), _verdicts);
          wireScanServer(fakes, server);
          await pumpApp(tester, fakes);

          // Act: photograph the page and analyse it.
          await tapAndSettle(tester, navDestination(_en.navScan));
          await tapAndSettle(tester, find.text(_en.scanScreenModePages));
          fakes.pagePicker.photos = [
            ScannedPage(mimeType: ScannedPage.png, bytes: whitePngBytes),
          ];
          await tapAndSettle(tester, find.text(_en.scanScreenActionTakePhoto));
          await tapAndSettle(
            tester,
            find.widgetWithText(FilledButton, _en.scanScreenAnalysePages),
          );

          // Assert: what to do, and nothing opened to put on the map.
          expect(find.text(message), findsOneWidget);
          expect(find.byType(DishCard), findsNothing);
          expect(find.text(_en.scanScreenPageCount(1, 6)), findsOneWidget);

          // Act: take the page out, photograph the menu and analyse that.
          await tapAndSettle(
            tester,
            find.byTooltip(_en.scanScreenRemovePage(1)),
          );
          fakes.pagePicker.photos = [
            ScannedPage(mimeType: ScannedPage.png, bytes: blackPngBytes),
          ];
          await tapAndSettle(tester, find.text(_en.scanScreenActionTakePhoto));
          expect(find.text(message), findsNothing);
          await tapAndSettle(
            tester,
            find.widgetWithText(FilledButton, _en.scanScreenAnalysePages),
          );

          // Assert: the menu is open.
          expect(server.requests, hasLength(2));
          expect(find.byType(DishCard), findsNWidgets(2));
        },
      );
    }
  });
}
