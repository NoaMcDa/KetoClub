// The preferences picker, its first-run gate and Settings' card (D64),
// each driven through the app's own routes over fakes.

import 'dart:io';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/app.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/diet_first_run_gate.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/screens/legal_screen.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/widgets/diet_preferences_card.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';
import 'package:ketoclub/widgets/legal_links.dart';

import '../fakes/fake_app_dependencies.dart';
import '../fakes/focus_ring_probe.dart';

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

/// The bundled fonts, loaded so the large-text tests lay out what the app
/// draws and not flutter_test's square stand-in.
const Map<String, List<String>> _fonts = {
  'Public Sans': [
    'PublicSans-400.ttf',
    'PublicSans-600.ttf',
    'PublicSans-700.ttf',
  ],
  'Noto Sans Hebrew': ['NotoSansHebrew-400.ttf', 'NotoSansHebrew-700.ttf'],
  'Instrument Serif': ['InstrumentSerif-400.ttf'],
};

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

/// Fakes for a build that offers the preferences; an install that has
/// [settings] when given, a fresh one otherwise.
Future<FakeAppDependencies> _offered({AppSettings? settings}) async {
  final fakes = FakeAppDependencies()..dietPreferencesEnabled = true;
  if (settings != null) await fakes.settingsStore.write(settings);
  return fakes;
}

/// Pumps the whole app over [fakes], tall enough for every row, or [size].
Future<void> _pumpApp(
  WidgetTester tester,
  FakeAppDependencies fakes, {
  Size size = const Size(390, 1400),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
  await tester.pumpAndSettle();
}

/// Pushes [route] in the pumped app.
Future<void> _push(WidgetTester tester, String route) async {
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .pushNamed(route)
      .ignore();
  await tester.pumpAndSettle();
}

Future<void> _tapRow(WidgetTester tester, DietProfile profile) async {
  await tester.ensureVisible(find.byKey(dietProfileRowKey(profile)));
  await tester.tap(find.byKey(dietProfileRowKey(profile)));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// The profiles whose row is ticked.
Set<DietProfile> _ticked(WidgetTester tester) => {
  for (final profile in DietProfile.values)
    if (tester
            .widget<CheckboxListTile>(
              find.descendant(
                of: find.byKey(dietProfileRowKey(profile)),
                matching: find.byType(CheckboxListTile),
              ),
            )
            .value ??
        false)
      profile,
};

bool _doneEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(dietPreferencesDoneKey)).enabled;

void main() {
  setUpAll(_loadFonts);

  group('First run (D64)', () {
    testWidgets('a fresh install is asked before the map, with nothing '
        'ticked and the button off', (tester) async {
      // Act
      await _pumpApp(tester, await _offered());

      // Assert
      expect(find.text(_en.dietPreferencesTitle), findsOneWidget);
      expect(find.byType(MapScreen, skipOffstage: false), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      expect(_ticked(tester), isEmpty);
      expect(_doneEnabled(tester), isFalse);
      expect(find.text(_en.dietPreferencesPicked(0)), findsOneWidget);
      expect(find.text(_en.dietPreferencesShow), findsOneWidget);
    });

    testWidgets('lists all thirteen in DietProfile order', (tester) async {
      // Act
      await _pumpApp(tester, await _offered());

      // Assert
      final tops = [
        for (final p in DietProfile.values)
          tester.getTopLeft(find.text(dietProfileName(_en, p))).dy,
      ];
      expect(tops, hasLength(13));
      expect(tops, [...tops]..sort());
    });

    testWidgets('a choice is saved, opens the map, and is not asked again', (
      tester,
    ) async {
      // Arrange
      final fakes = await _offered();
      await _pumpApp(tester, fakes);

      // Act: a contradictory pair is allowed.
      await _tapRow(tester, DietProfile.vegan);
      await _tapRow(tester, DietProfile.pescatarian);
      expect(find.text(_en.dietPreferencesPicked(2)), findsOneWidget);
      await _tap(tester, find.byKey(dietPreferencesDoneKey));

      // Assert
      expect(find.byType(MapScreen), findsOneWidget);
      expect((await fakes.settingsStore.read()).dietProfiles, const {
        DietProfile.pescatarian,
        DietProfile.vegan,
      });

      // Act: the app starts again.
      await tester.pumpWidget(const SizedBox());
      await _pumpApp(tester, fakes);

      // Assert
      expect(find.byType(DietPreferencesScreen), findsNothing);
      expect(find.byType(MapScreen), findsOneWidget);
    });

    testWidgets('Skip for now drops what was ticked, keeps keto and is not '
        'asked again', (tester) async {
      // Arrange
      final fakes = await _offered();
      await _pumpApp(tester, fakes);
      await _tapRow(tester, DietProfile.vegan);

      // Act
      await _tap(tester, find.byKey(dietPreferencesSkipKey));

      // Assert
      expect(find.byType(MapScreen), findsOneWidget);
      expect((await fakes.settingsStore.read()).dietProfiles, const {
        DietProfile.keto,
      });
      expect(await fakes.settingsStore.hasSaved(), isTrue);
    });

    testWidgets('closing the app unanswered asks again', (tester) async {
      // Arrange
      final fakes = await _offered();
      await _pumpApp(tester, fakes);
      await tester.pumpWidget(const SizedBox());

      // Act
      await _pumpApp(tester, fakes);

      // Assert
      expect(find.byType(DietPreferencesScreen), findsOneWidget);
    });

    testWidgets('an install with stored settings opens on the map', (
      tester,
    ) async {
      // Act
      await _pumpApp(tester, await _offered(settings: const AppSettings()));

      // Assert
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(DietPreferencesScreen), findsNothing);
    });

    testWidgets('an install with any history opens on the map', (tester) async {
      // Arrange
      final fakes = await _offered();
      fakes.visitHistory.seed(
        VisitEntry(
          ref: const VenueRef(source: MenuSource.scan, platformId: 'abc'),
          firstOpenedAt: DateTime.utc(2026),
          lastOpenedAt: DateTime.utc(2026),
          openCount: 1,
        ),
      );

      // Act
      await _pumpApp(tester, fakes);

      // Assert
      expect(find.byType(MapScreen), findsOneWidget);
      expect(await fakes.settingsStore.hasSaved(), isFalse);
    });

    testWidgets('a deep link on a fresh install opens at once', (tester) async {
      // Arrange
      final fakes = await _offered();
      tester.platformDispatcher.defaultRouteNameTestValue = termsRoutePath;
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);

      // Act
      await _pumpApp(tester, fakes);

      // Assert
      expect(find.byType(LegalScreen), findsOneWidget);
      expect(find.byType(DietFirstRunGate, skipOffstage: false), findsNothing);
    });
  });

  group('With the flag off (D64)', () {
    testWidgets('a fresh install opens on the map, Settings has no card and '
        'there is no page', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies();

      // Act
      await _pumpApp(tester, fakes);

      // Assert
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(DietFirstRunGate), findsNothing);
      expect(
        generateRoute(
          const RouteSettings(name: dietPreferencesRoutePath),
          fakes.dependencies,
        ),
        isNull,
      );

      // Act
      await _push(tester, settingsRoutePath);

      // Assert
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(DietPreferencesCard), findsNothing);
      expect(find.text(_en.settingsDietTitle), findsNothing);
      expect(fakes.settingsStore.writeCallCount, 0);
    });
  });

  group('From Settings (D64)', () {
    const chosen = AppSettings(
      languageTag: 'en',
      dietProfiles: {DietProfile.lowCarb, DietProfile.dairyFree},
    );

    testWidgets('the card comes first, names the choice, and Change saves '
        'and returns to Settings', (tester) async {
      // Arrange
      final fakes = await _offered(settings: chosen);
      await _pumpApp(tester, fakes);
      await _push(tester, settingsRoutePath);

      // Assert: above Language, one chip each.
      final card = find.byType(DietPreferencesCard);
      expect(
        tester.getTopLeft(card).dy,
        lessThan(tester.getTopLeft(find.text(_en.settingsLanguage)).dy),
      );
      expect(find.text(_en.dietProfileLowCarb), findsOneWidget);
      expect(find.text(_en.dietProfileDairyFree), findsOneWidget);
      expect(find.text(_en.dietProfileKeto), findsNothing);
      expect(find.text(_en.settingsDietNote), findsOneWidget);

      // Act
      await _tap(tester, find.text(_en.settingsDietChange));

      // Assert: the current choice is ticked, and there is no Skip.
      expect(_ticked(tester), chosen.dietProfiles);
      expect(find.byKey(dietPreferencesSkipKey), findsNothing);
      expect(find.text(_en.dietPreferencesSave), findsOneWidget);

      // Act
      await _tapRow(tester, DietProfile.dairyFree);
      await _tapRow(tester, DietProfile.vegan);
      await _tap(tester, find.byKey(dietPreferencesDoneKey));

      // Assert
      expect(find.byType(DietPreferencesScreen), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text(_en.dietProfileVegan), findsOneWidget);
      expect(find.text(_en.dietProfileDairyFree), findsNothing);
      expect((await fakes.settingsStore.read()).languageTag, 'en');
    });

    testWidgets('Back leaves the choice as it was', (tester) async {
      // Arrange
      final fakes = await _offered(settings: chosen);
      await _pumpApp(tester, fakes);
      await _push(tester, settingsRoutePath);
      await _tap(tester, find.byType(DietPreferencesCard));
      await _tapRow(tester, DietProfile.vegan);

      // Act
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(
        (await fakes.settingsStore.read()).dietProfiles,
        chosen.dietProfiles,
      );
    });

    testWidgets('clearing every row turns the button off', (tester) async {
      // Arrange
      await _pumpApp(tester, await _offered(settings: const AppSettings()));
      await _push(tester, dietPreferencesRoutePath);
      expect(_doneEnabled(tester), isTrue);

      // Act
      await _tapRow(tester, DietProfile.keto);

      // Assert
      expect(_doneEnabled(tester), isFalse);
    });

    testWidgets('a deep link to the page shows the stored choice', (
      tester,
    ) async {
      // Arrange
      tester.platformDispatcher.defaultRouteNameTestValue =
          '$dietPreferencesRoutePath/';
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);

      // Act
      await _pumpApp(tester, await _offered(settings: chosen));

      // Assert
      expect(_ticked(tester), chosen.dietProfiles);
    });
  });

  group('The safety notice (docs/DIET_PROFILES.md section 13)', () {
    testWidgets('shows for each of the four, and for no other', (tester) async {
      await _pumpApp(tester, await _offered());
      for (final profile in DietProfile.values) {
        await _tapRow(tester, profile);
        expect(
          find.byKey(dietSafetyNoticeKey),
          dietSafetyProfiles.contains(profile) ? findsOneWidget : findsNothing,
          reason: profile.wire,
        );
        await _tapRow(tester, profile);
      }
      expect(find.byKey(dietSafetyNoticeKey), findsNothing);
      expect(find.text(_en.dietPreferencesNotMedical), findsOneWidget);
    });

    for (final (language, l10n) in [('en', _en), ('he', _he)]) {
      testWidgets('$language on a small phone: the allergy line is on screen '
          'from the start, and each tick shows the whole notice above the '
          'buttons with no scroll (issue #934)', (tester) async {
        // Arrange
        tester.platformDispatcher.localesTestValue = [Locale(language)];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);
        await _pumpApp(tester, await _offered(), size: const Size(360, 640));

        // Assert
        final line = tester.getRect(find.text(l10n.dietPreferencesNotMedical));
        final done = tester.getRect(find.byKey(dietPreferencesDoneKey));
        expect(line.top, greaterThan(0));
        expect(line.bottom, lessThanOrEqualTo(done.top));

        // Act and assert: each of the four alone.
        for (final profile in dietSafetyProfiles) {
          await _tapRow(tester, profile);
          final notice = tester.getRect(find.byKey(dietSafetyNoticeKey));
          final row = tester.getRect(find.byKey(dietProfileRowKey(profile)));
          final bar = tester.getRect(find.text(l10n.dietPreferencesPicked(1)));
          expect(notice.top, greaterThanOrEqualTo(row.bottom));
          expect(notice.top, greaterThanOrEqualTo(0), reason: profile.wire);
          expect(
            notice.bottom,
            lessThanOrEqualTo(bar.top),
            reason: profile.wire,
          );
          await _tapRow(tester, profile);
        }
      });
    }

    testWidgets('stays where it appeared while others are ticked, and moves '
        'when its own row is cleared (issue #934)', (tester) async {
      // Arrange
      await _pumpApp(tester, await _offered());
      double top(Finder finder) => tester.getTopLeft(finder).dy;
      final notice = find.byKey(dietSafetyNoticeKey);
      Finder rowOf(DietProfile one) => find.byKey(dietProfileRowKey(one));

      // Act
      await _tapRow(tester, DietProfile.dairyFree);
      final before = top(notice);
      await _tapRow(tester, DietProfile.glutenFree);

      // Assert: it names both, in the same place.
      expect(top(notice), before);
      expect(
        find.text(
          dietSafetyText(_en, const {
            DietProfile.dairyFree,
            DietProfile.glutenFree,
          })!,
        ),
        findsOneWidget,
      );

      // Act
      await _tapRow(tester, DietProfile.dairyFree);

      // Assert
      expect(top(notice), greaterThan(top(rowOf(DietProfile.glutenFree))));
    });
  });

  group('The answer bar (#781)', () {
    /// Whether the whole of [finder] is inside the window, less [bottom].
    bool onScreen(WidgetTester tester, Finder finder, {double bottom = 0}) {
      final rect = tester.getRect(finder);
      final size = tester.view.physicalSize;
      return rect.top >= 0 && rect.bottom <= size.height - bottom;
    }

    for (final language in ['en', 'he']) {
      for (final size in const [Size(390, 844), Size(360, 640)]) {
        for (final scale in [1.0, 2.0]) {
          testWidgets('$language at ${size.width.toInt()}x'
              '${size.height.toInt()}, text x$scale: both answers are on '
              'screen before any scroll, and after a safety choice', (
            tester,
          ) async {
            // Arrange: a phone with a home indicator.
            tester.platformDispatcher.localesTestValue = [Locale(language)];
            addTearDown(tester.platformDispatcher.clearLocalesTestValue);
            tester.view.padding = const FakeViewPadding(bottom: 34);

            // Act
            await _pumpApp(
              tester,
              await _offered(),
              size: size,
              textScale: scale,
            );

            // Assert
            final done = find.byKey(dietPreferencesDoneKey);
            final skip = find.byKey(dietPreferencesSkipKey);
            expect(tester.takeException(), isNull);
            expect(onScreen(tester, done), isTrue);
            expect(onScreen(tester, skip, bottom: 34), isTrue);

            // Act
            await _tapRow(tester, DietProfile.lactoseFree);

            // Assert: the list still scrolls above the bar.
            expect(tester.takeException(), isNull);
            expect(onScreen(tester, done), isTrue);
            expect(onScreen(tester, skip, bottom: 34), isTrue);
            final row = find.byKey(dietProfileRowKey(DietProfile.lactoseFree));
            expect(
              tester.getRect(row).top,
              lessThan(tester.getRect(done).top - 48),
            );
          });
        }
      }

      testWidgets('$language from Settings: Save is on screen before any '
          'scroll', (tester) async {
        // Act
        await _pumpApp(
          tester,
          await _offered(settings: AppSettings(languageTag: language)),
          size: const Size(360, 640),
          textScale: 2,
        );
        await _push(tester, dietPreferencesRoutePath);

        // Assert
        expect(tester.takeException(), isNull);
        expect(onScreen(tester, find.byKey(dietPreferencesDoneKey)), isTrue);
      });
    }

    testWidgets('on a wide window the buttons line up with the list', (
      tester,
    ) async {
      // Act
      await _pumpApp(tester, await _offered(), size: const Size(1280, 800));

      // Assert
      final button = tester.getRect(find.byKey(dietPreferencesDoneKey));
      final card = tester.getRect(find.byType(Card).first);
      expect(button.left, card.left);
      expect(button.right, card.right);
    });
  });

  group('Reach (D64)', () {
    testWidgets('Hebrew is laid out right to left, checkbox on the left', (
      tester,
    ) async {
      // Arrange
      tester.platformDispatcher.localesTestValue = const [Locale('he')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);

      // Act
      await _pumpApp(tester, await _offered());

      // Assert
      expect(find.text(_he.dietPreferencesTitle), findsOneWidget);
      final row = find.byKey(dietProfileRowKey(DietProfile.keto));
      final box = find.descendant(of: row, matching: find.byType(Checkbox));
      expect(
        tester.getCenter(box).dx,
        lessThan(tester.getCenter(find.text(_he.dietProfileKeto)).dx),
      );
    });

    for (final language in ['en', 'he']) {
      for (final width in [320.0, 390.0, 1440.0]) {
        testWidgets('$language at ${width.toInt()}px with text twice as large '
            'overflows nowhere, dark theme included', (tester) async {
          // Arrange: everything chosen, the longest page and card.
          final l10n = language == 'he' ? _he : _en;
          final fakes = await _offered(
            settings: AppSettings(
              languageTag: language,
              themeMode: AppThemeMode.dark,
              dietProfiles: DietProfile.values.toSet(),
            ),
          );

          // Act
          await _pumpApp(tester, fakes, size: Size(width, 700), textScale: 2);
          await _push(tester, settingsRoutePath);
          expect(tester.takeException(), isNull);
          await _tap(tester, find.text(l10n.settingsDietTitle));

          // Assert: laid out without an exception, and its end reachable.
          expect(tester.takeException(), isNull);
          expect(
            Theme.of(tester.element(find.byType(DietPreferencesScreen)))
                .brightness,
            Brightness.dark,
          );
          await _tap(tester, find.byKey(dietPreferencesDoneKey));
          expect(find.byType(DietPreferencesScreen), findsNothing);
        });
      }
    }

    testWidgets('a screen reader hears each row as one checkbox, the count '
        'and the notice as they change, and the card as one button', (
      tester,
    ) async {
      // Arrange
      final handle = tester.ensureSemantics();
      final fakes = await _offered(
        settings: const AppSettings(dietProfiles: {DietProfile.glutenFree}),
      );
      await _pumpApp(tester, fakes);
      await _push(tester, settingsRoutePath);

      // Assert
      expect(
        tester.getSemantics(find.text(_en.settingsDietChange)),
        isSemantics(
          label:
              '${_en.settingsDietTitle}\n${_en.dietProfileGlutenFree}\n'
              '${_en.settingsDietNote}\n${_en.settingsDietChange}',
          isButton: true,
          isFocusable: true,
          hasTapAction: true,
        ),
      );

      // Act
      await _tap(tester, find.byType(DietPreferencesCard));

      // Assert
      expect(
        tester.getSemantics(find.text(_en.dietProfileGlutenFree)),
        isSemantics(
          label:
              '${_en.dietProfileGlutenFree}\n${_en.dietProfileGlutenFreeHint}',
          hasCheckedState: true,
          isChecked: true,
          isFocusable: true,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.text(_en.dietPreferencesPicked(1))),
        isSemantics(isLiveRegion: true),
      );
      expect(
        tester.getSemantics(find.byKey(dietSafetyNoticeKey)),
        isSemantics(
          isLiveRegion: true,
          label: dietSafetyText(_en, const {DietProfile.glutenFree}),
        ),
      );
      expect(
        tester.getSemantics(find.text(_en.dietPreferencesTitle)),
        isSemantics(isHeader: true),
      );
      handle.dispose();
    });

    testWidgets('the keyboard walks the rows in order with a visible ring, '
        'and Space ticks', (tester) async {
      // Arrange
      await _pumpApp(tester, await _offered());

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final first = find.byKey(dietProfileRowKey(DietProfile.keto));
      expect(focusRingShown(tester, first), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();

      // Assert
      expect(focusRingShown(tester, first), isFalse);
      expect(_ticked(tester), const {DietProfile.lowCarb});

      // Act: past the other rows to the button.
      for (var i = 2; i < DietProfile.values.length + 1; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(MapScreen), findsOneWidget);
    });
  });
}
