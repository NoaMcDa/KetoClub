import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/saved_screen.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/state/saved_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/premium_gates.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/engine_chip.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/skeletons.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_entitlement.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_visit_history_store.dart';

/// The English strings a test can read expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

const VenueRef _woltRef = VenueRef(
  source: MenuSource.wolt,
  platformId: 'vitrina-lilinblum',
);

/// A Recent row's count of one verdict, "{label}: {count}" (issue #591).
String _count(String label, int count, [AppLocalizations? l10n]) =>
    (l10n ?? _en).tileSemanticLabel(label, count);

/// The labelled Keep toggle reading [label] (issue #591).
Finder _keepButton(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(TextButton));

/// A minimal, valid [Menu] for [ref] fetched at [fetchedAt], with [dishes]
/// dishes and [venueName]. The dishes are named "מנה 0", "מנה 1"...: a
/// Hebrew menu, which gets verdicts (D40); [names], when given, names them
/// instead, one dish each.
Menu _menuWith(
  VenueRef ref,
  DateTime fetchedAt, {
  int dishes = 1,
  String? venueName,
  List<String>? names,
}) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: fetchedAt,
  venueName: venueName,
  categories: [
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: [
        for (var i = 0; i < (names?.length ?? dishes); i++)
          Dish(
            id: 'd$i',
            name: names?[i] ?? 'מנה $i',
            description: '',
            price: 10,
            options: const [],
          ),
      ],
    ),
  ],
);

/// A [MenuAnalysed] placing one green, one yellow and one red dish, which
/// scores `(1 + 0.5) / 3 * 10 = 5.0`.
MenuAnalysed _mixedAnalysis() => MenuAnalysed(
  dishes: const <AnalysedDish>[
    AnalysedDish(
      dishId: 'd0',
      name: 'Dish 0',
      verdict: DishVerdict.orderAsIs,
      why: 'No starch.',
    ),
    AnalysedDish(
      dishId: 'd1',
      name: 'Dish 1',
      verdict: DishVerdict.modifiable,
      why: 'Has a side.',
      modification: 'Swap the side.',
    ),
    AnalysedDish(
      dishId: 'd2',
      name: 'Dish 2',
      verdict: DishVerdict.nonKeto,
      why: 'Pasta.',
    ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'test/model', version: '0.4'),
  analysedAt: DateTime.utc(2026),
);

/// A Recent list's stores and its controller: a fake cache and a fake
/// visit history, seeded through [open] and [visit].
final class _Harness {
  /// The cached menus.
  final FakeMenuRepository repository = FakeMenuRepository();

  /// The menus opened on this device.
  final FakeVisitHistoryStore history = FakeVisitHistoryStore(
    FakeClock(DateTime.utc(2026)),
  );

  /// The controller under the screen, over [repository] and [history].
  late final SavedController controller = SavedController(repository, history);

  /// Caches [cached] and records a visit to it — the state opening a menu
  /// leaves behind — last opened at [openedAt] (default: when the menu
  /// was fetched), under [name] and in [city].
  void open(
    CachedMenu cached, {
    DateTime? openedAt,
    String? name,
    String? city,
    int openCount = 1,
  }) {
    repository.seedCache(cached);
    visit(
      cached.menu.venueRef,
      openedAt: openedAt ?? cached.menu.fetchedAt,
      name: name,
      city: city,
      openCount: openCount,
    );
  }

  /// Records a visit to [ref] only, with no cached copy unless [open] or
  /// the repository adds one; [openedAt] defaults to now.
  void visit(
    VenueRef ref, {
    DateTime? openedAt,
    String? name,
    String? city,
    int openCount = 1,
    int? dishCount,
    double? score,
    int? greenCount,
    int? yellowCount,
  }) {
    final at = openedAt ?? DateTime.now();
    history.seed(
      VisitEntry(
        ref: ref,
        name: name,
        city: city,
        firstOpenedAt: at,
        lastOpenedAt: at,
        openCount: openCount,
        dishCount: dishCount,
        score: score,
        greenCount: greenCount,
        yellowCount: yellowCount,
      ),
    );
  }
}

Future<void> _pump(
  WidgetTester tester,
  SavedController controller, {
  Locale locale = const Locale('en'),
  ValueChanged<String>? onNavigate,
  ValueChanged<Object?>? onNavigateArguments,
  ThemeData? theme,
  List<NavigatorObserver> navigatorObservers = const <NavigatorObserver>[],
  PremiumController? premium,
}) {
  final app = MaterialApp(
    theme: theme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    navigatorObservers: navigatorObservers,
    onGenerateRoute: (settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) {
        if (settings.name != '/') {
          onNavigate?.call(settings.name!);
          onNavigateArguments?.call(settings.arguments);
        }
        return settings.name == '/'
            ? ChangeNotifierProvider<SavedController>.value(
                value: controller,
                child: const SavedScreen(),
              )
            : Text('pushed:${settings.name}');
      },
    ),
  );
  return tester.pumpWidget(
    premium == null
        ? app
        : ChangeNotifierProvider<PremiumController>.value(
            value: premium,
            child: app,
          ),
  );
}

/// The rectangle, on screen, of the glyphs of the text [finder] finds: a
/// text given its row's whole width is as wide as the row, wherever its
/// words sit in it.
Rect _inkOf(WidgetTester tester, Finder finder) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(
      baseOffset: 0,
      extentOffset: paragraph.text.toPlainText().length,
    ),
  );
  final ink = boxes
      .map((box) => box.toRect())
      .reduce((a, b) => a.expandToInclude(b));
  return ink.shift(paragraph.localToGlobal(Offset.zero));
}

/// Whether [first] is read before [second] in a page laid out in
/// [direction]: on a line above it, or on the same line and nearer that
/// line's start (left in English, right in Hebrew).
bool _readsBefore(Rect first, Rect second, TextDirection direction) {
  if (first.bottom <= second.top) return true;
  if (second.bottom <= first.top) return false;
  return direction == TextDirection.rtl
      ? first.right > second.right
      : first.left < second.left;
}

/// The rectangle of the title row holding the name [title] finds (#628).
Rect _titleRowOf(WidgetTester tester, Finder title) => tester.getRect(
  find.ancestor(of: title, matching: find.byType(SizedBox)).first,
);

/// A [NavigatorObserver] recording the name of every route a
/// [Navigator.pushReplacementNamed] call replaces the current one with
/// (issue #63) — the way [SavedScreen]'s empty-state actions switch to
/// the Map and Scan tabs (issue #733).
final class _ReplaceRecordingObserver extends NavigatorObserver {
  /// Every replacement route's name, in call order.
  final List<String?> replacedWith = <String?>[];

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    replacedWith.add(newRoute?.settings.name);
  }
}

void main() {
  group('SavedScreen', () {
    testWidgets('a pasted menu is titled by its first dishes and labelled '
        'Pasted menu, never by its hash (issues #83, #591)', (tester) async {
      // Arrange
      const scanRef = VenueRef(source: MenuSource.scan, platformId: '0badf00d');
      final h = _Harness()
        ..open(CachedMenu(menu: _menuWith(scanRef, DateTime.now().toUtc())));
      final controller = h.controller;

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert: the title, and the "{platform} · {age}" line, which names
      // a paste as one (issue #609).
      expect(find.text('מנה 0'), findsOneWidget);
      expect(find.textContaining('${_en.sourcePasted} · '), findsOneWidget);
      expect(find.textContaining(_en.sourceScanned), findsNothing);
      expect(find.text('0badf00d'), findsNothing);
    });

    testWidgets('two pasted menus read apart: each is titled by its first two '
        'dishes, with an ellipsis when it has more (issue #591)', (
      tester,
    ) async {
      // Arrange
      const first = VenueRef(source: MenuSource.scan, platformId: 'aaaa');
      const second = VenueRef(source: MenuSource.scan, platformId: 'bbbb');
      final now = DateTime.now().toUtc();
      final h = _Harness()
        ..open(CachedMenu(menu: _menuWith(first, now, dishes: 3)))
        ..open(
          CachedMenu(
            menu: Menu(
              venueRef: second,
              currency: 'ILS',
              fetchedAt: now,
              categories: const [
                MenuCategory(
                  id: 'c1',
                  name: 'עיקריות',
                  dishes: [
                    Dish(
                      id: 'a',
                      name: 'סטייק אנטריקוט',
                      description: '',
                      price: 90,
                      options: [],
                    ),
                    Dish(
                      id: 'b',
                      name: 'סלט יווני',
                      description: '',
                      price: 40,
                      options: [],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert: the second reads right to left in the English UI.
      expect(find.text('מנה 0, מנה 1…'), findsOneWidget);
      final hebrew = find.text('סטייק אנטריקוט, סלט יווני');
      expect(hebrew, findsOneWidget);
      expect(tester.widget<Text>(hebrew).textDirection, TextDirection.rtl);
      expect(find.text(_en.sourcePasted), findsNothing);
    });

    testWidgets('a photographed scan is titled by its first dishes and '
        'labelled Scanned menu, never Pasted menu (issue #609)', (
      tester,
    ) async {
      // Arrange: the server reads every dish with its page (D22).
      const scanRef = VenueRef(source: MenuSource.scan, platformId: 'cafe');
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: Menu(
              venueRef: scanRef,
              currency: 'ILS',
              fetchedAt: DateTime.now().toUtc(),
              categories: const [
                MenuCategory(
                  id: 'c1',
                  name: 'עיקריות',
                  dishes: [
                    Dish(
                      id: 'a',
                      name: 'כבד אווז',
                      description: '',
                      price: 0,
                      options: [],
                      page: 1,
                    ),
                    Dish(
                      id: 'b',
                      name: 'אומלט',
                      description: '',
                      price: 0,
                      options: [],
                      page: 1,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('כבד אווז, אומלט'), findsOneWidget);
      expect(find.textContaining('${_en.sourceScanned} · '), findsOneWidget);
      expect(find.textContaining(_en.sourcePasted), findsNothing);
    });

    testWidgets('a website entry is titled by its host and labelled '
        'Restaurant website, never its host twice (issue #609)', (
      tester,
    ) async {
      // Arrange
      const siteRef = VenueRef(
        source: MenuSource.website,
        platformId: 'https://www.zozobra.co.il/menu',
      );
      final h = _Harness()
        ..open(CachedMenu(menu: _menuWith(siteRef, DateTime.now().toUtc())));

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert: shown with break marks after its dots (R5 T14), read
      // without them.
      expect(find.text('www.\u200Bzozobra.\u200Bco.\u200Bil'), findsOneWidget);
      expect(
        find.text(
          _en.menuSourceLine(_en.sourceWebsite, _en.savedOpenedJustNow),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('www.zozobra.co.il ·'), findsNothing);
    });

    testWidgets('a menu opened from a map pin is titled by its stored name, '
        'or as an unnamed restaurant, never by its place key (issue #722)', (
      tester,
    ) async {
      // Arrange: two pins' menus, one visit named, one not.
      const named = VenueRef(
        source: MenuSource.website,
        platformId: 'place/overture:0b5e1c',
      );
      const unnamed = VenueRef(
        source: MenuSource.website,
        platformId: 'place/osm:node/42',
      );
      final now = DateTime.now().toUtc();
      final h = _Harness()
        ..open(CachedMenu(menu: _menuWith(named, now)), name: 'Example grill')
        ..open(CachedMenu(menu: _menuWith(unnamed, now)));

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Example grill'), findsOneWidget);
      expect(find.text(_en.mapUnnamedRestaurant), findsOneWidget);
      expect(
        find.text(
          _en.menuSourceLine(_en.sourceWebsite, _en.savedOpenedJustNow),
        ),
        findsNWidgets(2),
      );
      expect(find.textContaining('place/'), findsNothing);
    });

    testWidgets('a named website entry keeps its host as the label '
        '(issue #609)', (tester) async {
      // Arrange
      const siteRef = VenueRef(
        source: MenuSource.website,
        platformId: 'https://www.zozobra.co.il/menu',
      );
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(
              siteRef,
              DateTime.now().toUtc(),
              venueName: 'Zozobra',
            ),
          ),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Zozobra'), findsOneWidget);
      expect(
        find.text(
          _en.menuSourceLine('www.zozobra.co.il', _en.savedOpenedJustNow),
        ),
        findsOneWidget,
      );
    });

    group('an English menu (issue #610)', () {
      /// An English menu cached with no analysis (D40), its visit recorded
      /// with a score an older build gave it.
      _Harness englishHarness() {
        const ref = VenueRef(source: MenuSource.scan, platformId: 'eng');
        return _Harness()
          ..open(
            CachedMenu(
              menu: _menuWith(
                ref,
                DateTime.now().toUtc(),
                names: const ['Caesar salad', 'Ribeye steak', 'Fries'],
              ),
            ),
          )
          ..visit(ref, dishCount: 3, score: 5, greenCount: 1, yellowCount: 1);
      }

      for (final (locale, l10n) in [
        (const Locale('en'), _en),
        (const Locale('he'), AppLocalizationsHe() as AppLocalizations),
      ]) {
        testWidgets('says why it shows no verdicts, with no score or '
            'counts, in ${locale.languageCode}', (tester) async {
          // Arrange
          final h = englishHarness();

          // Act
          await _pump(tester, h.controller, locale: locale);
          await tester.pumpAndSettle();

          // Assert
          expect(find.text(l10n.savedEntryDishCount(3)), findsOneWidget);
          expect(find.text(l10n.savedEntryNoVerdictsEnglish), findsOneWidget);
          expect(find.byType(KetoScoreBadge), findsNothing);
          expect(
            find.textContaining(l10n.tileSemanticLabel(l10n.tileGreenLabel, 1)),
            findsNothing,
          );
          expect(find.byType(EngineChip), findsNothing);
          // Its English title reads left to right and starts at the left
          // of the row, in a Hebrew UI too (#628), with no score beside it.
          final titleFinder = find.text('Caesar salad, Ribeye steak…');
          expect(
            tester.widget<Text>(titleFinder).textDirection,
            TextDirection.ltr,
          );
          expect(
            _inkOf(tester, titleFinder).left,
            closeTo(_titleRowOf(tester, titleFinder).left, 1),
          );
        });
      }

      testWidgets('a Hebrew menu has no such note', (tester) async {
        // Arrange
        final h = _Harness()
          ..open(
            CachedMenu(
              menu: _menuWith(_woltRef, DateTime.now().toUtc(), dishes: 3),
              analysis: _mixedAnalysis(),
            ),
          );

        // Act
        await _pump(tester, h.controller);
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.savedEntryNoVerdictsEnglish), findsNothing);
        expect(find.byType(KetoScoreBadge), findsOneWidget);
      });
    });

    testWidgets('a menu opened a moment ago reads "Opened just now" in '
        'lower case (issue #487)', (tester) async {
      // Arrange
      final now = DateTime.now();
      final h = _Harness()
        ..open(
          CachedMenu(menu: _menuWith(_woltRef, now, venueName: 'Vitrina')),
          openedAt: now,
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(_en.menuSourceLine('Wolt', _en.savedOpenedJustNow)),
        findsOneWidget,
      );
      expect(_en.savedOpenedJustNow, 'Opened just now');
    });

    testWidgets('a cached scan shows no expiry and no Keep pin '
        '(issue #288)', (tester) async {
      // Arrange
      const scanRef = VenueRef(source: MenuSource.scan, platformId: '0badf00d');
      final h = _Harness()
        ..open(CachedMenu(menu: _menuWith(scanRef, DateTime.now().toUtc())));

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert: and says why it is kept (issue #591).
      expect(find.text(_en.savedScanKept), findsOneWidget);
      expect(find.text(_en.savedKept), findsNothing);
      expect(find.text(_en.savedKeep), findsNothing);
      expect(find.text(_en.savedUnkeep), findsNothing);
    });

    for (final (locale, l10n) in [
      (const Locale('en'), _en),
      (const Locale('he'), AppLocalizationsHe() as AppLocalizations),
    ]) {
      testWidgets('why a paste is kept takes one line on a phone, in '
          '${locale.languageCode} (issue #628)', (tester) async {
        // Arrange
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        const scanRef = VenueRef(source: MenuSource.scan, platformId: 'feed');
        final h = _Harness()
          ..open(CachedMenu(menu: _menuWith(scanRef, DateTime.now().toUtc())));

        // Act
        await _pump(tester, h.controller, locale: locale);
        await tester.pumpAndSettle();

        // Assert: as tall as it is on one line, however wide the row.
        final kept = tester.renderObject<RenderParagraph>(
          find.text(l10n.savedScanKept),
        );
        expect(kept.size.height, kept.getMaxIntrinsicHeight(double.infinity));
        expect(l10n.savedScanKept.length, lessThan(24));
      });
    }

    for (final (locale, rtl) in [
      (const Locale('en'), false),
      (const Locale('he'), true),
    ]) {
      testWidgets('a Hebrew name starts at its own right edge and the score '
          'keeps the end of the row in ${locale.languageCode}, whatever the '
          "name's direction (issues #628, #641)", (tester) async {
        // Arrange: two menus, one named in each language; only the Hebrew
        // one is scored (an English menu has no verdicts).
        const hebrew = VenueRef(source: MenuSource.scan, platformId: 'aaaa');
        const english = VenueRef(source: MenuSource.scan, platformId: 'bbbb');
        final now = DateTime.now().toUtc();
        final h = _Harness()
          ..open(
            CachedMenu(
              menu: _menuWith(hebrew, now, dishes: 3),
              analysis: _mixedAnalysis(),
            ),
          )
          ..open(
            CachedMenu(
              menu: _menuWith(
                english,
                now,
                names: const ['Steak', 'Eggs', 'Fries'],
              ),
              analysis: _mixedAnalysis(),
            ),
          );

        // Act
        await _pump(tester, h.controller, locale: locale);
        await tester.pumpAndSettle();

        // Assert: the Hebrew name reads right to left from its own right
        // edge, so its ellipsis is its tail.
        final hebrewTitle = find.text('מנה 0, מנה 1…');
        final hebrewInk = _inkOf(tester, hebrewTitle);
        expect(
          tester.widget<Text>(hebrewTitle).textDirection,
          TextDirection.rtl,
        );
        expect(hebrewInk.right, closeTo(tester.getRect(hebrewTitle).right, 1));
        // The English name starts at its left edge.
        final englishTitle = find.text('Steak, Eggs…');
        final englishRow = _titleRowOf(tester, englishTitle);
        expect(_inkOf(tester, englishTitle).left, closeTo(englishRow.left, 1));
        // The score sits at the end of the row in the interface's
        // direction: the right of an English row, the left of a Hebrew
        // one, where a title with no score ends.
        final badge = tester.getRect(find.byType(KetoScoreBadge));
        if (rtl) {
          expect(badge.left, closeTo(englishRow.left, 1));
          expect(badge.right, lessThan(hebrewInk.left));
        } else {
          expect(badge.right, closeTo(englishRow.right, 1));
          expect(badge.left, greaterThan(hebrewInk.right));
        }
      });
    }

    for (final width in [320.0, 390.0]) {
      testWidgets('on a ${width.toInt()} px phone the score sits under the '
          'name, which keeps the whole line (R5 T14)', (tester) async {
        // Arrange
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 844);
        addTearDown(tester.view.reset);
        const ref = VenueRef(source: MenuSource.scan, platformId: 'eeee');
        final h = _Harness()
          ..open(
            CachedMenu(
              menu: _menuWith(ref, DateTime.now().toUtc(), dishes: 3),
              analysis: _mixedAnalysis(),
            ),
          );

        // Act
        await _pump(tester, h.controller);
        await tester.pumpAndSettle();

        // Assert: the badge is below the name, and the name spans the
        // row's text column, wider than the badge left it before.
        final title = find.text('מנה 0, מנה 1…');
        final name = tester.getRect(title);
        final badge = tester.getRect(find.byType(KetoScoreBadge));
        expect(badge.top, greaterThanOrEqualTo(name.bottom));
        expect(name.width, greaterThan(width / 2));
      });
    }

    testWidgets('a web address breaks only after a dot and is read without '
        'break marks (R5 T14)', (tester) async {
      // Arrange
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 844);
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      const siteRef = VenueRef(
        source: MenuSource.website,
        platformId: 'https://www.zozo.example.co.il/menu',
      );
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(siteRef, DateTime.now().toUtc(), dishes: 3),
            analysis: _mixedAnalysis(),
          ),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert: every line but the last ends just after a dot.
      final title = find.textContaining('zozo.\u200Bexample');
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: title, matching: find.byType(RichText)),
      );
      final text = paragraph.text.toPlainText();
      // Each character's line, by the top of its box; a character the
      // ellipsis cut off, or a zero-width mark, has none.
      double? top(int at) => paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: at, extentOffset: at + 1),
          )
          .firstOrNull
          ?.top;
      var breaks = 0;
      double? line;
      for (var at = 0; at < text.length; at++) {
        if (text[at] == '\u200B') continue;
        final here = top(at);
        if (here == null) break;
        if (line != null && here != line) {
          breaks++;
          final before = text.substring(0, at).replaceAll('\u200B', '');
          expect(before, endsWith('.'));
        }
        line = here;
      }
      expect(breaks, greaterThan(0));
      expect(
        find.bySemanticsLabel(RegExp(r'www\.zozo\.example\.co\.il')),
        findsWidgets,
      );
      semantics.dispose();
    });

    testWidgets('a long name holds to two lines with an ellipsis on a phone '
        '(issue #641)', (tester) async {
      // Arrange
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      const ref = VenueRef(source: MenuSource.scan, platformId: 'dddd');
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(
              ref,
              DateTime.now().toUtc(),
              names: const [
                'Slow roasted lamb shoulder with garlic and root vegetables',
                'Grilled sea bass fillet with lemon butter, capers and greens',
                'Salad',
              ],
            ),
          ),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      final title = find.textContaining('Slow roasted lamb');
      final text = tester.widget<Text>(title);
      expect(text.maxLines, 2);
      expect(text.overflow, TextOverflow.ellipsis);
      final paragraph = tester.renderObject<RenderParagraph>(title);
      expect(paragraph.didExceedMaxLines, isTrue);
    });

    testWidgets('a long Hebrew name in the English UI wraps with every '
        'line starting at the right (issue #628)', (tester) async {
      // Arrange
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      const ref = VenueRef(source: MenuSource.scan, platformId: 'cccc');
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(
              ref,
              DateTime.now().toUtc(),
              names: const [
                'כבד אווז עם בצל מקורמל ותפוחים',
                'אומלט שלוש ביצים עם פטריות',
                'סלט',
              ],
            ),
          ),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert: two lines or more, each starting at the row's right edge.
      final paragraph = tester.renderObject<RenderParagraph>(
        find.textContaining('כבד אווז'),
      );
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(
          baseOffset: 0,
          extentOffset: paragraph.text.toPlainText().length,
        ),
      );
      final tops = {for (final box in boxes) box.top};
      expect(tops.length, greaterThan(1));
      for (final top in tops) {
        final right = boxes
            .where((box) => box.top == top)
            .map((box) => box.right)
            .reduce((a, b) => a > b ? a : b);
        expect(right, closeTo(paragraph.size.width, 1), reason: 'line $top');
      }
    });

    for (final entry in {
      'light': AppTheme.light(),
      'dark': AppTheme.dark(),
    }.entries) {
      testWidgets(
        'shows three SavedEntrySkeletons under the ${entry.key} theme '
        'while the initial load is in flight (issue #63)',
        (tester) async {
          // Arrange: hold savedMenus() open so the transient isLoading
          // state stays on screen long enough to assert against.
          final gate = Completer<void>();
          final repository = FakeMenuRepository()..savedMenusGate = gate.future;
          final controller = SavedController(repository);

          // Act
          await _pump(tester, controller, theme: entry.value);
          await tester.pump();

          // Assert: the skeletons stand in for a spinner, announced once
          // through a Semantics label.
          expect(find.byType(SavedEntrySkeleton), findsNWidgets(3));
          expect(find.bySemanticsLabel(_en.savedLoading), findsOneWidget);

          // Cleanup: release the gate so no timer/future is left pending.
          gate.complete();
          await tester.pumpAndSettle();
        },
      );
    }

    for (final entry in {
      'light': AppTheme.light(),
      'dark': AppTheme.dark(),
    }.entries) {
      testWidgets('shows the empty state, the map first and filled, under the '
          '${entry.key} theme when nothing is listed (issues #63, #733)', (
        tester,
      ) async {
        // Arrange
        final controller = SavedController(FakeMenuRepository());

        // Act
        await _pump(tester, controller, theme: entry.value);
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.myPlacesTitle), findsOneWidget);
        expect(find.text(_en.savedPlaceholderBody), findsOneWidget);
        expect(
          find.widgetWithText(FilledButton, _en.savedEmptyFindOnMap),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(OutlinedButton, _en.actionOpenScan),
          findsOneWidget,
        );
      });
    }

    group('the empty state, the same on every device (issue #733)', () {
      for (final locale in const [Locale('en'), Locale('he')]) {
        testWidgets(
          'shows one body, the map first and filled, then Paste or scan a '
          'menu, naming no platform, in ${locale.languageCode}',
          (tester) async {
            // Arrange
            final controller = SavedController(FakeMenuRepository());
            final l10n = lookupAppLocalizations(locale);

            // Act
            await _pump(tester, controller, locale: locale);
            await tester.pumpAndSettle();

            // Assert: the one body and the two actions, one of each, on
            // every platform a phone or a browser reports.
            expect(find.text(l10n.savedPlaceholderBody), findsOneWidget);
            final map = find.widgetWithText(
              FilledButton,
              l10n.savedEmptyFindOnMap,
            );
            final scan = find.widgetWithText(
              OutlinedButton,
              l10n.actionOpenScan,
            );
            expect(map, findsOneWidget);
            expect(scan, findsOneWidget);
            expect(find.byType(FilledButton), findsOneWidget);

            // Assert: the map reads first, above Paste or scan or before
            // it on one line, in the interface's direction.
            expect(
              _readsBefore(
                tester.getRect(map),
                tester.getRect(scan),
                Directionality.of(tester.element(map)),
              ),
              isTrue,
            );

            // Assert: no word of it names a delivery platform.
            final shown = [
              for (final text in tester.widgetList<Text>(find.byType(Text)))
                text.data ?? '',
            ].join(' ');
            expect(
              shown,
              isNot(
                matches(RegExp('wolt|10bis|וולט|תן ביס', caseSensitive: false)),
              ),
            );
          },
          variant: TargetPlatformVariant.all(),
        );

        testWidgets('the map action switches to the Map tab, a '
            "pushReplacementNamed('/') like AppShell's own tab tap, in "
            '${locale.languageCode} (issues #63, #733)', (tester) async {
          // Arrange
          final controller = SavedController(FakeMenuRepository());
          final observer = _ReplaceRecordingObserver();
          await _pump(
            tester,
            controller,
            locale: locale,
            navigatorObservers: [observer],
          );
          await tester.pumpAndSettle();
          final l10n = lookupAppLocalizations(locale);

          // Act
          await tester.tap(find.text(l10n.savedEmptyFindOnMap));
          await tester.pumpAndSettle();

          // Assert
          expect(observer.replacedWith, ['/']);
        });

        testWidgets('Paste or scan a menu switches to the Scan tab, in '
            '${locale.languageCode} (issues #607, #733)', (tester) async {
          // Arrange
          final controller = SavedController(FakeMenuRepository());
          final observer = _ReplaceRecordingObserver();
          await _pump(
            tester,
            controller,
            locale: locale,
            navigatorObservers: [observer],
          );
          await tester.pumpAndSettle();
          final l10n = lookupAppLocalizations(locale);

          // Act
          await tester.tap(find.text(l10n.actionOpenScan));
          await tester.pumpAndSettle();

          // Assert
          expect(observer.replacedWith, ['/scan']);
        });
      }
    });

    testWidgets('lists a cached menu with its venue name, source line and '
        'dish count', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(
              _woltRef,
              DateTime.now(),
              dishes: 3,
              venueName: 'Vitrina',
            ),
          ),
        );
      final controller = h.controller;

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Vitrina'), findsOneWidget);
      expect(find.textContaining('Wolt'), findsOneWidget);
      expect(find.text(_en.savedEntryDishCount(3)), findsOneWidget);
      expect(find.byType(EngineChip), findsNothing);
    });

    testWidgets('falls back to the slug in words when venueName is null '
        '(#695)', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(CachedMenu(menu: _menuWith(_woltRef, DateTime.now())));
      final controller = h.controller;

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Vitrina Lilinblum'), findsOneWidget);
      expect(find.text(_woltRef.platformId), findsNothing);
    });

    testWidgets('shows an EngineChip for an analysed entry', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now()),
            analysis: MenuAnalysed(
              dishes: const <AnalysedDish>[],
              unclassified: const <String>[],
              engine: const ModelEngine(model: 'test/model', version: '0.4'),
              analysedAt: DateTime.utc(2026),
            ),
          ),
        );
      final controller = h.controller;

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(EngineChip), findsOneWidget);
      // No dish was placed, so there is no score to claim (never 0.0).
      expect(find.byType(KetoScoreBadge), findsNothing);
      expect(find.text(_en.venueCardGreenCount(0)), findsNothing);
    });

    for (final locale in const [Locale('en'), Locale('he')]) {
      testWidgets('a Keton-analysed entry shows the "Keton 0.4" chip and no '
          'rules chip in ${locale.languageCode} (issue #528)', (tester) async {
        // Arrange
        final l10n = locale.languageCode == 'he' ? AppLocalizationsHe() : _en;
        final h = _Harness()
          ..open(
            CachedMenu(
              menu: _menuWith(_woltRef, DateTime.now()),
              analysis: MenuAnalysed(
                dishes: const <AnalysedDish>[],
                unclassified: const <String>[],
                engine: const ModelEngine(model: 'keton', version: '0.4'),
                analysedAt: DateTime.utc(2026),
              ),
            ),
          );

        // Act
        await _pump(tester, h.controller, locale: locale);
        await tester.pumpAndSettle();

        // Assert: the name and version come from the stamp.
        expect(find.byType(EngineChip), findsOneWidget);
        expect(find.text('Keton'), findsOneWidget);
        expect(find.text(' 0.4'), findsOneWidget);
        expect(find.text(l10n.engineChipRules), findsNothing);
      });
    }

    testWidgets('shows the keto score and the green and yellow counts of an '
        'analysed entry', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now(), dishes: 3),
            analysis: _mixedAnalysis(),
          ),
        );
      final controller = h.controller;

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert: all three verdicts, as the menu's tiles name them (#591).
      expect(find.byType(KetoScoreBadge), findsOneWidget);
      expect(find.text('5.0'), findsOneWidget);
      expect(find.text(_count(_en.tileGreenLabel, 1)), findsOneWidget);
      expect(find.text(_count(_en.tileYellowLabel, 1)), findsOneWidget);
      expect(find.text(_count(_en.tileRedLabel, 1)), findsOneWidget);
    });

    testWidgets('in Hebrew the three counts read as the tiles do, with no '
        'bare number word (issue #591)', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now(), dishes: 3),
            analysis: _mixedAnalysis(),
          ),
        );

      // Act
      await _pump(tester, h.controller, locale: const Locale('he'));
      await tester.pumpAndSettle();

      // Assert
      final he = AppLocalizationsHe();
      expect(find.text(_count(he.tileGreenLabel, 1, he)), findsOneWidget);
      expect(find.text(_count(he.tileYellowLabel, 1, he)), findsOneWidget);
      expect(find.text(_count(he.tileRedLabel, 1, he)), findsOneWidget);
      expect(find.textContaining('אחת עם'), findsNothing);
    });

    testWidgets('shows no score for an entry that was never analysed', (
      tester,
    ) async {
      // Arrange
      final h = _Harness()
        ..open(CachedMenu(menu: _menuWith(_woltRef, DateTime.now())));
      final controller = h.controller;

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(KetoScoreBadge), findsNothing);
      expect(find.text(_count(_en.tileYellowLabel, 0)), findsNothing);
    });

    testWidgets('lists the most recently opened menu first, whenever it '
        'was fetched (issue #313)', (tester) async {
      // Arrange: the older visit's menu was fetched later.
      const olderRef = VenueRef(source: MenuSource.wolt, platformId: 'older');
      const newerRef = VenueRef(source: MenuSource.wolt, platformId: 'newer');
      final now = DateTime.now();
      final h = _Harness()
        ..open(
          CachedMenu(menu: _menuWith(olderRef, now, venueName: 'Older Place')),
          openedAt: now.subtract(const Duration(hours: 3)),
        )
        ..open(
          CachedMenu(
            menu: _menuWith(
              newerRef,
              now.subtract(const Duration(hours: 5)),
              venueName: 'Newer Place',
            ),
          ),
          openedAt: now.subtract(const Duration(hours: 1)),
        );
      final controller = h.controller;

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      final newerTop = tester.getTopLeft(find.text('Newer Place'));
      final olderTop = tester.getTopLeft(find.text('Older Place'));
      expect(newerTop.dy, lessThan(olderTop.dy));
    });

    testWidgets(
      'tapping an entry navigates to its venue route and forwards the '
      'cached venue name as arguments (issue #169)',
      (tester) async {
        // Arrange
        final h = _Harness()
          ..open(
            CachedMenu(
              menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
            ),
          );
        final controller = h.controller;
        String? navigated;
        Object? forwardedArgs;

        // Act
        await _pump(
          tester,
          controller,
          onNavigate: (name) => navigated = name,
          onNavigateArguments: (args) => forwardedArgs = args,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Vitrina'));
        await tester.pumpAndSettle();

        // Assert
        expect(
          navigated,
          '/venue/${_woltRef.source.name}/${_woltRef.platformId}',
        );
        expect(find.text('pushed:$navigated'), findsOneWidget);
        // Issue #169: the cached venue name rides along in the route's
        // VenueOpenHint (issue #307), so the menu header can show it
        // instead of the slug.
        expect(forwardedArgs, const VenueOpenHint(name: 'Vitrina'));
      },
    );

    testWidgets('a screen reader can press Keep and Remove: each node '
        'carries the tap (issue #285)', (tester) async {
      // Arrange
      final semantics = tester.ensureSemantics();
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
          ),
        );
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();
      final keep = find.semantics.byLabel(
        _en.savedKeepSemanticLabel('Vitrina'),
      );
      final remove = find.semantics.byLabel(
        _en.savedRemoveSemanticLabel('Vitrina'),
      );
      for (final node in [keep, remove]) {
        expect(
          node.evaluate().single.getSemanticsData().hasAction(
            SemanticsAction.tap,
          ),
          isTrue,
        );
      }

      // Act: a screen reader's double-tap on Keep, then on Remove.
      tester.semantics.tap(keep);
      await tester.pumpAndSettle();
      tester.semantics.tap(
        find.semantics.byLabel(_en.savedRemoveSemanticLabel('Vitrina')),
      );
      await tester.pump();

      // Assert
      expect(h.repository.pinCalls.single, (ref: _woltRef, pinned: true));
      expect(h.controller.entries, isEmpty);
      semantics.dispose();
    });

    testWidgets('removing via the trailing action deletes the menu at '
        'once, offers Undo, and Undo writes it back to both stores '
        '(issue #640)', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
          ),
        );
      await h.repository.pin(_woltRef);
      final controller = h.controller;
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Act: remove. Two pumps: the first applies the rebuild and starts
      // the SnackBar's enter animation, the second lets it finish.
      await tester.tap(find.byTooltip(_en.savedRemove));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Assert: gone from the screen and from both stores already, so a
      // reload now would not list it; Undo offered.
      expect(find.text('Vitrina'), findsNothing);
      expect(await h.history.read(_woltRef), isNull);
      expect(await h.repository.cached(_woltRef), isNull);
      expect(find.text(_en.savedRemovedMessage('Vitrina')), findsOneWidget);
      expect(find.text(_en.savedUndo), findsOneWidget);

      // Act: undo.
      await tester.tap(find.text(_en.savedUndo));
      await tester.pumpAndSettle();

      // Assert: back on screen and in both stores, still kept.
      expect(find.text('Vitrina'), findsOneWidget);
      expect(await h.history.read(_woltRef), isNotNull);
      expect(await h.repository.cached(_woltRef), isNotNull);
      expect(h.repository.restoreCalls.single.pinned, isTrue);
      expect(find.text(_en.savedUnkeep), findsOneWidget);
    });

    testWidgets('the undo SnackBar runs out after four seconds and the '
        'removal stands, with nothing put back (issue #640)', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
          ),
        );
      final controller = h.controller;
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Act: the SnackBar's timer starts once its entrance completes; the
      // screen passes `persist: false`, or a bar with an action would
      // never time out.
      await tester.tap(find.byTooltip(_en.savedRemove));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));

      // Assert: still offered just before the four seconds are up.
      expect(find.text(_en.savedUndo), findsOneWidget);

      // Act
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedUndo), findsNothing);
      expect(h.repository.removedRefs, [_woltRef]);
      expect(h.history.removedRefs, [_woltRef]);
      expect(h.repository.restoreCalls, isEmpty);
      expect(h.history.restoredEntries, isEmpty);
    });

    testWidgets('a second removal replaces the first bar at once, and its '
        'Undo puts back only its own menu (issue #640)', (tester) async {
      // Arrange
      const otherRef = VenueRef(source: MenuSource.wolt, platformId: 'other');
      final now = DateTime.now();
      final h = _Harness()
        ..open(CachedMenu(menu: _menuWith(_woltRef, now, venueName: 'Vitrina')))
        ..open(
          CachedMenu(
            menu: _menuWith(
              otherRef,
              now.subtract(const Duration(minutes: 5)),
              venueName: 'Other',
            ),
          ),
        );
      final controller = h.controller;
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Act: remove the first row, then the next one a moment later.
      await tester.tap(find.byTooltip(_en.savedRemove).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip(_en.savedRemove).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Assert: the second bar is up now, not four seconds from now.
      expect(find.text(_en.savedRemovedMessage('Other')), findsOneWidget);
      expect(find.text(_en.savedRemovedMessage('Vitrina')), findsNothing);
      expect(find.text(_en.savedUndo), findsOneWidget);

      // Act
      await tester.tap(find.text(_en.savedUndo));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Other'), findsOneWidget);
      expect(find.text('Vitrina'), findsNothing);
      expect(await h.history.read(otherRef), isNotNull);
      expect(await h.history.read(_woltRef), isNull);
    });

    testWidgets('leaving the Recent tab takes the undo bar with it: no Undo '
        'is left that does nothing (issue #640)', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
          ),
        );
      final controller = h.controller;
      await _pump(tester, controller);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(_en.savedRemove));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(_en.savedUndo), findsOneWidget);

      // Act: switch tabs the way AppShell does.
      Navigator.of(tester.element(find.byType(SavedScreen)))
          .pushReplacementNamed('/settings');
      await tester.pumpAndSettle();

      // Assert: the next tab shows no bar, and the removal stands.
      expect(find.text('pushed:/settings'), findsOneWidget);
      expect(find.text(_en.savedUndo), findsNothing);
      expect(find.text(_en.savedRemovedMessage('Vitrina')), findsNothing);
      expect(await h.history.read(_woltRef), isNull);
      expect(h.repository.restoreCalls, isEmpty);
    });

    testWidgets('an empty list shown after removing the only entry reads '
        'as the empty state', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
          ),
        );
      final controller = h.controller;
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.byTooltip(_en.savedRemove));
      await tester.pump();

      // Assert
      expect(find.text(_en.savedPlaceholderBody), findsOneWidget);
    });

    testWidgets('shows how long a fresh entry has left to live', (
      tester,
    ) async {
      // Arrange: fetched 19 hours ago, so 5 of the 24 remain.
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(
              _woltRef,
              DateTime.now().subtract(const Duration(hours: 19)),
              venueName: 'Vitrina',
            ),
          ),
        );
      final controller = h.controller;

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedExpiresHours(5)), findsOneWidget);
    });

    testWidgets('an entry past its window reads as expired', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(
              _woltRef,
              DateTime.now().subtract(const Duration(days: 3)),
              venueName: 'Vitrina',
            ),
          ),
        );
      final controller = h.controller;

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedExpired), findsOneWidget);
    });

    testWidgets("a map restaurant's menu claims no expiry, however long ago "
        'it was stored (issue #786)', (tester) async {
      // Arrange: opened just now, stored on the server three days ago.
      const onMap = VenueRef(
        source: MenuSource.website,
        platformId: 'place/overture:0b5e1c',
      );
      const scannedOnMap = VenueRef(
        source: MenuSource.scan,
        platformId: 'place/osm:node/42',
      );
      final stored = DateTime.now().subtract(const Duration(days: 3));
      final h = _Harness()
        ..open(
          CachedMenu(menu: _menuWith(onMap, stored)),
          openedAt: DateTime.now(),
          name: 'Pizza',
        )
        ..open(
          CachedMenu(menu: _menuWith(scannedOnMap, stored)),
          openedAt: DateTime.now(),
          name: 'Grill',
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert: when it was opened, and no word it cannot stand behind.
      expect(
        find.text(
          _en.menuSourceLine(_en.sourceWebsite, _en.savedOpenedJustNow),
        ),
        findsOneWidget,
      );
      expect(find.text(_en.savedExpired), findsNothing);
      expect(find.text(_en.savedScanKept), findsNothing);

      // Act: keeping it still says so.
      await tester.tap(_keepButton(_en.savedKeep));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedKept), findsOneWidget);
    });

    testWidgets('the remove icon is red ink in both themes and the pin '
        'stays neutral (#254)', (tester) async {
      for (final (theme, verdicts) in [
        (AppTheme.light(), VerdictColors.light()),
        (AppTheme.dark(), VerdictColors.dark()),
      ]) {
        // Arrange
        final h = _Harness()
          ..open(
            CachedMenu(
              menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
            ),
          );
        final controller = h.controller;
        await _pump(tester, controller, theme: theme);
        await tester.pumpAndSettle();

        // Assert
        Icon iconIn(Finder button) => tester.widget<Icon>(
          find.descendant(of: button, matching: find.byType(Icon)),
        );
        expect(iconIn(find.byTooltip(_en.savedRemove)).color, verdicts.red.ink);
        expect(iconIn(_keepButton(_en.savedKeep)).color, isNull);
      }
    });

    testWidgets('the pin toggle keeps an entry and replaces its countdown, '
        'and a second tap lets it expire again', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(
              _woltRef,
              DateTime.now().subtract(const Duration(hours: 19)),
              venueName: 'Vitrina',
            ),
          ),
        );
      final controller = h.controller;
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Act: keep it.
      await tester.tap(_keepButton(_en.savedKeep));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedKept), findsOneWidget);
      expect(find.text(_en.savedExpiresHours(5)), findsNothing);
      expect(h.repository.pinCalls.single, (ref: _woltRef, pinned: true));

      // Act: stop keeping it.
      await tester.tap(_keepButton(_en.savedUnkeep));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedKept), findsNothing);
      expect(find.text(_en.savedExpiresHours(5)), findsOneWidget);
    });

    testWidgets("the row's ink is clipped to the card's rounded corners "
        '(issue #641)', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
          ),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(
        tester.widget<Card>(find.byType(Card)).clipBehavior,
        Clip.antiAlias,
      );
    });

    testWidgets("the row counts the food dishes the menu's header counts, "
        'and its drinks and extras apart (issue #641)', (tester) async {
      // Arrange: two dishes and a drink.
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: Menu(
              venueRef: _woltRef,
              currency: 'ILS',
              fetchedAt: DateTime.now(),
              venueName: 'Vitrina',
              categories: const [
                MenuCategory(
                  id: 'c1',
                  name: 'עיקריות',
                  dishes: [
                    Dish(
                      id: 'd1',
                      name: 'סטייק',
                      description: '',
                      price: 90,
                      options: [],
                    ),
                    Dish(
                      id: 'd2',
                      name: 'שניצל',
                      description: '',
                      price: 60,
                      options: [],
                    ),
                  ],
                ),
                MenuCategory(
                  id: 'c2',
                  name: 'שתייה',
                  dishes: [
                    Dish(
                      id: 'd3',
                      name: 'קולה',
                      description: '',
                      price: 12,
                      options: [],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedEntryDishCountAndExtras(2, 1)), findsOneWidget);
      expect(find.text(_en.savedEntryDishCount(3)), findsNothing);
    });

    group('a row the cache no longer holds (issue #313)', () {
      testWidgets('reads not on this device, shows the snapshot counts, '
          'has no pin or engine chip, and still opens', (tester) async {
        // Arrange
        final h = _Harness()
          ..visit(
            _woltRef,
            name: 'Vitrina',
            city: 'Tel Aviv',
            dishCount: 12,
            score: 5,
            greenCount: 4,
            yellowCount: 2,
          );
        Object? forwardedArgs;
        String? navigated;
        await _pump(
          tester,
          h.controller,
          onNavigate: (name) => navigated = name,
          onNavigateArguments: (args) => forwardedArgs = args,
        );
        await tester.pumpAndSettle();

        // Assert: listed from the history alone.
        expect(find.text('Vitrina'), findsOneWidget);
        expect(find.text(_en.savedNotOnDevice), findsOneWidget);
        expect(find.text(_en.savedEntryDishCount(12)), findsOneWidget);
        expect(find.text('5.0'), findsOneWidget);
        expect(find.text(_count(_en.tileGreenLabel, 4)), findsOneWidget);
        expect(find.text(_count(_en.tileYellowLabel, 2)), findsOneWidget);
        // Recorded before #591: no red count, so none is shown.
        expect(find.textContaining(_en.tileRedLabel), findsNothing);
        expect(find.byType(EngineChip), findsNothing);
        expect(find.text(_en.savedKeep), findsNothing);
        expect(find.byTooltip(_en.savedRemove), findsOneWidget);

        // Act
        await tester.tap(find.text('Vitrina'));
        await tester.pumpAndSettle();

        // Assert: it opens online, with the name and city it was shown
        // under.
        expect(navigated, '/venue/wolt/${_woltRef.platformId}');
        expect(
          forwardedArgs,
          const VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv'),
        );
      });

      testWidgets('hides the counts row when neither side has a number', (
        tester,
      ) async {
        // Arrange
        final h = _Harness()..visit(_woltRef, name: 'Vitrina');

        // Act
        await _pump(tester, h.controller);
        await tester.pumpAndSettle();

        // Assert: the availability line's own Wrap only (#591), no counts.
        expect(find.text('Vitrina'), findsOneWidget);
        expect(find.byType(Wrap), findsOneWidget);
        expect(find.text(_en.savedEntryDishCount(0)), findsNothing);
        expect(find.byType(KetoScoreBadge), findsNothing);
      });

      testWidgets('a scan reads no longer on this device, is disabled with '
          'no pin, and can still be removed', (tester) async {
        // Arrange
        const scanRef = VenueRef(source: MenuSource.scan, platformId: 'beef');
        final h = _Harness()..visit(scanRef);
        String? navigated;
        await _pump(
          tester,
          h.controller,
          onNavigate: (name) => navigated = name,
        );
        await tester.pumpAndSettle();

        // Assert: listed, gone, disabled, unpinnable.
        expect(find.text(_en.savedScanGone), findsOneWidget);
        expect(find.text(_en.savedNotOnDevice), findsNothing);
        final tile = tester.widget<ListTile>(find.byType(ListTile));
        expect(tile.enabled, isFalse);
        expect(tile.onTap, isNull);
        expect(find.byTooltip(_en.savedKeep), findsNothing);
        expect(find.byTooltip(_en.savedUnkeep), findsNothing);

        // Act: a tap on the row goes nowhere.
        await tester.tap(find.text(_en.sourceScanOrPaste));
        await tester.pumpAndSettle();

        // Assert
        expect(navigated, isNull);

        // Act: remove it and let the undo window run out.
        await tester.tap(find.byTooltip(_en.savedRemove));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.savedScanGone), findsNothing);
        expect(h.history.removedRefs, [scanRef]);
        expect(h.repository.removedRefs, [scanRef]);
      });

      testWidgets('a gone scan can be swiped away', (tester) async {
        // Arrange
        const scanRef = VenueRef(source: MenuSource.scan, platformId: 'beef');
        final h = _Harness()..visit(scanRef);
        await _pump(tester, h.controller);
        await tester.pumpAndSettle();

        // Act
        await tester.drag(find.byType(ListTile), const Offset(-600, 0));
        await tester.pumpAndSettle();

        // Assert
        expect(find.text(_en.savedScanGone), findsNothing);
        expect(
          find.text(_en.savedRemovedMessage(_en.sourceScanOrPaste)),
          findsOneWidget,
        );
      });
    });

    testWidgets('a kept cached menu reads kept, no expiry', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(
              _woltRef,
              DateTime.now().subtract(const Duration(days: 3)),
              venueName: 'Vitrina',
            ),
          ),
        );
      await h.repository.pin(_woltRef);

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedKept), findsOneWidget);
      expect(find.text(_en.savedExpired), findsNothing);
      expect(_keepButton(_en.savedUnkeep), findsOneWidget);
    });

    testWidgets('the visit name wins over the cached menu name, which wins '
        'over the reference (issue #313)', (tester) async {
      // Arrange
      const otherRef = VenueRef(source: MenuSource.wolt, platformId: 'other');
      final now = DateTime.now();
      final h = _Harness()
        ..open(
          CachedMenu(menu: _menuWith(_woltRef, now, venueName: 'Cached Name')),
          name: 'Visit Name',
        )
        ..open(
          CachedMenu(menu: _menuWith(otherRef, now, venueName: 'Only Cached')),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Visit Name'), findsOneWidget);
      expect(find.text('Cached Name'), findsNothing);
      expect(find.text('Only Cached'), findsOneWidget);
      expect(find.text('other'), findsNothing);
    });

    testWidgets('the source line names the city and when the menu was '
        'last opened (issue #313)', (tester) async {
      // Arrange: fetched a day ago, opened two hours ago.
      final now = DateTime.now();
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(
              _woltRef,
              now.subtract(const Duration(days: 1)),
              venueName: 'Vitrina',
            ),
          ),
          openedAt: now.subtract(const Duration(hours: 2)),
          city: 'Tel Aviv',
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(
          _en.menuSourceLine(
            _en.sourceWithCity('Wolt', 'Tel Aviv'),
            _en.savedOpenedAgo(_en.ageHours(2)),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the source line leaves out an unknown city', (tester) async {
      // Arrange
      final now = DateTime.now();
      final h = _Harness()
        ..open(
          CachedMenu(menu: _menuWith(_woltRef, now, venueName: 'Vitrina')),
          openedAt: now.subtract(const Duration(hours: 2)),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(
          _en.menuSourceLine('Wolt', _en.savedOpenedAgo(_en.ageHours(2))),
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows how often a menu was opened, only once it was opened '
        'more than once', (tester) async {
      // Arrange
      const otherRef = VenueRef(source: MenuSource.wolt, platformId: 'other');
      final now = DateTime.now();
      final h = _Harness()
        ..open(
          CachedMenu(menu: _menuWith(_woltRef, now, venueName: 'Vitrina')),
          openCount: 3,
        )
        ..open(CachedMenu(menu: _menuWith(otherRef, now, venueName: 'Once')));

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedOpenCount(3)), findsOneWidget);
      expect(find.text(_en.savedOpenCount(1)), findsNothing);
    });

    testWidgets('a cached menu with no visit is not listed', (tester) async {
      // Arrange
      final h = _Harness();
      h.repository.seedCache(
        CachedMenu(
          menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
        ),
      );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Vitrina'), findsNothing);
      expect(find.text(_en.savedPlaceholderBody), findsOneWidget);
    });
  });

  group('renaming a scanned row (issue #315)', () {
    const scanRef = VenueRef(source: MenuSource.scan, platformId: 'beef');

    /// Every custom action label on [root] and below, in tree order.
    List<String> customActionLabels(SemanticsNode root) {
      final labels = <String>[];
      void visit(SemanticsNode node) {
        for (final id
            in node.getSemanticsData().customSemanticsActionIds ??
                const <int>[]) {
          final action = CustomSemanticsAction.getAction(id);
          if (action != null) labels.add(action.label!);
        }
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(root);
      return labels;
    }

    testWidgets('a scan row shows a Rename button the keyboard reaches, '
        'which opens the dialog (issue #641)', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(menu: _menuWith(scanRef, DateTime.now().toUtc())),
          name: 'Old name',
        );
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();
      final button = find.ancestor(
        of: find.text(_en.savedRename),
        matching: find.byType(TextButton),
      );
      expect(button, findsOneWidget);
      // A whole tap target on a phone (issue #934).
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));

      // Act: Tab until the button has focus, then press Enter.
      var reached = false;
      for (var step = 0; step < 10 && !reached; step++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focused = FocusManager.instance.primaryFocus?.context;
        reached =
            focused != null &&
            find
                .descendant(of: button, matching: find.byWidget(focused.widget))
                .evaluate()
                .isNotEmpty;
      }
      expect(reached, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.menuRenameTitle), findsOneWidget);
    });

    testWidgets('Rename and Remove take the screen-reader focus with the '
        'keyboard focus, and only the focused one is tinted (R5 T9)', (
      tester,
    ) async {
      // Arrange
      final semantics = tester.ensureSemantics();
      final h = _Harness()
        ..open(
          CachedMenu(menu: _menuWith(scanRef, DateTime.now().toUtc())),
          name: 'Old name',
        );
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();
      SemanticsData node(String label) =>
          find.semantics.byLabel(label).evaluate().single.getSemanticsData();
      bool focused(String label) =>
          node(label).flagsCollection.isFocused.toBoolOrNull() ?? false;
      final rename = _en.savedRenameSemanticLabel('Old name');
      final remove = _en.savedRemoveSemanticLabel('Old name');
      Color? rowTint() =>
          tester.widget<ListTile>(find.byType(ListTile)).focusColor;
      for (final label in [rename, remove]) {
        expect(
          node(label).flagsCollection.isFocused.toBoolOrNull(),
          isNotNull,
          reason: '$label can take the focus',
        );
      }

      // Act: Tab onto the row, then onto Rename, then onto Remove.
      final seen = <String>[];
      for (var step = 0; step < 12; step++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if (focused(rename)) {
          seen.add('rename');
          expect(focused(remove), isFalse);
          expect(rowTint()?.a, 0);
        } else if (focused(remove)) {
          seen.add('remove');
          expect(rowTint()?.a, 0);
          break;
        } else if (FocusManager.instance.primaryFocus?.debugLabel ==
            'Recent row') {
          seen.add('row');
          expect(rowTint(), isNull);
        }
      }

      // Assert
      expect(seen, ['row', 'rename', 'remove']);
      semantics.dispose();
    });

    testWidgets('a platform row shows no Rename button (issue #641)', (
      tester,
    ) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
          ),
        );

      // Act
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.savedRename), findsNothing);
    });

    testWidgets('a long-press on a scan row opens the dialog, prefilled; '
        'saving renames the row and the store', (tester) async {
      // Arrange
      final h = _Harness()
        ..open(
          CachedMenu(menu: _menuWith(scanRef, DateTime.now().toUtc())),
          name: 'Old name',
          city: 'Lod',
        );
      await h.controller.load();
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Act
      await tester.longPress(find.text('Old name'));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.menuRenameTitle), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('menuRenameName')))
            .controller!
            .text,
        'Old name',
      );

      // Act
      await tester.enterText(
        find.byKey(const ValueKey('menuRenameName')),
        'Café Noam',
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
      final stored = await h.history.read(scanRef);
      expect(stored!.name, 'Café Noam');
      expect(stored.city, 'Haifa');
    });

    testWidgets('a long-press on a Wolt row opens nothing', (tester) async {
      // Arrange
      final h = _Harness()..visit(_woltRef, name: 'Vitrina');
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Act
      await tester.longPress(find.text('Vitrina'));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('a gone scan row can still be renamed', (tester) async {
      // Arrange
      final h = _Harness()..visit(scanRef);
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();
      expect(find.text(_en.savedScanGone), findsOneWidget);

      // Act
      await tester.longPress(find.text(_en.sourceScanOrPaste));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('menuRenameName')),
        'Café Noam',
      );
      await tester.tap(find.byKey(const ValueKey('menuRenameSave')));
      await tester.pumpAndSettle();

      // Assert: renamed, and still gone.
      expect(find.text('Café Noam'), findsOneWidget);
      expect(find.text(_en.savedScanGone), findsOneWidget);
      expect((await h.history.read(scanRef))!.name, 'Café Noam');
    });

    testWidgets('cancelling the dialog renames nothing', (tester) async {
      // Arrange
      final h = _Harness()..visit(scanRef, name: 'Old name');
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Act
      await tester.longPress(find.text('Old name'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.actionCancel));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Old name'), findsOneWidget);
      expect(h.history.renameCalls, isEmpty);
    });

    testWidgets('a scan row offers a Rename screen-reader action named for '
        'it, and a Wolt row does not', (tester) async {
      // Arrange
      final semantics = tester.ensureSemantics();
      final h = _Harness()
        ..visit(scanRef, name: 'Old name')
        ..visit(_woltRef, name: 'Vitrina');
      await _pump(tester, h.controller);
      await tester.pumpAndSettle();

      // Assert
      Iterable<String> labelsOf(String title) => customActionLabels(
        tester.getSemantics(
          find.ancestor(
            of: find.text(title),
            matching: find.byType(Dismissible),
          ),
        ),
      );
      expect(labelsOf('Old name'), [_en.savedRenameSemanticLabel('Old name')]);
      expect(labelsOf('Vitrina'), isEmpty);
      semantics.dispose();
    });
  });

  group('cacheExpiryLabel', () {
    final now = DateTime.utc(2026, 6, 1, 12);

    String label(Duration remaining, {Duration ttl = const Duration(days: 3)}) {
      // fetchedAt is chosen so that exactly [remaining] is left of [ttl].
      return cacheExpiryLabel(
        now.add(remaining).subtract(ttl),
        now,
        _en,
        ttl: ttl,
      );
    }

    test('reads minutes under an hour, rounding a partial minute up', () {
      expect(label(const Duration(minutes: 40)), _en.savedExpiresMinutes(40));
      expect(
        label(const Duration(minutes: 39, seconds: 1)),
        _en.savedExpiresMinutes(40),
      );
      expect(label(const Duration(seconds: 10)), _en.savedExpiresMinutes(1));
    });

    test('reads hours from an hour up to a day', () {
      expect(label(const Duration(hours: 1)), _en.savedExpiresHours(1));
      expect(label(const Duration(hours: 5)), _en.savedExpiresHours(5));
      expect(
        label(const Duration(hours: 23, minutes: 30)),
        _en.savedExpiresHours(23),
      );
    });

    test('reads days from a day up', () {
      expect(label(const Duration(days: 1)), _en.savedExpiresDays(1));
      expect(label(const Duration(days: 2)), _en.savedExpiresDays(2));
    });

    test('defaults to the 24-hour cache window', () {
      expect(
        cacheExpiryLabel(now.subtract(const Duration(hours: 19)), now, _en),
        _en.savedExpiresHours(5),
      );
    });

    test('reads expired at and past the end of the window', () {
      expect(label(Duration.zero), _en.savedExpired);
      expect(label(const Duration(minutes: -5)), _en.savedExpired);
    });

    test('reads in Hebrew too', () {
      final he = AppLocalizationsHe();
      expect(
        cacheExpiryLabel(now.subtract(const Duration(hours: 19)), now, he),
        he.savedExpiresHours(5),
      );
    });
  });

  group('Keep behind Premium (issue #664)', () {
    /// A Recent list of one cached Wolt menu, with [premium] above it.
    Future<({_Harness h, List<String> pushed, List<Object?> arguments})>
    pumpWith(
      WidgetTester tester,
      FakeEntitlement entitlement, {
      bool pinned = false,
    }) async {
      final h = _Harness()
        ..open(
          CachedMenu(
            menu: _menuWith(_woltRef, DateTime.now(), venueName: 'Vitrina'),
          ),
        );
      if (pinned) {
        await h.repository.pin(_woltRef);
        h.repository.pinCalls.clear();
      }
      final premium = PremiumController(entitlement);
      addTearDown(premium.dispose);
      final pushed = <String>[];
      final arguments = <Object?>[];
      await _pump(
        tester,
        h.controller,
        premium: premium,
        onNavigate: pushed.add,
        onNavigateArguments: arguments.add,
      );
      await tester.pumpAndSettle();
      return (h: h, pushed: pushed, arguments: arguments);
    }

    testWidgets('on the free plan, Keep opens the paywall and keeps nothing', (
      tester,
    ) async {
      // Arrange
      final world = await pumpWith(tester, FakeEntitlement());

      // Act
      await tester.tap(_keepButton(_en.savedKeep));
      await tester.pumpAndSettle();

      // Assert
      expect(world.pushed, <String>['/premium']);
      expect(world.arguments, <Object?>[PremiumFeature.offlineUse]);
      expect(world.h.repository.pinCalls, isEmpty);
    });

    testWidgets('with Premium, Keep keeps at once', (tester) async {
      // Arrange
      final entitlement = FakeEntitlement()..isPremium = true;
      final world = await pumpWith(tester, entitlement);

      // Act
      await tester.tap(_keepButton(_en.savedKeep));
      await tester.pumpAndSettle();

      // Assert
      expect(world.pushed, isEmpty);
      expect(world.h.repository.pinCalls.single, (ref: _woltRef, pinned: true));
    });

    testWidgets('a kept menu can always be let go on the free plan', (
      tester,
    ) async {
      // Arrange: kept before Premium lapsed.
      final world = await pumpWith(tester, FakeEntitlement(), pinned: true);

      // Act
      await tester.tap(_keepButton(_en.savedUnkeep));
      await tester.pumpAndSettle();

      // Assert
      expect(world.pushed, isEmpty);
      expect(world.h.repository.pinCalls.single, (
        ref: _woltRef,
        pinned: false,
      ));
    });

    testWidgets('a build that sells nothing keeps as before', (tester) async {
      // Arrange
      final world = await pumpWith(
        tester,
        FakeEntitlement(sellsPremium: false),
      );

      // Act
      await tester.tap(_keepButton(_en.savedKeep));
      await tester.pumpAndSettle();

      // Assert
      expect(world.pushed, isEmpty);
      expect(world.h.repository.pinCalls.single.pinned, isTrue);
    });
  });
}
