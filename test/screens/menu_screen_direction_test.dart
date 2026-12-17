// The menu screen where the menu's language and the UI's differ, and its
// two panes under the keyboard (issue #638): the source line with a city
// of the other direction, the name in the app bar, and the order Tab
// walks the two-pane layout in.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/utils/venue_route.dart';
import 'package:ketoclub/widgets/category_chips.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/menu_filters_row.dart';
import 'package:ketoclub/widgets/menu_name_copy.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_connectivity.dart';
import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_menu_sharer.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_screen_brightness.dart';
import '../fakes/fake_settings_store.dart';

final AppLocalizations _en = AppLocalizationsEn();

const VenueRef _ref = VenueRef(source: MenuSource.wolt, platformId: 'v1');

/// An invented Hebrew city with a hyphen.
const String _hebrewCity = 'גבעת אורן-צפון';

/// An invented Hebrew name, longer than a phone's app bar is wide.
const String _hebrewName =
    'מסעדת הגבעה הירוקה של אורן וצפון ליד הנחל הקטן שבקצה הכפר';

/// An invented Latin name of the same kind.
const String _latinName =
    'The Green Hill Kitchen of Oren and North by the Little Stream';

/// A dish named [name] with the id [id].
Dish _dish(String name, String id) => Dish(
  id: id,
  name: name,
  description: '',
  price: 10,
  options: const <DishOption>[],
);

/// A menu of [sections] sections with [perSection] invented dishes each,
/// named [venueName] and fetched at [fetchedAt].
Menu _menu({
  int sections = 1,
  int perSection = 40,
  String? venueName,
  DateTime? fetchedAt,
}) => Menu(
  venueRef: _ref,
  currency: 'ILS',
  fetchedAt: fetchedAt ?? DateTime.utc(2026),
  venueName: venueName,
  categories: <MenuCategory>[
    for (var s = 0; s < sections; s++)
      MenuCategory(
        id: 'c$s',
        name: 'Section $s',
        dishes: [
          for (var i = 0; i < perSection; i++) _dish('Dish $s-$i', 'd$s-$i'),
        ],
      ),
  ],
);

/// Every dish of [menu] as a yellow one, so each card carries its note
/// button and its "Ask your waiter" disclosure: two Tab stops a card.
MenuAnalysed _allYellow(Menu menu) => MenuAnalysed(
  dishes: <AnalysedDish>[
    for (final dish in menu.allDishes)
      AnalysedDish(
        dishId: dish.id,
        name: dish.name,
        verdict: DishVerdict.modifiable,
        why: 'why',
        modification: 'Swap the side for a salad.',
      ),
  ],
  unclassified: const <String>[],
  engine: const RulesEngine(reason: MenuAnalysisFailureReason.notConfigured),
  analysedAt: DateTime.utc(2026),
);

/// Pumps the menu screen over [menu], [width] by [height] logical pixels,
/// in [locale], opened with [hint].
Future<void> _pump(
  WidgetTester tester,
  Menu menu, {
  double width = 390,
  double height = 844,
  Locale locale = const Locale('en'),
  VenueOpenHint? hint,
  MenuAnalysed? analysis,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final classifier = FakeMenuClassifier();
  if (analysis != null) classifier.respondWith(analysis);
  final controller = MenuController(
    FakeMenuRepository()..stub(_ref, MenuFetched(menu: menu)),
    classifier,
    FakeSettingsStore(),
    FakeNotesStore(),
  );
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: ChangeNotifierProvider<MenuController>.value(
        value: controller,
        child: MenuScreen(
          ref: _ref,
          screenBrightness: FakeScreenBrightness(),
          connectivity: FakeConnectivity(),
          externalLinkOpener: FakeExternalLinkOpener(),
          menuSharer: FakeMenuSharer(),
          hint: hint,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Where [part] is drawn inside the text [finder] finds, in the text's
/// own coordinates.
Rect _drawnAt(WidgetTester tester, Finder finder, String part) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final start = paragraph.text.toPlainText().indexOf(part);
  expect(start, isNot(-1), reason: '"$part" is not in the text');
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + part.length),
  );
  return boxes
      .map((box) => box.toRect())
      .reduce((a, b) => a.expandToInclude(b));
}

/// [name] inside the app bar, not the body header.
Finder _inAppBar(String name) =>
    find.descendant(of: find.byType(AppBar), matching: find.text(name));

/// Scrolls the menu until its header is under the app bar.
Future<void> _scrollHeaderUnder(WidgetTester tester) async {
  await tester.drag(find.byType(ListView), const Offset(0, -600));
  await tester.pumpAndSettle();
}

/// Which part of the menu body holds the keyboard focus: `tiles`,
/// `filters`, `chips` or a `dish`; `header` for the source line's buttons;
/// null outside the body (the app bar).
String? _regionOfFocus() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  if (context.findAncestorWidgetOfExactType<VerdictCounterTiles>() != null) {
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
  if (context.findAncestorWidgetOfExactType<ListView>() != null) {
    return 'header';
  }
  return null;
}

/// Presses Tab until focus has entered the menu body and left it again,
/// and returns the region of each stop inside it, in order.
Future<List<String>> _tabThroughBody(WidgetTester tester) async {
  final stops = <String>[];
  for (var i = 0; i < 80; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final region = _regionOfFocus();
    if (region == null && stops.isNotEmpty) break;
    if (region != null) stops.add(region);
  }
  return stops;
}

/// [stops] with each run of one region counted once.
List<String> _runs(List<String> stops) => <String>[
  for (final (i, stop) in stops.indexed)
    if (i == 0 || stops[i - 1] != stop) stop,
];

void main() {
  group('MenuScreen source line (issue #638)', () {
    testWidgets('in English a Hebrew city sits between the source and the '
        'age, the number after it', (tester) async {
      // Arrange
      final menu = _menu(
        perSection: 2,
        fetchedAt: DateTime.now().toUtc().subtract(
          const Duration(minutes: 14, seconds: 20),
        ),
      );
      final age = _en.ageMinutes(14);

      // Act
      // Wide enough for the line not to wrap, so left and right compare.
      await _pump(
        tester,
        menu,
        width: 800,
        hint: const VenueOpenHint(name: 'Inventa', city: _hebrewCity),
      );

      // Assert
      final line = find.text(
        menuSourceLine(
          menuSourceLabel(_ref, _en, title: 'Inventa', city: _hebrewCity),
          age,
          _en,
        ),
      );
      expect(line, findsOneWidget);
      final source = _drawnAt(tester, line, 'Wolt');
      final city = _drawnAt(tester, line, _hebrewCity);
      final number = _drawnAt(tester, line, '14');
      expect(source.right, lessThanOrEqualTo(city.left));
      expect(city.right, lessThanOrEqualTo(number.left));
    });
  });

  group('MenuScreen app-bar name (issue #638)', () {
    testWidgets('in English a Hebrew name is laid out right to left in the '
        'app bar and cut at its end: its first word at the right edge', (
      tester,
    ) async {
      // Arrange
      await _pump(tester, _menu(venueName: _hebrewName));

      // Act
      await _scrollHeaderUnder(tester);

      // Assert: the name's own direction, as the body header has it.
      final title = _inAppBar(_hebrewName);
      expect(title, findsOneWidget);
      expect(tester.widget<Text>(title).textDirection, TextDirection.rtl);
      // Cut, with the first word flush against the right edge: the dots
      // are not drawn before it.
      final paragraph = tester.renderObject<RenderParagraph>(title);
      expect(paragraph.didExceedMaxLines, isTrue);
      final firstWord = _hebrewName.split(' ').first;
      expect(
        _drawnAt(tester, title, firstWord).right,
        moreOrLessEquals(paragraph.size.width, epsilon: 0.5),
      );
    });

    testWidgets('in Hebrew a Latin name is laid out left to right in the '
        'app bar: its first word at the left edge', (tester) async {
      // Arrange
      await _pump(
        tester,
        _menu(venueName: _latinName),
        locale: const Locale('he'),
      );

      // Act
      await _scrollHeaderUnder(tester);

      // Assert
      final title = _inAppBar(_latinName);
      expect(title, findsOneWidget);
      expect(tester.widget<Text>(title).textDirection, TextDirection.ltr);
      final paragraph = tester.renderObject<RenderParagraph>(title);
      expect(paragraph.didExceedMaxLines, isTrue);
      expect(
        _drawnAt(tester, title, 'The').left,
        moreOrLessEquals(0, epsilon: 0.5),
      );
    });

    testWidgets("a name in the UI's own language keeps the UI's direction", (
      tester,
    ) async {
      // Arrange
      await _pump(tester, _menu(venueName: 'Sunny Diner'));

      // Act
      await _scrollHeaderUnder(tester);

      // Assert
      expect(
        tester.widget<Text>(_inAppBar('Sunny Diner')).textDirection,
        TextDirection.ltr,
      );
    });
  });

  group('MenuScreen two-pane Tab order (issue #638)', () {
    for (final locale in const [Locale('en'), Locale('he')]) {
      testWidgets('Tab walks the whole side pane, then the dishes, in '
          '${locale.languageCode}', (tester) async {
        // Arrange: two sections, so the side pane has a chip row, and
        // cards with two stops each beside it.
        final menu = _menu(sections: 2, perSection: 3);
        await _pump(
          tester,
          menu,
          width: 1440,
          height: 900,
          locale: locale,
          analysis: _allYellow(menu),
        );
        expect(find.byType(VerticalDivider), findsOneWidget);

        // Act
        final stops = await _tabThroughBody(tester);

        // Assert: the side pane top to bottom, then the dishes, and never
        // back: each region is entered once.
        expect(_runs(stops), <String>[
          'tiles',
          'header',
          'filters',
          'chips',
          'dish',
        ], reason: '$stops');
        // No stop is lost: both section chips, and the six cards' note
        // button and disclosure.
        expect(stops.where((stop) => stop == 'chips'), hasLength(2));
        expect(stops.where((stop) => stop == 'dish'), hasLength(12));
      });
    }

    testWidgets('Shift+Tab from the first dish goes back to the end of the '
        'side pane', (tester) async {
      // Arrange
      final menu = _menu(sections: 2, perSection: 3);
      await _pump(
        tester,
        menu,
        width: 1440,
        height: 900,
        analysis: _allYellow(menu),
      );
      for (var i = 0; i < 80 && _regionOfFocus() != 'dish'; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(_regionOfFocus(), 'dish');

      // Act
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      // Assert
      expect(_regionOfFocus(), 'chips');
    });

    testWidgets('in one pane the screen adds no traversal group of its '
        'own: the order is the reading order, as before', (tester) async {
      // Arrange
      final menu = _menu(sections: 2, perSection: 3);

      // Act
      await _pump(tester, menu, analysis: _allYellow(menu));

      // Assert
      expect(find.byType(VerticalDivider), findsNothing);
      expect(
        find.descendant(
          of: find.byType(MenuScreen),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is FocusTraversalGroup && widget.child is ListView,
          ),
        ),
        findsNothing,
      );
      final stops = await _tabThroughBody(tester);
      expect(_runs(stops), <String>[
        'tiles',
        'header',
        'filters',
        'chips',
        'dish',
      ], reason: '$stops');
    });
  });
}
