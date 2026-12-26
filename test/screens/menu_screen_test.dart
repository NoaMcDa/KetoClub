import 'dart:async';
import 'dart:convert';
// `intl` (imported below for `DateFormat`) also declares its own
// `TextDirection` class (`LTR`/`RTL`/`UNKNOWN`), which otherwise wins over
// `dart:ui`'s `TextDirection` (lowercase `ltr`/`rtl`, the type
// `Directionality.of` actually returns) for the bare, unprefixed name —
// this prefix import is only for the one RTL test below that needs the
// real one.
import 'dart:ui' as ui;

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/screens/waiter_card_sheet.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/platform/menu_sharer.dart';
import 'package:ketoclub/services/platform/screen_brightness.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/services/venue/venue_ref_resolver.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/menu_share_text.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/analysis_progress_row.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/category_chips.dart';
import 'package:ketoclub/widgets/comet_landing.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/engine_chip.dart';
import 'package:ketoclub/widgets/failure_copy.dart';
import 'package:ketoclub/widgets/fetch_failure_action.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/menu_filters_row.dart';
import 'package:ketoclub/widgets/menu_search_field.dart';
import 'package:ketoclub/widgets/note_editor_sheet.dart';
import 'package:ketoclub/widgets/offline_banner.dart';
import 'package:ketoclub/widgets/restaurant_notices_row.dart';
import 'package:ketoclub/widgets/rules_reason_banner.dart';
import 'package:ketoclub/widgets/scanned_page_chips.dart';
import 'package:ketoclub/widgets/scanned_page_header.dart';
import 'package:ketoclub/widgets/scanned_pages_sheet.dart';
import 'package:ketoclub/widgets/skeletons.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';
import 'package:ketoclub/widgets/word_wrap_label.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_connectivity.dart';
import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_menu_sharer.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_screen_brightness.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';
import '../fakes/focus_ring_probe.dart';

/// The venue every test opens, unless a test builds its own.
const VenueRef _ref = VenueRef(source: MenuSource.wolt, platformId: 'v1');

/// The English strings a test can read expected copy from, computed the
/// same way the widget under test does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings for the one Locale('he') test.
final AppLocalizations _he = AppLocalizationsHe();

/// A minimal, valid [Dish] named [name].
Dish _dish(String name, {String id = 'd1'}) => Dish(
  id: id,
  name: name,
  description: '',
  price: 10,
  options: const <DishOption>[],
);

/// A minimal, valid [Menu] for [ref], containing [dishes] under one
/// category.
Menu _menuOf(
  List<Dish> dishes, {
  VenueRef ref = _ref,
  DateTime? fetchedAt,
  String? venueName,
}) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: fetchedAt ?? DateTime.utc(2026),
  venueName: venueName,
  categories: <MenuCategory>[
    MenuCategory(id: 'c1', name: 'Mains', dishes: dishes),
  ],
);

/// A verdict for [dish] with [verdict], requiring [modification] only when
/// [verdict] is [DishVerdict.modifiable].
AnalysedDish _verdictFor(
  Dish dish,
  DishVerdict verdict, {
  String? modification,
}) => AnalysedDish(
  dishId: dish.id,
  name: dish.name,
  verdict: verdict,
  why: 'why',
  modification: modification,
);

/// Builds the [MenuController] the widget under test is pumped over.
MenuController _controllerFor({
  required FakeMenuRepository repository,
  FakeMenuClassifier? classifier,
  FakeSettingsStore? settings,
  FakeNotesStore? notes,
  VisitHistoryStore history = const NoVisitHistoryStore(),
}) => MenuController(
  repository,
  classifier ?? FakeMenuClassifier(),
  settings ?? FakeSettingsStore(),
  notes ?? FakeNotesStore(),
  history,
);

/// Gives the test surface a phone-tall viewport for the rest of the test.
///
/// The default 800×600 surface fits the header, the verdict tiles, the
/// legend, the search field, the chip row and a category heading with
/// room for only one dish card underneath; a lazy [ListView] then never
/// builds the second card, and every `find` for it comes back empty. The
/// size is reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Opens the menu screen's collapsed Filters row (issue #234), behind
/// which the search field and the legend sit.
Future<void> _openFilters(WidgetTester tester) async {
  await tester.tap(find.text(_en.menuFilters));
  await tester.pumpAndSettle();
}

/// The search field's own [TextField].
final Finder _searchField = find.descendant(
  of: find.byType(MenuSearchField),
  matching: find.byType(TextField),
);

/// A 1×1 transparent PNG, so a page thumbnail decodes like a real one.
final Uint8List _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChw'
  'GA60e6kgAAAABJRU5ErkJggg==',
);

/// The reference a scanned menu in the "View pages" tests is read into.
const VenueRef _scanRef = VenueRef(
  source: MenuSource.scan,
  platformId: '19a3c0ffee0',
);

/// Two photographed pages and a PDF, the pages a scan was read from.
ScannedMenu _threePages() => ScannedMenu(
  pages: <ScannedPage>[
    ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
    ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
    ScannedPage(
      mimeType: ScannedPage.pdf,
      bytes: Uint8List.fromList(utf8.encode('%PDF-1.7')),
    ),
  ],
);

/// A controller whose repository serves a one-dish menu at [_scanRef].
MenuController _scanController() => _controllerFor(
  repository: FakeMenuRepository()
    ..stub(
      _scanRef,
      MenuFetched(
        menu: _menuOf([_dish('Grilled salmon')], ref: _scanRef),
        fromCache: true,
      ),
    ),
);

/// The menu header's title (issue #609).
String? _headerTitle(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(menuHeaderTitleKey)).data;

/// A dish named [name] printed on scanned [page] (null: unknown page).
Dish _pagedDish(String name, String id, int? page) => Dish(
  id: id,
  name: name,
  description: '',
  price: 10,
  options: const <DishOption>[],
  page: page,
);

/// A controller whose repository serves, at [ref] (default [_scanRef]), a
/// menu with two dishes on page 1, one on page 2 and one on no known page
/// (issue #296) — or [dishes] instead, when given.
MenuController _pagedScanController({
  VenueRef ref = _scanRef,
  List<Dish>? dishes,
}) => _controllerFor(
  repository: FakeMenuRepository()
    ..stub(
      ref,
      MenuFetched(
        menu: _menuOf(
          dishes ??
              [
                _pagedDish('Grilled salmon', 'p1a', 1),
                _pagedDish('Caesar salad', 'p1b', 1),
                _pagedDish('Ribeye', 'p2a', 2),
                _pagedDish('Mystery dish', 'pu', null),
              ],
          ref: ref,
        ),
        fromCache: true,
      ),
    ),
);

/// The header of scanned page [n] (issue #296).
Finder _pageHeader(int n) => find.byKey(ValueKey('scannedPageHeader-$n'));

/// The header of the dishes no scanned page was matched to (issue #296).
final Finder _unknownPageHeader = find.byKey(
  const ValueKey('scannedPageHeader-unknown'),
);

/// The chip labelled [label] inside the page chip row (issue #296).
Finder _pageChip(String label) => find.descendant(
  of: find.byType(ScannedPageChips),
  matching: find.text(label),
);

/// Pumps a [MenuScreen] for [ref] over [controller], inside a localised
/// [MaterialApp] with [controller] provided through `provider` — the
/// shape every test in this file uses.
Future<void> _pump(
  WidgetTester tester,
  MenuController controller, {
  VenueRef ref = _ref,
  Locale locale = const Locale('en'),
  ScreenBrightness? screenBrightness,
  Connectivity? connectivity,
  FakeExternalLinkOpener? externalLinkOpener,
  FakeMenuSharer? menuSharer,
  ThemeData? theme,
  VenueOpenHint? hint,
  ScannedPagesRegistry? scannedPages,
}) {
  _useTallSurface(tester);
  return tester.pumpWidget(
    MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: ChangeNotifierProvider<MenuController>.value(
        value: controller,
        // Keyed by ref so that a test pumping a second ref onto the same
        // tree slot (the platform-name loop test) mounts a fresh
        // MenuScreen — and so runs initState's open() again — rather
        // than Flutter updating the previous element in place.
        child: MenuScreen(
          key: ValueKey(ref.cacheKey),
          ref: ref,
          screenBrightness: screenBrightness ?? FakeScreenBrightness(),
          connectivity: connectivity ?? FakeConnectivity(),
          externalLinkOpener: externalLinkOpener ?? FakeExternalLinkOpener(),
          menuSharer: menuSharer ?? FakeMenuSharer(),
          hint: hint,
          scannedPages: scannedPages,
        ),
      ),
    ),
  );
}

/// Pumps a [MenuScreen] like [_pump], but with a route table that records
/// every pushed route name into [pushedNames] instead of building it — for
/// tests that tap an app bar action or check where a route push landed,
/// rather than reading the body.
Future<void> _pumpWithRoutes(
  WidgetTester tester,
  MenuController controller,
  List<String> pushedNames, {
  Connectivity? connectivity,
  FakeMenuSharer? menuSharer,
}) {
  _useTallSurface(tester);
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: ChangeNotifierProvider<MenuController>.value(
        value: controller,
        child: MenuScreen(
          ref: _ref,
          screenBrightness: FakeScreenBrightness(),
          connectivity: connectivity ?? FakeConnectivity(),
          externalLinkOpener: FakeExternalLinkOpener(),
          menuSharer: menuSharer ?? FakeMenuSharer(),
        ),
      ),
      onGenerateRoute: (settings) {
        pushedNames.add(settings.name ?? '');
        return MaterialPageRoute<void>(
          builder: (_) => const SizedBox.shrink(),
          settings: settings,
        );
      },
    ),
  );
}

/// Pumps a [MenuScreen] whose classifier announces [announces] and then
/// holds its answer until [gate] completes, and pumps on until the
/// screen shows the menu under a progress row (issue #65).
///
/// Plain `pump`s, never `pumpAndSettle`: the progress row's spinner
/// animates for as long as [gate] is open, so the tree never settles.
Future<void> _pumpWhileClassifying(
  WidgetTester tester, {
  required List<ClassifyingEngine> announces,
  required Future<void> gate,
  Locale locale = const Locale('en'),
}) async {
  final repository = FakeMenuRepository()
    ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
  final classifier = FakeMenuClassifier()
    ..announces = announces
    ..gate = gate;
  final controller = _controllerFor(
    repository: repository,
    classifier: classifier,
  );
  await _pump(tester, controller, locale: locale);
  // The first pump runs the post-frame open() and its microtasks up to
  // the gate; the second renders the frame that state produced.
  await tester.pump();
  await tester.pump();
}

void main() {
  group('MenuScreen', () {
    testWidgets('a failed fetch leaves a page with no Settings action and '
        'no overflow: neither has anything to act on (issue #606)', (
      tester,
    ) async {
      for (final reason in MenuFetchFailureReason.values) {
        // Arrange
        final ref = VenueRef(source: MenuSource.scan, platformId: '$reason');
        final repository = FakeMenuRepository()
          ..stub(ref, MenuFetchFailed(reason: reason));
        final controller = _controllerFor(repository: repository);

        // Act
        await _pump(tester, controller, ref: ref);
        await tester.pumpAndSettle();

        // Assert
        expect(find.byIcon(Icons.settings), findsNothing, reason: '$reason');
        expect(
          find.byTooltip(_en.actionMoreMenuOptions),
          findsNothing,
          reason: '$reason',
        );
      }
    });

    testWidgets('tapping the settings action of a loaded menu pushes the '
        'settings route', (tester) async {
      // Arrange
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
      final controller = _controllerFor(repository: repository);
      final pushedNames = <String>[];
      await _pumpWithRoutes(tester, controller, pushedNames);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();

      // Assert
      expect(pushedNames, contains('/settings'));
    });

    for (final entry in {
      'light': AppTheme.light(),
      'dark': AppTheme.dark(),
    }.entries) {
      testWidgets('build shows the loader strip saying menuLoading over '
          'three DishCardSkeletons under the ${entry.key} theme before the '
          'fetch resolves (issues #63, #451)', (tester) async {
        // Arrange
        final repository = FakeMenuRepository();
        final controller = _controllerFor(repository: repository);

        // Act: a single pumpWidget renders the first frame, built
        // before the post-frame callback's open() call has had a
        // chance to resolve — the fake repository answers on a
        // microtask, not this frame.
        await _pump(tester, controller, theme: entry.value);

        // Assert: the loader and the status on screen, over the
        // skeletons, announced once through the strip's Semantics label.
        expect(find.byType(KetoLoaderStrip), findsOneWidget);
        expect(find.byType(CometLanding), findsOneWidget);
        expect(find.byType(DishCardSkeleton), findsNWidgets(3));
        expect(find.bySemanticsLabel(_en.menuLoading), findsOneWidget);
        expect(find.text(_en.menuLoading), findsOneWidget);
        expect(find.byType(DishCard), findsNothing);
      });
    }

    group('progress while the menu is analysed (issue #65)', () {
      testWidgets(
        'while only the rules engine runs the screen says "Applying the '
        'rules"',
        (tester) async {
          // Arrange
          final gate = Completer<void>();

          // Act
          await _pumpWhileClassifying(
            tester,
            announces: const [ClassifyingEngine.rules],
            gate: gate.future,
          );

          // Assert
          expect(find.text(_en.menuProgressApplyingRules), findsOneWidget);
          expect(find.text(_en.menuProgressAnalysing), findsNothing);

          gate.complete();
          await tester.pumpAndSettle();
        },
      );

      testWidgets(
        'before any engine announces itself the screen says "Analysing the '
        'menu" and names no engine',
        (tester) async {
          // Arrange
          final gate = Completer<void>();

          // Act
          await _pumpWhileClassifying(
            tester,
            announces: const <ClassifyingEngine>[],
            gate: gate.future,
          );

          // Assert
          expect(find.text(_en.menuProgressAnalysing), findsOneWidget);
          expect(find.text(_en.menuProgressApplyingRules), findsNothing);

          gate.complete();
          await tester.pumpAndSettle();
        },
      );

      testWidgets('the progress row is gone once the analysis lands', (
        tester,
      ) async {
        // Arrange
        final gate = Completer<void>();
        await _pumpWhileClassifying(
          tester,
          announces: const [ClassifyingEngine.rules],
          gate: gate.future,
        );
        expect(find.text(_en.menuProgressApplyingRules), findsOneWidget);

        // Act
        gate.complete();
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.menuProgressApplyingRules), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(RulesReasonBanner), findsOneWidget);
      });

      testWidgets('the progress copy is Hebrew under the he locale', (
        tester,
      ) async {
        // Arrange
        final gate = Completer<void>();

        // Act
        await _pumpWhileClassifying(
          tester,
          announces: const [ClassifyingEngine.rules],
          gate: gate.future,
          locale: const Locale('he'),
        );

        // Assert
        expect(find.text(_he.menuProgressApplyingRules), findsOneWidget);
        expect(find.byType(AnalysisProgressRow), findsOneWidget);

        gate.complete();
        await tester.pumpAndSettle();
      });
    });

    group('a finished wait leaves the screen (issue #626)', () {
      for (final locale in const [Locale('en'), Locale('he')]) {
        final l10n = locale.languageCode == 'he' ? _he : _en;

        testWidgets('the rules strip is gone, by sight and by semantics, as '
            'soon as the result is on screen, even while the analysis is '
            'still being stored ($locale)', (tester) async {
          // Arrange: Komeet's server could not be reached, so the rules
          // answer; the cache write that follows is held open, as a slow
          // disk would hold it.
          final handle = tester.ensureSemantics();
          final classifierGate = Completer<void>();
          final saveGate = Completer<void>();
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])))
            ..saveAnalysisGate = saveGate.future;
          final classifier = FakeMenuClassifier()
            ..announces = const [ClassifyingEngine.rules]
            ..gate = classifierGate.future
            ..derivedEngine = const RulesEngine(
              reason: MenuAnalysisFailureReason.backendUnreachable,
            );
          final controller = _controllerFor(
            repository: repository,
            classifier: classifier,
          );
          await _pump(tester, controller, locale: locale);
          // Single frames: a loader never settles.
          await tester.pump();
          await tester.pump();
          expect(find.byType(KetoLoaderStrip), findsOneWidget);
          expect(
            find.bySemanticsLabel(l10n.menuProgressApplyingRules),
            findsOneWidget,
          );

          // Act: the rules answer; the write is still open.
          classifierGate.complete();
          await tester.pump();
          await tester.pump();

          // Assert: the result and its notice, and no wait beside them.
          expect(controller.phase, LoadPhase.settling);
          expect(controller.isLoading, isTrue);
          expect(find.byType(RulesReasonBanner), findsOneWidget);
          expect(find.byType(DishCard), findsOneWidget);
          expect(find.byType(KetoLoaderStrip), findsNothing);
          expect(find.byType(CometLanding), findsNothing);
          expect(find.byType(KitchenTalk), findsNothing);
          expect(find.text(l10n.menuProgressApplyingRules), findsNothing);
          expect(
            find.bySemanticsLabel(l10n.menuProgressApplyingRules),
            findsNothing,
          );
          expect(
            find.bySemanticsLabel(l10n.menuProgressAnalysing),
            findsNothing,
          );

          // Act: the write ends.
          saveGate.complete();
          await tester.pumpAndSettle();

          // Assert
          expect(controller.phase, LoadPhase.idle);
          expect(find.byType(KetoLoaderStrip), findsNothing);
          expect(find.byType(RulesReasonBanner), findsOneWidget);
          handle.dispose();
        });

        testWidgets('a failed fetch leaves no "Reading the menu" beside the '
            'failure, by sight or by semantics ($locale)', (tester) async {
          // Arrange: the fetch is held open, so the loader is on screen.
          final handle = tester.ensureSemantics();
          final loadGate = Completer<void>();
          final repository = FakeMenuRepository()
            ..stub(
              _ref,
              const MenuFetchFailed(
                reason: MenuFetchFailureReason.backendUnreachable,
              ),
            )
            ..loadGate = loadGate.future;
          final controller = _controllerFor(repository: repository);
          await _pump(tester, controller, locale: locale);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(KetoLoaderStrip), findsOneWidget);
          expect(find.bySemanticsLabel(l10n.menuLoading), findsOneWidget);

          // Act: the fetch fails.
          loadGate.complete();
          await tester.pump();
          await tester.pump();

          // Assert: the failure page alone, in the very next frame.
          expect(controller.fetchFailure, isNotNull);
          expect(find.byType(FetchFailureAction), findsOneWidget);
          expect(find.byType(KetoLoaderStrip), findsNothing);
          expect(find.byType(CometLanding), findsNothing);
          expect(find.byType(DishCardSkeleton), findsNothing);
          expect(find.text(l10n.menuLoading), findsNothing);
          expect(find.bySemanticsLabel(l10n.menuLoading), findsNothing);
          await tester.pumpAndSettle();
          expect(find.bySemanticsLabel(l10n.menuLoading), findsNothing);
          handle.dispose();
        });
      }
    });

    group('the header name on a phone (issue #625)', () {
      /// A name made of a paste's first two dishes, as long as they come.
      const derived =
          'Grilled chicken breast with roasted seasonal vegetables and '
          'tahini, Slow-cooked beef short rib with creamy polenta and '
          'red wine sauce';

      testWidgets('a long derived name holds to two lines and ends in an '
          'ellipsis, where it would have taken four', (tester) async {
        // Arrange: a 390px phone.
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = FakeMenuRepository()
          ..stub(
            _scanRef,
            MenuFetched(
              menu: _menuOf(
                [_dish('Steak')],
                ref: _scanRef,
                venueName: derived,
              ),
              fromCache: true,
            ),
          );
        final controller = _controllerFor(repository: repository);

        // Act
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ChangeNotifierProvider<MenuController>.value(
              value: controller,
              child: MenuScreen(
                ref: _scanRef,
                screenBrightness: FakeScreenBrightness(),
                connectivity: FakeConnectivity(),
                externalLinkOpener: FakeExternalLinkOpener(),
                menuSharer: FakeMenuSharer(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Assert
        final title = tester.widget<Text>(find.byKey(menuHeaderTitleKey));
        expect(title.data, derived);
        expect(title.maxLines, menuHeaderTitleMaxLines);
        expect(title.overflow, TextOverflow.ellipsis);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(menuHeaderTitleKey),
            matching: find.byType(RichText),
          ),
        );
        final lineHeight = paragraph.getFullHeightForCaret(
          const TextPosition(offset: 0),
        );
        expect(paragraph.didExceedMaxLines, isTrue);
        expect(
          paragraph.size.height,
          lessThanOrEqualTo(lineHeight * menuHeaderTitleMaxLines + 1),
        );
        expect(menuHeaderTitleMaxLines, 2);
      });

      testWidgets('a short name is drawn whole, on one line', (tester) async {
        // Arrange
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = FakeMenuRepository()
          ..stub(
            _ref,
            MenuFetched(menu: _menuOf([_dish('Steak')], venueName: 'Hamosad')),
          );
        final controller = _controllerFor(repository: repository);

        // Act
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ChangeNotifierProvider<MenuController>.value(
              value: controller,
              child: MenuScreen(
                ref: _ref,
                screenBrightness: FakeScreenBrightness(),
                connectivity: FakeConnectivity(),
                externalLinkOpener: FakeExternalLinkOpener(),
                menuSharer: FakeMenuSharer(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Assert
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(menuHeaderTitleKey),
            matching: find.byType(RichText),
          ),
        );
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(
          paragraph.size.height,
          lessThan(
            paragraph.getFullHeightForCaret(const TextPosition(offset: 0)) *
                1.5,
          ),
        );
      });
    });

    group('another menu opens unfiltered (issue #625)', () {
      testWidgets('a filter left on the last menu is not applied to this '
          'one: every dish shows, and the stored filter is cleared', (
        tester,
      ) async {
        // Arrange: "With changes" was left on at another menu.
        const other = VenueRef(source: MenuSource.wolt, platformId: 'other');
        final salmon = _dish('Salmon');
        final burger = _dish('Burger', id: 'd2');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([salmon, burger])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [
                _verdictFor(salmon, DishVerdict.orderAsIs),
                _verdictFor(
                  burger,
                  DishVerdict.modifiable,
                  modification: 'No bun.',
                ),
              ],
              unclassified: const <String>[],
              engine: const ModelEngine(model: 'Keton', version: '0.4'),
              analysedAt: DateTime.utc(2026),
            ),
          );
        final settings = FakeSettingsStore(
          initial: const AppSettings(
            lastVenue: other,
            lastFilter: MenuFilter.yellowOnly,
          ),
        );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
          settings: settings,
        );

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert
        expect(controller.filter, const AppSettings().filter);
        expect(controller.query, isEmpty);
        expect(find.text('Salmon'), findsOneWidget);
        expect(find.text('Burger'), findsOneWidget);
        expect((await settings.read()).lastFilter, isNull);
      });
    });

    testWidgets(
      'the header falls back to the pasted reference when venueName is '
      'null — the normal case, not an edge case (Menu.venueName)',
      (tester) async {
        // Arrange: _menuOf never sets venueName, matching every real Wolt
        // fetch today.
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        final controller = _controllerFor(repository: repository);

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert: falls back to the ref's own slug in words (#695),
        // never the raw slug nor a placeholder like "Restaurant".
        expect(find.text('V1'), findsOneWidget);
        expect(find.text(_ref.platformId), findsNothing);
        expect(find.text('Restaurant'), findsNothing);
      },
    );

    testWidgets('the header shows the name a venue card passed along '
        'before falling back to the reference', (tester) async {
      // Arrange: the menu names no venue, as every real Wolt fetch today.
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
      final controller = _controllerFor(repository: repository);

      // Act
      await _pump(
        tester,
        controller,
        hint: const VenueOpenHint(name: 'Vitrina'),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Vitrina'), findsOneWidget);
      expect(find.text(_ref.platformId), findsNothing);
    });

    testWidgets('a hint-less reopen names the venue from the visit history '
        'the first open recorded (issue #312)', (tester) async {
      // Arrange: the menu names no venue; the first open came from a card.
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
      final history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)));
      await _pump(
        tester,
        _controllerFor(repository: repository, history: history),
        hint: const VenueOpenHint(name: 'Vitrina'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Vitrina'), findsOneWidget);

      // Act: a deep link reopens it, with no hint.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(
        tester,
        _controllerFor(repository: repository, history: history),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Vitrina'), findsOneWidget);
      expect(find.text(_ref.platformId), findsNothing);
    });

    testWidgets('the remembered name shows while the menu is still being '
        'analysed (issue #312)', (tester) async {
      // Arrange: the history already names the venue; analysis is held.
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
      final history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)))
        ..seed(
          VisitEntry(
            ref: _ref,
            name: 'Vitrina',
            firstOpenedAt: DateTime.utc(2025),
            lastOpenedAt: DateTime.utc(2025),
            openCount: 1,
          ),
        );
      final gate = Completer<void>();
      final classifier = FakeMenuClassifier()..gate = gate.future;
      final controller = _controllerFor(
        repository: repository,
        classifier: classifier,
        history: history,
      );

      // Act
      await _pump(tester, controller);
      await tester.pump();
      await tester.pump();

      // Assert
      expect(controller.phase.isClassifying, isTrue);
      expect(find.text('Vitrina'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('the header shows Menu.venueName when the platform named '
        'the venue', (tester) async {
      // Arrange
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: [
          MenuCategory(id: 'c1', name: 'Mains', dishes: [_dish('Steak')]),
        ],
        venueName: 'Sunny Diner',
      );
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: menu));
      final controller = _controllerFor(repository: repository);

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Sunny Diner'), findsOneWidget);
      expect(find.text(_ref.platformId), findsNothing);
    });

    testWidgets("the venue's name is the screen's heading for a screen "
        'reader, before anything scrolls (issue #594)', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: [
          MenuCategory(id: 'c1', name: 'Mains', dishes: [_dish('Steak')]),
        ],
        venueName: 'Sunny Diner',
      );
      final controller = _controllerFor(
        repository: FakeMenuRepository()..stub(_ref, MenuFetched(menu: menu)),
      );

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(
        tester.getSemantics(find.text('Sunny Diner')),
        isSemantics(isHeader: true),
      );
      handle.dispose();
    });

    testWidgets("the venue's heading reads its name alone, the score is a "
        'node of its own, and each category is a heading under it '
        '(issue #619)', (tester) async {
      // Arrange: two categories and a score.
      final handle = tester.ensureSemantics();
      final steak = _dish('Steak', id: 'steak');
      final salad = _dish('Greek salad', id: 'salad');
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: [
          MenuCategory(id: 'c1', name: 'Starters', dishes: [salad]),
          MenuCategory(id: 'c2', name: 'Mains', dishes: [steak]),
        ],
        venueName: 'Sunny Diner',
      );
      final controller = _controllerFor(
        repository: FakeMenuRepository()..stub(_ref, MenuFetched(menu: menu)),
        classifier: FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [
                _verdictFor(salad, DishVerdict.orderAsIs),
                _verdictFor(steak, DishVerdict.orderAsIs),
              ],
              unclassified: const <String>[],
              engine: const ModelEngine(model: 'keton', version: '0.4'),
              analysedAt: DateTime.utc(2026),
            ),
          ),
      );

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert: the title, with no score in it.
      final title = tester.getSemantics(find.text('Sunny Diner'));
      expect(title, isSemantics(label: 'Sunny Diner', isHeader: true));
      expect(title.childrenCount, 0);
      final score = controller.ketoScoreOutOfTen!.toStringAsFixed(1);
      expect(
        tester.getSemantics(find.byType(KetoScoreBadge)),
        isSemantics(
          label: _en.menuKetoScoreSemanticLabel(score),
          isHeader: false,
        ),
      );

      // Assert: a category's name is drawn twice, as a jump chip and as
      // the list's header; the header is an h3 of its own, the chip not.
      for (final category in ['Starters', 'Mains']) {
        final headings = [
          for (var i = 0; i < find.text(category).evaluate().length; i++)
            tester.getSemantics(find.text(category).at(i)),
        ].where((node) => node.getSemanticsData().flagsCollection.isHeader);
        expect(headings, hasLength(1), reason: category);
        expect(
          headings.single,
          isSemantics(label: category, isHeader: true),
          reason: category,
        );
        expect(
          headings.single.getSemanticsData().headingLevel,
          3,
          reason: category,
        );
      }
      handle.dispose();
    });

    testWidgets('the app bar names the venue once the header scrolls under '
        'it, and the score badge stays in the body (issue #237)', (
      tester,
    ) async {
      // Arrange: a 40-dish menu, far taller than the phone-tall surface.
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: [
          MenuCategory(
            id: 'c1',
            name: 'Mains',
            dishes: [for (var i = 0; i < 40; i++) _dish('Dish $i', id: 'd$i')],
          ),
        ],
        venueName: 'Sunny Diner',
      );
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: menu));
      final controller = _controllerFor(repository: repository);
      final inAppBar = find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Sunny Diner'),
      );
      await _pump(tester, controller, theme: AppTheme.light());
      await tester.pumpAndSettle();
      expect(inAppBar, findsNothing);

      // Act
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();

      // Assert: the name is in the bar, the badge never moved there, and
      // the bar stays flat over the list (audit G2).
      expect(inAppBar, findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(KetoScoreBadge),
        ),
        findsNothing,
      );
      final barMaterial = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(AppBar),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(barMaterial.elevation, 0);

      // Scrolled back to the top, the header names the venue alone again.
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(inAppBar, findsNothing);
      expect(find.text('Sunny Diner'), findsOneWidget);
    });

    testWidgets(
      'the source line names the platform and shows for a freshly fetched '
      'menu, not only a cached one',
      (tester) async {
        // Arrange: fetched two minutes ago, not from cache.
        final fetchedAt = DateTime.now().toUtc().subtract(
          const Duration(minutes: 2),
        );
        final repository = FakeMenuRepository()
          ..stub(
            _ref,
            MenuFetched(menu: _menuOf([_dish('Steak')], fetchedAt: fetchedAt)),
          );
        final controller = _controllerFor(repository: repository);

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert
        expect(controller.isFromCache, isFalse);
        expect(
          find.text(_en.menuSourceLine('Wolt', _en.ageMinutes(2))),
          findsOneWidget,
        );
      },
    );

    testWidgets('the source line names the city the opener passed '
        '(issue #312)', (tester) async {
      // Arrange
      final fetchedAt = DateTime.now().toUtc().subtract(
        const Duration(minutes: 2),
      );
      final repository = FakeMenuRepository()
        ..stub(
          _ref,
          MenuFetched(menu: _menuOf([_dish('Steak')], fetchedAt: fetchedAt)),
        );
      final controller = _controllerFor(repository: repository);

      // Act
      await _pump(
        tester,
        controller,
        hint: const VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv'),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(
          _en.menuSourceLine(
            _en.sourceWithCity('Wolt', 'Tel Aviv'),
            _en.ageMinutes(2),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('with no hint, the source line names the city the visit '
        'history remembers (issue #312)', (tester) async {
      // Arrange
      final fetchedAt = DateTime.now().toUtc().subtract(
        const Duration(minutes: 2),
      );
      final repository = FakeMenuRepository()
        ..stub(
          _ref,
          MenuFetched(menu: _menuOf([_dish('Steak')], fetchedAt: fetchedAt)),
        );
      final history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)))
        ..seed(
          VisitEntry(
            ref: _ref,
            city: 'Haifa',
            firstOpenedAt: DateTime.utc(2025),
            lastOpenedAt: DateTime.utc(2025),
            openCount: 1,
          ),
        );
      final controller = _controllerFor(
        repository: repository,
        history: history,
      );

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(
          _en.menuSourceLine(
            _en.sourceWithCity('Wolt', 'Haifa'),
            _en.ageMinutes(2),
          ),
        ),
        findsOneWidget,
      );
    });

    group('open on platform (issue #53)', () {
      testWidgets(
        'the open-on-platform action appears beside the source line for a '
        'Wolt ref and opens the derived Wolt URL through the external link '
        'opener',
        (tester) async {
          // Arrange
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
          final controller = _controllerFor(repository: repository);
          final opener = FakeExternalLinkOpener();

          // Act
          await _pump(tester, controller, externalLinkOpener: opener);
          await tester.pumpAndSettle();

          // Assert: the action is present, tooltipped with the platform
          // name — the same string a screen reader reads as its label.
          final label = _en.menuOpenOnPlatform('Wolt');
          expect(find.byTooltip(label), findsOneWidget);
          expect(find.byIcon(Icons.open_in_new), findsOneWidget);

          // Act: tap it.
          await tester.tap(find.byIcon(Icons.open_in_new));
          await tester.pumpAndSettle();

          // Assert: opened through the fake opener with the URL
          // VenueRefResolver.platformUrl derives for this ref, never
          // handled inside the app itself.
          expect(
            opener.openCalls,
            equals([VenueRefResolver.platformUrl(_ref)]),
          );
        },
      );

      testWidgets(
        'the open-on-platform action opens the derived 10bis URL for a '
        '10bis ref',
        (tester) async {
          // Arrange
          const ref = VenueRef(source: MenuSource.tenbis, platformId: '999');
          final repository = FakeMenuRepository()
            ..stub(ref, MenuFetched(menu: _menuOf([_dish('Steak')], ref: ref)));
          final controller = _controllerFor(repository: repository);
          final opener = FakeExternalLinkOpener();

          // Act
          await _pump(tester, controller, ref: ref, externalLinkOpener: opener);
          await tester.pumpAndSettle();
          final label = _en.menuOpenOnPlatform('10bis');
          expect(find.byTooltip(label), findsOneWidget);
          await tester.tap(find.byIcon(Icons.open_in_new));
          await tester.pumpAndSettle();

          // Assert
          expect(opener.openCalls, equals([VenueRefResolver.platformUrl(ref)]));
        },
      );

      testWidgets(
        'the open-on-platform action is hidden for a source with no known '
        'URL form (Tabit)',
        (tester) async {
          // Arrange
          const ref = VenueRef(source: MenuSource.tabit, platformId: 't1');
          final repository = FakeMenuRepository()
            ..stub(ref, MenuFetched(menu: _menuOf([_dish('Steak')], ref: ref)));
          final controller = _controllerFor(repository: repository);

          // Act
          await _pump(tester, controller, ref: ref);
          await tester.pumpAndSettle();

          // Assert: no icon and no tooltip for any platform name renders
          // the action.
          expect(find.byIcon(Icons.open_in_new), findsNothing);
          for (final platform in ['Wolt', '10bis', 'Tabit', 'Ontopo']) {
            expect(
              find.byTooltip(_en.menuOpenOnPlatform(platform)),
              findsNothing,
            );
          }
        },
      );
    });

    testWidgets('the source line renders the platform name and age for a 10bis '
        'VenueRef (issue #47)', (tester) async {
      // Arrange: a 10bis venue, fetched five minutes ago.
      const tenBisRef = VenueRef(source: MenuSource.tenbis, platformId: 'r1');
      final fetchedAt = DateTime.now().toUtc().subtract(
        const Duration(minutes: 5),
      );
      final repository = FakeMenuRepository()
        ..stub(
          tenBisRef,
          MenuFetched(
            menu: _menuOf(
              [_dish('Steak')],
              ref: tenBisRef,
              fetchedAt: fetchedAt,
            ),
          ),
        );
      final controller = _controllerFor(repository: repository);

      // Act
      await _pump(tester, controller, ref: tenBisRef);
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(_en.menuSourceLine('10bis', _en.ageMinutes(5))),
        findsOneWidget,
      );
    });

    testWidgets('tapping the refresh action reaches the repository with '
        'forceRefresh: true (issue #47)', (tester) async {
      // Arrange
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
      final controller = _controllerFor(repository: repository);
      await _pump(tester, controller);
      await tester.pumpAndSettle();
      final loadCallsBefore = repository.loadCalls.length;

      // Act: tap the refresh action beside the source line, found by its
      // tooltip / semantics label rather than by icon, since the icon is
      // not itself asserted on here.
      await tester.tap(find.byTooltip(_en.actionRefreshMenu));
      await tester.pumpAndSettle();

      // Assert: a second, forced load beyond the one initState's open()
      // already made — the same contract MenuController.refresh itself
      // upholds (issue #49), now reached from the header action too.
      expect(repository.loadCalls.length, greaterThan(loadCallsBefore));
      expect(
        repository.loadCalls.last,
        equals((ref: _ref, forceRefresh: true)),
      );
    });

    testWidgets(
      'the age label updates after a successful refresh (issue #47)',
      (tester) async {
        // Arrange: fetched two minutes ago.
        final firstFetchedAt = DateTime.now().toUtc().subtract(
          const Duration(minutes: 2),
        );
        final repository = FakeMenuRepository()
          ..stub(
            _ref,
            MenuFetched(
              menu: _menuOf([_dish('Steak')], fetchedAt: firstFetchedAt),
            ),
          );
        final controller = _controllerFor(repository: repository);
        await _pump(tester, controller);
        await tester.pumpAndSettle();
        expect(
          find.text(_en.menuSourceLine('Wolt', _en.ageMinutes(2))),
          findsOneWidget,
        );

        // Arrange: the refetch this tap triggers returns a fresher
        // fetchedAt — overwriting the single-ref stub the same way the
        // controller-level refresh tests do.
        final secondFetchedAt = DateTime.now().toUtc();
        repository.stub(
          _ref,
          MenuFetched(
            menu: _menuOf([_dish('Steak')], fetchedAt: secondFetchedAt),
          ),
        );

        // Act
        await tester.tap(find.byTooltip(_en.actionRefreshMenu));
        await tester.pumpAndSettle();

        // Assert: the age reads "just now", derived from the fresh
        // MenuController.fetchedAt this screen already rebuilds on — no
        // separate wiring needed for the label to move forward.
        expect(
          find.text(_en.menuSourceLine('Wolt', _en.ageJustNow)),
          findsOneWidget,
        );
        expect(
          find.text(_en.menuSourceLine('Wolt', _en.ageMinutes(2))),
          findsNothing,
        );
      },
    );

    testWidgets(
      'the keto score badge renders no digit when the analysis has not '
      'produced one — never a fallback 0.0',
      (tester) async {
        // Arrange: the fetch succeeds but analysis fails, so
        // ketoScoreOutOfTen is null.
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            const MenuAnalysisFailed(
              reason: MenuAnalysisFailureReason.badResponse,
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert: no score label, and no stray "0.0".
        expect(controller.ketoScoreOutOfTen, isNull);
        expect(find.text(_en.menuKetoScoreLabel.toUpperCase()), findsNothing);
        expect(find.text('0.0'), findsNothing);
      },
    );

    testWidgets('build shows fetchFailureMessage and a retry affordance for a '
        'reason that retries (issue #68)', (tester) async {
      // Arrange
      final repository = FakeMenuRepository()
        ..stub(
          _ref,
          const MenuFetchFailed(
            reason: MenuFetchFailureReason.offline,
            statusCode: 404,
          ),
        );
      final controller = _controllerFor(repository: repository);

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      final message = fetchFailureMessage(
        MenuFetchFailureReason.offline,
        _en,
        platform: 'Wolt',
        statusCode: 404,
      );
      expect(find.text(message), findsOneWidget);
      expect(find.text(_en.actionRetry), findsOneWidget);
    });

    testWidgets(
      'every MenuFetchFailureReason renders its own action (issue #68)',
      (tester) async {
        const retryable = <MenuFetchFailureReason>{
          MenuFetchFailureReason.offline,
          MenuFetchFailureReason.backendUnreachable,
          MenuFetchFailureReason.backendUnavailable,
          MenuFetchFailureReason.websiteUnreachable,
          MenuFetchFailureReason.websiteRateLimited,
          MenuFetchFailureReason.backendRateLimited,
          MenuFetchFailureReason.websitePdfUnread,
        };
        // Nothing about asking again would help: the way back first.
        const backFirst = <MenuFetchFailureReason>{
          MenuFetchFailureReason.notFound,
          MenuFetchFailureReason.platformChanged,
          MenuFetchFailureReason.unsupportedSource,
          MenuFetchFailureReason.notARestaurant,
          MenuFetchFailureReason.placeMenuUnreadable,
        };

        for (final reason in MenuFetchFailureReason.values) {
          // Arrange
          final ref = VenueRef(source: MenuSource.wolt, platformId: '$reason');
          final repository = FakeMenuRepository()
            ..stub(ref, MenuFetchFailed(reason: reason, statusCode: 404));
          final controller = _controllerFor(repository: repository);

          // Act
          await _pump(tester, controller, ref: ref);
          await tester.pumpAndSettle();

          // Assert: one filled action, which the reason picks.
          final filled = retryable.contains(reason)
              ? _en.actionRetry
              : backFirst.contains(reason)
              ? _en.actionBackToExplore
              : reason == MenuFetchFailureReason.scanNotSaved
              // Pasted or photographed again, from the Scan tab (#595).
              ? _en.scanTitle
              // A menu still there to paste or photograph (#575, #606).
              : _en.actionOpenScan;
          expect(
            find.widgetWithText(FilledButton, filled),
            findsOneWidget,
            reason: '$reason should put "$filled" first',
          );
          expect(find.byType(FilledButton), findsOneWidget, reason: '$reason');
          expect(
            find.text(_en.actionRetry),
            retryable.contains(reason) ? findsOneWidget : findsNothing,
            reason: '$reason and Try again',
          );
          // Every page goes back to Explore and on to the Scan tab (#623);
          // a scan no longer saved has its own Scan action.
          expect(
            find.text(_en.actionBackToExplore),
            findsOneWidget,
            reason: '$reason and the way back',
          );
          expect(
            find.text(_en.actionOpenScan),
            reason == MenuFetchFailureReason.scanNotSaved
                ? findsNothing
                : findsOneWidget,
            reason: '$reason and the Scan tab',
          );
          // No link was pasted and a test has no web address of its own.
          expect(
            find.text(_en.actionCopyLink),
            findsNothing,
            reason: '$reason and the link',
          );
        }
      },
    );

    for (final (source, id, platform, name) in [
      (MenuSource.wolt, 'some-venue', 'Wolt', 'Some Venue'),
      (MenuSource.tenbis, '38716', '10bis', null),
    ]) {
      testWidgets('a $platform link Komeet does not read is a titled page '
          'whose way out is the Scan tab (issues #575, #606, D61)', (
        tester,
      ) async {
        // Arrange
        final ref = VenueRef(source: source, platformId: id);
        final repository = FakeMenuRepository()
          ..stub(
            ref,
            const MenuFetchFailed(
              reason: MenuFetchFailureReason.platformNotRead,
            ),
          );
        final controller = _controllerFor(repository: repository);
        final pushedNames = <String>[];
        _useTallSurface(tester);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ChangeNotifierProvider<MenuController>.value(
              value: controller,
              child: MenuScreen(
                ref: ref,
                screenBrightness: FakeScreenBrightness(),
                connectivity: FakeConnectivity(),
                externalLinkOpener: FakeExternalLinkOpener(),
                menuSharer: FakeMenuSharer(),
              ),
            ),
            onGenerateRoute: (settings) {
              pushedNames.add(settings.name ?? '');
              return MaterialPageRoute<void>(
                builder: (_) => const SizedBox.shrink(),
                settings: settings,
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        // Assert: the title in the app bar, the restaurant named when the
        // link names it, the copy naming the platform without blaming it,
        // no retry and no Settings.
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text(_en.fetchFailedPlatformNotReadTitle),
          ),
          findsOneWidget,
        );
        expect(find.text(id), findsNothing);
        if (name != null) expect(find.text(name), findsOneWidget);
        final message = _en.fetchFailedPlatformNotRead(platform);
        expect(find.text(message), findsOneWidget);
        expect(message, isNot(contains('block')));
        expect(message, isNot(contains('browser')));
        expect(find.text(_en.actionRetry), findsNothing);
        expect(find.byIcon(Icons.settings), findsNothing);
        expect(find.byIcon(Icons.link_off), findsOneWidget);
        expect(
          find.widgetWithText(FilledButton, _en.actionOpenScan),
          findsOneWidget,
        );

        // Act
        await tester.tap(find.text(_en.actionOpenScan));
        await tester.pumpAndSettle();

        // Assert: the Scan tab replaces the stack, as a tab tap does.
        expect(pushedNames, contains('/scan'));
      });
    }

    testWidgets('a website in a build with no server keeps its own page, '
        'apart from the not-read page (D61, D73)', (tester) async {
      // Arrange
      const ref = VenueRef(
        source: MenuSource.website,
        platformId: 'https://www.mezcal.co.il/',
      );
      final repository = FakeMenuRepository()
        ..stub(
          ref,
          const MenuFetchFailed(reason: MenuFetchFailureReason.websiteNoServer),
        );

      // Act
      await _pump(tester, _controllerFor(repository: repository), ref: ref);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.websiteNoServerTitle), findsOneWidget);
      expect(find.text(_en.fetchFailedPlatformNotReadTitle), findsNothing);
      expect(find.byIcon(Icons.public_off), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, _en.actionOpenScan),
        findsOneWidget,
      );
    });

    for (final (platformId, first) in [
      ('https://www.mezcal.co.il/', _en.actionOpenScan),
      ('place/N1', _en.actionRetry),
    ]) {
      testWidgets('an unreachable server offers "$first" first for the '
          'website reference $platformId (D73)', (tester) async {
        // Arrange: only the server reads a site; a map restaurant's menu
        // comes from the store, where asking again may help.
        final ref = VenueRef(
          source: MenuSource.website,
          platformId: platformId,
        );
        final repository = FakeMenuRepository()
          ..stub(
            ref,
            const MenuFetchFailed(
              reason: MenuFetchFailureReason.backendUnreachable,
            ),
          );

        // Act
        await _pump(tester, _controllerFor(repository: repository), ref: ref);
        await tester.pumpAndSettle();

        // Assert
        expect(find.widgetWithText(FilledButton, first), findsOneWidget);
        expect(find.text(_en.actionOpenScan), findsOneWidget);
        expect(find.text(_en.actionRetry), findsOneWidget);
      });
    }

    group('Copy link on a page that could not open (issues #606, #623)', () {
      /// The texts `Clipboard.setData` was handed, or null to let the
      /// platform refuse every write.
      List<String>? clipboard;

      setUp(() {
        clipboard = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method != 'Clipboard.setData') return null;
              final copied = clipboard;
              if (copied == null) {
                throw PlatformException(code: 'clipboard-refused');
              }
              final data = call.arguments as Map<Object?, Object?>;
              copied.add(data['text']! as String);
              return null;
            });
      });

      tearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      /// Pumps the page [reason] leaves for [ref], opened with [hint].
      Future<void> open(
        WidgetTester tester,
        VenueRef ref, {
        VenueOpenHint? hint,
        MenuFetchFailureReason reason = MenuFetchFailureReason.platformNotRead,
      }) async {
        final repository = FakeMenuRepository()
          ..stub(ref, MenuFetchFailed(reason: reason));
        await _pump(
          tester,
          _controllerFor(repository: repository),
          ref: ref,
          hint: hint,
        );
        await tester.pumpAndSettle();
      }

      /// Pumps the page [reason] leaves for [ref], opened with [hint], and
      /// taps Copy link.
      Future<void> copy(
        WidgetTester tester,
        VenueRef ref, {
        VenueOpenHint? hint,
        MenuFetchFailureReason reason = MenuFetchFailureReason.platformNotRead,
      }) async {
        await open(tester, ref, hint: hint, reason: reason);
        await tester.tap(find.text(_en.actionCopyLink));
        await tester.pumpAndSettle();
      }

      testWidgets('copies the very link the user pasted, and says so', (
        tester,
      ) async {
        // Arrange
        const pasted = 'https://wolt.com/he/isr/herzliya/restaurant/some-venue';

        // Act
        await copy(
          tester,
          const VenueRef(source: MenuSource.wolt, platformId: 'some-venue'),
          hint: const VenueOpenHint(link: pasted),
        );

        // Assert
        expect(clipboard, <String>[pasted]);
        expect(find.text(_en.linkCopied), findsOneWidget);
      });

      testWidgets('a deep link to a Wolt or 10bis venue, with no pasted '
          'link, offers no address built for it: a Wolt address names a '
          'city the link never gave (issue #623)', (tester) async {
        for (final ref in const [
          VenueRef(source: MenuSource.wolt, platformId: 'hamosad'),
          VenueRef(source: MenuSource.tenbis, platformId: '38716'),
        ]) {
          // Act: a test runs at no web address, so the page has no link
          // of its own to offer either (`appLinkFor`).
          await open(tester, ref);

          // Assert
          expect(find.text(_en.actionCopyLink), findsNothing, reason: '$ref');
          expect(find.text(_en.actionBackToExplore), findsOneWidget);
        }
        expect(clipboard, isEmpty);
      });

      testWidgets("a website that could not be read copies the site's own "
          'address, which is the link it was given (issue #623)', (
        tester,
      ) async {
        // Arrange
        const ref = VenueRef(
          source: MenuSource.website,
          platformId: 'https://www.mezcal.co.il/menu',
        );

        // Act
        await copy(
          tester,
          ref,
          reason: MenuFetchFailureReason.websiteUnreachable,
        );

        // Assert
        expect(clipboard, <String>['https://www.mezcal.co.il/menu']);
        expect(find.text(_en.linkCopied), findsOneWidget);
      });

      testWidgets('a server error on a pasted Wolt link still offers that '
          'very link (issue #623)', (tester) async {
        // Arrange
        const pasted = 'https://wolt.com/he/isr/haifa/restaurant/some-venue';

        // Act
        await copy(
          tester,
          const VenueRef(source: MenuSource.wolt, platformId: 'some-venue'),
          hint: const VenueOpenHint(link: pasted),
          reason: MenuFetchFailureReason.backendUnavailable,
        );

        // Assert
        expect(clipboard, <String>[pasted]);
      });

      testWidgets('a scan no longer saved has no link to copy', (tester) async {
        // Act
        await open(
          tester,
          _scanRef,
          reason: MenuFetchFailureReason.scanNotSaved,
        );

        // Assert
        expect(find.text(_en.actionCopyLink), findsNothing);
      });

      testWidgets('says so when the browser refuses the copy', (tester) async {
        // Arrange
        clipboard = null;

        // Act
        await copy(
          tester,
          const VenueRef(source: MenuSource.wolt, platformId: 'some-venue'),
          hint: const VenueOpenHint(
            link: 'https://wolt.com/en/isr/eilat/restaurant/some-venue',
          ),
        );

        // Assert
        expect(find.text(_en.linkCopyFailed), findsOneWidget);
        expect(find.text(_en.linkCopied), findsNothing);
      });
    });

    testWidgets('a scan no longer saved is a titled page with no slug, '
        'Settings or overflow, in English and Hebrew (issue #606)', (
      tester,
    ) async {
      for (final (locale, l10n) in <(Locale, AppLocalizations)>[
        (const Locale('en'), _en),
        (const Locale('he'), AppLocalizationsHe()),
      ]) {
        // Arrange
        final repository = FakeMenuRepository()
          ..stub(
            _scanRef,
            const MenuFetchFailed(reason: MenuFetchFailureReason.scanNotSaved),
          );
        // A fresh screen for each language, opening its own controller.
        await tester.pumpWidget(const SizedBox.shrink());

        // Act
        await _pump(
          tester,
          _controllerFor(repository: repository),
          ref: _scanRef,
          locale: locale,
        );
        await tester.pumpAndSettle();

        // Assert
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text(l10n.fetchFailedScanNotSavedTitle),
          ),
          findsOneWidget,
          reason: locale.languageCode,
        );
        expect(find.text(l10n.fetchFailedScanNotSaved), findsOneWidget);
        expect(find.text(_scanRef.platformId), findsNothing);
        expect(find.byIcon(Icons.settings), findsNothing);
        expect(find.byTooltip(l10n.actionMoreMenuOptions), findsNothing);
      }
    });

    testWidgets('the Hebrew not-read page names the restaurant, Explore and '
        'the link (issue #606, D61)', (tester) async {
      // Arrange
      final repository = FakeMenuRepository()
        ..stub(
          _ref,
          const MenuFetchFailed(reason: MenuFetchFailureReason.platformNotRead),
        );
      final he = AppLocalizationsHe();

      // Act
      await _pump(
        tester,
        _controllerFor(repository: repository),
        locale: const Locale('he'),
        hint: const VenueOpenHint(
          link: 'https://wolt.com/he/isr/haifa/restaurant/v1',
        ),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(he.fetchFailedPlatformNotReadTitle), findsOneWidget);
      expect(find.text('V1'), findsOneWidget);
      expect(find.text(he.actionBackToExplore), findsOneWidget);
      expect(find.text(he.actionCopyLink), findsOneWidget);
      expect(he.actionBackToExplore, isNot(contains('חיפוש')));
    });

    testWidgets('a website with no menu Komeet can read is headed by the '
        'site, and puts "Paste or scan a menu" first (issue #606)', (
      tester,
    ) async {
      // Arrange
      const ref = VenueRef(
        source: MenuSource.website,
        platformId: 'https://www.mezcal.co.il/',
      );
      final repository = FakeMenuRepository()
        ..stub(
          ref,
          const MenuFetchFailed(reason: MenuFetchFailureReason.menuNotFound),
        );

      // Act
      await _pump(tester, _controllerFor(repository: repository), ref: ref);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('www.mezcal.co.il'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, _en.actionOpenScan),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, _en.actionBackToExplore),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.settings), findsNothing);
    });

    testWidgets('under Hebrew the not-read page puts a hyphen between the '
        'prefix and the platform (issue #575, D61)', (tester) async {
      // Arrange
      final repository = FakeMenuRepository()
        ..stub(
          _ref,
          const MenuFetchFailed(reason: MenuFetchFailureReason.platformNotRead),
        );
      final controller = _controllerFor(repository: repository);

      // Act
      await _pump(tester, controller, locale: const Locale('he'));
      await tester.pumpAndSettle();

      // Assert: "מ‑Wolt", never "מWolt".
      final he = AppLocalizationsHe();
      final message = he.fetchFailedPlatformNotRead('Wolt');
      expect(find.text(message), findsOneWidget);
      expect(message, contains('מ‑Wolt'));
      expect(message, isNot(contains('מWolt')));
    });

    testWidgets('a website that did not answer says the site could not be '
        'read and offers Retry and the Scan tab (issue #598)', (tester) async {
      // Arrange
      const ref = VenueRef(
        source: MenuSource.website,
        platformId: 'https://www.mezcal.co.il/',
      );
      final repository = FakeMenuRepository()
        ..stub(
          ref,
          const MenuFetchFailed(
            reason: MenuFetchFailureReason.websiteUnreachable,
            statusCode: 502,
          ),
        );
      final controller = _controllerFor(repository: repository);

      // Act
      await _pump(tester, controller, ref: ref);
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(_en.websiteUnreachable('www.mezcal.co.il')),
        findsOneWidget,
      );
      expect(find.text(_en.actionRetry), findsOneWidget);
      expect(find.text(_en.actionOpenScan), findsOneWidget);
    });

    for (final (locale, l10n) in <(Locale, AppLocalizations)>[
      (const Locale('en'), _en),
      (const Locale('he'), AppLocalizationsHe()),
    ]) {
      for (final reason in const [
        MenuFetchFailureReason.websiteUnreachable,
        MenuFetchFailureReason.backendUnreachable,
        MenuFetchFailureReason.backendUnavailable,
        MenuFetchFailureReason.backendRateLimited,
        MenuFetchFailureReason.offline,
      ]) {
        testWidgets('$reason is a titled page that names the site and offers '
            'the Scan tab, the link and the way back beside Try again, in '
            '${locale.languageCode} (issue #623)', (tester) async {
          // Arrange
          const ref = VenueRef(
            source: MenuSource.website,
            platformId: 'https://www.hamosad.co.il/',
          );
          final repository = FakeMenuRepository()
            ..stub(ref, MenuFetchFailed(reason: reason, statusCode: 502));

          // Act
          await _pump(
            tester,
            _controllerFor(repository: repository),
            ref: ref,
            locale: locale,
          );
          await tester.pumpAndSettle();

          // Assert: what went wrong in the app bar, the host as the
          // heading, the sentence, and the four ways out.
          expect(
            find.descendant(
              of: find.byType(AppBar),
              matching: find.text(fetchFailureTitle(reason, l10n)),
            ),
            findsOneWidget,
          );
          expect(find.text('www.hamosad.co.il'), findsOneWidget);
          expect(
            find.text(
              fetchFailureMessage(
                reason,
                l10n,
                platform: 'www.hamosad.co.il',
                statusCode: 502,
              ),
            ),
            findsOneWidget,
          );
          // The site may answer next time; the server is a website's only
          // reader, so while it cannot answer pasting comes first (D73).
          final (
            first,
            beside,
          ) = reason == MenuFetchFailureReason.websiteUnreachable
              ? (l10n.actionRetry, l10n.actionOpenScan)
              : (l10n.actionOpenScan, l10n.actionRetry);
          expect(find.widgetWithText(FilledButton, first), findsOneWidget);
          expect(find.widgetWithText(OutlinedButton, beside), findsOneWidget);
          expect(find.text(l10n.actionCopyLink), findsOneWidget);
          expect(
            find.widgetWithText(OutlinedButton, l10n.actionBackToExplore),
            findsOneWidget,
          );
          expect(find.byIcon(Icons.settings), findsNothing);
        });
      }

      testWidgets('a website failure opened from the Scan tab goes back to '
          'the Scan tab as it was left, and says so, in '
          '${locale.languageCode} (issue #623)', (tester) async {
        // Arrange: the menu pushed over the Scan tab, as its Website mode
        // pushes it.
        const ref = VenueRef(
          source: MenuSource.website,
          platformId: 'https://www.nanuchka.co.il/',
        );
        final repository = FakeMenuRepository()
          ..stub(
            ref,
            const MenuFetchFailed(reason: MenuFetchFailureReason.menuNotFound),
          );
        final controller = _controllerFor(repository: repository);
        final generated = <String>[];
        _useTallSurface(tester);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: locale,
            initialRoute: '/scan',
            onGenerateInitialRoutes: (_) => [
              MaterialPageRoute<void>(
                settings: const RouteSettings(name: '/scan'),
                builder: (_) => const Scaffold(body: Text('the scan tab')),
              ),
              MaterialPageRoute<void>(
                builder: (_) => ChangeNotifierProvider<MenuController>.value(
                  value: controller,
                  child: MenuScreen(
                    ref: ref,
                    hint: const VenueOpenHint(opener: VenueOpener.scan),
                    screenBrightness: FakeScreenBrightness(),
                    connectivity: FakeConnectivity(),
                    externalLinkOpener: FakeExternalLinkOpener(),
                    menuSharer: FakeMenuSharer(),
                  ),
                ),
              ),
            ],
            onGenerateRoute: (settings) {
              generated.add(settings.name ?? '');
              return MaterialPageRoute<void>(
                builder: (_) => const SizedBox.shrink(),
                settings: settings,
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        // Assert: one button to the Scan tab, named; Explore nowhere.
        expect(
          find.widgetWithText(FilledButton, l10n.actionBackToScan),
          findsOneWidget,
        );
        expect(find.text(l10n.actionBackToExplore), findsNothing);
        expect(find.text(l10n.actionOpenScan), findsNothing);

        // Act
        await tester.tap(find.text(l10n.actionBackToScan));
        await tester.pumpAndSettle();

        // Assert: popped to the tab under it, nothing built afresh.
        expect(find.text('the scan tab'), findsOneWidget);
        expect(find.byType(MenuScreen), findsNothing);
        expect(generated, isEmpty);
      });
    }

    testWidgets('a retryable failure opened from the Scan tab offers "Back '
        'to Scan" beside Try again (issue #623)', (tester) async {
      // Arrange
      const ref = VenueRef(
        source: MenuSource.website,
        platformId: 'https://www.aroma.co.il/',
      );
      final repository = FakeMenuRepository()
        ..stub(
          ref,
          const MenuFetchFailed(
            reason: MenuFetchFailureReason.websiteUnreachable,
          ),
        );

      // Act
      await _pump(
        tester,
        _controllerFor(repository: repository),
        ref: ref,
        hint: const VenueOpenHint(opener: VenueOpener.scan),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.widgetWithText(FilledButton, _en.actionRetry),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, _en.actionBackToScan),
        findsOneWidget,
      );
      expect(find.text(_en.actionBackToExplore), findsNothing);
    });

    testWidgets(
      'tapping Back to Explore on notFound pops down to Explore when the '
      'menu was opened from it, past any route between (issues #68, #606)',
      (tester) async {
        // Arrange: a MenuScreen pushed over another route over Explore
        // (`/explore`, over the map's "/" since issue #653), as a Recent
        // row or the drinks guide could leave it.
        final repository = FakeMenuRepository()
          ..stub(
            _ref,
            const MenuFetchFailed(reason: MenuFetchFailureReason.notFound),
          );
        final controller = _controllerFor(repository: repository);
        final rootKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            navigatorKey: rootKey,
            home: const Scaffold(body: Text('root')),
          ),
        );
        rootKey.currentState!
          ..push(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: exploreRoutePath),
              builder: (_) => const Scaffold(body: Text('explore')),
            ),
          )
          ..push(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/drinks'),
              builder: (_) => const Scaffold(body: Text('between')),
            ),
          )
          ..push(
            MaterialPageRoute<void>(
              builder: (_) => ChangeNotifierProvider<MenuController>.value(
                value: controller,
                child: MenuScreen(
                  ref: _ref,
                  screenBrightness: FakeScreenBrightness(),
                  connectivity: FakeConnectivity(),
                  externalLinkOpener: FakeExternalLinkOpener(),
                  menuSharer: FakeMenuSharer(),
                ),
              ),
            ),
          );
        await tester.pumpAndSettle();

        // Act
        await tester.tap(find.text(_en.actionBackToExplore));
        await tester.pumpAndSettle();

        // Assert: back on Explore, MenuScreen and the route between
        // gone, the map's root still under it.
        expect(find.text('explore'), findsOneWidget);
        expect(find.text('root', skipOffstage: false), findsOneWidget);
        expect(find.text('between', skipOffstage: false), findsNothing);
        expect(find.byType(MenuScreen), findsNothing);
      },
    );

    testWidgets(
      'tapping Back to Explore on notFound opens Explore over "/" when '
      'MenuScreen has no previous route to pop back to (issues #68, #653)',
      (tester) async {
        // Arrange
        final repository = FakeMenuRepository()
          ..stub(
            _ref,
            const MenuFetchFailed(reason: MenuFetchFailureReason.notFound),
          );
        final controller = _controllerFor(repository: repository);
        final pushedNames = <String>[];
        // No `home`: a MaterialApp with one answers "/" itself without
        // consulting onGenerateRoute, so the replacement would never be
        // recorded here. The app's own router (app.dart) has no `home`
        // either — every route, "/" included, goes through generateRoute.
        // onGenerateInitialRoutes makes MenuScreen the only route on the
        // stack, so there is nothing for Back to Explore to pop back to.
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateInitialRoutes: (_) => [
              MaterialPageRoute<void>(
                builder: (_) => ChangeNotifierProvider<MenuController>.value(
                  value: controller,
                  child: MenuScreen(
                    ref: _ref,
                    screenBrightness: FakeScreenBrightness(),
                    connectivity: FakeConnectivity(),
                    externalLinkOpener: FakeExternalLinkOpener(),
                    menuSharer: FakeMenuSharer(),
                  ),
                ),
              ),
            ],
            onGenerateRoute: (settings) {
              pushedNames.add(settings.name ?? '');
              return MaterialPageRoute<void>(
                builder: (_) => Text('route ${settings.name}'),
                settings: settings,
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        // Act
        await tester.tap(find.text(_en.actionBackToExplore));
        await tester.pumpAndSettle();

        // Assert: "/" replaced this screen, and Explore opened over it.
        expect(pushedNames, ['/', exploreRoutePath]);
        expect(find.text('route $exploreRoutePath'), findsOneWidget);
        expect(find.byType(MenuScreen), findsNothing);
      },
    );

    testWidgets('a pasted menu shows no price and no refresh action, and is '
        'named by its dishes, labelled Pasted menu, never by its hash '
        '(issues #83, #609)', (tester) async {
      // Arrange
      const scanRef = VenueRef(source: MenuSource.scan, platformId: '0badf00d');
      final repository = FakeMenuRepository()
        ..stub(
          scanRef,
          MenuFetched(
            menu: _menuOf([_dish('Grilled salmon')], ref: scanRef),
            fromCache: true,
          ),
        );
      final controller = _controllerFor(repository: repository);

      // Act
      await _pump(tester, controller, ref: scanRef);
      await tester.pumpAndSettle();

      // Assert: the dish names the menu; the source is a label under it.
      expect(_headerTitle(tester), 'Grilled salmon');
      expect(find.textContaining('₪'), findsNothing);
      expect(find.textContaining('${_en.sourcePasted} · '), findsOneWidget);
      expect(find.text(_en.sourcePasted), findsNothing);
      expect(find.textContaining(_en.sourceScanned), findsNothing);
      expect(find.text('0badf00d'), findsNothing);
      expect(find.byTooltip(_en.actionRefreshMenu), findsNothing);
    });

    testWidgets('a website menu shows its host, no price and a link back '
        'to the site (issue #181)', (tester) async {
      // Arrange: even a priced dish shows no price — a site's is
      // unverified (D19).
      const siteRef = VenueRef(
        source: MenuSource.website,
        platformId: 'https://cafe-noir.co.il/menu',
      );
      final repository = FakeMenuRepository()
        ..stub(
          siteRef,
          MenuFetched(menu: _menuOf([_dish('Grilled salmon')], ref: siteRef)),
        );
      final controller = _controllerFor(repository: repository);
      final opener = FakeExternalLinkOpener();

      // Act
      await _pump(tester, controller, ref: siteRef, externalLinkOpener: opener);
      await tester.pumpAndSettle();

      // Assert: the header reads the host, not the URL, and the source
      // line under it says what the host is rather than repeating it
      // (issue #609).
      expect(find.text('Grilled salmon'), findsOneWidget);
      expect(find.textContaining('₪'), findsNothing);
      expect(_headerTitle(tester), 'cafe-noir.co.il');
      expect(find.text('cafe-noir.co.il'), findsOneWidget);
      expect(find.textContaining('${_en.sourceWebsite} · '), findsOneWidget);
      expect(find.textContaining('cafe-noir.co.il ·'), findsNothing);
      expect(find.text('https://cafe-noir.co.il/menu'), findsNothing);
      expect(find.byTooltip(_en.actionRefreshMenu), findsOneWidget);
      await tester.tap(
        find.byTooltip(_en.menuOpenOnPlatform('cafe-noir.co.il')),
      );
      expect(opener.openCalls, [Uri.parse('https://cafe-noir.co.il/menu')]);
    });

    for (final width in [390.0, 680.0]) {
      testWidgets('a 30-character website host is shown in full beside the '
          'refresh and open icons at ${width.toInt()}px (issue #245)', (
        tester,
      ) async {
        // Arrange
        const host = 'cafe-hashalom-tel-aviv-b.co.il';
        const siteRef = VenueRef(
          source: MenuSource.website,
          platformId: 'https://$host/menu',
        );
        final repository = FakeMenuRepository()
          ..stub(
            siteRef,
            MenuFetched(
              // Named, so the source line reads the host (issue #609).
              menu: _menuOf(
                [_dish('Grilled salmon')],
                ref: siteRef,
                venueName: 'Café Hashalom',
              ),
            ),
          );
        final controller = _controllerFor(repository: repository);

        // Act
        await _pump(tester, controller, ref: siteRef);
        tester.view.physicalSize = Size(width, 1600);
        await tester.pumpAndSettle();

        // Assert: the text is not cut (on a phone it wraps to two lines, on
        // a computer it is one line wider than the old 180px cap), and the
        // icons sit beside it.
        final source = find.textContaining('$host ·');
        expect(source, findsOneWidget);
        final text = tester.getRect(source);
        final refresh = tester.getRect(find.byTooltip(_en.actionRefreshMenu));
        final open = tester.getRect(
          find.byTooltip(_en.menuOpenOnPlatform(host)),
        );
        expect(text.width, greaterThan(180));
        expect(text.right, lessThanOrEqualTo(refresh.left + 0.01));
        expect(refresh.right, lessThanOrEqualTo(open.left + 0.01));
        expect(open.right, lessThanOrEqualTo(width));
        expect(text.center.dy, closeTo(refresh.center.dy, 20));
        // Each is a whole tap target (issue #934).
        for (final icon in [Icons.refresh, Icons.open_in_new]) {
          final button = tester.getSize(find.widgetWithIcon(IconButton, icon));
          expect(button.shortestSide, greaterThanOrEqualTo(48));
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('build names the platform matching ref.source in the '
        'failure message', (tester) async {
      // Arrange
      const cases = <({VenueRef ref, String name})>[
        (ref: VenueRef(source: MenuSource.wolt, platformId: 'a'), name: 'Wolt'),
        (
          ref: VenueRef(source: MenuSource.tenbis, platformId: 'b'),
          name: '10bis',
        ),
        (
          ref: VenueRef(source: MenuSource.tabit, platformId: 'c'),
          name: 'Tabit',
        ),
        (
          ref: VenueRef(source: MenuSource.ontopo, platformId: 'd'),
          name: 'Ontopo',
        ),
        (
          // Nothing loaded says whether it was scanned or pasted (#609).
          ref: VenueRef(source: MenuSource.scan, platformId: 'e'),
          name: 'Scanned or pasted menu',
        ),
        // A website names its own host (D19).
        (
          ref: VenueRef(
            source: MenuSource.website,
            platformId: 'https://cafe-noir.co.il/menu',
          ),
          name: 'cafe-noir.co.il',
        ),
      ];

      for (final testCase in cases) {
        final repository = FakeMenuRepository()
          ..stub(
            testCase.ref,
            const MenuFetchFailed(
              reason: MenuFetchFailureReason.platformChanged,
              statusCode: 500,
            ),
          );
        final controller = _controllerFor(repository: repository);

        // Act
        await _pump(tester, controller, ref: testCase.ref);
        await tester.pumpAndSettle();

        // Assert
        final message = fetchFailureMessage(
          MenuFetchFailureReason.platformChanged,
          _en,
          platform: testCase.name,
          statusCode: 500,
        );
        expect(find.text(message), findsOneWidget);
      }
    });

    testWidgets('a RulesEngine result shows the RulesReasonBanner with '
        'analysisFailureMessage and a Settings action for consentWithheld '
        '(issue #119)', (tester) async {
      // Arrange
      final green = _dish('Steak', id: 'green');
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([green])));
      final classifier = FakeMenuClassifier()
        ..respondWith(
          MenuAnalysed(
            dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
            unclassified: const <String>[],
            engine: const RulesEngine(
              reason: MenuAnalysisFailureReason.consentWithheld,
            ),
            analysedAt: DateTime.utc(2026),
          ),
        );
      final controller = _controllerFor(
        repository: repository,
        classifier: classifier,
      );
      final pushedNames = <String>[];

      // Act
      await _pumpWithRoutes(tester, controller, pushedNames);
      await tester.pumpAndSettle();

      // Assert: the full sentence renders and the "Rules" chip is gone, as
      // the banner already says it (audit M14, issue #236).
      expect(find.byType(RulesReasonBanner), findsOneWidget);
      expect(find.byType(EngineChip), findsNothing);
      expect(find.text(_en.engineChipRules), findsNothing);
      expect(
        find.text(
          analysisFailureMessage(
            MenuAnalysisFailureReason.consentWithheld,
            _en,
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(_en.actionOpenSettings), findsOneWidget);

      // Act: tap the Settings action.
      await tester.tap(find.text(_en.actionOpenSettings));
      await tester.pumpAndSettle();

      // Assert
      expect(pushedNames, contains('/settings'));
    });

    testWidgets('a ModelEngine (Keton) result shows the engine chip and no '
        'RulesReasonBanner (issue #518)', (tester) async {
      // Arrange
      final green = _dish('Steak', id: 'green');
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([green])));
      final classifier = FakeMenuClassifier()
        ..respondWith(
          MenuAnalysed(
            dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'keton', version: '0.4'),
            analysedAt: DateTime.utc(2026),
          ),
        );
      final controller = _controllerFor(
        repository: repository,
        classifier: classifier,
      );

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert: a Keton result counts as an analysis, so it is named by
      // the chip rather than explained by a rules banner. The chip reads
      // "Keton 0.4" from the stamp, never "AI" (issue #528).
      expect(find.byType(EngineChip), findsOneWidget);
      expect(find.text('Keton'), findsOneWidget);
      expect(find.text(' 0.4'), findsOneWidget);
      for (final reason in MenuAnalysisFailureReason.values) {
        expect(find.text(analysisFailureMessage(reason, _en)), findsNothing);
      }
    });

    testWidgets("a rules result's yellow and red dishes show their reason "
        "in the app's language, as a Keton result's do (issue #618)", (
      tester,
    ) async {
      // Arrange: the rule engine's own verdicts on QA's dish and a red
      // one, stamped as the router stamps them when the server is down.
      final yellow = _dish(
        'סלט קיסר עם חזה עוף בגריל בלי קרוטונים',
        id: 'yellow',
      );
      final red = _dish('ספגטי בולונז', id: 'red');
      final menu = _menuOf([yellow, red]);
      final analysed =
          (await HeuristicMenuClassifier(
            clock: FakeClock(DateTime.utc(2026)),
          ).classify(menu) as MenuAnalysed).copyWithEngine(
            const RulesEngine(
              reason: MenuAnalysisFailureReason.backendUnreachable,
            ),
          );
      expect(analysed.dishes.map((dish) => dish.verdict), [
        DishVerdict.modifiable,
        DishVerdict.nonKeto,
      ]);
      final redDish = analysed.dishes.last;
      expect(redDish.whyIn('en'), startsWith('Built on'));
      expect(redDish.whyIn('he'), startsWith('המנה מבוססת על'));

      for (final (locale, yellowWhy, redWhy) in [
        (const Locale('en'), yellowWhyEn, redDish.whyIn('en')),
        (const Locale('he'), yellowWhyHe, redDish.whyIn('he')),
      ]) {
        final controller = _controllerFor(
          repository: FakeMenuRepository()..stub(_ref, MenuFetched(menu: menu)),
          classifier: FakeMenuClassifier()..respondWith(analysed),
        );

        // Act
        await _pump(tester, controller, locale: locale);
        await tester.pumpAndSettle();

        // Assert: one reason line per dish, in the app's language.
        expect(controller.engine, isA<RulesEngine>());
        final reasons = tester.widgetList<Text>(
          find.byKey(const ValueKey('dishCardReason')),
        );
        expect(reasons.map((reason) => reason.data), [
          yellowWhy,
          redWhy,
        ], reason: '$locale');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets(
      'tapping the RulesReasonBanner Retry action re-runs the classifier '
      'without refetching the menu (issue #68)',
      (tester) async {
        // Arrange
        final green = _dish('Steak', id: 'green');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([green])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.timeout,
              ),
              analysedAt: DateTime.utc(2026),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );
        await _pump(tester, controller);
        await tester.pumpAndSettle();
        final loadCallsBefore = repository.loadCalls.length;
        final classifyCallsBefore = classifier.calls.length;

        // Act
        await tester.tap(find.text(_en.actionRetry));
        await tester.pumpAndSettle();

        // Assert: reclassified, but no new fetch.
        expect(repository.loadCalls.length, equals(loadCallsBefore));
        expect(classifier.calls.length, greaterThan(classifyCallsBefore));
      },
    );

    testWidgets(
      'the RulesReasonBanner offers no Retry action for notConfigured '
      '(issue #68)',
      (tester) async {
        // Arrange
        final green = _dish('Steak', id: 'green');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([green])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.notConfigured,
              ),
              analysedAt: DateTime.utc(2026),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.actionRetry), findsNothing);
      },
    );

    testWidgets(
      'build shows the offline banner while Connectivity reports offline '
      '(issue #68)',
      (tester) async {
        // Arrange
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        final controller = _controllerFor(repository: repository);

        // Act
        await _pump(
          tester,
          controller,
          connectivity: FakeConnectivity(online: false),
        );
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(OfflineBanner), findsOneWidget);
        expect(find.text(_en.offlineBannerMessage), findsOneWidget);
      },
    );

    testWidgets(
      'the offline banner is inset from a phone screen edges (R5 T19)',
      (tester) async {
        // Arrange
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        final controller = _controllerFor(repository: repository);

        // Act: a 390px phone, set after _pump's own tall surface.
        await _pump(
          tester,
          controller,
          connectivity: FakeConnectivity(online: false),
        );
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();

        // Assert
        final banner = tester.getRect(
          find.descendant(
            of: find.byType(OfflineBanner),
            matching: find.byType(AppNotice),
          ),
        );
        expect(banner.left, 20);
        expect(banner.right, 370);
      },
    );

    testWidgets(
      'build shows no offline banner while Connectivity reports online '
      '(issue #68)',
      (tester) async {
        // Arrange
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        final controller = _controllerFor(repository: repository);

        // Act
        await _pump(tester, controller, connectivity: FakeConnectivity());
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.offlineBannerMessage), findsNothing);
      },
    );

    testWidgets('Try again shows the loader for at least '
        'fetchRetryMinimumWait, however soon the same failure returns '
        '(issue #637)', (tester) async {
      // Arrange: a server that refuses at once, every time.
      final repository = FakeMenuRepository()
        ..stub(
          _ref,
          const MenuFetchFailed(
            reason: MenuFetchFailureReason.backendUnreachable,
          ),
        );
      final controller = _controllerFor(repository: repository);
      await _pump(tester, controller);
      await tester.pumpAndSettle();
      final calls = repository.loadCalls.length;

      // Act: one frame after the tap, the failure is already back.
      await tester.tap(find.text(_en.actionRetry));
      await tester.pump();
      await tester.pump();

      // Assert: the loader, not the page, and the fetch was made.
      expect(repository.loadCalls.length, calls + 1);
      expect(controller.fetchFailure, isNotNull);
      expect(find.byType(KetoLoaderStrip), findsOneWidget);
      expect(find.text(_en.actionRetry), findsNothing);

      // Act: a tap's worth short of the wait.
      await tester.pump(
        fetchRetryMinimumWait - const Duration(milliseconds: 50),
      );

      // Assert
      expect(find.byType(KetoLoaderStrip), findsOneWidget);

      // Act: the wait out.
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();

      // Assert: the same page again.
      expect(find.byType(KetoLoaderStrip), findsNothing);
      expect(find.text(_en.actionRetry), findsOneWidget);
    });

    testWidgets(
      'a fetch that fails after the device went offline brings the banner '
      'up (issue #700)',
      (tester) async {
        // Arrange: online when the screen opens; the fetch is held open.
        final connectivity = FakeConnectivity();
        final gate = Completer<void>();
        final repository = FakeMenuRepository()
          ..loadGate = gate.future
          ..stub(
            _ref,
            const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
          );
        final controller = _controllerFor(repository: repository);
        await _pump(tester, controller, connectivity: connectivity);
        await tester.pump();
        expect(find.text(_en.offlineBannerMessage), findsNothing);

        // Act: the network drops, then the fetch fails.
        connectivity.online = false;
        gate.complete();
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.offlineBannerMessage), findsOneWidget);
        expect(find.text(_en.fetchFailedOffline), findsOneWidget);
      },
    );

    testWidgets('the offline banner clears once a retry finds the device back '
        'online (issue #68)', (tester) async {
      // Arrange: offline at first, so the fetch fails and the banner
      // shows; the fake flips to online before the retry.
      final fakeConnectivity = FakeConnectivity(online: false);
      final repository = FakeMenuRepository()
        ..stub(
          _ref,
          const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
        );
      final controller = _controllerFor(repository: repository);
      await _pump(tester, controller, connectivity: fakeConnectivity);
      await tester.pumpAndSettle();
      expect(find.text(_en.offlineBannerMessage), findsOneWidget);

      // Act: back online, then retry.
      fakeConnectivity.online = true;
      repository.stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
      await tester.tap(find.text(_en.actionRetry));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.offlineBannerMessage), findsNothing);
      expect(find.text('Steak'), findsOneWidget);
    });

    testWidgets(
      "the legend states the rules' fixed 6g line, even for an analysis "
      'an older build recorded under another limit',
      (tester) async {
        // Arrange: a rules analysis recorded under a 9 g limit.
        final green = _dish('Steak', id: 'green');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([green])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.consentWithheld,
              ),
              analysedAt: DateTime.utc(2026),
              options: const AnalysisOptionsSnapshot(netCarbLimitGrams: 9),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );
        await _pump(tester, controller);
        await tester.pumpAndSettle();
        await _openFilters(tester);

        // Act
        await tester.tap(find.text(_en.legendToggle));
        await tester.pumpAndSettle();

        // Assert
        expect(
          find.textContaining(
            'net carbohydrates 6g or less',
            findRichText: true,
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'net carbohydrates 9g or less',
            findRichText: true,
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'tapping the legend toggle shows the same three verdict definitions '
      'the system prompt sends (issue #17), and hides them again',
      (tester) async {
        // Arrange
        final green = _dish('Steak', id: 'green');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([green])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.notConfigured,
              ),
              analysedAt: DateTime.utc(2026),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );
        await _pump(tester, controller);
        await tester.pumpAndSettle();
        await _openFilters(tester);

        // Assert: collapsed by default.
        expect(find.text(_en.legendToggle), findsOneWidget);
        expect(
          find.textContaining(_en.verdictOrderAsIs, findRichText: true),
          findsNothing,
        );

        // Act
        await tester.tap(find.text(_en.legendToggle));
        await tester.pumpAndSettle();

        // Assert: the definitions come from verdictDefinitionsFor
        // itself, not a re-typed copy.
        expect(find.text(_en.legendHide), findsOneWidget);
        expect(
          find.textContaining(_en.verdictOrderAsIs, findRichText: true),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'net carbohydrates 6g or less',
            findRichText: true,
          ),
          findsOneWidget,
        );
        expect(find.text(_en.legendNote), findsOneWidget);
        expect(find.text(_en.legendEngines), findsOneWidget);
        expect(find.text(_en.legendFoodOnly), findsOneWidget);

        // Assert: the search field is the only field behind the row.
        expect(find.byType(TextField), findsOneWidget);

        // Act: collapse again.
        await tester.tap(find.text(_en.legendHide));
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.legendToggle), findsOneWidget);
        expect(
          find.textContaining(
            'net carbohydrates 6g or less',
            findRichText: true,
          ),
          findsNothing,
        );
        expect(find.text(_en.legendEngines), findsNothing);
      },
    );

    for (final (locale, l10n) in [
      (const Locale('en'), _en),
      (const Locale('he'), _he),
    ]) {
      testWidgets(
        'a ModelEngine (Keton) result shows the Keton definitions and '
        'legendEngineModel, and names no AI model, prompt, gram limit or '
        'carb estimate, in ${locale.languageCode} (issue #528)',
        (tester) async {
          // Arrange: recorded under a 9 g limit, which a Keton legend must
          // not state, since Keton is given no limit.
          final green = _dish('Steak', id: 'green');
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([green])));
          final classifier = FakeMenuClassifier()
            ..respondWith(
              MenuAnalysed(
                dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
                unclassified: const <String>[],
                engine: const ModelEngine(model: 'keton', version: '0.4'),
                analysedAt: DateTime.utc(2026),
                options: const AnalysisOptionsSnapshot(netCarbLimitGrams: 9),
              ),
            );
          final controller = _controllerFor(
            repository: repository,
            classifier: classifier,
          );
          await _pump(tester, controller, locale: locale);
          await tester.pumpAndSettle();
          await tester.tap(find.text(l10n.menuFilters));
          await tester.pumpAndSettle();

          // Act
          await tester.tap(find.text(l10n.legendToggle));
          await tester.pumpAndSettle();

          // Assert: the Keton texts, the name from the stamp.
          for (final definition in [
            l10n.legendKetonOrderAsIs,
            l10n.legendKetonModifiable,
            l10n.legendKetonNonKeto,
          ]) {
            expect(
              find.textContaining(definition, findRichText: true),
              findsOneWidget,
            );
          }
          expect(find.text(l10n.legendEngineModel('Keton')), findsOneWidget);
          expect(find.text(l10n.legendFoodOnly), findsOneWidget);

          // Assert: nothing about the rules' definitions.
          expect(find.text(l10n.legendNote), findsNothing);
          expect(find.text(l10n.legendEngines), findsNothing);
          expect(
            find.textContaining(
              verdictDefinitionsFor(9).split('\n').first.split('—').last.trim(),
              findRichText: true,
            ),
            findsNothing,
          );
          expect(find.textContaining('9g', findRichText: true), findsNothing);
          expect(find.textContaining('6g', findRichText: true), findsNothing);
        },
      );
    }

    testWidgets(
      'build still shows the raw menu with analysisFailureMessage above it '
      'when analysis fails',
      (tester) async {
        // Arrange
        final steak = _dish('Steak');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([steak])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            const MenuAnalysisFailed(
              reason: MenuAnalysisFailureReason.badResponse,
              detail: 'bad json',
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert
        final message = analysisFailureMessage(
          MenuAnalysisFailureReason.badResponse,
          _en,
          detail: 'bad json',
        );
        expect(find.text(message), findsOneWidget);
        expect(find.text('Steak'), findsOneWidget);
        expect(find.byType(EngineChip), findsNothing);
        expect(find.byType(VerdictCounterTiles), findsNothing);
      },
    );

    testWidgets(
      'build composes the cachedFrom line and the analysisFailureMessage '
      'line when both apply',
      (tester) async {
        // Arrange
        final fetchedAt = DateTime.utc(2025, 12, 1, 8);
        final repository = FakeMenuRepository()
          ..stub(
            _ref,
            MenuFetched(
              menu: _menuOf([_dish('Steak')], fetchedAt: fetchedAt),
              fromCache: true,
              staleReason: MenuFetchFailureReason.offline,
            ),
          );
        final classifier = FakeMenuClassifier()
          ..respondWith(
            const MenuAnalysisFailed(reason: MenuAnalysisFailureReason.timeout),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert
        expect(
          find.text(
            analysisFailureMessage(MenuAnalysisFailureReason.timeout, _en),
          ),
          findsOneWidget,
        );
        expect(
          find.text(fetchFailureMessage(MenuFetchFailureReason.offline, _en)),
          findsOneWidget,
        );
        final formatted = DateFormat.yMMMd('en')
            .add_Hm()
            .format(fetchedAt.toLocal());
        expect(find.text(_en.cachedFrom(formatted)), findsOneWidget);
      },
    );

    for (final entry in {
      'light': AppTheme.light(),
      'dark': AppTheme.dark(),
    }.entries) {
      testWidgets(
        'build shows menuEmpty and a Refresh action for a menu with no '
        'dishes under the ${entry.key} theme (issue #63)',
        (tester) async {
          // Arrange
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf(const <Dish>[])));
          final controller = _controllerFor(repository: repository);

          // Act
          await _pump(tester, controller, theme: entry.value);
          await tester.pumpAndSettle();

          // Assert
          expect(find.text(_en.menuEmpty), findsOneWidget);
          expect(find.text(_en.actionRefreshMenu), findsOneWidget);
        },
      );
    }

    testWidgets("tapping the empty menu's Refresh action re-fetches with "
        'forceRefresh (issue #63)', (tester) async {
      // Arrange
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf(const <Dish>[])));
      final controller = _controllerFor(repository: repository);
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.text(_en.actionRefreshMenu));
      await tester.pumpAndSettle();

      // Assert
      expect(repository.loadCalls.last.forceRefresh, isTrue);
    });

    testWidgets(
      'tapping the Skip tile filters to red dishes only; tapping it again '
      'returns to all — issue #29 replaces the old always-shown collapsed '
      'red group with this tile',
      (tester) async {
        // Arrange
        final green = _dish('Steak', id: 'green');
        final red = _dish('Spaghetti Carbonara', id: 'red');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([green, red])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [
                _verdictFor(green, DishVerdict.orderAsIs),
                _verdictFor(red, DishVerdict.nonKeto),
              ],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.notConfigured,
              ),
              analysedAt: DateTime.utc(2026),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert: the default filter (all) shows every dish, red included.
        expect(find.text('Steak'), findsOneWidget);
        expect(find.text('Spaghetti Carbonara'), findsOneWidget);
        // The tile and the red dish's badge now share one name (#243), so
        // the tile is found inside the counter row.
        final skipTile = find.descendant(
          of: find.byType(VerdictCounterTiles),
          matching: find.text(_en.tileRedLabel.toUpperCase()),
        );
        expect(skipTile, findsOneWidget);

        // Act: tap the Skip tile.
        await tester.tap(skipTile);
        await tester.pumpAndSettle();

        // Assert: only the red dish shows, and the label says so.
        expect(find.text('Spaghetti Carbonara'), findsOneWidget);
        expect(find.text('Steak'), findsNothing);
        expect(find.text(_en.menuShowingRed), findsOneWidget);

        // Act: tap the now-active Skip tile again.
        await tester.tap(skipTile);
        await tester.pumpAndSettle();

        // Assert: back to showing everything.
        expect(find.text('Steak'), findsOneWidget);
        expect(find.text('Spaghetti Carbonara'), findsOneWidget);
        expect(find.text(_en.menuShowingAll(2)), findsOneWidget);
      },
    );

    testWidgets('the unclassified section renders each dish as a card with '
        'the neutral badge and its description (issue #244)', (tester) async {
      // Arrange: one dish the menu has, one name only the model gave.
      final green = _dish('Steak', id: 'green');
      const mystery = Dish(
        id: 'mystery',
        name: 'Mystery bowl',
        description: 'Chef special of the day',
        price: 42,
        options: <DishOption>[],
      );
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([green, mystery])));
      final classifier = FakeMenuClassifier()
        ..respondWith(
          MenuAnalysed(
            dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
            unclassified: const <String>['Mystery bowl', 'Invented plate'],
            engine: const RulesEngine(
              reason: MenuAnalysisFailureReason.notConfigured,
            ),
            analysedAt: DateTime.utc(2026),
          ),
        );
      final controller = _controllerFor(
        repository: repository,
        classifier: classifier,
      );

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();
      // Order as-is only: the section still shows them (constraint 8).
      await controller.setFilter(MenuFilter.greenOnly);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Invented plate'),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      // Assert: heading and explanation stay, each name is a DishCard.
      expect(find.text(_en.unclassifiedTitle(2)), findsOneWidget);
      expect(find.text(_en.unclassifiedExplain), findsOneWidget);
      expect(find.text('Mystery bowl'), findsOneWidget);
      expect(find.text('Chef special of the day'), findsOneWidget);
      expect(find.text('Invented plate'), findsOneWidget);
      expect(find.text(_en.unclassifiedBadge.toUpperCase()), findsNWidgets(2));
      expect(
        find.ancestor(
          of: find.text('Mystery bowl'),
          matching: find.byType(DishCard),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the unclassified section offers no Try again, which changed '
        'nothing (issue #587)', (tester) async {
      // Arrange
      final green = _dish('Steak', id: 'green');
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([green])));
      final classifier = FakeMenuClassifier()
        ..respondWith(
          MenuAnalysed(
            dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
            unclassified: const <String>['Mystery bowl'],
            engine: const RulesEngine(
              reason: MenuAnalysisFailureReason.notConfigured,
            ),
            analysedAt: DateTime.utc(2026),
          ),
        );
      final controller = _controllerFor(
        repository: repository,
        classifier: classifier,
      );
      _useTallSurface(tester);

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.unclassifiedExplain), findsOneWidget);
      final section = find.ancestor(
        of: find.text(_en.unclassifiedExplain),
        matching: find.byType(Column),
      );
      expect(
        find.descendant(
          of: section.first,
          matching: find.widgetWithText(TextButton, _en.actionRetry),
        ),
        findsNothing,
      );
    });

    testWidgets('switching the filter changes which cards are visible', (
      tester,
    ) async {
      // Arrange
      final green = _dish('Steak', id: 'green');
      final yellow = _dish('Fries', id: 'yellow');
      final red = _dish('Pasta', id: 'red');
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([green, yellow, red])));
      final classifier = FakeMenuClassifier()
        ..respondWith(
          MenuAnalysed(
            dishes: [
              _verdictFor(green, DishVerdict.orderAsIs),
              _verdictFor(yellow, DishVerdict.modifiable, modification: 'x'),
              _verdictFor(red, DishVerdict.nonKeto),
            ],
            unclassified: const <String>[],
            engine: const RulesEngine(
              reason: MenuAnalysisFailureReason.notConfigured,
            ),
            analysedAt: DateTime.utc(2026),
          ),
        );
      final controller = _controllerFor(
        repository: repository,
        classifier: classifier,
      );
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Act: tap the Order-as-is tile. Scoped to VerdictCounterTiles: its
      // label text is identical to the green DishCard's own StatusBadge
      // pill ("Order as-is"), so an unscoped find.text would be ambiguous.
      await tester.tap(
        find.descendant(
          of: find.byType(VerdictCounterTiles),
          matching: find.text(hyphensJoined(_en.tileGreenLabel.toUpperCase())),
        ),
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(DishCard), findsOneWidget);
      expect(find.text('Steak'), findsOneWidget);
      expect(find.text(_en.menuShowingGreen), findsOneWidget);
    });

    testWidgets(
      'a verdict filter with no matching dish says the group is empty, not '
      'that a search failed, with a Clear filter action (issues #63, #585)',
      (tester) async {
        // Arrange: every dish is green, so the yellow filter (set as a
        // saved filter would be; its 0 tile is disabled) leaves nothing
        // visible.
        final green = _dish('Steak', id: 'green');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([green])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.notConfigured,
              ),
              analysedAt: DateTime.utc(2026),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Act: the 0 tile is disabled, so a tap changes nothing.
        await tester.tap(find.text(_en.tileYellowLabel.toUpperCase()));
        await tester.pumpAndSettle();

        // Assert
        expect(controller.filter, MenuFilter.all);
        expect(find.text('Steak'), findsOneWidget);

        // Act
        await controller.setFilter(MenuFilter.yellowOnly);
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.menuNoResultsInGroup), findsOneWidget);
        expect(find.text(_en.menuNoResults), findsNothing);
        expect(find.text(_en.menuClearFilter), findsOneWidget);

        // Act: tapping it returns to the all filter and the dish
        // reappears.
        await tester.tap(find.text(_en.menuClearFilter));
        await tester.pumpAndSettle();

        // Assert
        expect(find.text('Steak'), findsOneWidget);
        expect(find.text(_en.menuClearFilter), findsNothing);
      },
    );

    testWidgets('menuNoResults from a search query alone (filter already all) '
        'shows no Clear filter action — the search field has its own '
        'clear button', (tester) async {
      // Arrange
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
      final controller = _controllerFor(repository: repository);
      await _pump(tester, controller);
      await tester.pumpAndSettle();
      await _openFilters(tester);

      // Act
      await tester.enterText(find.byType(TextField), 'sushi');
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.menuNoResults), findsOneWidget);
      expect(find.text(_en.menuClearFilter), findsNothing);
    });

    testWidgets('a menu whose every dish is unread says none could be '
        'placed, not that a search failed (issue #585)', (tester) async {
      // Arrange
      final repository = FakeMenuRepository()
        ..stub(
          _ref,
          MenuFetched(
            menu: _menuOf([_dish('Steak', id: 'a'), _dish('Soup', id: 'b')]),
          ),
        );
      final classifier = FakeMenuClassifier()
        ..respondWith(
          MenuAnalysed(
            dishes: const <AnalysedDish>[],
            unclassified: const <String>['Steak', 'Soup'],
            engine: const ModelEngine(model: 'keton', version: '0.4'),
            analysedAt: DateTime.utc(2026),
          ),
        );
      final controller = _controllerFor(
        repository: repository,
        classifier: classifier,
      );
      _useTallSurface(tester);

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.menuNoResultsAllUnread), findsOneWidget);
      expect(find.text(_en.menuNoResults), findsNothing);
      expect(find.text(_en.menuClearFilter), findsNothing);
      expect(find.text(_en.unclassifiedTitle(2)), findsOneWidget);
    });

    testWidgets('the Skip tile lists exactly its count, and the drinks of '
        'that verdict sit apart under a heading saying they are not '
        'counted (issue #585)', (tester) async {
      // Arrange: two red food dishes and two red drinks.
      final pasta = _dish('Pasta', id: 'pasta');
      final pizza = _dish('Pizza', id: 'pizza');
      final cola = _dish('Coca-Cola', id: 'cola');
      final beer = _dish('Beer', id: 'beer');
      final steak = _dish('Steak', id: 'steak');
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: <MenuCategory>[
          MenuCategory(id: 'c1', name: 'Mains', dishes: [steak, pasta, pizza]),
          MenuCategory(id: 'c2', name: 'Drinks', dishes: [cola, beer]),
        ],
      );
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: menu));
      final classifier = FakeMenuClassifier()
        ..respondWith(
          MenuAnalysed(
            dishes: [
              _verdictFor(steak, DishVerdict.orderAsIs),
              _verdictFor(pasta, DishVerdict.nonKeto),
              _verdictFor(pizza, DishVerdict.nonKeto),
              _verdictFor(cola, DishVerdict.nonKeto),
              _verdictFor(beer, DishVerdict.nonKeto),
            ],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'keton', version: '0.4'),
            analysedAt: DateTime.utc(2026),
          ),
        );
      final controller = _controllerFor(
        repository: repository,
        classifier: classifier,
      );
      _useTallSurface(tester);
      await _pump(tester, controller);
      await tester.pumpAndSettle();
      // Scoped to the tiles: a red card's badge reads "SKIP" too.
      final skipTile = find.descendant(
        of: find.byType(VerdictCounterTiles),
        matching: find.text(_en.tileRedLabel.toUpperCase()),
      );

      // Act
      await tester.tap(skipTile);
      await tester.pumpAndSettle();

      // Assert: the tile reads 2, two food cards precede the heading, and
      // the two drinks follow it.
      expect(controller.redCount, 2);
      final section = find.byKey(const ValueKey('menuUncountedSection'));
      expect(section, findsOneWidget);
      expect(
        find.descendant(
          of: section,
          matching: find.text(_en.menuUncountedHeading),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: section, matching: find.byType(DishCard)),
        findsNWidgets(2),
      );
      expect(find.byType(DishCard), findsNWidgets(4));
      for (final name in ['Pasta', 'Pizza']) {
        expect(
          find.descendant(of: section, matching: find.text(name)),
          findsNothing,
          reason: name,
        );
      }
      expect(find.text('Steak'), findsNothing);

      // Act: back to every dish.
      await tester.tap(skipTile);
      await tester.pumpAndSettle();

      // Assert: no section; every dish in one list.
      expect(section, findsNothing);
      expect(find.byType(DishCard), findsNWidgets(5));
    });

    testWidgets('the Showing line counts dishes as the tiles do and names '
        'the drinks apart (issue #605, QA F7)', (tester) async {
      // Arrange: three food dishes and two drinks, all placed.
      final steak = _dish('Steak', id: 'steak');
      final pasta = _dish('Pasta', id: 'pasta');
      final pizza = _dish('Pizza', id: 'pizza');
      final cola = _dish('Coca-Cola', id: 'cola');
      final beer = _dish('Beer', id: 'beer');
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: <MenuCategory>[
          MenuCategory(id: 'c1', name: 'Mains', dishes: [steak, pasta, pizza]),
          MenuCategory(id: 'c2', name: 'Drinks', dishes: [cola, beer]),
        ],
      );
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: menu));
      final classifier = FakeMenuClassifier()
        ..respondWith(
          MenuAnalysed(
            dishes: [
              _verdictFor(steak, DishVerdict.orderAsIs),
              _verdictFor(pasta, DishVerdict.nonKeto),
              _verdictFor(pizza, DishVerdict.nonKeto),
              _verdictFor(cola, DishVerdict.nonKeto),
              _verdictFor(beer, DishVerdict.orderAsIs),
            ],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'keton', version: '0.4'),
            analysedAt: DateTime.utc(2026),
          ),
        );
      final controller = _controllerFor(
        repository: repository,
        classifier: classifier,
      );
      _useTallSurface(tester);

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert: the line's 3 dishes are the tiles' 1 + 0 + 2.
      final tiles = tester.widget<VerdictCounterTiles>(
        find.byType(VerdictCounterTiles),
      );
      expect(tiles.greenCount + tiles.yellowCount + tiles.redCount, 3);
      expect(find.text(_en.menuShowingAllAndExtras(3, 2)), findsOneWidget);
      expect(find.text(_en.menuShowingAll(5)), findsNothing);
      expect(_en.menuShowingAllAndExtras(3, 2), contains('3 dishes'));
      expect(_en.menuShowingAllAndExtras(1, 1), contains('1 drink or extra'));
    });

    testWidgets(
      'tapping a yellow card opens the Waiter Card and the script text is '
      'present',
      (tester) async {
        // Arrange
        const script = 'Ask for a salad instead of fries.';
        final yellow = _dish('Fries', id: 'yellow');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([yellow])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [
                _verdictFor(
                  yellow,
                  DishVerdict.modifiable,
                  modification: script,
                ),
              ],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.notConfigured,
              ),
              analysedAt: DateTime.utc(2026),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Act
        await tester.tap(find.text(_en.dishCardAskWaiter));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.dishCardFullScreen));
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(WaiterCardSheet), findsOneWidget);
        expect(find.text(_en.waiterCardTitle), findsOneWidget);
        expect(find.text(script), findsWidgets);
      },
    );

    testWidgets(
      'opening the waiter card raises the screen brightness and restores '
      'it on close: MenuScreen passes its ScreenBrightness down, so the '
      'sheet is not left with the no-op default (issue #31)',
      (tester) async {
        // Arrange
        const script = 'Ask for a salad instead of fries.';
        final yellow = _dish('Fries', id: 'yellow');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([yellow])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [
                _verdictFor(
                  yellow,
                  DishVerdict.modifiable,
                  modification: script,
                ),
              ],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.notConfigured,
              ),
              analysedAt: DateTime.utc(2026),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );
        final brightness = FakeScreenBrightness();
        await _pump(tester, controller, screenBrightness: brightness);
        await tester.pumpAndSettle();
        expect(brightness.raiseCount, 0);

        // Act
        await tester.tap(find.text(_en.dishCardAskWaiter));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.dishCardFullScreen));
        await tester.pumpAndSettle();

        // Assert
        expect(brightness.raiseCount, 1);
        expect(brightness.restoreCount, 0);

        // Act again: dismissing the sheet must restore it.
        Navigator.of(tester.element(find.byType(WaiterCardSheet))).pop();
        await tester.pumpAndSettle();

        // Assert
        expect(brightness.restoreCount, 1);
      },
    );

    testWidgets('build renders Hebrew copy under the he locale', (
      tester,
    ) async {
      // Arrange
      final green = _dish('Steak', id: 'green');
      final red = _dish('Pasta', id: 'red');
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([green, red])));
      final classifier = FakeMenuClassifier()
        ..respondWith(
          MenuAnalysed(
            dishes: [
              _verdictFor(green, DishVerdict.orderAsIs),
              _verdictFor(red, DishVerdict.nonKeto),
            ],
            unclassified: const <String>[],
            engine: const RulesEngine(
              reason: MenuAnalysisFailureReason.notConfigured,
            ),
            analysedAt: DateTime.utc(2026),
          ),
        );
      final controller = _controllerFor(
        repository: repository,
        classifier: classifier,
      );

      // Act
      await _pump(tester, controller, locale: const Locale('he'));
      await tester.pumpAndSettle();

      // Assert
      // Each verdict name appears on its tile and on its dish's badge.
      expect(find.text(_he.tileGreenLabel.toUpperCase()), findsNWidgets(2));
      expect(find.text(_he.tileRedLabel.toUpperCase()), findsNWidgets(2));
      expect(find.text(_he.menuKetoScoreLabel.toUpperCase()), findsOneWidget);
    });

    testWidgets(
      'pulling the loaded menu down triggers a RefreshIndicator that calls '
      'MenuController.refresh (issue #49)',
      (tester) async {
        // Arrange
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        final controller = _controllerFor(repository: repository);
        await _pump(tester, controller);
        await tester.pumpAndSettle();
        final loadCallsBefore = repository.loadCalls.length;

        // Act: drag the list down far and fast enough to cross
        // RefreshIndicator's trigger threshold.
        // RefreshIndicator arms once the overscroll passes a sixth of the
        // viewport, which is ~260 px on the tall test surface _pump sets.
        await tester.fling(find.byType(ListView), const Offset(0, 600), 1000);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        // Assert: a second, forced load — MenuController.refresh's own
        // contract — beyond the one initState's open() already made.
        expect(repository.loadCalls.length, greaterThan(loadCallsBefore));
        expect(
          repository.loadCalls.last,
          equals((ref: _ref, forceRefresh: true)),
        );
      },
    );

    testWidgets(
      'pulling to refresh is not disabled by the active filter (issue #49)',
      (tester) async {
        // Arrange: filter narrowed to a verdict with no matching dish, so
        // visibleRows is empty, but the RefreshIndicator must still work.
        final green = _dish('Steak', id: 'green');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([green])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.notConfigured,
              ),
              analysedAt: DateTime.utc(2026),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );
        await _pump(tester, controller);
        await tester.pumpAndSettle();
        await controller.setFilter(MenuFilter.redOnly);
        await tester.pumpAndSettle();
        expect(find.byType(DishCard), findsNothing);
        final loadCallsBefore = repository.loadCalls.length;

        // Act
        // RefreshIndicator arms once the overscroll passes a sixth of the
        // viewport, which is ~260 px on the tall test surface _pump sets.
        await tester.fling(find.byType(ListView), const Offset(0, 600), 1000);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        // Assert
        expect(repository.loadCalls.length, greaterThan(loadCallsBefore));
      },
    );

    testWidgets(
      'retry after a failed fetch calls open again with forceRefresh true',
      (tester) async {
        // Arrange
        final repository = FakeMenuRepository()
          ..stub(
            _ref,
            const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
          );
        final controller = _controllerFor(repository: repository);
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Act
        await tester.tap(find.text(_en.actionRetry));
        await tester.pumpAndSettle();

        // Assert
        expect(
          repository.loadCalls,
          equals([
            (ref: _ref, forceRefresh: false),
            (ref: _ref, forceRefresh: true),
          ]),
        );
      },
    );

    group('personal notes (issue #52)', () {
      testWidgets(
        'a dish with a stored note shows it on the card, not the prompt',
        (tester) async {
          // Arrange
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
          final notes = FakeNotesStore();
          await notes.write(_ref, 'd1', 'Ask for no cheese.');
          final controller = _controllerFor(
            repository: repository,
            notes: notes,
          );

          // Act
          await _pump(tester, controller);
          await tester.pumpAndSettle();

          // Assert
          expect(find.text('Ask for no cheese.'), findsOneWidget);
          expect(find.byTooltip(_en.dishCardAddNote), findsNothing);
        },
      );

      testWidgets(
        'tapping the note prompt opens the note editor, and saving shows '
        'the note on the card afterwards',
        (tester) async {
          // Arrange
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
          final controller = _controllerFor(repository: repository);
          await _pump(tester, controller);
          await tester.pumpAndSettle();

          // Act: open the editor.
          await tester.tap(find.byTooltip(_en.dishCardAddNote));
          await tester.pumpAndSettle();

          // Assert: the sheet is open.
          expect(find.byType(NoteEditorSheet), findsOneWidget);

          // Act: type a note and save.
          // Scoped to the sheet: the menu's search field (issue #51) is a
          // TextField too, and it is still in the tree under the sheet.
          await tester.enterText(
            find.descendant(
              of: find.byType(NoteEditorSheet),
              matching: find.byType(TextField),
            ),
            'Waitstaff happily substituted cauliflower.',
          );
          await tester.tap(find.text(_en.noteEditorSave));
          await tester.pumpAndSettle();

          // Assert: the sheet closed and the card now shows the note.
          expect(find.byType(NoteEditorSheet), findsNothing);
          expect(
            find.text('Waitstaff happily substituted cauliflower.'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'clearing an existing note in the editor removes it from the card',
        (tester) async {
          // Arrange
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
          final notes = FakeNotesStore();
          await notes.write(_ref, 'd1', 'Ask for no cheese.');
          final controller = _controllerFor(
            repository: repository,
            notes: notes,
          );
          await _pump(tester, controller);
          await tester.pumpAndSettle();

          // Act: open the editor and clear.
          await tester.tap(find.text('Ask for no cheese.'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_en.noteEditorClear));
          await tester.pumpAndSettle();

          // Assert
          expect(find.byType(NoteEditorSheet), findsNothing);
          expect(find.text('Ask for no cheese.'), findsNothing);
          expect(find.byTooltip(_en.dishCardAddNote), findsOneWidget);
        },
      );

      testWidgets(
        'a note is shown for a non-keto dish too, not only a modifiable '
        'one',
        (tester) async {
          // Arrange
          final red = _dish('Pasta', id: 'red');
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([red])));
          final classifier = FakeMenuClassifier()
            ..respondWith(
              MenuAnalysed(
                dishes: [_verdictFor(red, DishVerdict.nonKeto)],
                unclassified: const <String>[],
                engine: const RulesEngine(
                  reason: MenuAnalysisFailureReason.notConfigured,
                ),
                analysedAt: DateTime.utc(2026),
              ),
            );
          final notes = FakeNotesStore();
          await notes.write(_ref, 'red', 'Skip it.');
          final controller = _controllerFor(
            repository: repository,
            classifier: classifier,
            notes: notes,
          );

          // Act
          await _pump(tester, controller);
          await tester.pumpAndSettle();

          // Assert
          expect(find.text('Skip it.'), findsOneWidget);
        },
      );
    });

    group('share action (issue #54)', () {
      testWidgets('the share action is absent without a MenuAnalysed result', (
        tester,
      ) async {
        // Arrange
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            const MenuAnalysisFailed(
              reason: MenuAnalysisFailureReason.badResponse,
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert: a failed analysis has no green or yellow dish to
        // share, and share is all the overflow holds (the drinks guide
        // moved to Explore, issue #257), so the whole overflow is hidden.
        expect(find.byTooltip(_en.actionMoreMenuOptions), findsNothing);
        expect(find.text(_en.actionShareMenu), findsNothing);
      });

      testWidgets('the share action appears once the analysis has at least one '
          'green or yellow dish', (tester) async {
        // Arrange
        final green = _dish('Steak', id: 'green');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([green])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.notConfigured,
              ),
              analysedAt: DateTime.utc(2026),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert: no icon in the bar; the overflow carries a text item.
        expect(find.byIcon(Icons.share), findsNothing);
        await tester.tap(find.byTooltip(_en.actionMoreMenuOptions));
        await tester.pumpAndSettle();
        expect(find.text(_en.actionShareMenu), findsOneWidget);
      });

      testWidgets('tapping the share action hands the sharer the text '
          'MenuShareText.build produces', (tester) async {
        // Arrange
        final green = _dish('Steak', id: 'green');
        final yellow = _dish('Fries', id: 'yellow');
        final menu = _menuOf([green, yellow]);
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: menu));
        final analysis = MenuAnalysed(
          dishes: [
            _verdictFor(green, DishVerdict.orderAsIs),
            _verdictFor(
              yellow,
              DishVerdict.modifiable,
              modification: 'Ask for a salad instead of fries.',
            ),
          ],
          unclassified: const <String>[],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: DateTime.utc(2026),
        );
        final classifier = FakeMenuClassifier()..respondWith(analysis);
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );
        final sharer = FakeMenuSharer();
        await _pump(tester, controller, menuSharer: sharer);
        await tester.pumpAndSettle();

        // Act
        await tester.tap(find.byTooltip(_en.actionMoreMenuOptions));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.actionShareMenu));
        await tester.pumpAndSettle();

        // Assert: the exact text MenuShareText.build produces for the
        // same inputs the screen itself reads — the pasted ref's slug
        // in words (#695), since _menuOf never sets venueName.
        final expected = MenuShareText.build(
          venueName: 'V1',
          preferences: const ['Keto'],
          safety: null,
          menu: menu,
          analysis: analysis,
        );
        expect(sharer.shareCalls, hasLength(1));
        expect(sharer.shareCalls.single.text, equals(expected));
      });

      group('when no share sheet can be shown (issue #586)', () {
        /// The texts `Clipboard.setData` was handed, or null to let the
        /// platform refuse every write.
        List<String>? clipboard;

        setUp(() {
          clipboard = <String>[];
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, (call) async {
                if (call.method != 'Clipboard.setData') return null;
                final copied = clipboard;
                if (copied == null) {
                  throw PlatformException(code: 'clipboard-refused');
                }
                final data = call.arguments as Map<Object?, Object?>;
                copied.add(data['text']! as String);
                return null;
              });
        });

        tearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        /// Pumps a one-green-dish menu over a sharer answering [outcome],
        /// taps Share in the overflow and returns the summary text.
        Future<String> share(WidgetTester tester, ShareOutcome outcome) async {
          final green = _dish('Steak', id: 'green');
          final menu = _menuOf([green]);
          final analysis = MenuAnalysed(
            dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'keton', version: '0.4'),
            analysedAt: DateTime.utc(2026),
          );
          final controller = _controllerFor(
            repository: FakeMenuRepository()
              ..stub(_ref, MenuFetched(menu: menu)),
            classifier: FakeMenuClassifier()..respondWith(analysis),
          );
          final sharer = FakeMenuSharer()..answer = outcome;
          await _pump(tester, controller, menuSharer: sharer);
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip(_en.actionMoreMenuOptions));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_en.actionShareMenu));
          await tester.pumpAndSettle();
          expect(sharer.shareCalls, hasLength(1));
          return MenuShareText.build(
            venueName: 'V1',
            preferences: const ['Keto'],
            safety: null,
            menu: menu,
            analysis: analysis,
          );
        }

        testWidgets('the summary is copied and a notice says so', (
          tester,
        ) async {
          // Act
          final text = await share(tester, ShareOutcome.unavailable);

          // Assert
          expect(clipboard, [text]);
          expect(find.text(_en.menuShareCopied), findsOneWidget);
        });

        testWidgets('a clipboard that refuses too gets its own notice', (
          tester,
        ) async {
          // Arrange
          clipboard = null;

          // Act
          await share(tester, ShareOutcome.unavailable);

          // Assert
          expect(find.text(_en.menuShareFailed), findsOneWidget);
          expect(find.text(_en.menuShareCopied), findsNothing);
        });

        for (final outcome in [ShareOutcome.shared, ShareOutcome.dismissed]) {
          testWidgets('a ${outcome.name} share copies nothing and shows no '
              'notice', (tester) async {
            // Act
            await share(tester, outcome);

            // Assert
            expect(clipboard, isEmpty);
            expect(find.byType(SnackBar), findsNothing);
          });
        }
      });
    });

    group('search and category jump (issue #51)', () {
      testWidgets('typing in the search field narrows the dish cards', (
        tester,
      ) async {
        // Arrange
        final steak = _dish('Grilled Steak', id: 'steak');
        final salad = _dish('Greek Salad', id: 'salad');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([steak, salad])));
        final controller = _controllerFor(repository: repository);
        await _pump(tester, controller);
        await tester.pumpAndSettle();
        expect(find.byType(DishCard), findsNWidgets(2));
        await _openFilters(tester);

        // Act
        await tester.enterText(find.byType(TextField), 'steak');
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(DishCard), findsOneWidget);
        expect(find.text('Grilled Steak'), findsOneWidget);
        expect(find.text('Greek Salad'), findsNothing);
      });

      testWidgets(
        'clearing the search field with its clear button restores every '
        'dish card',
        (tester) async {
          // Arrange
          final steak = _dish('Grilled Steak', id: 'steak');
          final salad = _dish('Greek Salad', id: 'salad');
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([steak, salad])));
          final controller = _controllerFor(repository: repository);
          await _pump(tester, controller);
          await tester.pumpAndSettle();
          await _openFilters(tester);
          await tester.enterText(find.byType(TextField), 'steak');
          await tester.pumpAndSettle();
          expect(find.byType(DishCard), findsOneWidget);

          // Act
          await tester.tap(find.byIcon(Icons.clear));
          await tester.pumpAndSettle();

          // Assert
          expect(find.byType(DishCard), findsNWidgets(2));
        },
      );

      testWidgets(
        "tapping a category chip brings that category's header on screen "
        '— it is not there before the tap, since a ListView is lazy and '
        'this menu is long enough to keep it off the built range',
        (tester) async {
          // Arrange: eight categories of five dishes each — long enough
          // that the last category's header is not yet in the element
          // tree when the screen first settles.
          final categories = <MenuCategory>[
            for (var c = 0; c < 8; c++)
              MenuCategory(
                id: 'cat$c',
                name: 'Category $c',
                dishes: [
                  for (var d = 0; d < 5; d++) _dish('Dish $c-$d', id: 'd$c-$d'),
                ],
              ),
          ];
          final menu = Menu(
            venueRef: _ref,
            currency: 'ILS',
            fetchedAt: DateTime.utc(2026),
            categories: categories,
          );
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: menu));
          final controller = _controllerFor(repository: repository);
          await _pump(tester, controller);
          await tester.pumpAndSettle();

          // Assert: only the chip carries this label so far — the header
          // for the same category, far down the list, has not been built.
          expect(find.text('Category 7'), findsOneWidget);

          // Act: the eighth chip sits past the right edge of the chip
          // row, so scroll it into view first — a tap on an off-screen
          // widget lands on nothing.
          await tester.ensureVisible(find.text('Category 7'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Category 7'));
          await tester.pumpAndSettle();

          // Assert: the header (the styled Text; the chip's label has no
          // style of its own) is now built and on screen.
          final header = find.byWidgetPredicate(
            (widget) =>
                widget is Text &&
                widget.data == 'Category 7' &&
                widget.style != null,
            description: "the 'Category 7' heading",
          );
          expect(header, findsOneWidget);
          final headerRect = tester.getRect(header);
          final screen = tester.getRect(find.byType(MenuScreen));
          expect(screen.overlaps(headerRect), isTrue);
        },
      );
    });

    group('scanned pages (issue #89)', () {
      testWidgets('a scan whose pages are held reads as read from them and '
          'offers View pages, with no price', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()..put(_scanRef, _threePages());

        // Act
        await _pump(
          tester,
          _scanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert: named by its dish, labelled a scan once (issue #609),
        // by the source line alone (issue #622).
        expect(_headerTitle(tester), 'Grilled salmon');
        expect(find.text(_en.scannedMenuReadFromPages), findsNothing);
        expect(find.text(_en.scannedMenuViewPages), findsOneWidget);
        expect(find.text(_en.sourceScanned), findsNothing);
        expect(
          find.textContaining(_en.menuSourceLine(_en.sourceScanned, '')),
          findsOneWidget,
        );
        expect(find.textContaining(_en.sourcePasted), findsNothing);
        expect(find.text('19a3c0ffee0'), findsNothing);
        expect(find.textContaining('₪'), findsNothing);
      });

      testWidgets('pages too small to read well are named in one notice '
          'with a retake action (#565)', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()
          ..put(_scanRef, _threePages(), tooSmallPages: const <int>[1, 3]);

        // Act
        await _pump(
          tester,
          _scanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert
        expect(
          find.text(_en.scannedMenuPagesTooSmall(2, '1, 3')),
          findsOneWidget,
        );
        expect(find.text(_en.scannedMenuRetakeAction), findsOneWidget);
        // The dish is still listed (the header is named by it too, #609).
        expect(
          find.descendant(
            of: find.byType(DishCard),
            matching: find.text('Grilled salmon'),
          ),
          findsOneWidget,
        );
      });

      testWidgets('a one-page scan too small to read well speaks of the '
          'photo (#565)', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()
          ..put(
            _scanRef,
            ScannedMenu(pages: _threePages().pages.sublist(0, 1)),
            tooSmallPages: const <int>[1],
          );

        // Act
        await _pump(
          tester,
          _scanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.scannedMenuPhotoTooSmall), findsOneWidget);
      });

      testWidgets('pages nothing was read from are named in one notice with '
          'a retake action (#565, #588)', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()
          ..put(_scanRef, _threePages(), unreadPages: const <int>[2, 3]);

        // Act
        await _pump(
          tester,
          _scanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert
        expect(
          find.text(_en.scannedMenuPagesUnread(2, '2, 3')),
          findsOneWidget,
        );
        expect(find.text(_en.scannedMenuRetakeAction), findsOneWidget);
        // The dish is still listed (the header is named by it too, #609).
        expect(
          find.descendant(
            of: find.byType(DishCard),
            matching: find.text('Grilled salmon'),
          ),
          findsOneWidget,
        );
      });

      testWidgets('with pages both too small and unread, one retake action '
          'serves both notices (#588)', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()
          ..put(
            _scanRef,
            _threePages(),
            tooSmallPages: const <int>[1],
            unreadPages: const <int>[3],
          );

        // Act
        await _pump(
          tester,
          _scanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.scannedMenuPagesUnread(1, '3')), findsOneWidget);
        expect(find.text(_en.scannedMenuRetakeAction), findsOneWidget);
      });

      for (final (pages, message) in <(ScannedMenu, String)>[
        (_threePages(), _en.scannedMenuPagesDoubtful(1, '2')),
        (
          ScannedMenu(pages: _threePages().pages.sublist(0, 1)),
          _en.scannedMenuPhotoDoubtful,
        ),
      ]) {
        testWidgets('${pages.pages.length} pages, one a dish may be missing '
            'from: the menu says so and offers a retake (D106)', (
          tester,
        ) async {
          // Arrange
          final registry = ScannedPagesRegistry()
            ..put(
              _scanRef,
              pages,
              doubtfulPages: <int>[if (pages.pages.length == 1) 1 else 2],
            );

          // Act
          await _pump(
            tester,
            _scanController(),
            ref: _scanRef,
            scannedPages: registry,
          );
          await tester.pumpAndSettle();

          // Assert
          expect(find.text(message), findsOneWidget);
          expect(find.text(_en.scannedMenuRetakeAction), findsOneWidget);
        });
      }

      testWidgets('a scan with no page too small shows no retake notice', (
        tester,
      ) async {
        // Arrange
        final registry = ScannedPagesRegistry()..put(_scanRef, _threePages());

        // Act
        await _pump(
          tester,
          _scanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.scannedMenuRetakeAction), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('scan-pages-unread')),
          findsNothing,
        );
      });

      // Issue #581: a menu Komeet read itself stops at maxAnalysedDishes.
      const websiteRef = VenueRef(
        source: MenuSource.website,
        platformId: 'https://cafe.co.il',
      );
      for (final (ref, shown) in <(VenueRef, bool)>[
        (_scanRef, true),
        (websiteRef, true),
        (_ref, false),
      ]) {
        testWidgets('a ${ref.source.name} menu at the dish cap '
            '${shown ? 'says later dishes were not read' : 'says nothing'} '
            '(#581)', (tester) async {
          // Arrange
          final controller = _controllerFor(
            repository: FakeMenuRepository()
              ..stub(
                ref,
                MenuFetched(
                  menu: _menuOf([
                    for (var i = 0; i < maxAnalysedDishes; i++)
                      _dish('Dish $i', id: 'd$i'),
                  ], ref: ref),
                  fromCache: true,
                ),
              ),
          );

          // Act
          await _pump(tester, controller, ref: ref);
          await tester.pumpAndSettle();

          // Assert
          expect(
            find.text(_en.menuDishCapNotice(maxAnalysedDishes)),
            shown ? findsOneWidget : findsNothing,
          );
        });
      }

      testWidgets('a scan under the dish cap says nothing of it (#581)', (
        tester,
      ) async {
        // Act
        await _pump(tester, _scanController(), ref: _scanRef);
        await tester.pumpAndSettle();

        // Assert
        expect(
          find.byKey(const ValueKey<String>('menu-dish-cap')),
          findsNothing,
        );
      });

      testWidgets('the dish cap notice reads in Hebrew, with the limit '
          'grouped (#581)', (tester) async {
        // Arrange
        final controller = _controllerFor(
          repository: FakeMenuRepository()
            ..stub(
              _scanRef,
              MenuFetched(
                menu: _menuOf([
                  for (var i = 0; i < maxAnalysedDishes; i++)
                    _dish('מנה $i', id: 'd$i'),
                ], ref: _scanRef),
                fromCache: true,
              ),
            ),
        );

        // Act
        await _pump(
          tester,
          controller,
          ref: _scanRef,
          locale: const Locale('he'),
        );
        await tester.pumpAndSettle();

        // Assert
        final notice = _he.menuDishCapNotice(maxAnalysedDishes);
        expect(notice, contains('1,000'));
        expect(find.text(notice), findsOneWidget);
      });

      for (final fromScanTab in <bool>[true, false]) {
        testWidgets('retake goes to the Scan tab '
            '(${fromScanTab ? 'back to it' : 'opened afresh'}, #565)', (
          tester,
        ) async {
          // Arrange: the Scan tab, or another screen, under the menu.
          _useTallSurface(tester);
          final registry = ScannedPagesRegistry()
            ..put(_scanRef, _threePages(), tooSmallPages: const <int>[2]);
          final controller = _scanController();
          final scanBuilds = <int>[];
          Widget menu() => ChangeNotifierProvider<MenuController>.value(
            value: controller,
            child: MenuScreen(
              ref: _scanRef,
              screenBrightness: FakeScreenBrightness(),
              connectivity: FakeConnectivity(),
              externalLinkOpener: FakeExternalLinkOpener(),
              menuSharer: FakeMenuSharer(),
              scannedPages: registry,
            ),
          );
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              initialRoute: fromScanTab ? '/scan' : '/saved',
              onGenerateRoute: (settings) {
                if (settings.name == '/scan') scanBuilds.add(1);
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => Scaffold(body: Text('tab ${settings.name}')),
                );
              },
            ),
          );
          tester
              .state<NavigatorState>(find.byType(Navigator))
              .push(MaterialPageRoute<void>(builder: (_) => menu()));
          await tester.pumpAndSettle();
          final builtBefore = scanBuilds.length;

          // Act
          await tester.tap(find.text(_en.scannedMenuRetakeAction));
          await tester.pumpAndSettle();

          // Assert: on the Scan tab, the menu and any other screen gone.
          expect(find.text('tab /scan'), findsOneWidget);
          expect(find.byType(MenuScreen), findsNothing);
          expect(find.text('tab /saved'), findsNothing);
          // Back to it keeps the tab (and its pages); afresh opens one.
          expect(scanBuilds.length > builtBefore, !fromScanTab);
        });
      }

      testWidgets('View pages opens a dismissible sheet with a thumbnail '
          'per page and a PDF tile', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()..put(_scanRef, _threePages());
        await _pump(
          tester,
          _scanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Act
        await tester.tap(find.text(_en.scannedMenuViewPages));
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(ScannedPagesSheet), findsOneWidget);
        expect(find.text(_en.scannedMenuPagesTitle), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ScannedPagesSheet),
            matching: find.byType(Image),
          ),
          findsNWidgets(2),
        );
        expect(find.text(_en.scannedMenuPdfPage), findsOneWidget);

        // Act: dismiss it.
        await tester.tap(find.byTooltip(_en.scannedMenuPagesClose));
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(ScannedPagesSheet), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a scan whose pages are gone still reads as scanned, '
          'from the page numbers its dishes keep (issue #609)', (tester) async {
        // Act: no pages held, but the dishes remember their pages (D22).
        await _pump(tester, _pagedScanController(), ref: _scanRef);
        await tester.pumpAndSettle();

        // Assert
        expect(_headerTitle(tester), 'Grilled salmon, Caesar salad…');
        expect(find.textContaining('${_en.sourceScanned} · '), findsOneWidget);
        expect(find.textContaining(_en.sourcePasted), findsNothing);
      });

      testWidgets('the shared text names a paste as its header does '
          '(issue #609)', (tester) async {
        // Arrange
        final steak = _dish('Steak', id: 'green');
        final fries = _dish('Fries', id: 'yellow');
        final menu = _menuOf([steak, fries], ref: _scanRef);
        final analysis = MenuAnalysed(
          dishes: [
            _verdictFor(steak, DishVerdict.orderAsIs),
            _verdictFor(fries, DishVerdict.nonKeto),
          ],
          unclassified: const <String>[],
          engine: const RulesEngine(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
          analysedAt: DateTime.utc(2026),
        );
        final controller = _controllerFor(
          repository: FakeMenuRepository()
            ..stub(_scanRef, MenuFetched(menu: menu, fromCache: true)),
          classifier: FakeMenuClassifier()..respondWith(analysis),
        );
        final sharer = FakeMenuSharer();
        await _pump(tester, controller, ref: _scanRef, menuSharer: sharer);
        await tester.pumpAndSettle();

        // Act
        await tester.tap(find.byTooltip(_en.actionMoreMenuOptions));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.actionShareMenu));
        await tester.pumpAndSettle();

        // Assert
        expect(_headerTitle(tester), 'Steak, Fries');
        expect(
          sharer.shareCalls.single.text,
          MenuShareText.build(
            venueName: 'Steak, Fries',
            preferences: const ['Keto'],
            safety: null,
            menu: menu,
            analysis: analysis,
          ),
        );
      });

      testWidgets('a scan with no pages held and no page numbers reads as '
          'pasted (issue #609)', (tester) async {
        // Arrange: pages held for another scan only.
        final registry = ScannedPagesRegistry()
          ..put(
            const VenueRef(source: MenuSource.scan, platformId: 'other'),
            _threePages(),
          );

        // Act
        await _pump(
          tester,
          _scanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert
        expect(find.textContaining('${_en.sourcePasted} · '), findsOneWidget);
        expect(find.text(_en.scannedMenuReadFromPages), findsNothing);
        expect(find.text(_en.scannedMenuViewPages), findsNothing);
      });

      testWidgets('a non-scan menu never offers pages', (tester) async {
        // Arrange: a registry that, oddly, holds pages for a Wolt ref.
        final registry = ScannedPagesRegistry()..put(_ref, _threePages());
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));

        // Act
        await _pump(
          tester,
          _controllerFor(repository: repository),
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.scannedMenuReadFromPages), findsNothing);
        expect(find.text(_en.scannedMenuViewPages), findsNothing);
      });

      testWidgets('under Locale(he) the scanned header is Hebrew and '
          'right-to-left', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()..put(_scanRef, _threePages());

        // Act
        await _pump(
          tester,
          _scanController(),
          ref: _scanRef,
          locale: const Locale('he'),
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert
        expect(_headerTitle(tester), 'Grilled salmon');
        expect(
          find.textContaining(_he.menuSourceLine(_he.sourceScanned, '')),
          findsOneWidget,
        );
        expect(find.text(_he.scannedMenuReadFromPages), findsNothing);
        final context = tester.element(find.text(_he.scannedMenuViewPages));
        expect(Directionality.of(context), ui.TextDirection.rtl);
        final title = tester.getCenter(find.byKey(menuHeaderTitleKey));
        final score = tester.getCenter(find.byType(KetoScoreBadge));
        expect(score.dx, lessThan(title.dx));

        // Act: the sheet is Hebrew too.
        await tester.tap(find.text(_he.scannedMenuViewPages));
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_he.scannedMenuPagesTitle), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });

    group('scanned pages by dish (issue #296)', () {
      testWidgets('a held scan heads its dishes by page in order, unknown '
          'last, each with its page and dish count', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()..put(_scanRef, _threePages());

        // Act
        await _pump(
          tester,
          _pagedScanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert: three headers, top to bottom, no category heading.
        expect(find.byType(ScannedPageHeader), findsNWidgets(3));
        final one = tester.getTopLeft(_pageHeader(1)).dy;
        final two = tester.getTopLeft(_pageHeader(2)).dy;
        final unknown = tester.getTopLeft(_unknownPageHeader).dy;
        expect(one, lessThan(two));
        expect(two, lessThan(unknown));
        expect(find.text(_en.scannedPageHeader(1, 3)), findsOneWidget);
        expect(find.text(_en.scannedPageHeader(2, 3)), findsOneWidget);
        expect(find.text(_en.scannedPageDishCount(2)), findsOneWidget);
        expect(
          find.descendant(
            of: _pageHeader(2),
            matching: find.text(_en.scannedPageDishCount(1)),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _unknownPageHeader,
            matching: find.text(_en.scannedPageUnknown),
          ),
          findsOneWidget,
        );
        expect(find.text('Mains'), findsNothing);

        // Assert: each dish sits under its own page's header.
        final salad = tester.getTopLeft(find.text('Caesar salad')).dy;
        final ribeye = tester.getTopLeft(find.text('Ribeye')).dy;
        final mystery = tester.getTopLeft(find.text('Mystery dish')).dy;
        expect(salad, inExclusiveRange(one, two));
        expect(ribeye, inExclusiveRange(two, unknown));
        expect(mystery, greaterThan(unknown));

        // Assert: a held scan shows thumbnails and no pages-gone notice.
        expect(
          find.descendant(of: _pageHeader(1), matching: find.byType(Image)),
          findsOneWidget,
        );
        expect(find.text(_en.scannedMenuPagesGone), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('tapping a page header opens the pages sheet at that '
          'page', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()..put(_scanRef, _threePages());
        await _pump(
          tester,
          _pagedScanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Act
        await tester.tap(_pageHeader(2));
        await tester.pumpAndSettle();

        // Assert
        final sheet = tester.widget<ScannedPagesSheet>(
          find.byType(ScannedPagesSheet),
        );
        expect(sheet.initialPage, 1);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the page chips filter the dishes and All pages restores '
          'them', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()..put(_scanRef, _threePages());
        await _pump(
          tester,
          _pagedScanController(),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();
        expect(find.byType(DishCard), findsNWidgets(4));
        expect(_pageChip(_en.scannedPageUnknown), findsOneWidget);

        // Act
        await tester.tap(_pageChip(_en.scannedMenuPageLabel(2)));
        await tester.pumpAndSettle();

        // Assert: page 2 alone, under its own header only.
        expect(find.byType(DishCard), findsOneWidget);
        expect(find.text('Ribeye'), findsOneWidget);
        expect(_pageHeader(2), findsOneWidget);
        expect(_pageHeader(1), findsNothing);
        expect(_unknownPageHeader, findsNothing);

        // Act: the last chip sits past the row's edge until scrolled to.
        await tester.ensureVisible(_pageChip(_en.scannedPageUnknown));
        await tester.pumpAndSettle();
        await tester.tap(_pageChip(_en.scannedPageUnknown));
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(DishCard), findsOneWidget);
        expect(find.text('Mystery dish'), findsOneWidget);
        expect(_unknownPageHeader, findsOneWidget);
        expect(_pageHeader(2), findsNothing);

        // Act
        await tester.ensureVisible(_pageChip(_en.scannedPageChipAll));
        await tester.pumpAndSettle();
        await tester.tap(_pageChip(_en.scannedPageChipAll));
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(DishCard), findsNWidgets(4));
        expect(find.byType(ScannedPageHeader), findsNWidgets(3));
      });

      testWidgets('a scan read from several pages with sections gets the '
          'section chips, and each page heads its sections again '
          '(issue #612)', (tester) async {
        // Arrange: Starters on page 1, Mains running on to page 2.
        final registry = ScannedPagesRegistry()..put(_scanRef, _threePages());
        final controller = _controllerFor(
          repository: FakeMenuRepository()
            ..stub(
              _scanRef,
              MenuFetched(
                menu: Menu(
                  venueRef: _scanRef,
                  currency: 'ILS',
                  fetchedAt: DateTime.utc(2026, 12, 8),
                  categories: [
                    MenuCategory(
                      id: 'scanned-1',
                      name: 'Starters',
                      dishes: [_pagedDish('Soup', 's1', 1)],
                    ),
                    MenuCategory(
                      id: 'scanned-2',
                      name: 'Mains',
                      dishes: [
                        _pagedDish('Ribeye', 'm1', 1),
                        _pagedDish('Salmon', 'm2', 2),
                      ],
                    ),
                  ],
                ),
                fromCache: true,
              ),
            ),
        );

        // Act
        await _pump(tester, controller, ref: _scanRef, scannedPages: registry);
        await tester.pumpAndSettle();

        // Assert: both section chips, beside the page chips.
        final chips = find.byType(CategoryChips);
        expect(
          find.descendant(of: chips, matching: find.text('Starters')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: chips, matching: find.text('Mains')),
          findsOneWidget,
        );
        expect(find.byType(ScannedPageChips), findsOneWidget);

        // Assert: page 1 heads Starters then Mains; page 2 heads Mains
        // again above its own dish.
        List<double> headerTops(String name) {
          final inChips = find
              .descendant(of: chips, matching: find.text(name))
              .evaluate()
              .toSet();
          return [
            for (final element in find.text(name).evaluate())
              if (!inChips.contains(element))
                tester
                    .getTopLeft(find.byElementPredicate((e) => e == element))
                    .dy,
          ]..sort();
        }

        final mains = headerTops('Mains');
        expect(mains, hasLength(2));
        expect(headerTops('Starters'), hasLength(1));
        final pageOne = tester.getTopLeft(_pageHeader(1)).dy;
        final pageTwo = tester.getTopLeft(_pageHeader(2)).dy;
        final starters = headerTops('Starters').single;
        final mainsOne = mains.first;
        final mainsTwo = mains.last;
        expect(pageOne, lessThan(starters));
        expect(starters, lessThan(tester.getTopLeft(find.text('Soup')).dy));
        expect(mainsOne, inExclusiveRange(starters, pageTwo));
        expect(mainsTwo, greaterThan(pageTwo));
        expect(
          tester.getTopLeft(find.text('Salmon')).dy,
          greaterThan(mainsTwo),
        );
        expect(tester.takeException(), isNull);
      });

      for (final (kind, id, name) in <(String, String, String)>[
        ('a paste', pastedCategoryId, 'Pasted menu'),
        ('a scan', scannedCategoryId, scannedCategoryNameEn),
      ]) {
        testWidgets('the dishes before the first heading of $kind have no '
            'header and no chip (issue #622)', (tester) async {
          // Arrange: one dish before any heading, then two sections.
          final controller = _controllerFor(
            repository: FakeMenuRepository()
              ..stub(
                _scanRef,
                MenuFetched(
                  menu: Menu(
                    venueRef: _scanRef,
                    currency: 'ILS',
                    fetchedAt: DateTime.utc(2026, 12, 8),
                    categories: [
                      MenuCategory(id: id, name: name, dishes: [_dish('Soup')]),
                      MenuCategory(
                        id: '$id-1',
                        name: 'Mains',
                        dishes: [_dish('Ribeye', id: 'm1')],
                      ),
                      MenuCategory(
                        id: '$id-2',
                        name: 'Desserts',
                        dishes: [_dish('Sorbet', id: 's1')],
                      ),
                    ],
                  ),
                  fromCache: true,
                ),
              ),
          );

          // Act
          await _pump(tester, controller, ref: _scanRef);
          await tester.pumpAndSettle();

          // Assert: the placeholder's name is nowhere: no chip, no header.
          expect(find.text(name), findsNothing);
          final chips = find.byType(CategoryChips);
          for (final section in <String>['Mains', 'Desserts']) {
            expect(
              find.descendant(of: chips, matching: find.text(section)),
              findsOneWidget,
            );
            // The chip and the header over the section's dishes.
            expect(find.text(section), findsNWidgets(2));
          }
          // Its dish is still listed, first.
          expect(
            tester.getTopLeft(find.text('Soup')).dy,
            lessThan(tester.getTopLeft(find.text('Ribeye')).dy),
          );
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('a one-page scan shows no page header and no page chips', (
        tester,
      ) async {
        // Arrange
        final registry = ScannedPagesRegistry()
          ..put(
            _scanRef,
            ScannedMenu(
              pages: <ScannedPage>[
                ScannedPage(mimeType: ScannedPage.png, bytes: _pngBytes),
              ],
            ),
          );

        // Act
        await _pump(
          tester,
          _pagedScanController(
            dishes: [
              _pagedDish('Grilled salmon', 'a', 1),
              _pagedDish('Caesar salad', 'b', 1),
            ],
          ),
          ref: _scanRef,
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert: no page heading, and no category heading either: one
        // category heads nothing (issue #593).
        expect(find.byType(ScannedPageHeader), findsNothing);
        expect(find.byType(ScannedPageChips), findsNothing);
        expect(find.text('Mains'), findsNothing);
        expect(find.byType(DishCard), findsNWidgets(2));
        expect(find.text(_en.scannedMenuPagesGone), findsNothing);
      });

      testWidgets('with the pages gone from memory the headers are numbered '
          'only, open nothing, and a notice says why', (tester) async {
        // Act: no registry holds this scan's pages.
        await _pump(
          tester,
          _pagedScanController(),
          ref: _scanRef,
          scannedPages: ScannedPagesRegistry(),
        );
        await tester.pumpAndSettle();

        // Assert: the count is the highest page a dish names.
        expect(find.text(_en.scannedPageHeader(1, 2)), findsOneWidget);
        expect(find.text(_en.scannedPageHeader(2, 2)), findsOneWidget);
        expect(_unknownPageHeader, findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ScannedPageHeader),
            matching: find.byType(Image),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(ScannedPageHeader),
            matching: find.byType(InkWell),
          ),
          findsNothing,
        );
        expect(find.bySemanticsLabel(_en.scannedPageHeaderOpen), findsNothing);
        expect(find.text(_en.scannedMenuPagesGone), findsOneWidget);
        expect(find.text(_en.scannedMenuViewPages), findsNothing);

        // Act: a tap opens nothing; the chips still filter.
        await tester.tap(_pageHeader(1));
        await tester.pumpAndSettle();
        expect(find.byType(ScannedPagesSheet), findsNothing);
        await tester.tap(_pageChip(_en.scannedMenuPageLabel(1)));
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(DishCard), findsNWidgets(2));
        expect(_pageHeader(2), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a Wolt menu shows no page header, chip or notice', (
        tester,
      ) async {
        // Arrange: Wolt dishes that, oddly, name pages.
        final registry = ScannedPagesRegistry()..put(_ref, _threePages());

        // Act
        await _pump(
          tester,
          _pagedScanController(ref: _ref),
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(ScannedPageHeader), findsNothing);
        expect(find.byType(ScannedPageChips), findsNothing);
        expect(find.text(_en.scannedMenuPagesGone), findsNothing);
        // One category: neither a chip nor a heading (issue #593).
        expect(find.text('Mains'), findsNothing);
        expect(find.byType(DishCard), findsNWidgets(4));
      });

      testWidgets('at 1200px the page chips wrap in the side pane beside '
          'the headed dish list', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()..put(_scanRef, _threePages());
        await _pump(
          tester,
          _pagedScanController(),
          ref: _scanRef,
          scannedPages: registry,
        );

        // Act
        tester.view.physicalSize = const Size(1200, 900);
        await tester.pumpAndSettle();

        // Assert
        final sidePane = find.byWidgetPredicate(
          (widget) => widget is ListView && widget.primary == false,
          description: 'the side pane',
        );
        expect(
          find.descendant(
            of: sidePane,
            matching: find.byType(ScannedPageChips),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(ScannedPageChips),
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: sidePane, matching: _pageHeader(1)),
          findsNothing,
        );
        expect(_pageHeader(1), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('under Locale(he) the page headers and chips are Hebrew '
          'and right-to-left', (tester) async {
        // Arrange
        final registry = ScannedPagesRegistry()..put(_scanRef, _threePages());

        // Act
        await _pump(
          tester,
          _pagedScanController(),
          ref: _scanRef,
          locale: const Locale('he'),
          scannedPages: registry,
        );
        await tester.pumpAndSettle();

        // Assert
        final title = find.text(_he.scannedPageHeader(1, 3));
        expect(title, findsOneWidget);
        expect(_pageChip(_he.scannedPageChipAll), findsOneWidget);
        expect(Directionality.of(tester.element(title)), ui.TextDirection.rtl);
        final header = tester.getRect(_pageHeader(1));
        expect(tester.getRect(title).right, greaterThan(header.center.dx));
        expect(tester.takeException(), isNull);
      });
    });

    group('content width on a wide window (issue #221)', () {
      /// A loaded menu with one green and one yellow dish, analysed, so
      /// the verdict tiles and two dish cards are on screen.
      MenuController analysedController() {
        final green = _dish('Steak', id: 'green');
        final yellow = _dish('Fries', id: 'yellow');
        return _controllerFor(
          repository: FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([green, yellow]))),
          classifier: FakeMenuClassifier()
            ..respondWith(
              MenuAnalysed(
                dishes: [
                  _verdictFor(green, DishVerdict.orderAsIs),
                  _verdictFor(
                    yellow,
                    DishVerdict.modifiable,
                    modification: 'Ask for a salad instead of fries.',
                  ),
                ],
                unclassified: const <String>[],
                engine: const ModelEngine(model: 'test-model', version: '0.4'),
                analysedAt: DateTime.utc(2026),
              ),
            ),
        );
      }

      /// Resizes the surface [_pump] set up to [width] logical pixels,
      /// keeping its height, and lays the screen out again.
      Future<void> resizeTo(WidgetTester tester, double width) async {
        tester.view.physicalSize = Size(width, 1600);
        await tester.pumpAndSettle();
      }

      testWidgets('at 1440px the dish cards and the verdict tiles sit '
          'inside the two-pane cap, centred in the window (issue #225 '
          'widened the cap past 1080px)', (tester) async {
        // Arrange
        await _pump(tester, analysedController());
        await tester.pumpAndSettle();

        // Act
        await resizeTo(tester, 1440);

        // Assert: the tiles (left pane) and the cards (right pane) sit
        // 20px inside a capped column with equal margins either side.
        const gutter = (1440 - menuTwoPaneMaxWidth) / 2;
        final tiles = tester.getRect(find.byType(VerdictCounterTiles));
        expect(tiles.width, lessThanOrEqualTo(contentMaxWidth));
        expect(tiles.left, closeTo(gutter + 20, 0.01));
        final cards = find.byType(DishCard);
        expect(cards, findsNWidgets(2));
        for (final card in cards.evaluate()) {
          final rect = tester.getRect(find.byWidget(card.widget));
          expect(rect.left, greaterThan(tiles.right));
          expect(rect.right, closeTo(1440 - gutter - 20, 0.01));
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('at 390px a dish card and the verdict tiles span the '
          'phone width inside the 20px gutters, as before the cap', (
        tester,
      ) async {
        // Arrange
        await _pump(tester, analysedController());
        await tester.pumpAndSettle();

        // Act
        await resizeTo(tester, 390);

        // Assert
        final tiles = tester.getRect(find.byType(VerdictCounterTiles));
        expect(tiles.left, 20);
        expect(tiles.width, 350);
        final card = tester.getRect(find.byType(DishCard).first);
        expect(card.left, 20);
        expect(card.width, 350);
        expect(tester.takeException(), isNull);
      });

      testWidgets('at 1440px a failed fetch reads inside the capped '
          'column', (tester) async {
        // Arrange
        final controller = _controllerFor(
          repository: FakeMenuRepository()
            ..stub(
              _ref,
              const MenuFetchFailed(
                reason: MenuFetchFailureReason.platformNotRead,
              ),
            ),
        );
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Act
        await resizeTo(tester, 1440);

        // Assert
        final message = fetchFailureMessage(
          MenuFetchFailureReason.platformNotRead,
          _en,
          platform: 'Wolt',
        );
        final rect = tester.getRect(find.text(message));
        const gutter = (1440 - contentMaxWidth) / 2;
        expect(rect.left, greaterThanOrEqualTo(gutter));
        expect(rect.right, lessThanOrEqualTo(1440 - gutter));
      });
    });

    group('two panes on a wide window (issue #225)', () {
      /// Eight categories of five dishes, the venue named "Sunny Diner",
      /// analysed by the model: "Dish 0-0" is the one yellow dish, every
      /// other dish is green.
      Menu longMenu() => Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: [
          for (var c = 0; c < 8; c++)
            MenuCategory(
              id: 'cat$c',
              name: 'Category $c',
              dishes: [
                for (var d = 0; d < 5; d++) _dish('Dish $c-$d', id: 'd$c-$d'),
              ],
            ),
        ],
        venueName: 'Sunny Diner',
      );

      /// A controller serving [longMenu] from [repository], analysed.
      MenuController longController(FakeMenuRepository repository) {
        final menu = longMenu();
        repository.stub(_ref, MenuFetched(menu: menu));
        return _controllerFor(
          repository: repository,
          classifier: FakeMenuClassifier()
            ..respondWith(
              MenuAnalysed(
                dishes: [
                  for (final dish in menu.allDishes)
                    if (dish.id == 'd0-0')
                      _verdictFor(
                        dish,
                        DishVerdict.modifiable,
                        modification: 'Swap the fries for a salad.',
                      )
                    else
                      _verdictFor(dish, DishVerdict.orderAsIs),
                ],
                unclassified: const <String>[],
                engine: const ModelEngine(model: 'test-model', version: '0.4'),
                analysedAt: DateTime.utc(2026),
              ),
            ),
        );
      }

      /// Pumps [controller]'s menu and lays it out [width] logical pixels
      /// wide and 900 tall.
      Future<void> pumpAt(
        WidgetTester tester,
        MenuController controller,
        double width,
      ) async {
        await _pump(tester, controller);
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpAndSettle();
      }

      /// The dish list: the one [ListView] holding the screen's scroll
      /// controller, in either layout.
      final dishList = find.byWidgetPredicate(
        (widget) => widget is ListView && widget.controller != null,
        description: 'the dish list',
      );

      /// The two-pane layout's side pane.
      final sidePane = find.byWidgetPredicate(
        (widget) => widget is ListView && widget.primary == false,
        description: 'the side pane',
      );

      /// The venue name inside the app bar, not the body header.
      final nameInAppBar = find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Sunny Diner'),
      );

      testWidgets('at 1200px the header, tiles, Filters row and chips stay '
          'put beside a dish list that scrolls on its own, and the app bar '
          'never names the venue; back at 390px it is one list again', (
        tester,
      ) async {
        // Arrange
        await pumpAt(tester, longController(FakeMenuRepository()), 1200);

        // Assert: two panes, the controls in the side pane, wrapped chips.
        expect(find.byType(ListView), findsNWidgets(2));
        expect(find.byType(VerticalDivider), findsOneWidget);
        for (final type in [
          VerdictCounterTiles,
          MenuFiltersRow,
          CategoryChips,
          KetoScoreBadge,
        ]) {
          expect(
            find.descendant(of: sidePane, matching: find.byType(type)),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(
            of: find.byType(CategoryChips),
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );
        final tiles = tester.getRect(find.byType(VerdictCounterTiles));
        final card = tester.getRect(find.byType(DishCard).first);
        expect(tiles.right, lessThan(card.left));
        final header = tester.getRect(find.text('Sunny Diner'));

        // Act
        await tester.drag(dishList, const Offset(0, -600));
        await tester.pumpAndSettle();

        // Assert: the dishes moved, the header did not, and the bar stays
        // empty since the header never went under it.
        expect(find.text('Dish 0-0'), findsNothing);
        expect(tester.getRect(find.text('Sunny Diner')), header);
        expect(nameInAppBar, findsNothing);

        // Act: narrow the window to a phone.
        tester.view.physicalSize = const Size(390, 900);
        await tester.pumpAndSettle();

        // Assert: one list from the top, so the bar is still empty, until
        // the header scrolls under it as before (issue #237).
        expect(find.byType(ListView), findsOneWidget);
        expect(find.byType(VerticalDivider), findsNothing);
        expect(nameInAppBar, findsNothing);
        await tester.drag(dishList, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(nameInAppBar, findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('at 1200px a category chip jumps the dish list, a search '
          'narrows it and a verdict tile filters it', (tester) async {
        // Arrange
        await pumpAt(tester, longController(FakeMenuRepository()), 1200);
        final heading = find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.data == 'Category 7' &&
              widget.style != null,
          description: "the 'Category 7' heading",
        );
        expect(heading, findsNothing);

        // Act: the chip is in reach without scrolling the chip row.
        await tester.tap(find.text('Category 7'));
        await tester.pumpAndSettle();

        // Assert: the heading is on screen inside the dish list.
        expect(heading, findsOneWidget);
        final list = tester.getRect(dishList);
        expect(list.overlaps(tester.getRect(heading)), isTrue);

        // Act
        await _openFilters(tester);
        await tester.enterText(_searchField, 'Dish 7-3');
        await tester.pumpAndSettle();

        // Assert: the one card left is that dish (the field holds the
        // same text, so the find is scoped to the cards).
        expect(find.byType(DishCard), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(DishCard),
            matching: find.text('Dish 7-3'),
          ),
          findsOneWidget,
        );

        // Act: clear the search, then filter to the one yellow dish.
        await tester.tap(find.byIcon(Icons.clear));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(VerdictCounterTiles),
            matching: find.text(_en.tileYellowLabel.toUpperCase()),
          ),
        );
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(DishCard), findsOneWidget);
        expect(find.text('Dish 0-0'), findsOneWidget);
        expect(find.text(_en.menuShowingYellow), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('at 1200px the refresh action and a pull on the dish list '
          'both refetch, and a dish still opens its Waiter Card', (
        tester,
      ) async {
        // Arrange
        final repository = FakeMenuRepository();
        await pumpAt(tester, longController(repository), 1200);
        final loadCallsBefore = repository.loadCalls.length;

        // Act
        await tester.tap(find.byTooltip(_en.actionRefreshMenu));
        await tester.pumpAndSettle();

        // Assert
        expect(repository.loadCalls.length, loadCallsBefore + 1);
        expect(
          repository.loadCalls.last,
          equals((ref: _ref, forceRefresh: true)),
        );

        // Act: pull the dish list down past RefreshIndicator's threshold.
        await tester.fling(dishList, const Offset(0, 600), 1000);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        // Assert
        expect(repository.loadCalls.length, loadCallsBefore + 2);
        expect(
          repository.loadCalls.last,
          equals((ref: _ref, forceRefresh: true)),
        );

        // Act
        await tester.tap(find.text(_en.dishCardAskWaiter));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.dishCardFullScreen));
        await tester.pumpAndSettle();

        // Assert
        expect(find.byType(WaiterCardSheet), findsOneWidget);
      });

      testWidgets('at 390px the menu is the one list it always was: tiles '
          'above the first card, chips in a sideways row, no divider', (
        tester,
      ) async {
        // Arrange & Act
        await pumpAt(tester, longController(FakeMenuRepository()), 390);

        // Assert
        expect(find.byType(ListView), findsOneWidget);
        expect(find.byType(VerticalDivider), findsNothing);
        final tiles = tester.getRect(find.byType(VerdictCounterTiles));
        final card = tester.getRect(find.byType(DishCard).first);
        expect(tiles.bottom, lessThan(card.top));
        expect(tiles.width, 350);
        expect(
          find.descendant(
            of: find.byType(CategoryChips),
            matching: find.byType(SingleChildScrollView),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('at 1200px an empty menu keeps the single capped column', (
        tester,
      ) async {
        // Arrange
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf(const <Dish>[])));

        // Act
        await pumpAt(tester, _controllerFor(repository: repository), 1200);

        // Assert
        expect(find.text(_en.menuEmpty), findsOneWidget);
        expect(find.byType(VerticalDivider), findsNothing);
        final rect = tester.getRect(find.text(_en.menuEmpty));
        expect(rect.left, greaterThanOrEqualTo((1200 - contentMaxWidth) / 2));
      });
    });

    group('right-to-left (architecture.md §8.3)', () {
      testWidgets(
        'under Locale(he) the screen renders under RTL directionality and '
        "mirrors the header: the score sits left of the venue's name",
        (tester) async {
          // Arrange
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));
          final controller = _controllerFor(repository: repository);

          // Act
          await _pump(tester, controller, locale: const Locale('he'));
          await tester.pumpAndSettle();

          // Assert: real layout mirroring, not only Hebrew strings under
          // an LTR frame — the same claim `waiter_card_sheet_test.dart`
          // and `venue_card_test.dart` already pin for their own screens.
          final context = tester.element(find.byType(MenuScreen));
          expect(Directionality.of(context), ui.TextDirection.rtl);
          final name = tester.getCenter(find.text('V1'));
          final score = tester.getCenter(find.byType(KetoScoreBadge));
          expect(score.dx, lessThan(name.dx));
          expect(tester.takeException(), isNull);
        },
      );
    });

    group('top of the list and the Filters row (issue #234)', () {
      testWidgets(
        'at 390×844 the first dish card is on screen without scrolling for '
        'a 20-dish menu with a rules banner',
        (tester) async {
          // Arrange: twenty described dishes, alternating green and
          // yellow, classified by the rules because no backend is
          // configured — the web build's everyday case — so the rules
          // banner shows above the list (the chip is dropped, #236).
          final dishes = <Dish>[
            for (var i = 0; i < 20; i++)
              Dish(
                id: 'd$i',
                name: 'Grilled chicken plate $i',
                description: 'Chicken thigh with a side of fries and salad',
                price: 62,
                options: const <DishOption>[],
              ),
          ];
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf(dishes)));
          final classifier = FakeMenuClassifier()
            ..respondWith(
              MenuAnalysed(
                dishes: [
                  for (final (i, dish) in dishes.indexed)
                    _verdictFor(
                      dish,
                      i.isEven ? DishVerdict.orderAsIs : DishVerdict.modifiable,
                      modification: i.isEven ? null : 'Swap the fries',
                    ),
                ],
                unclassified: const <String>[],
                engine: const RulesEngine(
                  reason: MenuAnalysisFailureReason.notConfigured,
                ),
                analysedAt: DateTime.utc(2026),
              ),
            );
          final controller = _controllerFor(
            repository: repository,
            classifier: classifier,
          );
          await _pump(tester, controller, theme: AppTheme.light());
          tester.view.physicalSize = const Size(390, 844);
          await tester.pumpAndSettle();
          expect(find.byType(RulesReasonBanner), findsOneWidget);

          // Assert: the whole first card sits inside the screen.
          final screen = tester.getRect(find.byType(MenuScreen));
          final firstCard = tester.getRect(find.byType(DishCard).first);
          expect(firstCard.top, greaterThanOrEqualTo(screen.top));
          expect(firstCard.bottom, lessThanOrEqualTo(screen.bottom));
        },
      );

      testWidgets(
        'the Filters row starts collapsed, and opening it shows the search '
        'field and the legend; closing it hides them again',
        (tester) async {
          // Arrange
          final green = _dish('Steak', id: 'green');
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([green])));
          final classifier = FakeMenuClassifier()
            ..respondWith(
              MenuAnalysed(
                dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
                unclassified: const <String>[],
                engine: const ModelEngine(model: 'keton', version: '0.4'),
                analysedAt: DateTime.utc(2026),
              ),
            );
          final controller = _controllerFor(
            repository: repository,
            classifier: classifier,
          );
          await _pump(tester, controller);
          await tester.pumpAndSettle();

          // Assert: collapsed — only the row itself shows.
          expect(find.text(_en.menuFilters), findsOneWidget);
          expect(find.byType(MenuSearchField), findsNothing);
          expect(find.text(_en.legendToggle), findsNothing);

          // Act
          await _openFilters(tester);

          // Assert
          expect(find.byType(MenuSearchField), findsOneWidget);
          expect(find.text(_en.legendToggle), findsOneWidget);

          // Act: close it again.
          await _openFilters(tester);

          // Assert
          expect(find.byType(MenuSearchField), findsNothing);
          expect(find.text(_en.legendToggle), findsNothing);
        },
      );

      testWidgets(
        'a search typed behind the Filters row keeps narrowing the list '
        'and keeps its text while the row is closed, and the closed row '
        'counts it as active',
        (tester) async {
          // Arrange
          final steak = _dish('Grilled Steak', id: 'steak');
          final salad = _dish('Greek Salad', id: 'salad');
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: _menuOf([steak, salad])));
          final controller = _controllerFor(repository: repository);
          await _pump(tester, controller);
          await tester.pumpAndSettle();
          await _openFilters(tester);
          await tester.enterText(find.byType(TextField), 'steak');
          await tester.pumpAndSettle();

          // Act: close the row.
          await tester.tap(find.text(_en.menuFiltersActive(1)));
          await tester.pumpAndSettle();

          // Assert: still narrowed, and the row says why.
          expect(find.byType(MenuSearchField), findsNothing);
          expect(find.byType(DishCard), findsOneWidget);
          expect(find.text(_en.menuFiltersActive(1)), findsOneWidget);

          // Act: open it again.
          await tester.tap(find.text(_en.menuFiltersActive(1)));
          await tester.pumpAndSettle();

          // Assert: the typed text survived.
          final field = tester.widget<TextField>(find.byType(TextField));
          expect(field.controller?.text, 'steak');
        },
      );

      testWidgets(
        'a verdict tile, a search behind the Filters row and a category '
        'chip still combine',
        (tester) async {
          // Arrange: a green and a yellow dish in each of two categories.
          final steak = _dish('Grilled Steak', id: 'steak');
          final burger = _dish('Steak Burger', id: 'burger');
          final salad = _dish('Greek Salad', id: 'salad');
          final wings = _dish('Hot Wings', id: 'wings');
          final menu = Menu(
            venueRef: _ref,
            currency: 'ILS',
            fetchedAt: DateTime.utc(2026),
            categories: [
              MenuCategory(id: 'c1', name: 'Mains', dishes: [steak, burger]),
              MenuCategory(id: 'c2', name: 'Starters', dishes: [salad, wings]),
            ],
          );
          final repository = FakeMenuRepository()
            ..stub(_ref, MenuFetched(menu: menu));
          final classifier = FakeMenuClassifier()
            ..respondWith(
              MenuAnalysed(
                dishes: [
                  _verdictFor(steak, DishVerdict.orderAsIs),
                  _verdictFor(
                    burger,
                    DishVerdict.modifiable,
                    modification: 'No bun',
                  ),
                  _verdictFor(salad, DishVerdict.orderAsIs),
                  _verdictFor(wings, DishVerdict.orderAsIs),
                ],
                unclassified: const <String>[],
                engine: const ModelEngine(model: 'keton', version: '0.4'),
                analysedAt: DateTime.utc(2026),
              ),
            );
          final controller = _controllerFor(
            repository: repository,
            classifier: classifier,
          );
          await _pump(tester, controller);
          await tester.pumpAndSettle();

          // Act: green only, then a search for "steak".
          await tester.tap(
            find.descendant(
              of: find.byType(VerdictCounterTiles),
              matching: find.text(
                hyphensJoined(_en.tileGreenLabel.toUpperCase()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await _openFilters(tester);
          await tester.enterText(_searchField, 'steak');
          await tester.pumpAndSettle();

          // Assert: only the green steak is left, under Mains.
          expect(find.byType(DishCard), findsOneWidget);
          expect(find.text('Grilled Steak'), findsOneWidget);
          expect(find.text('Steak Burger'), findsNothing);

          // Act: widen the search to the starters and jump to them.
          await tester.enterText(_searchField, 'wings');
          await tester.pumpAndSettle();
          await tester.tap(
            find.descendant(
              of: find.byType(CategoryChips),
              matching: find.text('Starters'),
            ),
          );
          await tester.pumpAndSettle();

          // Assert
          expect(find.byType(DishCard), findsOneWidget);
          expect(find.text('Hot Wings'), findsOneWidget);
        },
      );
    });
  });

  // D32: no result, whatever its engine, offers an "ask about this menu"
  // action.
  group('no ask-about-this-menu action (D32)', () {
    for (final (name, engine) in <(String, AnalysisEngine)>[
      ('a Keton', const ModelEngine(model: 'keton', version: '0.4')),
      ('a rules', const RulesEngine(reason: MenuAnalysisFailureReason.offline)),
    ]) {
      testWidgets('the app bar has no question action for $name '
          'result', (tester) async {
        // Arrange
        final green = _dish('Steak', id: 'green');
        final repository = FakeMenuRepository()
          ..stub(_ref, MenuFetched(menu: _menuOf([green])));
        final classifier = FakeMenuClassifier()
          ..respondWith(
            MenuAnalysed(
              dishes: [_verdictFor(green, DishVerdict.orderAsIs)],
              unclassified: const <String>[],
              engine: engine,
              analysedAt: DateTime.utc(2026),
            ),
          );
        final controller = _controllerFor(
          repository: repository,
          classifier: classifier,
        );

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(green.name), findsOneWidget);
        expect(find.byIcon(Icons.question_answer), findsNothing);
      });
    }
  });

  group('keyboard navigation (issue #264)', () {
    /// Which region of the menu body the focused widget sits in, or null.
    String? regionOfFocus() {
      final context = FocusManager.instance.primaryFocus?.context;
      if (context == null) return null;
      if (context.findAncestorWidgetOfExactType<VerdictCounterTiles>() !=
          null) {
        return 'tiles';
      }
      if (context.findAncestorWidgetOfExactType<MenuFiltersRow>() != null) {
        return 'filters';
      }
      if (context.findAncestorWidgetOfExactType<CategoryChips>() != null) {
        return 'chips';
      }
      if (context.findAncestorWidgetOfExactType<DishCard>() != null) {
        return 'dish';
      }
      return null;
    }

    testWidgets('Tab visits the tiles, then the Filters row, the category '
        'chips and the first dish, in that order, and Enter opens the '
        "dish's script", (tester) async {
      // Arrange: one yellow dish, so its card has the amber disclosure, and
      // a second category, so there is a chip row (issue #593).
      final yellow = _dish('Fries', id: 'yellow');
      final salad = _dish('Side salad', id: 'salad');
      final repository = FakeMenuRepository()
        ..stub(
          _ref,
          MenuFetched(
            menu: Menu(
              venueRef: _ref,
              currency: 'ILS',
              fetchedAt: DateTime.utc(2026),
              categories: <MenuCategory>[
                MenuCategory(id: 'c1', name: 'Mains', dishes: [yellow]),
                MenuCategory(id: 'c2', name: 'Sides', dishes: [salad]),
              ],
            ),
          ),
        );
      final classifier = FakeMenuClassifier()
        ..respondWith(
          MenuAnalysed(
            dishes: [
              _verdictFor(
                yellow,
                DishVerdict.modifiable,
                modification: 'Swap the fries for a salad.',
              ),
              _verdictFor(salad, DishVerdict.orderAsIs),
            ],
            unclassified: const <String>[],
            engine: const RulesEngine(
              reason: MenuAnalysisFailureReason.notConfigured,
            ),
            analysedAt: DateTime.utc(2026),
          ),
        );
      await _pump(
        tester,
        _controllerFor(repository: repository, classifier: classifier),
      );
      await tester.pumpAndSettle();

      // Act: Tab on, noting each region the first time focus enters it.
      final visited = <String>[];
      var tilesVisited = 0;
      for (var i = 0; i < 40 && !visited.contains('dish'); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final region = regionOfFocus();
        if (region == 'tiles') tilesVisited++;
        if (region != null && !visited.contains(region)) visited.add(region);
      }

      // Assert: two tile stops, as-is and with changes (the Skip tile
      // counts 0 and is disabled, issue #585), then the regions in reading
      // order.
      expect(tilesVisited, 2);
      expect(visited, <String>['tiles', 'filters', 'chips', 'dish']);

      // Act: the card's note button comes first; one more Tab reaches the
      // amber disclosure, which shows the ring.
      for (var i = 0; i < 3; i++) {
        if (focusRingShown(tester, find.byType(DishCard))) break;
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }

      // Assert
      expect(focusRingShown(tester, find.byType(DishCard)), isTrue);

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Swap the fries for a salad.'), findsOneWidget);
    });
  });

  group('rename a scanned menu (issue #315)', () {
    /// A history that already names [_scanRef] [name] in [city].
    FakeVisitHistoryStore namedHistory({String? name, String? city}) =>
        FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)))..seed(
          VisitEntry(
            ref: _scanRef,
            name: name,
            city: city,
            firstOpenedAt: DateTime.utc(2025),
            lastOpenedAt: DateTime.utc(2025),
            openCount: 1,
          ),
        );

    MenuController scanControllerOver(VisitHistoryStore history) =>
        _controllerFor(
          repository: FakeMenuRepository()
            ..stub(
              _scanRef,
              MenuFetched(
                menu: _menuOf([_dish('Grilled salmon')], ref: _scanRef),
                fromCache: true,
              ),
            ),
          history: history,
        );

    Future<void> openOverflow(WidgetTester tester) async {
      await tester.tap(find.byTooltip(_en.actionMoreMenuOptions));
      await tester.pumpAndSettle();
    }

    testWidgets("a platform menu's overflow has Share but no Rename", (
      tester,
    ) async {
      // Arrange
      final repository = FakeMenuRepository()
        ..stub(_ref, MenuFetched(menu: _menuOf([_dish('Steak')])));

      // Act
      await _pump(tester, _controllerFor(repository: repository));
      await tester.pumpAndSettle();
      await openOverflow(tester);

      // Assert
      expect(find.text(_en.actionShareMenu), findsOneWidget);
      expect(find.text(_en.menuRenameAction), findsNothing);
    });

    testWidgets("a scanned menu's overflow has Rename beside Share", (
      tester,
    ) async {
      // Act
      await _pump(tester, scanControllerOver(namedHistory()), ref: _scanRef);
      await tester.pumpAndSettle();
      await openOverflow(tester);

      // Assert
      expect(find.text(_en.menuRenameAction), findsOneWidget);
      expect(find.text(_en.actionShareMenu), findsOneWidget);
    });

    testWidgets('a scanned menu with nothing to share still offers Rename', (
      tester,
    ) async {
      // Arrange
      final controller = _controllerFor(
        repository: FakeMenuRepository()
          ..stub(
            _scanRef,
            MenuFetched(
              menu: _menuOf([_dish('Grilled salmon')], ref: _scanRef),
              fromCache: true,
            ),
          ),
        classifier: FakeMenuClassifier()
          ..respondWith(
            const MenuAnalysisFailed(
              reason: MenuAnalysisFailureReason.badResponse,
            ),
          ),
      );

      // Act
      await _pump(tester, controller, ref: _scanRef);
      await tester.pumpAndSettle();
      await openOverflow(tester);

      // Assert
      expect(find.text(_en.menuRenameAction), findsOneWidget);
      expect(find.text(_en.actionShareMenu), findsNothing);
    });

    testWidgets('the dialog opens prefilled; saving renames the header and '
        'the source line without reopening', (tester) async {
      // Arrange
      final history = namedHistory(name: 'Old name', city: 'Lod');
      await _pump(tester, scanControllerOver(history), ref: _scanRef);
      await tester.pumpAndSettle();
      expect(find.text('Old name'), findsOneWidget);

      // Act
      await openOverflow(tester);
      await tester.tap(find.text(_en.menuRenameAction));
      await tester.pumpAndSettle();

      // Assert: the dialog is titled and prefilled.
      expect(find.text(_en.menuRenameTitle), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('menuRenameName')))
            .controller!
            .text,
        'Old name',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('menuRenameCity')))
            .controller!
            .text,
        'Lod',
      );

      // Act
      await tester.enterText(
        find.byKey(const ValueKey('menuRenameName')),
        '  Café Noam ',
      );
      await tester.enterText(
        find.byKey(const ValueKey('menuRenameCity')),
        'Haifa',
      );
      await tester.tap(find.byKey(const ValueKey('menuRenameSave')));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Café Noam'), findsOneWidget);
      expect(find.text('Old name'), findsNothing);
      expect(
        find.textContaining(_en.sourceWithCity(_en.sourcePasted, 'Haifa')),
        findsOneWidget,
      );
      final stored = await history.read(_scanRef);
      expect(stored!.name, 'Café Noam');
      expect(stored.city, 'Haifa');
    });

    testWidgets('an empty name falls back to the dishes and an empty city '
        'leaves the source line bare (issue #609)', (tester) async {
      // Arrange
      final history = namedHistory(name: 'Old name', city: 'Lod');
      await _pump(tester, scanControllerOver(history), ref: _scanRef);
      await tester.pumpAndSettle();

      // Act
      await openOverflow(tester);
      await tester.tap(find.text(_en.menuRenameAction));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('menuRenameName')), '');
      await tester.enterText(find.byKey(const ValueKey('menuRenameCity')), ' ');
      await tester.tap(find.byKey(const ValueKey('menuRenameSave')));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Old name'), findsNothing);
      expect(_headerTitle(tester), 'Grilled salmon');
      expect(find.textContaining('${_en.sourcePasted} · '), findsOneWidget);
      expect(find.textContaining('Lod'), findsNothing);
      expect((await history.read(_scanRef))!.name, isNull);
      expect((await history.read(_scanRef))!.city, isNull);
    });

    testWidgets('cancelling changes nothing', (tester) async {
      // Arrange
      final history = namedHistory(name: 'Old name', city: 'Lod');
      await _pump(tester, scanControllerOver(history), ref: _scanRef);
      await tester.pumpAndSettle();

      // Act
      await openOverflow(tester);
      await tester.tap(find.text(_en.menuRenameAction));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('menuRenameName')),
        'Café Noam',
      );
      await tester.tap(find.text(_en.actionCancel));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Old name'), findsOneWidget);
      expect(history.renameCalls, isEmpty);
    });
  });

  group('MenuScreen and a menu notice (issue #445)', () {
    const noticeHeading = 'שימו לב! 💙';
    const noticeName = 'מידע לאלרגנים! 💙';
    const noticeText = 'למידע על אלרגנים יש ליצור קשר עם המסעדה!!';

    // The menu the issue was reported on, in small: a notice-only
    // category ahead of the real dishes.
    Menu menuWithNotice() => Menu(
      venueRef: _ref,
      currency: 'ILS',
      fetchedAt: DateTime.utc(2026),
      categories: <MenuCategory>[
        const MenuCategory(
          id: 'c0',
          name: noticeHeading,
          dishes: [
            Dish(
              id: 'notice',
              name: noticeName,
              description: noticeText,
              price: 0,
              options: <DishOption>[],
            ),
          ],
        ),
        MenuCategory(
          id: 'c1',
          name: 'Mains',
          dishes: [_dish('Steak', id: 'steak')],
        ),
      ],
    );

    MenuController controllerOver(Menu menu) => _controllerFor(
      repository: FakeMenuRepository()..stub(_ref, MenuFetched(menu: menu)),
    );

    testWidgets('the notice is not a dish card and its heading is neither a '
        'chip nor a section header', (tester) async {
      // Act
      await _pump(tester, controllerOver(menuWithNotice()));
      await tester.pumpAndSettle();

      // Assert: one card, for the steak; nothing of the notice on screen.
      expect(find.byType(DishCard), findsOneWidget);
      expect(find.text(noticeName), findsNothing);
      expect(find.text(noticeText), findsNothing);
      expect(find.text(noticeHeading), findsNothing);
      // Mains is the one dish category: a notice's heading does not make a
      // second one, so there is no chip row at all (issue #593).
      expect(
        find.descendant(
          of: find.byType(CategoryChips),
          matching: find.text('Mains'),
        ),
        findsNothing,
      );
      expect(find.text(_en.menuShowingAll(1)), findsOneWidget);
    });

    testWidgets('one quiet row offers the notice and opens on a tap', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, controllerOver(menuWithNotice()));
      await tester.pumpAndSettle();
      expect(find.byType(RestaurantNoticesRow), findsOneWidget);
      final label = find.text(_en.menuRestaurantNotices(1));
      expect(label, findsOneWidget);

      // Act
      await tester.tap(label);
      await tester.pumpAndSettle();

      // Assert: the restaurant's own words, and still one dish card.
      expect(find.text(noticeName), findsOneWidget);
      expect(find.text(noticeText), findsOneWidget);
      expect(find.byType(DishCard), findsOneWidget);

      // Act: a second tap closes it again.
      await tester.tap(label);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(noticeName), findsNothing);
    });

    testWidgets('a menu of only a notice says the menu has no dishes and '
        'still offers the notice (issue #460)', (tester) async {
      // Arrange
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: <MenuCategory>[menuWithNotice().categories.first],
      );

      // Act
      await _pump(tester, controllerOver(menu));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.menuEmpty), findsOneWidget);
      expect(find.text(_en.menuNoResults), findsNothing);
      expect(find.byType(RestaurantNoticesRow), findsOneWidget);
    });

    testWidgets('the category heading and the notice read right to left in '
        'the English UI (issue #463)', (tester) async {
      // Arrange
      final menu = Menu(
        venueRef: _ref,
        currency: 'ILS',
        fetchedAt: DateTime.utc(2026),
        categories: const <MenuCategory>[
          MenuCategory(
            id: 'c1',
            name: 'מבצעים:',
            dishes: [
              Dish(
                id: 'd',
                name: 'סטייק',
                description: '',
                price: 40,
                options: <DishOption>[],
              ),
            ],
          ),
          // A second category, so the headings are drawn (issue #593).
          MenuCategory(
            id: 'c2',
            name: 'שתייה',
            dishes: [
              Dish(
                id: 'w',
                name: 'מים',
                description: '',
                price: 8,
                options: <DishOption>[],
              ),
            ],
          ),
        ],
      );

      // Act
      await _pump(tester, controllerOver(menu));
      await tester.pumpAndSettle();

      // Assert: the heading, not the chip beside it.
      final heading = find.text('מבצעים:');
      final texts = tester.widgetList<Text>(heading).toList();
      expect(texts.map((t) => t.textDirection), contains(ui.TextDirection.rtl));
      expect(
        texts.every((t) => t.textDirection == ui.TextDirection.rtl),
        isTrue,
      );
    });

    testWidgets('a menu with no notice has no notices row', (tester) async {
      // Act
      await _pump(tester, controllerOver(_menuOf([_dish('Steak')])));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(RestaurantNoticesRow), findsNothing);
      expect(find.byType(DishCard), findsOneWidget);
    });
  });
}
