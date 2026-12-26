// The map's card in large text, on a narrow and on a sideways phone, with
// the keyboard and with a screen reader (issue #933).

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show FontLoader, LogicalKeyboardKey, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/utils/map_filters.dart';
import 'package:ketoclub/widgets/app_shell.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_location_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_restaurant_map_service.dart';
import '../fakes/fake_settings_store.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));
final AppLocalizations _he = lookupAppLocalizations(const Locale('he'));

const String _name = 'Example grill';

/// The app's own fonts: the test font is so wide that every label wraps.
Future<void> _loadFonts() async {
  for (final MapEntry(key: family, value: files) in {
    'Public Sans': ['PublicSans-400', 'PublicSans-600', 'PublicSans-700'],
    'Instrument Serif': ['InstrumentSerif-400'],
    'Noto Sans Hebrew': ['NotoSansHebrew-400', 'NotoSansHebrew-700'],
  }.entries) {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(rootBundle.load('assets/fonts/$file.ttf'));
    }
    await loader.load();
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

/// The Map tab in the app's shell over two far-apart restaurants, at
/// [size] with text [scale] times its size.
Future<RestaurantMapController> _pump(
  WidgetTester tester, {
  required Size size,
  double scale = 1,
  Locale locale = const Locale('en'),
  MapFilters? filters,
  FakeRestaurantMapService? service,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final controller = RestaurantMapController(
    service ??
        FakeRestaurantMapService(
          restaurants: <Restaurant>[
            sampleRestaurant('grill', name: _name, score: 8.6),
            sampleRestaurant(
              'pasta',
              name: 'Pasta place',
              score: 3.4,
              latitude: 32.8,
              longitude: 35,
            ),
          ],
        ),
    FakeSettingsStore(),
    FakeLocationService(),
    FakeMenuRepository(),
    debounce: Duration.zero,
  );
  addTearDown(controller.dispose);
  if (filters != null) controller.setFilters(filters);
  await tester.pumpWidget(
    ChangeNotifierProvider<RestaurantMapController>.value(
      value: controller,
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const AppShell(
          currentIndex: AppShell.mapIndex,
          child: MapScreen(tiles: null),
        ),
      ),
    ),
  );
  await _settle(tester);
  return controller;
}

/// Selects the first restaurant, as a tap on its pin does.
Future<void> _select(
  WidgetTester tester,
  RestaurantMapController controller,
) async {
  controller.select(
    controller.visible.firstWhere((found) => found.name == _name),
  );
  await _settle(tester);
}

Finder _inCard(Finder matching) =>
    find.descendant(of: find.byType(RestaurantCard), matching: matching);

Rect _button(WidgetTester tester, IconData icon) => tester.getRect(
  find
      .ancestor(
        of: find.byIcon(icon),
        matching: find.byWidgetPredicate(
          (widget) => widget is ButtonStyleButton,
        ),
      )
      .first,
);

/// Whether the keyboard's focus is inside [finder].
bool _focusIn(Finder finder) {
  final target = finder.evaluate().single;
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  if (context == target) return true;
  var found = false;
  context.visitAncestorElements((element) {
    found = element == target;
    return !found;
  });
  return found;
}

Finder _pin(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(MapPin));

Future<void> _tabUntil(WidgetTester tester, Finder finder) async {
  for (var press = 0; press < 20; press++) {
    if (_focusIn(finder)) return;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  fail('Tab never reached $finder');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  for (final (locale, l10n) in [
    (const Locale('en'), _en),
    (const Locale('he'), _he),
  ]) {
    group('The card in ${locale.languageCode} (issue #933)', () {
      for (final (size, scale) in [
        (const Size(360, 640), 2.0),
        (const Size(360, 740), 1.3),
        (const Size(320, 640), 1.0),
        (const Size(320, 568), 2.0),
        (const Size(844, 390), 1.0),
        (const Size(740, 360), 1.0),
        (const Size(740, 360), 2.0),
      ]) {
        final where =
            '${size.width.toInt()}x${size.height.toInt()}, '
            'text x$scale';
        testWidgets('at $where can be read, scrolled and closed', (
          tester,
        ) async {
          // Arrange
          final controller = await _pump(
            tester,
            size: size,
            scale: scale,
            locale: locale,
          );
          await _select(tester, controller);

          // Assert: it stands clear of the search and inside the screen.
          expect(tester.takeException(), isNull);
          final card = tester.getRect(find.byType(RestaurantCard));
          final search = tester.getRect(find.byType(TextField));
          final chips = tester.getRect(find.byType(ActionChip).first);
          expect(card.overlaps(search), isFalse);
          expect(card.overlaps(chips), isFalse);
          expect((Offset.zero & size).intersect(card), card);
          final close = find.byTooltip(l10n.mapCloseCard);
          expect(close.hitTestable(), findsOneWidget);

          // Act: scroll down to the last button.
          final about = _inCard(find.text(l10n.mapAboutPlace));
          await tester.ensureVisible(about);
          await tester.pump();

          // Assert: both buttons can be tapped, with their words whole.
          expect(about.hitTestable(), findsOneWidget);
          final open = _inCard(find.text(l10n.mapOpenMenu));
          await tester.ensureVisible(open);
          await tester.pump();
          expect(open.hitTestable(), findsOneWidget);
          final line = MediaQuery.textScalerOf(tester.element(open)).scale(14);
          expect(tester.getSize(open).height, lessThan(line * 1.9));

          // Act: the close button is still there.
          if (scale == 2) expect(close.hitTestable(), findsOneWidget);
          await tester.ensureVisible(close);
          await tester.pump();
          await tester.tap(close);
          await _settle(tester);

          // Assert
          expect(find.byType(RestaurantCard), findsNothing);
          expect(tester.takeException(), isNull);
        });

        testWidgets('at $where nothing covers the search, with and without '
            'the card', (tester) async {
          // Arrange
          final controller = await _pump(
            tester,
            size: size,
            scale: scale,
            locale: locale,
          );
          final screen = Offset.zero & size;

          for (final open in [false, true]) {
            // Act
            if (open) await _select(tester, controller);

            // Assert
            expect(find.byType(TextField).hitTestable(), findsOneWidget);
            final search = tester.getRect(find.byType(TextField));
            for (final icon in [Icons.list, Icons.my_location]) {
              final button = _button(tester, icon);
              expect(screen.intersect(button), button);
              expect(button.overlaps(search), isFalse);
              expect(find.byIcon(icon).hitTestable(), findsOneWidget);
            }
          }
        });
      }

      testWidgets('sideways stands at the end of the line', (tester) async {
        final controller = await _pump(
          tester,
          size: const Size(740, 360),
          locale: locale,
        );
        await _select(tester, controller);

        final card = tester.getRect(find.byType(RestaurantCard));
        final search = tester.getRect(find.byType(TextField));
        if (locale.languageCode == 'he') {
          expect(card.right, lessThan(search.left));
        } else {
          expect(card.left, greaterThan(search.right));
        }
      });
    });
  }

  testWidgets('sideways with no server, the notice leaves the search free', (
    tester,
  ) async {
    await _pump(
      tester,
      size: const Size(740, 360),
      service: FakeRestaurantMapService(isConfigured: false),
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.list).hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.my_location).hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text(_en.mapScanAction));
    await tester.pump();
    expect(find.text(_en.mapScanAction).hitTestable(), findsOneWidget);
  });

  testWidgets('with the keyboard up the search stays free over the card', (
    tester,
  ) async {
    // Arrange
    final controller = await _pump(tester, size: const Size(360, 640));
    await _select(tester, controller);

    // Act
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await _settle(tester);

    // Assert
    expect(tester.takeException(), isNull);
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    expect(find.byTooltip(_en.mapCloseCard).hitTestable(), findsOneWidget);
  });

  testWidgets('at normal size on a phone the name stands beside the score', (
    tester,
  ) async {
    final controller = await _pump(tester, size: const Size(390, 844));
    await _select(tester, controller);

    final name = tester.getRect(_inCard(find.text(_name)));
    final score = tester.getRect(find.byType(RestaurantScoreBox));
    final open = tester.getRect(_inCard(find.byType(FilledButton)));
    final about = tester.getRect(_inCard(find.byType(OutlinedButton)));
    expect(name.top, moreOrLessEquals(score.top, epsilon: 4));
    expect(name.right, lessThan(score.left));
    expect(open.center.dy, moreOrLessEquals(about.center.dy, epsilon: 1));
  });

  group('With the keyboard (issue #933)', () {
    for (final size in const [Size(400, 800), Size(844, 390)]) {
      testWidgets('at ${size.width.toInt()} wide the card takes the focus '
          'from its pin, Tab leaves it, and Escape gives it back', (
        tester,
      ) async {
        // Arrange
        await _pump(tester, size: size);
        await _tabUntil(tester, _pin('8.6'));

        // Act
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await _settle(tester);

        // Assert: close, then the menu, then the page, and out.
        expect(_focusIn(find.byTooltip(_en.mapCloseCard)), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        expect(_focusIn(_inCard(find.byType(FilledButton))), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        expect(_focusIn(_inCard(find.byType(OutlinedButton))), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(_focusIn(find.byType(RestaurantCard)), isFalse);

        // Act: back into the card, and Escape.
        await _tabUntil(tester, find.byType(RestaurantCard));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _settle(tester);

        // Assert
        expect(find.byType(RestaurantCard), findsNothing);
        expect(_focusIn(_pin('8.6')), isTrue);
      });
    }

    testWidgets('Tab goes from the search to the chips, the pins, the map '
        "'s buttons and the card", (tester) async {
      // Arrange
      final controller = await _pump(tester, size: const Size(400, 800));
      await _select(tester, controller);
      final stops = <Finder>[
        find.byType(TextField),
        find.byType(ActionChip).first,
        _pin('3.4'),
        _pin('8.6'),
        find.ancestor(
          of: find.byIcon(Icons.list),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
        find.byTooltip(_en.mapCentreOnMe),
        find.byTooltip(_en.mapCloseCard),
        find.byType(NavigationBar),
      ];

      // Act: one whole round, from the search on.
      await _tabUntil(tester, stops.first);
      final seen = <int>[];
      for (var press = 0; press < 20; press++) {
        final at = stops.indexWhere(_focusIn);
        if (at >= 0 && !seen.contains(at)) seen.add(at);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }

      // Assert
      expect(seen, [for (var i = 0; i < stops.length; i++) i]);
    });

    testWidgets('Escape closes a card opened with a tap', (tester) async {
      await _pump(tester, size: const Size(400, 800));
      await tester.tap(_pin('8.6'));
      await _settle(tester);
      expect(find.byType(RestaurantCard), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);

      expect(find.byType(RestaurantCard), findsNothing);
    });

    testWidgets('Escape in a sheet over the map leaves the card', (
      tester,
    ) async {
      // Arrange
      final controller = await _pump(tester, size: const Size(400, 800));
      await _select(tester, controller);
      await tester.tap(find.byType(ActionChip).first);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(RestaurantCard), findsOneWidget);
    });

    testWidgets('Clear gives the focus back to the search field', (
      tester,
    ) async {
      // Arrange
      final controller = await _pump(tester, size: const Size(400, 800));
      await tester.enterText(find.byType(TextField), 'pasta');
      await _settle(tester);
      await _tabUntil(tester, find.byTooltip(_en.mapSearchClear));

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);

      // Assert: empty, focused, and typing reaches it.
      expect(controller.query, isEmpty);
      expect(find.byTooltip(_en.mapSearchClear), findsNothing);
      expect(_focusIn(find.byType(TextField)), isTrue);
      expect(tester.testTextInput.hasAnyClients, isTrue);
      tester.testTextInput.enterText('grill');
      await _settle(tester);
      expect(controller.query, 'grill');
    });

    testWidgets('Clear with a finger does not open the keyboard', (
      tester,
    ) async {
      // Arrange
      final controller = await _pump(tester, size: const Size(400, 800));
      await tester.enterText(find.byType(TextField), 'pasta');
      FocusManager.instance.primaryFocus?.unfocus();
      await _settle(tester);

      // Act
      await tester.tap(find.byTooltip(_en.mapSearchClear));
      await _settle(tester);

      // Assert
      expect(controller.query, isEmpty);
      expect(_focusIn(find.byType(TextField)), isFalse);
    });
  });

  group('With a screen reader (issue #933)', () {
    testWidgets('a filter chip that is on can be switched off', (tester) async {
      // Arrange
      final semantics = tester.ensureSemantics();
      final controller = await _pump(
        tester,
        size: const Size(400, 800),
        filters: const MapFilters(minScore: 3),
      );
      final chip = find.semantics.byLabel(_en.mapChipScore(3));

      // Assert
      expect(
        chip,
        isSemantics(
          label: _en.mapChipScore(3),
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          isSelected: true,
          hasTapAction: true,
        ),
      );

      // Act
      tester.semantics.tap(chip);
      await _settle(tester);

      // Assert
      expect(controller.filters.isEmpty, isTrue);
      semantics.dispose();
    });

    testWidgets('the card is a region with its restaurant for a name', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final controller = await _pump(tester, size: const Size(844, 390));
      await _select(tester, controller);

      final order = tester.semantics
          .simulatedAccessibilityTraversal()
          .map((node) => node.label)
          .toList();
      final last = order.indexOf(_en.mapAboutPlace);
      expect(find.semantics.byLabel(_name), findsAtLeast(1));
      // The page ends with the card, as Tab does.
      expect(last, greaterThan(order.indexOf(_en.mapShowList)));
      expect(last, order.length - 1);
      semantics.dispose();
    });
  });
}
