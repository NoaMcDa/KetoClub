import 'dart:io';
import 'dart:typed_data';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/contact_screen.dart';
import 'package:ketoclub/screens/legal_screen.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/state/contact_controller.dart';
import 'package:ketoclub/state/locale_controller.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/place_memory_controller.dart';
import 'package:ketoclub/state/settings_controller.dart';
import 'package:ketoclub/state/theme_mode_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/category_chips.dart';
import 'package:ketoclub/widgets/engine_chip.dart';
import 'package:ketoclub/widgets/legal_links.dart';
import 'package:ketoclub/widgets/restaurant_notices_row.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_app_info.dart';
import '../fakes/fake_clock.dart';
import '../fakes/fake_connectivity.dart';
import '../fakes/fake_contact_client.dart';
import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_menu_sharer.dart';
import '../fakes/fake_my_places_store.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_screen_brightness.dart';
import '../fakes/fake_settings_store.dart';

/// The bundled font files by family. flutter_test paints every family in
/// its Ahem stand-in unless the real file is loaded, which hides real
/// overflows (issue #462), so these tests load what the app bundles.
const Map<String, List<String>> _fonts = {
  'Public Sans': [
    'PublicSans-400.ttf',
    'PublicSans-500.ttf',
    'PublicSans-600.ttf',
    'PublicSans-700.ttf',
    'PublicSans-800.ttf',
  ],
  'Rubik': ['Rubik-400.ttf'],
  'Noto Sans Hebrew': ['NotoSansHebrew-400.ttf', 'NotoSansHebrew-700.ttf'],
  'Instrument Serif': ['InstrumentSerif-400.ttf'],
};

/// Loads every bundled font once for this file.
Future<void> _loadFonts() async {
  for (final entry in _fonts.entries) {
    final loader = FontLoader(entry.key);
    for (final file in entry.value) {
      loader.addFont(
        Future.syncValue(
          ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync()),
        ),
      );
    }
    await loader.load();
  }
}

/// Sets the view to [width] logical pixels at [scale] text size.
void _setView(WidgetTester tester, double width, {double scale = 1}) {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _pumpApp(
  WidgetTester tester,
  Widget home, {
  Locale locale = const Locale('en'),
}) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Scaffold(body: home),
  ),
);

/// Pumps the real Settings screen in [locale] over fresh fakes and lets its
/// load settle.
Future<void> _pumpSettings(WidgetTester tester, Locale locale) async {
  final controller = SettingsController(
    FakeSettingsStore(),
    FakeMenuRepository(),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsController>.value(value: controller),
          ChangeNotifierProvider<LocaleController>.value(
            value: LocaleController(FakeSettingsStore()),
          ),
          ChangeNotifierProvider<ThemeModeController>.value(
            value: ThemeModeController(FakeSettingsStore()),
          ),
        ],
        child: SettingsScreen(
          appInfo: FakeAppInfo(),
          externalLinkOpener: FakeExternalLinkOpener(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Dish _dish(String name, {String id = 'd1', String description = ''}) => Dish(
  id: id,
  name: name,
  description: description,
  price: 0,
  options: const <DishOption>[],
);

void main() {
  setUpAll(_loadFonts);

  group('Settings segmented controls (issue #482)', () {
    for (final locale in ['en', 'he']) {
      for (final width in [320.0, 360.0, 390.0]) {
        testWidgets('every segment is fully on screen at $width px in '
            '$locale', (tester) async {
          // Arrange
          _setView(tester, width);
          final controller = SettingsController(
            FakeSettingsStore(),
            FakeMenuRepository(),
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale(locale),
              home: MultiProvider(
                providers: [
                  ChangeNotifierProvider<SettingsController>.value(
                    value: controller,
                  ),
                  ChangeNotifierProvider<LocaleController>.value(
                    value: LocaleController(FakeSettingsStore()),
                  ),
                  ChangeNotifierProvider<ThemeModeController>.value(
                    value: ThemeModeController(FakeSettingsStore()),
                  ),
                ],
                child: SettingsScreen(
                  appInfo: FakeAppInfo(),
                  externalLinkOpener: FakeExternalLinkOpener(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Act
          final buttons = find.byWidgetPredicate((w) => w is SegmentedButton);
          expect(buttons, findsNWidgets(3));
          for (var i = 0; i < 3; i++) {
            final button = buttons.at(i);
            await tester.ensureVisible(button);
            await tester.pumpAndSettle();
            final box = tester.getRect(button);

            // Assert: the control sits inside the screen, and every label
            // sits inside the control.
            expect(box.left, greaterThanOrEqualTo(0));
            expect(box.right, lessThanOrEqualTo(width + 0.01));
            final labels = find.descendant(
              of: button,
              matching: find.byType(Text),
            );
            expect(labels, findsAtLeastNWidgets(3));
            for (final label in labels.evaluate()) {
              final rect = tester.getRect(find.byWidget(label.widget));
              expect(rect.left, greaterThanOrEqualTo(box.left - 0.01));
              expect(rect.right, lessThanOrEqualTo(box.right + 0.01));
            }
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('Settings segment labels keep their size (issue #583)', () {
    for (final locale in ['en', 'he']) {
      for (final width in [360.0, 390.0]) {
        testWidgets('no label is drawn below 13 px and none breaks '
            'mid-word at $width px in $locale', (tester) async {
          // Arrange
          _setView(tester, width);
          await _pumpSettings(tester, Locale(locale));

          // Act
          final buttons = find.byWidgetPredicate((w) => w is SegmentedButton);
          expect(buttons, findsNWidgets(3));
          for (var i = 0; i < 3; i++) {
            final button = buttons.at(i);
            await tester.ensureVisible(button);
            await tester.pumpAndSettle();
            final labels = find.descendant(
              of: button,
              matching: find.byType(RichText),
            );
            expect(labels, findsAtLeastNWidgets(3));

            // Assert: nothing scales a label down, its text is at least
            // 13 px, it takes at most two lines, and every word fits its
            // segment on one line.
            expect(
              find.descendant(of: button, matching: find.byType(FittedBox)),
              findsNothing,
            );
            for (final element in labels.evaluate()) {
              final paragraph = element.renderObject! as RenderParagraph;
              final style = paragraph.text.style!;
              // Two lines stand clear of the outline, which is drawn at the
              // segment's own edge: 32px of letters filled a 32px outline
              // inside a 40px segment (#794).
              final label = find.byWidget(element.widget);
              final segment = tester.getRect(
                find.ancestor(of: label, matching: find.byType(InkWell)).first,
              );
              final lines = tester.getRect(label);
              final outline = tester.widget<SegmentedButton<Object?>>(button);
              expect(
                outline.style?.tapTargetSize,
                MaterialTapTargetSize.shrinkWrap,
              );
              expect(lines.top - segment.top, greaterThanOrEqualTo(8));
              expect(segment.bottom - lines.bottom, greaterThanOrEqualTo(8));
              expect(style.fontSize, greaterThanOrEqualTo(13));
              final text = paragraph.text.toPlainText();
              final whole = TextPainter(
                text: TextSpan(text: text, style: style),
                textDirection: paragraph.textDirection,
                textScaler: paragraph.textScaler,
              )..layout(maxWidth: paragraph.constraints.maxWidth);
              expect(
                whole.computeLineMetrics().length,
                lessThanOrEqualTo(2),
                reason: '"$text" takes more than two lines',
              );
              whole.dispose();
              for (final word in text.split(' ')) {
                final painter = TextPainter(
                  text: TextSpan(text: word, style: style),
                  textDirection: paragraph.textDirection,
                  textScaler: paragraph.textScaler,
                )..layout();
                expect(
                  painter.width,
                  lessThanOrEqualTo(paragraph.constraints.maxWidth + 0.01),
                  reason: '"$word" of "$text" breaks mid-word',
                );
                painter.dispose();
              }
            }
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group("The menu's name in the app bar (#799)", () {
    for (final locale in ['en', 'he']) {
      testWidgets('a 16-letter name fits beside the icons at 390 px in '
          '$locale', (tester) async {
        // Arrange
        const ref = VenueRef(source: MenuSource.website, platformId: 'w1');
        final name = locale == 'he' ? 'המסעדה של דנה ונ' : 'The Danish Grill';
        final repository = FakeMenuRepository()
          ..stub(
            ref,
            MenuFetched(
              menu: Menu(
                venueRef: ref,
                currency: 'ILS',
                fetchedAt: DateTime.utc(2026),
                venueName: name,
                categories: [
                  MenuCategory(
                    id: 'c',
                    name: 'Mains',
                    dishes: [
                      for (var i = 0; i < 40; i++) _dish('Dish $i', id: 'd$i'),
                    ],
                  ),
                ],
              ),
            ),
          );
        final settings = FakeSettingsStore();
        final memory = PlaceMemoryController(
          FakeMyPlacesStore(),
          FakeClock(DateTime.utc(2026)),
        );
        addTearDown(memory.dispose);
        _setView(tester, 390);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale(locale),
            home: const SizedBox(),
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => MultiProvider(
                providers: [
                  ChangeNotifierProvider<MenuController>(
                    create: (_) => MenuController(
                      repository,
                      FakeMenuClassifier(),
                      settings,
                      FakeNotesStore(),
                    ),
                  ),
                  ChangeNotifierProvider<PlaceMemoryController?>.value(
                    value: memory,
                  ),
                ],
                child: MenuScreen(
                  ref: ref,
                  screenBrightness: FakeScreenBrightness(),
                  connectivity: FakeConnectivity(),
                  externalLinkOpener: FakeExternalLinkOpener(),
                  menuSharer: FakeMenuSharer(),
                ),
              ),
            ),
          ),
        );
        // Over another page, so the bar has its Back arrow too.
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .pushNamed('/venue')
            .ignore();
        await tester.pumpAndSettle();

        // Act
        await tester.drag(find.byType(ListView).first, const Offset(0, -700));
        await tester.pumpAndSettle();

        // Assert: laid out whole, and in room it did not have at 30px.
        final bar = find.byType(AppBar);
        final title = find.descendant(of: bar, matching: find.text(name));
        expect(title, findsOneWidget);
        expect(
          find.descendant(of: bar, matching: find.byType(IconButton)),
          findsAtLeastNWidgets(3),
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: title, matching: find.byType(RichText)),
        );
        expect(paragraph.didExceedMaxLines, isFalse);
      });
    }
  });

  group('EngineChip (issue #462)', () {
    for (final locale in ['en', 'he']) {
      for (final width in [320.0, 360.0]) {
        for (final scale in [1.0, 2.0]) {
          testWidgets('does not overflow at $width px, ${scale}x text, '
              '$locale', (tester) async {
            // Arrange
            _setView(tester, width, scale: scale);

            // Act: a chip in a row the width of a Recent tile's body.
            await _pumpApp(
              tester,
              const Padding(
                padding: EdgeInsets.all(20),
                child: Wrap(
                  children: [
                    EngineChip(
                      engine: ModelEngine(model: 'keton', version: '0.4'),
                    ),
                  ],
                ),
              ),
              locale: Locale(locale),
            );

            // Assert
            expect(tester.takeException(), isNull);
            expect(
              tester.getRect(find.byType(EngineChip)).right,
              lessThanOrEqualTo(width),
            );
          });
        }
      }
    }
  });

  group('CategoryChips (issues #484, #463)', () {
    testWidgets('shows a Wolt name that opens with an unclosed RLE in full, '
        'in its own direction', (tester) async {
      // Arrange
      _setView(tester, 390);
      const raw = '\u202bבחירה ירוקה 🌿';
      String? selected;

      // Act
      await _pumpApp(
        tester,
        CategoryChips(categories: const [raw], onSelected: (c) => selected = c),
      );

      // Assert: the label has no bidi control, reads right to left and
      // fits its chip, and the tap still reports the stored name.
      final label = tester.widget<Text>(
        find.descendant(
          of: find.byType(ActionChip),
          matching: find.byType(Text),
        ),
      );
      expect(label.data, 'בחירה ירוקה 🌿');
      expect(label.textDirection, TextDirection.rtl);
      final chip = tester.getRect(find.byType(ActionChip));
      final text = tester.getRect(find.text('בחירה ירוקה 🌿'));
      expect(text.left, greaterThanOrEqualTo(chip.left));
      expect(text.right, lessThanOrEqualTo(chip.right));
      await tester.tap(find.byType(ActionChip));
      expect(selected, raw);
    });
  });

  group('RestaurantNoticesRow (issue #463)', () {
    testWidgets('lays a Hebrew notice out right to left in the English UI', (
      tester,
    ) async {
      // Arrange
      _setView(tester, 390);

      // Act
      await _pumpApp(
        tester,
        RestaurantNoticesRow(
          notices: [
            _dish('מידע לאלרגנים!', description: 'יש ליצור קשר עם המסעדה!!'),
          ],
          expanded: true,
          onToggle: () {},
        ),
      );

      // Assert
      for (final text in ['מידע לאלרגנים!', 'יש ליצור קשר עם המסעדה!!']) {
        expect(
          tester.widget<Text>(find.text(text)).textDirection,
          TextDirection.rtl,
        );
      }
    });
  });

  group('Settings cache row (issue #462)', () {
    testWidgets('does not overflow at 320 px and 2x text', (tester) async {
      // Arrange
      _setView(tester, 320, scale: 2);
      final controller = SettingsController(
        FakeSettingsStore(),
        FakeMenuRepository(),
      );

      // Act
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsController>.value(
                value: controller,
              ),
              ChangeNotifierProvider<LocaleController>.value(
                value: LocaleController(FakeSettingsStore()),
              ),
              ChangeNotifierProvider<ThemeModeController>.value(
                value: ThemeModeController(FakeSettingsStore()),
              ),
            ],
            child: SettingsScreen(
              appInfo: FakeAppInfo(),
              externalLinkOpener: FakeExternalLinkOpener(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scrollable = find.byType(Scrollable).first;
      await tester.fling(scrollable, const Offset(0, -3000), 3000);
      await tester.pumpAndSettle();

      // Assert
      expect(tester.takeException(), isNull);
    });
  });

  // Keeps the failure import honest: the engine chip is also built for a
  // rules result.
  testWidgets('a rules engine chip fits at 320 px', (tester) async {
    _setView(tester, 320, scale: 2);
    await _pumpApp(
      tester,
      const Padding(
        padding: EdgeInsets.all(20),
        child: Wrap(
          children: [
            EngineChip(
              engine: RulesEngine(reason: MenuAnalysisFailureReason.offline),
            ),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  group('LegalScreen and ContactScreen (D102)', () {
    for (final locale in const [Locale('en'), Locale('he')]) {
      for (final (name, page) in <(String, Widget)>[
        for (final page in LegalPage.values)
          (page.name, LegalScreen(page: page, operatorName: 'Example Person')),
        (
          'contact',
          ChangeNotifierProvider<ContactController>(
            create: (_) => ContactController(FakeContactClient()),
            child: const ContactScreen(),
          ),
        ),
      ]) {
        testWidgets('at 360px and 200% text $name lays out in '
            '${locale.languageCode}', (tester) async {
          // Arrange
          _setView(tester, 360, scale: 2);

          // Act: the page scrolls, so its whole text is laid out.
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: locale,
              home: page,
            ),
          );
          await tester.pumpAndSettle();

          // Assert
          expect(tester.takeException(), isNull);
          expect(find.byType(LegalLinks), findsOneWidget);
        });
      }
    }
  });
}
