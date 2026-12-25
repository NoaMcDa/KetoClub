// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4, D107; issue
// #850): the journey of photographing a menu in a build whose server has
// hard-to-read photographs copied by a company's model. The first time, a
// question names the company before anything is sent. After "OK" the request
// names the same one, and the dishes come back judged, one of them with the
// stronger note to check it on the menu and the other with the usual one.
// After "only on Komeet's server" the request names nobody. A build that names
// nobody asks and sends nothing of it.
//
// The real scan path runs — `di.dart`'s `scannedClassifierFor`, the router
// and `BackendScannedMenuClassifier`; only `POST /v1/scan` at the far end is
// scripted. No model is asked, and the company and the menu are invented.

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
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The company this build names, which exists nowhere.
const String _company = 'Example AI';

/// The Analyse-pages button on the Scan tab.
Finder get _analysePages =>
    find.widgetWithText(FilledButton, _en.scanScreenAnalysePages);

/// A dish of the one photographed page, with no price (D106).
Dish _dish(String id, String name, String description, {bool unsure = false}) =>
    Dish(
      id: id,
      name: name,
      description: description,
      price: 0,
      options: const <DishOption>[],
      page: 1,
      unsure: unsure,
      copied: true,
    );

/// The menu the server answers with.
Menu _readMenu() => Menu(
  venueRef: const VenueRef(source: MenuSource.scan, platformId: '0badcafe'),
  currency: 'ILS',
  fetchedAt: FlowFakeClock().now(),
  categories: [
    MenuCategory(
      id: 'scanned-1',
      name: 'עיקריות',
      dishes: [
        _dish('p1', 'פילה סלמון', 'חמאת לימון, שעועית ירוקה'),
        _dish('p2', 'ספגטי ברוטב', 'עגבניות, בזיליקום', unsure: true),
      ],
    ),
  ],
);

/// The verdicts on [_readMenu]'s dishes, in menu order.
const List<AnalysedDish> _verdicts = <AnalysedDish>[
  AnalysedDish(
    dishId: 'p1',
    name: 'פילה סלמון',
    verdict: DishVerdict.orderAsIs,
    why: 'Nothing in the dish text points to carbs.',
  ),
  AnalysedDish(
    dishId: 'p2',
    name: 'ספגטי ברוטב',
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

/// Opens the Scan tab and photographs one page.
Future<void> _photograph(WidgetTester tester, FakeAppDependencies fakes) async {
  fakes.pagePicker.photos = [
    ScannedPage(mimeType: ScannedPage.png, bytes: whitePngBytes),
  ];
  await tapAndSettle(tester, navDestination(_en.navScan));
  await tapAndSettle(tester, find.text(_en.scanScreenModePages));
  await tapAndSettle(tester, find.text(_en.scanScreenActionTakePhoto));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('A scan whose photographs a company copies (D107)', () {
    testWidgets('asks before sending, and shows the dishes', (tester) async {
      // Setup
      _useTallSurface(tester);
      final fakes = FakeAppDependencies();
      final server = FlowScanServer()
        ..enqueueMenu(
          _readMenu(),
          _verdicts,
          extra: const <String, Object?>{
            'doubtfulPages': <int>[1],
          },
        );
      wireScanServer(fakes, server, photosProvider: _company);
      await pumpApp(tester, fakes);

      // Act: photograph a page and analyse it.
      await _photograph(tester, fakes);
      await tapAndSettle(tester, _analysePages);

      // Assert: the question names the company, with nothing sent.
      expect(find.text(_en.photosQuestionTitle(_company)), findsOneWidget);
      expect(find.text(_en.photosQuestionBody(_company)), findsOneWidget);
      expect(server.requests, isEmpty);

      // Act
      await tapAndSettle(tester, find.text(_en.photosQuestionAllow));

      // Assert: one request, which names the company the person agreed to.
      expect(server.requests.single.provider, _company);

      // Assert: the dishes with their verdicts, a note on each to check it,
      // and the notice that one may be missing.
      expect(find.byType(DishCard), findsNWidgets(2));
      expect(find.text('פילה סלמון'), findsOneWidget);
      expect(find.text('ספגטי ברוטב'), findsOneWidget);
      expect(
        tester
            .widgetList<StatusBadge>(find.byType(StatusBadge))
            .map((badge) => badge.verdict),
        [DishVerdict.orderAsIs, DishVerdict.nonKeto],
      );
      expect(find.text(_en.dishCardUnsure), findsOneWidget);
      expect(find.text(_en.dishCardCopied), findsOneWidget);
      expect(find.text(_en.scannedMenuPhotoDoubtful), findsOneWidget);
    });

    testWidgets("only on Komeet's server names nobody, and is remembered", (
      tester,
    ) async {
      // Setup
      _useTallSurface(tester);
      final fakes = FakeAppDependencies();
      final server = FlowScanServer()..enqueueMenu(_readMenu(), _verdicts);
      wireScanServer(fakes, server, photosProvider: _company);
      await pumpApp(tester, fakes);

      // Act
      await _photograph(tester, fakes);
      await tapAndSettle(tester, _analysePages);
      await tapAndSettle(tester, find.text(_en.photosQuestionServerOnly));

      // Assert
      expect(server.requests.single.provider, isNull);
      expect(find.byType(DishCard), findsNWidgets(2));
      final settings = await fakes.settingsStore.read();
      expect(settings.photosAnswerFor(_company), isFalse);
    });

    testWidgets('a build that names nobody asks and sends no company', (
      tester,
    ) async {
      // Setup
      _useTallSurface(tester);
      final fakes = FakeAppDependencies();
      final server = FlowScanServer()..enqueueMenu(_readMenu(), _verdicts);
      wireScanServer(fakes, server);
      await pumpApp(tester, fakes);

      // Act
      await _photograph(tester, fakes);
      expect(find.text(_en.scanScreenDisclosure), findsOneWidget);
      await tapAndSettle(tester, _analysePages);

      // Assert
      expect(find.byType(AlertDialog), findsNothing);
      expect(server.requests.single.provider, isNull);
      expect(find.byType(DishCard), findsNWidgets(2));
    });
  });
}
