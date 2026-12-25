import 'dart:async';

import 'package:flutter/foundation.dart';
// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/licences_screen.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/locale_controller.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/state/settings_controller.dart';
import 'package:ketoclub/state/theme_mode_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/legal_links.dart';
import 'package:ketoclub/widgets/premium_prompts.dart';
import 'package:ketoclub/widgets/word_wrap_label.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_app_info.dart';
import '../fakes/fake_clock.dart';
import '../fakes/fake_entitlement.dart';
import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

/// The English strings a test can read expected copy from, computed the
/// same way the widget under test does.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings for the one Locale('he') test.
final AppLocalizations _he = AppLocalizationsHe();

/// The `find.text` match for [label], scoped to the language section's
/// segmented control ([languageRadioGroupKey]), so a label that happens to
/// match another section's (as `settingsLanguageSystem` and
/// `settingsAppearanceSystem` once did) can never make `find.text`
/// ambiguous.
Finder _languageOption(String label) => find.descendant(
  of: find.byKey(languageRadioGroupKey),
  matching: find.text(label),
);

/// The `find.text` match for [label], scoped to the appearance section's
/// segmented control ([appearanceRadioGroupKey]); see [_languageOption].
Finder _appearanceOption(String label) => find.descendant(
  of: find.byKey(appearanceRadioGroupKey),
  matching: find.text(label),
);

/// A [SettingsStore] whose [write] waits on [release], so a test can look
/// at the screen while the controller is busy writing.
final class _GatedSettingsStore implements SettingsStore {
  /// Completed by the test to let the pending write finish.
  final Completer<void> release = Completer<void>();

  @override
  Future<AppSettings> read() async => const AppSettings();

  @override
  Future<bool> hasSaved() async => true;

  @override
  Future<void> write(AppSettings settings) => release.future;

  @override
  Future<AppSettings> update(
    AppSettings Function(AppSettings latest) change,
  ) async {
    await release.future;
    return change(const AppSettings());
  }
}

/// Builds the [SettingsController] the widget under test is pumped over,
/// from fresh fakes unless the caller seeds one.
SettingsController _controllerFor({
  FakeSettingsStore? settingsStore,
  FakeMenuRepository? repository,
  FakeVisitHistoryStore? history,
}) => SettingsController(
  settingsStore ?? FakeSettingsStore(),
  repository ?? FakeMenuRepository(),
  history ?? FakeVisitHistoryStore(FakeClock(DateTime.utc(2026, 11, 12))),
);

/// Pumps the real [SettingsScreen] over a real [SettingsController] and a
/// real [LocaleController], inside a localised [MaterialApp] — the shape
/// every test in this file uses. A [LocaleController] is provided here
/// because the language section reaches one via `context.read` after a
/// successful [SettingsController.setLanguage] call, exactly as
/// `KetoClubApp` provides one above its `Navigator` in the real app. Does
/// not itself wait for [SettingsController.load] to settle; callers that
/// need loaded state call `tester.pumpAndSettle()` afterwards, exactly as
/// the app's own post-frame load is expected to resolve. A named route the
/// screen pushes (the terms page, issue #604) is added to [pushedRoutes]
/// and shown as a page holding its name.
Future<void> _pump(
  WidgetTester tester,
  SettingsController controller, {
  Locale locale = const Locale('en'),
  LocaleController? localeController,
  ThemeModeController? themeModeController,
  FakeAppInfo? appInfo,
  FakeExternalLinkOpener? externalLinkOpener,
  bool backendConfigured = false,
  String? factsProvider,
  String? photosProvider,
  List<String>? pushedRoutes,
  ThemeData? theme,
  PremiumController? premium,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      onGenerateRoute: (settings) {
        pushedRoutes?.add(settings.name ?? '');
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => Scaffold(body: Text('route ${settings.name}')),
        );
      },
      home: MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsController>.value(value: controller),
          ChangeNotifierProvider<LocaleController>.value(
            value: localeController ?? LocaleController(FakeSettingsStore()),
          ),
          ChangeNotifierProvider<ThemeModeController>.value(
            value:
                themeModeController ?? ThemeModeController(FakeSettingsStore()),
          ),
          if (premium != null)
            ChangeNotifierProvider<PremiumController>.value(value: premium),
        ],
        child: SettingsScreen(
          appInfo: appInfo ?? FakeAppInfo(),
          externalLinkOpener: externalLinkOpener ?? FakeExternalLinkOpener(),
          backendConfigured: backendConfigured,
          factsProvider: factsProvider,
          photosProvider: photosProvider,
        ),
      ),
    ),
  );
}

/// Opens the "What leaves this device" disclosure ([consentDisclosureKey]),
/// which is collapsed by default (issue #255), so the consent body text is
/// built and a test can find it.
Future<void> _expandConsentDisclosure(WidgetTester tester) async {
  final disclosure = find.byKey(consentDisclosureKey);
  await tester.ensureVisible(disclosure);
  await tester.tap(disclosure);
  await tester.pumpAndSettle();
}

/// The vertical position of [finder]'s top edge, for asserting the order
/// of the screen's sections.
double _top(WidgetTester tester, Finder finder) => tester.getTopLeft(finder).dy;

void main() {
  group('SettingsScreen', () {
    testWidgets('the consent body is collapsed by default, with the checkbox '
        'visible (issue #255)', (tester) async {
      // Arrange
      final controller = _controllerFor();

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.settingsAiPrivacy), findsOneWidget);
      expect(find.text(_en.settingsConsentTitle), findsOneWidget);
      expect(find.text(_en.settingsConsentBodyOnDevice), findsNothing);
      expect(find.text(_en.settingsConsentAccept), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsOneWidget);
    });

    testWidgets('opening the disclosure shows the consent body and keeps '
        'the checkbox', (tester) async {
      // Arrange
      final controller = _controllerFor();
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Act
      await _expandConsentDisclosure(tester);

      // Assert: no backend in this build, so the on-device text (D32).
      expect(find.text(_en.settingsConsentBodyOnDevice), findsOneWidget);
      expect(find.text(_en.settingsConsentAccept), findsOneWidget);
    });

    testWidgets(
      'sections run Language, Appearance, default filter, AI & privacy, '
      'Recent menus '
      '(issue #255)',
      (tester) async {
        // Arrange
        final controller = _controllerFor();

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert
        final tops = [
          _en.settingsLanguage,
          _en.settingsAppearance,
          _en.settingsFilter,
          _en.settingsAiPrivacy,
          _en.settingsCacheSection,
        ].map((label) => _top(tester, find.text(label))).toList();
        for (var i = 1; i < tops.length; i++) {
          expect(tops[i], greaterThan(tops[i - 1]));
        }
      },
    );

    testWidgets('each group label is a heading of its own, one level under '
        "the screen's title, for a screen reader (issue #619)", (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();
      final controller = _controllerFor();

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert: the label alone, so the web build draws it as an h3.
      for (final label in [
        _en.settingsLanguage,
        _en.settingsAppearance,
        _en.settingsFilter,
        _en.settingsCacheSection,
      ]) {
        final node = tester.getSemantics(find.text(label));
        expect(node, isSemantics(label: label, isHeader: true), reason: label);
        expect(node.getSemanticsData().headingLevel, 3, reason: label);
        expect(node.childrenCount, 0, reason: label);
      }
      handle.dispose();
    });

    testWidgets('the drinks guide moved to Explore: Settings has no drinks '
        'row (issue #257)', (tester) async {
      // Arrange
      final controller = _controllerFor();

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byIcon(Icons.local_bar), findsNothing);
      expect(find.text(_en.drinksGuideTitle.toUpperCase()), findsNothing);
    });

    testWidgets('the cache group carries the "Recent menus" label above '
        'its count (issue #255)', (tester) async {
      // Arrange
      final controller = _controllerFor();

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      final label = find.text(_en.settingsCacheSection);
      expect(label, findsOneWidget);
      expect(
        _top(tester, label),
        lessThan(_top(tester, find.text(_en.settingsCacheSummary(0)))),
      );
    });

    testWidgets(
      'the consent checkbox starts checked on a fresh install (D16, issue '
      '#167) and unticking it persists false',
      (tester) async {
        // Arrange: a virgin store — the D16 default of true kicks in.
        final settingsStore = FakeSettingsStore();
        final controller = _controllerFor(settingsStore: settingsStore);
        await _pump(tester, controller);
        await tester.pumpAndSettle();
        expect(controller.consentGiven, isTrue);

        // Act: untick the checkbox.
        final accept = find.text(_en.settingsConsentAccept);
        await tester.ensureVisible(accept);
        await tester.tap(accept);
        await tester.pumpAndSettle();

        // Assert
        expect(controller.consentGiven, isFalse);
        final stored = await settingsStore.read();
        expect(stored.estimationConsentGiven, isFalse);
      },
    );

    for (final backend in [true, false]) {
      testWidgets('turning analysis off says what it did, '
          '${backend ? 'with' : 'without'} a backend (issue #604)', (
        tester,
      ) async {
        // Arrange
        final controller = _controllerFor();
        await _pump(tester, controller, backendConfigured: backend);
        await tester.pumpAndSettle();
        final accept = find.text(_en.settingsConsentAccept);
        await tester.ensureVisible(accept);

        // Act
        await tester.tap(accept);
        await tester.pump();
        await tester.pump();

        // Assert: the confirmation for this build, and only that one.
        expect(
          find.text(_en.consentTurnedOff),
          backend ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(_en.consentTurnedOffOnDevice),
          backend ? findsNothing : findsOneWidget,
        );
      });
    }

    testWidgets('turning analysis back on shows no confirmation', (
      tester,
    ) async {
      // Arrange
      final controller = _controllerFor(
        settingsStore: FakeSettingsStore(
          initial: const AppSettings(estimationConsentGiven: false),
        ),
      );
      await _pump(tester, controller, backendConfigured: true);
      await tester.pumpAndSettle();
      final accept = find.text(_en.settingsConsentAccept);
      await tester.ensureVisible(accept);

      // Act
      await tester.tap(accept);
      await tester.pump();
      await tester.pump();

      // Assert
      expect(controller.consentGiven, isTrue);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets(
      'an install that persisted a refusal keeps its refusal, and the '
      'checkbox is unticked (D16, issue #167)',
      (tester) async {
        // Arrange
        final settingsStore = FakeSettingsStore(
          initial: const AppSettings(estimationConsentGiven: false),
        );
        final controller = _controllerFor(settingsStore: settingsStore);

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert
        expect(controller.consentGiven, isFalse);
      },
    );

    testWidgets('choosing English sets the language tag to en', (tester) async {
      // Arrange
      final settingsStore = FakeSettingsStore();
      final controller = _controllerFor(settingsStore: settingsStore);
      final localeController = LocaleController(settingsStore);
      await _pump(tester, controller, localeController: localeController);
      await tester.pumpAndSettle();

      // Act
      final english = _languageOption(_en.settingsLanguageEnglish);
      await tester.ensureVisible(english);
      await tester.tap(english);
      await tester.pumpAndSettle();

      // Assert
      expect(controller.languageTag, equals('en'));
      expect((await settingsStore.read()).languageTag, equals('en'));
      // The app-level controller picks the change up without a second
      // write to the store (issue #8 — see LocaleController's class doc).
      expect(localeController.locale, equals(const Locale('en')));
      expect(settingsStore.writeCallCount, equals(1));
    });

    testWidgets('choosing Hebrew sets the language tag to he', (tester) async {
      // Arrange
      final settingsStore = FakeSettingsStore();
      final controller = _controllerFor(settingsStore: settingsStore);
      final localeController = LocaleController(settingsStore);
      await _pump(tester, controller, localeController: localeController);
      await tester.pumpAndSettle();

      // Act
      final hebrew = _languageOption(_en.settingsLanguageHebrew);
      await tester.ensureVisible(hebrew);
      await tester.tap(hebrew);
      await tester.pumpAndSettle();

      // Assert
      expect(controller.languageTag, equals('he'));
      expect((await settingsStore.read()).languageTag, equals('he'));
      expect(localeController.locale, equals(const Locale('he')));
      expect(settingsStore.writeCallCount, equals(1));
    });

    testWidgets(
      'choosing "match my device" clears a previously set language tag',
      (tester) async {
        // Arrange
        final settingsStore = FakeSettingsStore(
          initial: const AppSettings(languageTag: 'he'),
        );
        final controller = _controllerFor(settingsStore: settingsStore);
        final localeController = LocaleController(settingsStore);
        await _pump(tester, controller, localeController: localeController);
        await tester.pumpAndSettle();

        // Act
        final system = _languageOption(_en.settingsLanguageSystem);
        await tester.ensureVisible(system);
        await tester.tap(system);
        await tester.pumpAndSettle();

        // Assert
        expect(controller.languageTag, isNull);
        expect((await settingsStore.read()).languageTag, isNull);
        expect(localeController.locale, isNull);
      },
    );

    testWidgets('choosing Dark sets the theme mode and applies it', (
      tester,
    ) async {
      // Arrange
      final settingsStore = FakeSettingsStore();
      final controller = _controllerFor(settingsStore: settingsStore);
      final themeModeController = ThemeModeController(settingsStore);
      await _pump(tester, controller, themeModeController: themeModeController);
      await tester.pumpAndSettle();

      // Act
      final dark = _appearanceOption(_en.settingsAppearanceDark);
      await tester.ensureVisible(dark);
      await tester.tap(dark);
      await tester.pumpAndSettle();

      // Assert
      expect(controller.themeMode, equals(AppThemeMode.dark));
      expect((await settingsStore.read()).themeMode, equals(AppThemeMode.dark));
      // The app-level controller picks the change up without a second
      // write to the store (mirrors the language section's own test).
      expect(themeModeController.mode, equals(AppThemeMode.dark));
    });

    testWidgets('choosing Light sets the theme mode and applies it', (
      tester,
    ) async {
      // Arrange
      final settingsStore = FakeSettingsStore();
      final controller = _controllerFor(settingsStore: settingsStore);
      final themeModeController = ThemeModeController(settingsStore);
      await _pump(tester, controller, themeModeController: themeModeController);
      await tester.pumpAndSettle();

      // Act
      final light = _appearanceOption(_en.settingsAppearanceLight);
      await tester.ensureVisible(light);
      await tester.tap(light);
      await tester.pumpAndSettle();

      // Assert
      expect(controller.themeMode, equals(AppThemeMode.light));
      expect(themeModeController.mode, equals(AppThemeMode.light));
    });

    testWidgets(
      'choosing "match my device" restores the theme mode to system',
      (tester) async {
        // Arrange
        final settingsStore = FakeSettingsStore(
          initial: const AppSettings(themeMode: AppThemeMode.dark),
        );
        final controller = _controllerFor(settingsStore: settingsStore);
        final themeModeController = ThemeModeController(settingsStore)
          ..applyMode(AppThemeMode.dark);
        await _pump(
          tester,
          controller,
          themeModeController: themeModeController,
        );
        await tester.pumpAndSettle();

        // Act
        final system = _appearanceOption(_en.settingsAppearanceSystem);
        await tester.ensureVisible(system);
        await tester.tap(system);
        await tester.pumpAndSettle();

        // Assert
        expect(controller.themeMode, equals(AppThemeMode.system));
        expect(
          (await settingsStore.read()).themeMode,
          equals(AppThemeMode.system),
        );
        expect(themeModeController.mode, equals(AppThemeMode.system));
      },
    );

    testWidgets('language and appearance are one-row segmented controls '
        'showing the stored choice (issue #256)', (tester) async {
      // Arrange
      final controller = _controllerFor(
        settingsStore: FakeSettingsStore(
          initial: const AppSettings(
            languageTag: 'he',
            themeMode: AppThemeMode.dark,
          ),
        ),
      );

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert
      final language = tester.widget<SegmentedButton<String?>>(
        find.descendant(
          of: find.byKey(languageRadioGroupKey),
          matching: find.byType(SegmentedButton<String?>),
        ),
      );
      final appearance = tester.widget<SegmentedButton<AppThemeMode>>(
        find.descendant(
          of: find.byKey(appearanceRadioGroupKey),
          matching: find.byType(SegmentedButton<AppThemeMode>),
        ),
      );
      expect(language.selected, equals(<String?>{'he'}));
      expect(appearance.selected, equals(<AppThemeMode>{AppThemeMode.dark}));
      expect(find.byType(RadioListTile<String?>), findsNothing);
      expect(find.byType(RadioListTile<AppThemeMode>), findsNothing);
    });

    testWidgets('"match my device" shows as selected when no language is '
        'stored (issue #256)', (tester) async {
      // Arrange
      final controller = _controllerFor();

      // Act
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Assert: a null segment value is a real selection, not "none".
      final language = tester.widget<SegmentedButton<String?>>(
        find.byType(SegmentedButton<String?>),
      );
      expect(language.selected, equals(<String?>{null}));
    });

    testWidgets('language and appearance cannot be changed while the '
        'screen is busy (issue #256)', (tester) async {
      // Arrange
      final store = _GatedSettingsStore();
      final controller = SettingsController(store, FakeMenuRepository());
      await _pump(tester, controller);
      await tester.pumpAndSettle();

      // Act: start a write and look before it finishes.
      final pending = controller.setConsent(given: true);
      await tester.pump();

      // Assert
      expect(controller.isBusy, isTrue);
      expect(
        tester
            .widget<SegmentedButton<String?>>(
              find.byType(SegmentedButton<String?>),
            )
            .onSelectionChanged,
        isNull,
      );
      expect(
        tester
            .widget<SegmentedButton<AppThemeMode>>(
              find.byType(SegmentedButton<AppThemeMode>),
            )
            .onSelectionChanged,
        isNull,
      );
      store.release.complete();
      await pending;
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SegmentedButton<String?>>(
              find.byType(SegmentedButton<String?>),
            )
            .onSelectionChanged,
        isNotNull,
      );
    });

    testWidgets(
      'in Hebrew at 390px no label is scaled down (issues #256, #583)',
      (tester) async {
        // Arrange: a phone-sized, Hebrew screen, the longest labels.
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller = _controllerFor();

        // Act
        await _pump(tester, controller, locale: const Locale('he'));
        await tester.pumpAndSettle();

        // Assert: the test font (Ahem) is far wider than a real one, so the
        // fit itself is asserted with the bundled fonts in
        // phone_width_layout_test.dart. What holds here is that a long
        // label wraps rather than shrinking: nothing scales it down.
        for (final label in [
          _he.settingsLanguageSystem,
          _he.settingsLanguageEnglish,
          _he.settingsLanguageHebrew,
          _he.settingsAppearanceSystem,
          _he.settingsAppearanceLight,
          _he.settingsAppearanceDark,
          _he.tileGreenLabel,
        ]) {
          final text = find.text(hyphensJoined(label)).first;
          expect(
            find.ancestor(of: text, matching: find.byType(FittedBox)),
            findsNothing,
          );
          expect(
            tester.renderObject<RenderParagraph>(text).text.style!.fontSize,
            greaterThanOrEqualTo(segmentLabelFontSize),
          );
        }
      },
    );

    testWidgets('choosing each filter persists it', (tester) async {
      // The four values on offer match exactly what the menu screen's own
      // verdict counter tiles can produce (issue #35); greenAndYellow is
      // no longer one of the choices here, though it still decodes safely
      // for an install that persisted it before this change.
      for (final testCase in <({String label, MenuFilter filter})>[
        (label: _en.tileGreenLabel, filter: MenuFilter.greenOnly),
        (label: _en.tileYellowLabel, filter: MenuFilter.yellowOnly),
        (label: _en.tileRedLabel, filter: MenuFilter.redOnly),
        (label: _en.filterAll, filter: MenuFilter.all),
      ]) {
        // Arrange
        final settingsStore = FakeSettingsStore();
        final controller = _controllerFor(settingsStore: settingsStore);
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Act
        final segment = find.text(hyphensJoined(testCase.label));
        await tester.ensureVisible(segment);
        await tester.tap(segment);
        await tester.pumpAndSettle();

        // Assert
        expect(controller.filter, equals(testCase.filter));
        expect((await settingsStore.read()).filter, equals(testCase.filter));
      }
    });

    testWidgets(
      'an install with a persisted greenAndYellow filter opens Settings '
      'without crashing, even though no segment offers that choice any '
      'more',
      (tester) async {
        // Arrange: a filter value no longer reachable from this control
        // (issue #35), but still a legal, previously-persisted one.
        final settingsStore = FakeSettingsStore(
          initial: const AppSettings(filter: MenuFilter.greenAndYellow),
        );
        final controller = _controllerFor(settingsStore: settingsStore);

        // Act
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Assert: the screen renders — no exception, and the stored value
        // is unchanged since the user has not touched the control.
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(controller.filter, equals(MenuFilter.greenAndYellow));
      },
    );

    group('saved menus block (issue #61)', () {
      /// Seeds [repository] with one cached menu for a fresh [VenueRef],
      /// so the count section has something to show besides zero.
      Future<void> seedOneMenu(FakeMenuRepository repository) async {
        const ref = VenueRef(source: MenuSource.wolt, platformId: 'x');
        final fetched = await repository.load(ref) as MenuFetched;
        repository.seedCache(CachedMenu(menu: fetched.menu));
      }

      /// A history holding the one menu [seedOneMenu] opened (#488).
      Future<FakeVisitHistoryStore> openedHistory() async {
        final history = FakeVisitHistoryStore(
          FakeClock(DateTime.utc(2026, 11, 12)),
        );
        await history.recordVisit(
          const VenueRef(source: MenuSource.wolt, platformId: 'x'),
        );
        return history;
      }

      testWidgets(
        'tapping Clear opens a confirmation dialog that clears nothing '
        'by itself',
        (tester) async {
          // Arrange
          final repository = FakeMenuRepository();
          await seedOneMenu(repository);
          final controller = _controllerFor(
            repository: repository,
            history: await openedHistory(),
          );
          await _pump(tester, controller);
          await tester.pumpAndSettle();

          // Act
          final clearCache = find.text(_en.settingsClearCache);
          await tester.ensureVisible(clearCache);
          await tester.tap(clearCache);
          await tester.pumpAndSettle();

          // Assert
          expect(find.text(_en.settingsClearCacheConfirmTitle), findsOneWidget);
          expect(find.text(_en.settingsClearCacheConfirmBody), findsOneWidget);
          expect(repository.clearCacheCallCount, equals(0));
        },
      );

      testWidgets('cancelling the confirmation dialog clears nothing', (
        tester,
      ) async {
        // Arrange
        final repository = FakeMenuRepository();
        await seedOneMenu(repository);
        final controller = _controllerFor(
          repository: repository,
          history: await openedHistory(),
        );
        await _pump(tester, controller);
        await tester.pumpAndSettle();

        // Act
        final clearCache = find.text(_en.settingsClearCache);
        await tester.ensureVisible(clearCache);
        await tester.tap(clearCache);
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.actionCancel));
        await tester.pumpAndSettle();

        // Assert
        expect(repository.clearCacheCallCount, equals(0));
        expect(find.text(_en.settingsCacheCleared), findsNothing);
        expect(find.text(_en.settingsCacheSummary(1)), findsOneWidget);
      });

      testWidgets('confirming the dialog calls the repository, shows '
          'settingsCacheCleared and updates the count to 0', (tester) async {
        // Arrange
        final repository = FakeMenuRepository();
        await seedOneMenu(repository);
        final controller = _controllerFor(
          repository: repository,
          history: await openedHistory(),
        );
        await _pump(tester, controller);
        await tester.pumpAndSettle();
        expect(find.text(_en.settingsCacheCleared), findsNothing);

        // Act
        final clearCache = find.text(_en.settingsClearCache);
        await tester.ensureVisible(clearCache);
        await tester.tap(clearCache);
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.settingsClearCacheConfirmAction));
        await tester.pumpAndSettle();

        // Assert
        expect(repository.clearCacheCallCount, equals(1));
        expect(find.text(_en.settingsCacheCleared), findsOneWidget);
        expect(find.text(_en.settingsCacheSummary(0)), findsOneWidget);
      });

      for (final (locale, strings) in [('en', _en), ('he', _he)]) {
        testWidgets('the dialog names pasted and scanned menus and its '
            'confirm is drawn in the error colour, in $locale (issue #596)', (
          tester,
        ) async {
          // Arrange
          final repository = FakeMenuRepository();
          await seedOneMenu(repository);
          final controller = _controllerFor(
            repository: repository,
            history: await openedHistory(),
          );
          await _pump(tester, controller, locale: Locale(locale));
          await tester.pumpAndSettle();

          // Act
          final clearCache = find.text(strings.settingsClearCache);
          await tester.ensureVisible(clearCache);
          await tester.tap(clearCache);
          await tester.pumpAndSettle();

          // Assert: copy that covers pastes and scans, not "open a venue".
          final body = strings.settingsClearCacheConfirmBody;
          expect(find.text(body), findsOneWidget);
          expect(
            body,
            locale == 'en' ? contains('pasted or scanned') : contains('סרקתם'),
          );
          final confirm = tester.widget<FilledButton>(
            find.byKey(clearCacheConfirmKey),
          );
          final scheme = Theme.of(
            tester.element(find.byKey(clearCacheConfirmKey)),
          ).colorScheme;
          expect(
            confirm.style!.backgroundColor!.resolve(<WidgetState>{}),
            scheme.error,
          );
          expect(
            confirm.style!.foregroundColor!.resolve(<WidgetState>{}),
            scheme.onError,
          );
        });
      }

      for (final dark in [false, true]) {
        testWidgets('on a desktop the dialog is capped like the sheets and '
            'edged apart from the page, ${dark ? 'dark' : 'light'} '
            '(issue #611)', (tester) async {
          // Arrange
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(1440, 900);
          addTearDown(tester.view.reset);
          final repository = FakeMenuRepository();
          await seedOneMenu(repository);
          final controller = _controllerFor(
            repository: repository,
            history: await openedHistory(),
          );
          await _pump(
            tester,
            controller,
            locale: const Locale('he'),
            theme: dark ? AppTheme.dark() : AppTheme.light(),
          );
          await tester.pumpAndSettle();

          // Act
          final clearCache = find.text(_he.settingsClearCache);
          await tester.ensureVisible(clearCache);
          await tester.tap(clearCache);
          await tester.pumpAndSettle();

          // Assert: the surface is no wider than a sheet (it was about
          // 1100 px), and drawn with an edge against the scrim.
          final dialog = find.byType(AlertDialog);
          expect(dialog, findsOneWidget);
          final surfaceFinder = find
              .descendant(of: dialog, matching: find.byType(Material))
              .first;
          expect(
            tester.getSize(surfaceFinder).width,
            lessThanOrEqualTo(kSheetMaxWidth),
          );
          final surface = tester.widget<Material>(surfaceFinder);
          final shape = surface.shape! as RoundedRectangleBorder;
          expect(shape.side.style, BorderStyle.solid);
          expect(
            shape.side.color,
            Theme.of(tester.element(dialog)).dividerColor,
          );
        });
      }

      testWidgets('Clear is disabled while the Recent list is empty '
          '(issue #596)', (tester) async {
        // Arrange
        final repository = FakeMenuRepository();
        await _pump(tester, _controllerFor(repository: repository));
        await tester.pumpAndSettle();

        // Act
        final clearCache = find.text(_en.settingsClearCache);
        await tester.ensureVisible(clearCache);
        await tester.tap(clearCache, warnIfMissed: false);
        await tester.pumpAndSettle();

        // Assert
        final button = tester.widget<TextButton>(
          find.ancestor(of: clearCache, matching: find.byType(TextButton)),
        );
        expect(button.onPressed, isNull);
        expect(find.text(_en.settingsClearCacheConfirmTitle), findsNothing);
      });

      for (final (locale, strings) in [('en', _en), ('he', _he)]) {
        testWidgets('on a desktop Clear sits at the end of its row, not '
            'mid-card, in $locale (issue #628)', (tester) async {
          // Arrange
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(1440, 900);
          addTearDown(tester.view.reset);
          final repository = FakeMenuRepository();
          await seedOneMenu(repository);
          final controller = _controllerFor(
            repository: repository,
            history: await openedHistory(),
          );

          // Act
          await _pump(tester, controller, locale: Locale(locale));
          await tester.pumpAndSettle();

          // Assert: the button ends where the card's content does, a few
          // pixels inside the card's end edge, on the end side for the
          // direction.
          final label = find.text(strings.settingsClearCache);
          final button = tester.getRect(
            find.ancestor(of: label, matching: find.byType(TextButton)),
          );
          final card = tester.getRect(
            find.ancestor(of: label, matching: find.byType(Card)),
          );
          final summary = tester.getRect(
            find.text(strings.settingsCacheSummary(1)),
          );
          if (locale == 'en') {
            expect(card.right - button.right, inInclusiveRange(0, 12));
            expect(button.left, greaterThan(summary.right));
          } else {
            expect(button.left - card.left, inInclusiveRange(0, 12));
            expect(button.right, lessThan(summary.left));
          }
        });
      }
    });

    group('right-to-left (architecture.md §8.3)', () {
      testWidgets(
        'under Locale(he) the screen renders under RTL directionality and '
        'mirrors the appearance control: "light" sits left of "system"',
        (tester) async {
          // Act
          await _pump(tester, _controllerFor(), locale: const Locale('he'));
          await tester.pumpAndSettle();

          // Assert: real layout mirroring, not only Hebrew strings under
          // an LTR frame — the same claim `waiter_card_sheet_test.dart`
          // and `venue_card_test.dart` already pin for their own screens.
          // Under LTR the segments read system, light, dark, left to
          // right; under RTL the row reverses that order, so "system"
          // (first in source order) ends up to the right of "light".
          final context = tester.element(find.byType(SettingsScreen));
          expect(Directionality.of(context), TextDirection.rtl);
          Finder segment(String label) => find.descendant(
            of: find.byKey(appearanceRadioGroupKey),
            matching: find.text(label),
          );
          final system = tester.getCenter(
            segment(_he.settingsAppearanceSystem),
          );
          final light = tester.getCenter(segment(_he.settingsAppearanceLight));
          expect(system.dx, greaterThan(light.dx));
          expect(tester.takeException(), isNull);
        },
      );
    });
  });

  group('SettingsScreen without a model key (D32)', () {
    for (final backend in [false, true]) {
      testWidgets('a build ${backend ? 'with' : 'with no'} backend has no '
          'key section and names no model provider', (tester) async {
        // Act
        await _pump(tester, _controllerFor(), backendConfigured: backend);
        await tester.pumpAndSettle();
        await _expandConsentDisclosure(tester);

        // Assert
        for (final needle in ['API key', 'Gemini', 'Google']) {
          expect(
            find.textContaining(needle, findRichText: true),
            findsNothing,
            reason: needle,
          );
        }
      });
    }
  });

  group('Consent copy per build (issue #530, D32)', () {
    // Each build, in each language, shows its one consent body and not the
    // other.
    for (final locale in const <Locale>[Locale('en'), Locale('he')]) {
      final l10n = locale.languageCode == 'he' ? _he : _en;
      final bodies = <String, String>{
        'a build with a backend': l10n.settingsConsentBody,
        'a build with no backend': l10n.settingsConsentBodyOnDevice,
      };
      for (final variant in bodies.keys) {
        testWidgets('$variant shows its own consent body in '
            '${locale.languageCode}', (tester) async {
          // Act
          await _pump(
            tester,
            _controllerFor(),
            locale: locale,
            backendConfigured: variant == 'a build with a backend',
          );
          await tester.pumpAndSettle();
          await _expandConsentDisclosure(tester);

          // Assert
          for (final MapEntry(:key, :value) in bodies.entries) {
            expect(
              find.text(value),
              key == variant ? findsOneWidget : findsNothing,
            );
          }
        });
      }
    }

    test("the backend strings say Komeet's server analyses dish text "
        'itself, name no model provider, and say nothing stored identifies '
        'the user', () {
      // Arrange: Settings' consent text, in both languages.
      final en = <String>[_en.settingsConsentBody];
      final he = <String>[_he.settingsConsentBody];

      // Assert
      for (final body in en) {
        expect(body, contains("sent to Komeet's server"));
        expect(body, contains('which analyses them itself.'));
        expect(body, isNot(contains('Google')));
        expect(body, contains('The server may also keep dish text'));
        expect(body, contains('with nothing that identifies you'));
        // Understandable without knowing the classifier's name.
        expect(body, isNot(contains('Keton')));
      }
      for (final body in he) {
        expect(body, contains('נשלחים לשרת של Komeet'));
        expect(body, contains('שמנתח אותם בעצמו.'));
        expect(body, isNot(contains('Google')));
        expect(body, contains('השרת עשוי גם לשמור את טקסט המנות'));
        expect(body, contains('בלי שום פרט שמזהה אתכם'));
      }
    });

    test('Settings, Scan and the terms say the same of a shared menu: only '
        'when its restaurant is named and sharing is left on (#787)', () {
      for (final body in [
        _en.settingsConsentBody,
        _en.scanScreenDisclosure,
        _en.scanPasteDisclosure,
      ]) {
        expect(body, contains('shared with others only'));
        expect(body, contains('leave sharing on'));
        // What they said before: every pasted or scanned menu was stored.
        expect(body, isNot(contains('stored on')));
      }
      for (final body in [
        _he.settingsConsentBody,
        _he.scanScreenDisclosure,
        _he.scanPasteDisclosure,
      ]) {
        expect(body, contains('משותף עם אחרים רק אם'));
        expect(body, isNot(contains('נשמרים')));
      }
      // The install id goes out with a confirmation alone (D74), and no claim
      // that nothing is collected while the server may keep dish text.
      expect(
        _en.settingsConsentBody,
        contains('used only to count each device once'),
      );
      expect(
        _he.settingsConsentBody,
        contains('רק כדי לספור כל מכשיר פעם אחת'),
      );
      expect(_he.settingsConsentBody, isNot(contains('אין איסוף נתונים')));
    });

    test('the no-backend strings say no dish text leaves the device', () {
      expect(
        _en.settingsConsentBodyOnDevice,
        contains('no dish text leaves it'),
      );
      expect(
        _he.settingsConsentBodyOnDevice,
        contains('ושום טקסט של מנה לא יוצא ממנו'),
      );
      for (final l10n in <AppLocalizations>[_en, _he]) {
        expect(l10n.settingsConsentBodyOnDevice, isNot(contains('Google')));
      }
    });
  });

  group('About section (issue #258)', () {
    testWidgets('shows the version and build after the first frame', (
      tester,
    ) async {
      // Arrange
      final appInfo = FakeAppInfo();
      await _pump(tester, _controllerFor(), appInfo: appInfo);

      // Act
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(aboutVersionKey));

      // Assert
      expect(appInfo.loadCalls, 1);
      expect(find.text(_en.settingsAboutSection), findsOneWidget);
      expect(
        find.text(_en.settingsAboutVersionValue('1.2.3', '45')),
        findsOneWidget,
      );
    });

    testWidgets('does not read the version while building', (tester) async {
      // Arrange
      final appInfo = FakeAppInfo();

      // Act: one frame only, no post-frame work awaited.
      await _pump(tester, _controllerFor(), appInfo: appInfo);

      // Assert: the load is scheduled after the first frame, then runs.
      await tester.pumpAndSettle();
      expect(appInfo.loadCalls, 1);
    });

    testWidgets('shows no version text when the platform cannot say', (
      tester,
    ) async {
      // Arrange
      final appInfo = FakeAppInfo(answer: null);
      await _pump(tester, _controllerFor(), appInfo: appInfo);

      // Act
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(aboutVersionKey));

      // Assert
      expect(find.text(_en.settingsAboutVersion), findsOneWidget);
      expect(find.textContaining('build'), findsNothing);
    });

    testWidgets('licences row opens the Komeet licences page, not '
        'the stock Flutter one (issue #611)', (tester) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, _controllerFor(), pushedRoutes: pushed);
      await tester.pumpAndSettle();
      pushed.clear();

      // Act
      await tester.ensureVisible(find.byKey(aboutLicencesKey));
      await tester.tap(find.byKey(aboutLicencesKey));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, [licencesRoutePath]);
      expect(find.byType(LicensePage), findsNothing);
    });

    for (final (name, key, path) in [
      ('privacy', aboutPrivacyKey, privacyRoutePath),
      ('contact', aboutContactKey, contactRoutePath),
    ]) {
      testWidgets('the $name row opens its page (D102)', (tester) async {
        // Arrange
        final pushed = <String>[];
        await _pump(tester, _controllerFor(), pushedRoutes: pushed);
        await tester.pumpAndSettle();
        pushed.clear();
        await tester.ensureVisible(find.byKey(key));
        expect(
          find.descendant(
            of: find.byKey(key),
            matching: find.byIcon(Icons.chevron_right),
          ),
          findsOneWidget,
        );

        // Act
        await tester.tap(find.byKey(key));
        await tester.pumpAndSettle();

        // Assert
        expect(pushed, [path]);
      });
    }

    for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
      testWidgets('the consent disclosure is announced as a button that says '
          'whether it is open, without the checkbox (issue #802), '
          '${platform.name}', (tester) async {
        // Arrange
        debugDefaultTargetPlatformOverride = platform;
        final handle = tester.ensureSemantics();
        await _pump(tester, _controllerFor(), backendConfigured: true);
        await tester.pumpAndSettle();
        final title = find.text(_en.settingsConsentTitle);

        /// Whether the header's node is exactly the header, [open] or not.
        void expectHeader({required bool open}) {
          final node = tester.getSemantics(title);
          expect(node.label, _en.settingsConsentTitle);
          expect(
            node,
            isSemantics(
              isButton: true,
              isFocusable: true,
              hasTapAction: true,
              hasExpandedState: true,
              isExpanded: open,
            ),
          );
          expect(node.childrenCount, 0);
        }

        // Assert: closed.
        expectHeader(open: false);

        // Act: a screen reader's own tap.
        tester.semantics.tap(find.semantics.byLabel(_en.settingsConsentTitle));
        await tester.pumpAndSettle();

        // Assert: open, with the text beside it as a node of its own.
        expectHeader(open: true);
        expect(
          tester.getSemantics(find.text(_en.settingsConsentBody)).label,
          _en.settingsConsentBody,
        );
        handle.dispose();
        debugDefaultTargetPlatformOverride = null;
      });
    }

    for (final provider in [null, 'Example AI']) {
      testWidgets('the consent text names who else reads the dishes: '
          '$provider (issue #812)', (tester) async {
        // Arrange
        await _pump(
          tester,
          _controllerFor(),
          backendConfigured: true,
          factsProvider: provider,
        );
        await tester.pumpAndSettle();

        // Act
        await _expandConsentDisclosure(tester);

        // Assert
        expect(find.text(_en.settingsConsentBody), findsOneWidget);
        expect(
          find.text(_en.factsProviderNote('Example AI')),
          provider == null ? findsNothing : findsOneWidget,
        );
      });
    }

    group('the switch for photographs (D107)', () {
      const company = 'Example AI';

      Future<void> pump(
        WidgetTester tester,
        FakeSettingsStore store, {
        String? provider = company,
      }) async {
        await _pump(
          tester,
          _controllerFor(settingsStore: store),
          backendConfigured: true,
          photosProvider: provider,
        );
        await tester.pumpAndSettle();
      }

      SwitchListTile shown(WidgetTester tester) =>
          tester.widget<SwitchListTile>(find.byKey(photosSwitchKey));

      testWidgets('is off until a yes, names the company, and changes the '
          'answer both ways', (tester) async {
        final store = FakeSettingsStore(initial: const AppSettings());
        await pump(tester, store);
        expect(shown(tester).value, isFalse);
        expect(find.text(_en.settingsPhotosMayLeave(company)), findsOneWidget);
        expect(find.text(_en.settingsPhotosNote(company)), findsOneWidget);

        for (final allowed in [true, false]) {
          await tester.ensureVisible(find.byKey(photosSwitchKey));
          await tester.tap(find.byKey(photosSwitchKey));
          await tester.pumpAndSettle();
          expect(shown(tester).value, allowed);
          expect((await store.read()).photosAnswerFor(company), allowed);
        }
      });

      testWidgets('is off and cannot be turned while analysis is off', (
        tester,
      ) async {
        await pump(
          tester,
          FakeSettingsStore(
            initial: const AppSettings(
              estimationConsentGiven: false,
              photosAskedAbout: company,
              photosMayLeave: true,
            ),
          ),
        );
        expect(shown(tester).value, isFalse);
        expect(shown(tester).onChanged, isNull);
      });

      testWidgets('is not there in a build that names no company', (
        tester,
      ) async {
        await pump(tester, FakeSettingsStore(), provider: null);
        expect(find.byKey(photosSwitchKey), findsNothing);
      });
    });

    for (final backend in [false, true]) {
      testWidgets('the expanded consent text holds no position sentence, '
          '${backend ? 'with' : 'without'} a backend: where a position goes '
          'is on the terms page (issue #604)', (tester) async {
        // Arrange
        await _pump(tester, _controllerFor(), backendConfigured: backend);
        await tester.pumpAndSettle();

        // Act
        await _expandConsentDisclosure(tester);

        // Assert: the title and the body alone.
        final texts = tester
            .widgetList<Text>(
              find.descendant(
                of: find.byKey(consentDisclosureKey),
                matching: find.byType(Text),
              ),
            )
            .map((text) => text.data)
            .toList();
        expect(texts, [
          _en.settingsConsentTitle,
          if (backend)
            _en.settingsConsentBody
          else
            _en.settingsConsentBodyOnDevice,
        ]);
      });
    }

    test('no consent body names the position (issue #604)', () {
      for (final l10n in <AppLocalizations>[_en, _he]) {
        for (final body in <String>[
          l10n.settingsConsentBody,
          l10n.settingsConsentBodyOnDevice,
        ]) {
          expect(body, isNot(contains('Wolt')));
        }
      }
    });

    testWidgets('the terms row opens the terms page (issue #604)', (
      tester,
    ) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, _controllerFor(), pushedRoutes: pushed);
      await tester.pumpAndSettle();
      final row = find.byKey(aboutTermsKey);
      await tester.ensureVisible(row);
      expect(
        find.descendant(of: row, matching: find.text(_en.termsTitle)),
        findsOneWidget,
      );

      // Act
      await tester.tap(row);
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, [termsRoutePath]);
    });

    testWidgets('the terms row is reached with Tab and opened with Enter '
        '(issue #604)', (tester) async {
      // Arrange
      final pushed = <String>[];
      await _pump(tester, _controllerFor(), pushedRoutes: pushed);
      await tester.pumpAndSettle();
      final rowFocus = Focus.of(
        tester.element(
          find.descendant(
            of: find.byKey(aboutTermsKey),
            matching: find.text(_en.termsTitle),
          ),
        ),
      );

      // Act: Tab through the screen until the row has the focus.
      for (var i = 0; i < 40 && !rowFocus.hasPrimaryFocus; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(rowFocus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, [termsRoutePath]);
    });

    testWidgets('the terms row sits between the licences and the privacy '
        'rows (issue #604)', (tester) async {
      // Arrange / Act
      await _pump(tester, _controllerFor());
      await tester.pumpAndSettle();

      // Assert
      final licences = _top(tester, find.byKey(aboutLicencesKey));
      final terms = _top(tester, find.byKey(aboutTermsKey));
      final privacy = _top(tester, find.byKey(aboutPrivacyKey));
      expect(terms, greaterThan(licences));
      expect(privacy, greaterThan(terms));
    });

    testWidgets('report row opens the issue tracker', (tester) async {
      // Arrange
      final opener = FakeExternalLinkOpener();
      await _pump(tester, _controllerFor(), externalLinkOpener: opener);
      await tester.pumpAndSettle();

      // Act
      await tester.ensureVisible(find.byKey(aboutReportKey));
      await tester.tap(find.byKey(aboutReportKey));
      await tester.pumpAndSettle();

      // Assert
      expect(opener.openCalls, [reportProblemUri]);
      expect(find.text(_en.settingsAboutLinkFailed), findsNothing);
    });

    testWidgets('report row says so when the link cannot open', (tester) async {
      // Arrange
      final opener = FakeExternalLinkOpener()..answer = false;
      await _pump(tester, _controllerFor(), externalLinkOpener: opener);
      await tester.pumpAndSettle();

      // Act
      await tester.ensureVisible(find.byKey(aboutReportKey));
      await tester.tap(find.byKey(aboutReportKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.settingsAboutLinkFailed), findsOneWidget);
    });

    testWidgets('renders the About group in Hebrew', (tester) async {
      // Arrange
      await _pump(tester, _controllerFor(), locale: const Locale('he'));

      // Act
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(aboutReportKey));

      // Assert
      expect(find.text(_he.settingsAboutSection), findsOneWidget);
      expect(find.text(_he.settingsAboutReport), findsOneWidget);
      expect(
        find.text(_he.settingsAboutVersionValue('1.2.3', '45')),
        findsOneWidget,
      );
    });
  });

  group('Premium group (issue #664)', () {
    /// A controller over [entitlement], disposed when the test ends.
    PremiumController premiumOver(FakeEntitlement entitlement) {
      final premium = PremiumController(entitlement);
      addTearDown(premium.dispose);
      return premium;
    }

    testWidgets('a build that sells nothing shows no Premium row', (
      tester,
    ) async {
      // Arrange
      await _pump(
        tester,
        _controllerFor(),
        premium: premiumOver(FakeEntitlement(sellsPremium: false)),
      );

      // Act
      await tester.pumpAndSettle();

      // Assert
      expect(find.byKey(settingsPremiumKey), findsNothing);
      expect(find.text(_en.premiumTitle), findsNothing);
    });

    testWidgets('a build that sells it has one row, in its own group, that '
        'opens the paywall', (tester) async {
      // Arrange
      final pushed = <String>[];
      await _pump(
        tester,
        _controllerFor(),
        premium: premiumOver(FakeEntitlement()),
        pushedRoutes: pushed,
      );
      await tester.pumpAndSettle();

      // Act
      await tester.ensureVisible(find.byKey(settingsPremiumKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.premiumSectionTitle), findsOneWidget);
      expect(find.text(_en.premiumSettingsHint), findsOneWidget);

      // Act
      await tester.tap(find.byKey(settingsPremiumKey));
      await tester.pumpAndSettle();

      // Assert
      expect(pushed, <String>['/premium']);
    });

    testWidgets('says when Premium is on', (tester) async {
      // Arrange
      final entitlement = FakeEntitlement()..isPremium = true;
      await _pump(tester, _controllerFor(), premium: premiumOver(entitlement));

      // Act
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(settingsPremiumKey));

      // Assert
      expect(find.text(_en.premiumSettingsActive), findsOneWidget);
      expect(find.text(_en.premiumSettingsHint), findsNothing);
    });

    testWidgets('with Premium on, says when the trial ends and opens the '
        "store's page to manage or cancel it (D53)", (tester) async {
      // Arrange
      final ends = DateTime(2027, 4, 2, 10);
      final entitlement = FakeEntitlement()
        ..isPremium = true
        ..subscription = PremiumSubscription(
          plan: PremiumPlan.yearly,
          renewsAt: ends,
          inTrial: true,
        );
      final opener = FakeExternalLinkOpener();
      await _pump(
        tester,
        _controllerFor(),
        premium: premiumOver(entitlement),
        externalLinkOpener: opener,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(settingsManageSubscriptionKey));
      await tester.pumpAndSettle();

      // Assert
      expect(
        find.text(_en.premiumSettingsTrialEnds(premiumDate(_en, ends))),
        findsOneWidget,
      );

      // Act
      await tester.tap(find.byKey(settingsManageSubscriptionKey));
      await tester.pumpAndSettle();

      // Assert
      expect(opener.openCalls.single.host, 'play.google.com');
    });

    testWidgets('a renewing subscription says when it renews; the free plan '
        'has no manage row', (tester) async {
      final renews = DateTime(2027, 9, 1, 10);
      final entitlement = FakeEntitlement()
        ..isPremium = true
        ..subscription = PremiumSubscription(
          plan: PremiumPlan.yearly,
          renewsAt: renews,
          inTrial: false,
        );
      await _pump(tester, _controllerFor(), premium: premiumOver(entitlement));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(settingsPremiumKey));

      expect(
        find.text(_en.premiumSettingsRenews(premiumDate(_en, renews))),
        findsOneWidget,
      );

      entitlement.isPremium = false;
      await tester.pumpAndSettle();

      expect(find.byKey(settingsManageSubscriptionKey), findsNothing);
    });
  });
}
