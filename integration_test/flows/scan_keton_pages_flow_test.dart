// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D22, D33;
// issue #506): the journey of photographing two menu pages on the Scan tab,
// having KetoClub's server read them with no tokens and classify them with
// Keton, and seeing the dishes grouped by the page each was read from, with
// Keton's verdicts and its engine chip.
//
// The real scan path runs — `di.dart`'s `scannedClassifierFor`, the router
// and `BackendScannedMenuClassifier`; only `POST /v1/scan` at the far end is
// scripted (`FlowScanServer.enqueueMenu`), answering exactly the body the
// server's reader returns: a `scan/<fingerprint hex>` menu with each dish's
// page and price 0, and Keton's analysis under the request's options.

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
import 'package:ketoclub/widgets/rules_reason_banner.dart';
import 'package:ketoclub/widgets/scanned_page_chips.dart';
import 'package:ketoclub/widgets/scanned_page_header.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Analyse-pages button on the Scan tab.
Finder get _analysePages =>
    find.widgetWithText(FilledButton, _en.scanScreenAnalysePages);

/// The chip labelled [label] in the menu's page chip row (issue #296).
Finder _pageChip(String label) => find.descendant(
  of: find.byType(ScannedPageChips),
  matching: find.text(label),
);

/// A dish as the server's reader returns it: no price, and its page.
Dish _dish(String id, String name, String description, int page) => Dish(
  id: id,
  name: name,
  description: description,
  price: 0,
  options: const <DishOption>[],
  page: page,
);

/// The menu the server read from the two pages: a heading on each page,
/// two dishes under it, addressed by its fingerprint as the server's
/// reader (and the app's own paste reader) addresses a scan. The
/// descriptions are Hebrew, so the menu is in a language an engine answers
/// (D40).
Menu _readMenu() {
  final categories = <MenuCategory>[
    MenuCategory(
      id: 'scanned-1',
      name: 'Mains',
      dishes: [
        _dish('v1', 'Grilled salmon', 'חמאת לימון, שעועית ירוקה', 1),
        _dish('v2', 'Smash burger', 'לחמניית בריוש, צ׳יפס', 1),
      ],
    ),
    MenuCategory(
      id: 'scanned-2',
      name: 'Pasta',
      dishes: [
        _dish('v3', 'Lamb chops', 'רוזמרין, שום', 2),
        _dish('v4', 'Spaghetti carbonara', 'ביצה, פקורינו, גואנצ׳לה', 2),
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

/// Keton's verdicts on [_readMenu]'s dishes, in menu order.
const List<AnalysedDish> _ketonVerdicts = <AnalysedDish>[
  AnalysedDish(
    dishId: 'v1',
    name: 'Grilled salmon',
    verdict: DishVerdict.orderAsIs,
    why: 'Nothing in the dish text points to carbs.',
  ),
  AnalysedDish(
    dishId: 'v2',
    name: 'Smash burger',
    verdict: DishVerdict.modifiable,
    why: 'The bun and the fries are carbs.',
    modification: 'Ask for it without the bun and swap the fries for salad.',
  ),
  AnalysedDish(
    dishId: 'v3',
    name: 'Lamb chops',
    verdict: DishVerdict.orderAsIs,
    why: 'Nothing in the dish text points to carbs.',
  ),
  AnalysedDish(
    dishId: 'v4',
    name: 'Spaghetti carbonara',
    verdict: DishVerdict.nonKeto,
    why: 'Built on pasta.',
  ),
];

/// Gives the surface a phone-tall viewport, so a lazy `ListView` builds
/// every card (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Scan pages read with no tokens and classified by Keton (D33)', () {
    testWidgets(
      'two photographed pages come back as dishes grouped by page, with '
      "Keton's verdicts and its chip",
      (tester) async {
        // Setup: the real scan path over a server whose reader answers two
        // pages of dishes, classified by Keton.
        _useTallSurface(tester);
        final fakes = FakeAppDependencies();
        final server = FlowScanServer()
          ..enqueueMenu(_readMenu(), _ketonVerdicts);
        wireScanServer(fakes, server);
        await pumpApp(tester, fakes);

        // Act: open the Scan tab and photograph two pages.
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

        // Assert: both photographs are pages of the scan.
        expect(fakes.pagePicker.calls, ['takePhoto', 'takePhoto']);
        expect(find.text(_en.scanScreenPageCount(2, 6)), findsOneWidget);

        // Act: analyse them.
        await tapAndSettle(tester, _analysePages);

        // Assert: one request to KetoClub's server, both pages in the order
        // they were taken.
        expect(server.requests, hasLength(1));
        final pages = server.requests.single.pages;
        expect(pages[0].bytes, orderedEquals(whitePngBytes));
        expect(pages[1].bytes, orderedEquals(blackPngBytes));

        // Assert: every dish the server read, under the page it was read
        // from, and the neutral line saying where the dishes came from.
        expect(find.byType(DishCard), findsNWidgets(4));
        for (final name in [
          'Grilled salmon',
          'Smash burger',
          'Lamb chops',
          'Spaghetti carbonara',
        ]) {
          expect(find.text(name), findsOneWidget);
        }
        expect(find.byType(ScannedPageHeader), findsNWidgets(2));
        expect(find.text(_en.scannedPageHeader(1, 2)), findsOneWidget);
        expect(find.text(_en.scannedPageHeader(2, 2)), findsOneWidget);
        expect(find.text(_en.scannedMenuViewPages), findsOneWidget);
        expect(find.textContaining('₪'), findsNothing);

        // Assert: Keton's verdicts, and its chip with the version stamped,
        // with no rules chip or rules banner.
        final verdicts = tester
            .widgetList<StatusBadge>(find.byType(StatusBadge))
            .map((badge) => badge.verdict)
            .toList();
        expect(verdicts, [
          DishVerdict.orderAsIs,
          DishVerdict.modifiable,
          DishVerdict.orderAsIs,
          DishVerdict.nonKeto,
        ]);
        expect(find.text('Keton'), findsOneWidget);
        expect(find.text(' 0.4'), findsOneWidget);
        expect(find.text(_en.engineChipRules), findsNothing);
        expect(
          find.descendant(
            of: find.byType(RulesReasonBanner),
            matching: find.byType(Text),
          ),
          findsNothing,
        );

        // Act: keep page 2 only.
        await tapAndSettle(tester, _pageChip(_en.scannedMenuPageLabel(2)));

        // Assert: only the second page's dishes, still Keton's.
        expect(find.byType(DishCard), findsNWidgets(2));
        expect(find.text('Lamb chops'), findsOneWidget);
        expect(find.text('Spaghetti carbonara'), findsOneWidget);
        expect(find.text('Grilled salmon'), findsNothing);
        expect(find.text(_en.scannedPageHeader(1, 2)), findsNothing);
      },
    );
  });
}
