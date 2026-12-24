// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/screens/menu_screen.dart';
import 'package:ketoclub/services/classifier/scan_improvement_client.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/scan_improvement_watcher.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/diet_menu_copy.dart';
import 'package:ketoclub/widgets/diet_menu_widgets.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/pass_code_sheet.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';
import 'package:ketoclub/widgets/status_badge.dart';
import 'package:ketoclub/widgets/verdict_counter_tiles.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_account_client.dart';
import '../fakes/fake_account_hint_store.dart';
import '../fakes/fake_auth_service.dart';
import '../fakes/fake_clock.dart';
import '../fakes/fake_connectivity.dart';
import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_facts_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_menu_sharer.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_screen_brightness.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

final AppLocalizations _en = AppLocalizationsEn();
final AppLocalizations _he = AppLocalizationsHe();

const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: 'https://inventa.example.invalid',
);

final DateTime _now = DateTime.utc(2026, 12, 22);

/// Four invented dishes: one that suits a dairy-free choice, one with a
/// topping to leave out, one to ask about and one built on cheese.
final Menu _menu = Menu(
  venueRef: _ref,
  venueName: 'אינוונטה',
  currency: 'ILS',
  fetchedAt: _now,
  categories: <MenuCategory>[
    MenuCategory(
      id: 'c',
      name: 'עיקריות',
      dishes: <Dish>[
        for (final (id, name, description) in [
          ('ok', 'סלמון בגריל', 'עם שעועית ירוקה ולימון'),
          ('top', 'סלט קיסר', 'חסה, עוף ופרמזן'),
          ('ask', 'סטייק אנטריקוט', 'עם ירקות שורש'),
          ('no', 'לזניה', 'בשר, בשמל ומוצרלה'),
        ])
          Dish(
            id: id,
            name: name,
            description: description,
            price: 72,
            options: const <DishOption>[],
          ),
      ],
    ),
  ],
);

final MenuFacts _facts = menuFacts({
  'ok': dishFacts(groups: {FactGroup.fishSeafood: FactRole.core}),
  'top': dishFacts(
    groups: {
      FactGroup.meat: FactRole.core,
      FactGroup.dairy: FactRole.removable,
    },
    evidence: {FactGroup.dairy: 'פרמזן'},
  ),
  'ask': dishFacts(
    groups: {FactGroup.meat: FactRole.core, FactGroup.dairy: FactRole.possible},
  ),
  'no': dishFacts(
    groups: {FactGroup.meat: FactRole.core, FactGroup.dairy: FactRole.core},
    evidence: {FactGroup.dairy: 'בשמל, מוצרלה'},
  ),
});

final class _Rig {
  new({this.profiles = const <DietProfile>{DietProfile.dairyFree}});

  final Set<DietProfile> profiles;
  final FakeSettingsStore settings = FakeSettingsStore(
    initial: const AppSettings(),
  );
  final FakeMenuFactsService facts = FakeMenuFactsService(
    MenuFactsRead(_facts),
  );
  final FakeAuthService auth = FakeAuthService();
  final FakeAccountClient account = FakeAccountClient();
  final List<String?> pushed = <String?>[];

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    ThemeData? theme,
    double textScale = 1,
    Size size = const Size(390, 2600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final history = FakeVisitHistoryStore(FakeClock(_now));
    final repository = FakeMenuRepository()
      ..stub(_ref, MenuFetched(menu: _menu));
    final preferences = DietPreferencesController(
      settings,
      history,
      enabled: true,
    );
    await preferences.save(profiles);
    final registry = ScannedPagesRegistry();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        onGenerateRoute: (route) {
          pushed.add(route.name);
          return MaterialPageRoute<void>(builder: (_) => const SizedBox());
        },
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: MultiProvider(
          providers: [
            ChangeNotifierProvider<DietPreferencesController>.value(
              value: preferences,
            ),
            ChangeNotifierProvider<AccountController>(
              create: (_) => AccountController(
                auth: auth,
                client: account,
                hints: FakeAccountHintStore(),
              ),
            ),
            ChangeNotifierProvider<MenuController>(
              create: (_) => MenuController(
                repository,
                FakeMenuClassifier(),
                settings,
                FakeNotesStore(),
                history,
                const NoMenuStoreClient(),
                facts,
                preferences,
              ),
            ),
            ChangeNotifierProvider<ScanImprovementWatcher>(
              create: (_) => ScanImprovementWatcher(
                client: const NoScanImprovementClient(),
                clock: FakeClock(_now),
                settingsStore: settings,
                scannedPages: registry,
              ),
            ),
          ],
          child: MenuScreen(
            ref: _ref,
            screenBrightness: FakeScreenBrightness(),
            connectivity: FakeConnectivity(),
            externalLinkOpener: FakeExternalLinkOpener(),
            menuSharer: FakeMenuSharer(),
            scannedPages: registry,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

/// The badge that reads [label] on a dish card.
Finder _badge(String label) => find.descendant(
  of: find.byType(StatusBadge),
  matching: find.text(label.toUpperCase()),
);

void main() {
  group('MenuScreen judged by preferences (D64)', () {
    for (final l10n in [_en, _he]) {
      testWidgets('says what suits, what to change and why, in '
          '${l10n.localeName}', (tester) async {
        final rig = _Rig();

        await rig.pump(tester, locale: Locale(l10n.localeName));

        // One of four fits as it is, and the keto score is nowhere.
        expect(find.byType(DietFitBadge), findsOneWidget);
        expect(find.text(l10n.dietFitPercent(25)), findsOneWidget);
        expect(find.byType(KetoScoreBadge), findsNothing);
        expect(find.text(l10n.dietProfileDairyFree), findsOneWidget);
        expect(_badge(l10n.dietVerdictSuitable), findsOneWidget);
        expect(_badge(l10n.dietVerdictWithChange), findsOneWidget);
        expect(_badge(l10n.dietVerdictAskFirst), findsOneWidget);
        expect(_badge(l10n.dietVerdictNotSuitable), findsOneWidget);
        expect(
          find.text(l10n.dietReasonEvidence(l10n.dietGroupDairy, 'פרמזן')),
          findsOneWidget,
        );
        expect(
          find.text(l10n.dietReasonPossible(l10n.dietGroupDairy)),
          findsOneWidget,
        );
        expect(find.text(l10n.dietSayToWaiter.toUpperCase()), findsOneWidget);
        expect(find.text(l10n.dietAskWaiter.toUpperCase()), findsOneWidget);
        // The safety sentence, with the choice's name.
        expect(find.byKey(const ValueKey('menuDietSafety')), findsOneWidget);
        expect(
          find.text(dietSafetyText(l10n, {DietProfile.dairyFree})!),
          findsOneWidget,
        );
      });
    }

    for (final l10n in [_en, _he]) {
      testWidgets('a sandwich points to a similar dish, and a filled pita '
          'asks for a plate, in ${l10n.localeName} (D80)', (tester) async {
        DishFacts inBread(FactRole role, DishBread bread) => dishFacts(
          groups: {
            FactGroup.gluten: role,
            FactGroup.grains: role,
            FactGroup.meat: FactRole.core,
          },
          carbFacts: {
            CarbFact.inBread,
            if (role == FactRole.removable) CarbFact.ketoCore,
          },
          carbLoad: role == FactRole.core ? CarbLoad.high : CarbLoad.trace,
          bread: bread,
        );
        final rig = _Rig(profiles: {DietProfile.glutenFree});
        rig.facts.result = MenuFactsRead(
          menuFacts({
            'ok': dishFacts(),
            'top': inBread(FactRole.core, DishBread.isTheDish),
            'ask': inBread(FactRole.removable, DishBread.askForPlate),
            // Refused for its flour, and its bread is not the dish.
            'no': dishFacts(groups: {FactGroup.gluten: FactRole.core}),
          }),
        );

        await rig.pump(tester, locale: Locale(l10n.localeName));

        expect(find.text(l10n.dietBreadIsTheDish), findsOneWidget);
        expect(_badge(l10n.dietVerdictNotSuitable), findsNWidgets(2));
        // The line is in the menu's language, whatever the app's is.
        expect(find.text('יש את זה בצלחת?'), findsOneWidget);
        expect(_badge(l10n.dietVerdictAskFirst), findsOneWidget);
      });
    }

    testWidgets('a choice nobody takes for a medical diet has no safety '
        'sentence', (tester) async {
      await _Rig(profiles: {DietProfile.vegetarian}).pump(tester);

      expect(find.byType(DietFitBadge), findsOneWidget);
      expect(find.byKey(const ValueKey('menuDietSafety')), findsNothing);
    });

    testWidgets('keto alone is the screen it always was', (tester) async {
      final rig = _Rig(profiles: {DietProfile.keto});

      await rig.pump(tester);

      expect(find.byType(KetoScoreBadge), findsWidgets);
      expect(find.byType(DietFitBadge), findsNothing);
      expect(find.byType(DietChosenRow), findsNothing);
      expect(find.byType(DietReasons), findsNothing);
      expect(rig.facts.calls, isEmpty);
    });

    testWidgets('keto alone from the facts keeps its score, and says why '
        'and what to ask as any preference does (D82)', (tester) async {
      final rig = _Rig(profiles: {DietProfile.keto});
      rig.facts
        ..answersKeto = true
        ..result = MenuFactsRead(
          menuFacts({
            for (final id in ['ok', 'top']) id: dishFacts(),
            'ask': dishFacts(
              carbFacts: {CarbFact.ketoCore, CarbFact.inBread},
              bread: DishBread.askForPlate,
            ),
            'no': dishFacts(
              groups: {
                FactGroup.gluten: FactRole.core,
                FactGroup.grains: FactRole.core,
              },
              carbFacts: {CarbFact.inBread},
              carbLoad: CarbLoad.high,
              bread: DishBread.isTheDish,
            ),
          }),
        );

      await rig.pump(tester);

      expect(
        tester.widget<KetoScoreBadge>(find.byType(KetoScoreBadge).first).score,
        6.3,
      );
      expect(find.byType(DietFitBadge), findsNothing);
      expect(find.byType(DietChosenRow), findsNothing);
      expect(_badge(_en.dietVerdictSuitable), findsNWidgets(2));
      expect(_badge(_en.dietVerdictAskFirst), findsOneWidget);
      expect(find.text('יש את זה בצלחת?'), findsOneWidget);
      expect(find.text(_en.dietBreadIsTheDish), findsOneWidget);
      // The tiles speak as the badges do.
      expect(
        tester
            .widget<VerdictCounterTiles>(find.byType(VerdictCounterTiles))
            .byPreferences,
        isTrue,
      );
    });

    testWidgets('without facts, the dishes are shown with no verdict and a '
        'plain reason, and Retry asks again', (tester) async {
      final rig = _Rig();
      rig.facts.result = const MenuFactsFailed(MenuFactsFailureReason.timeout);

      await rig.pump(tester);

      expect(
        find.text(menuFactsFailureMessage(_en, MenuFactsFailureReason.timeout)),
        findsOneWidget,
      );
      expect(find.text('לזניה'), findsOneWidget);
      expect(find.text(_en.dietFitLabel.toUpperCase()), findsNothing);
      expect(_badge(_en.dietVerdictNotSuitable), findsNothing);

      rig.facts.result = MenuFactsRead(_facts);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('menuFactsFailure')),
          matching: find.byType(TextButton),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('menuFactsFailure')), findsNothing);
      expect(_badge(_en.dietVerdictNotSuitable), findsOneWidget);
    });

    testWidgets('a new menu that needs an account offers to sign in, a spent '
        'taste offers a code, and each asks again (D105)', (tester) async {
      final rig = _Rig();
      rig.facts.result = const MenuFactsFailed(
        MenuFactsFailureReason.signInRequired,
      );
      await rig.pump(tester);
      expect(find.text(_en.dietFactsSignInRequired), findsOneWidget);
      expect(find.text('לזניה'), findsOneWidget);

      rig.facts.result = const MenuFactsFailed(
        MenuFactsFailureReason.tasteSpent,
      );
      await tester.tap(find.text(_en.accountSignInRow));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(signInGoogleKey));
      await tester.pumpAndSettle();
      expect(find.text(_en.dietFactsTasteSpent), findsOneWidget);
      expect(rig.facts.calls, hasLength(2));

      rig.facts.result = MenuFactsRead(_facts);
      await tester.tap(find.text(_en.passCodeAction));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(passCodeFieldKey), 'ABCD-EFGH-JKMN');
      await tester.tap(find.byKey(passCodeOpenKey));
      await tester.pumpAndSettle();

      expect(rig.account.codes, ['ABCD-EFGH-JKMN']);
      expect(rig.facts.calls, hasLength(3));
      expect(find.byKey(const ValueKey('menuFactsFailure')), findsNothing);
      expect(_badge(_en.dietVerdictNotSuitable), findsOneWidget);
    });

    testWidgets('a session the backend refuses is signed in again (D105)', (
      tester,
    ) async {
      final rig = _Rig();
      rig.facts.result = const MenuFactsFailed(
        MenuFactsFailureReason.signInRequired,
      );
      await rig.pump(tester);
      for (var time = 1; time <= 2; time++) {
        await tester.tap(find.text(_en.accountSignInRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(signInGoogleKey));
        await tester.pumpAndSettle();
        expect(rig.auth.signInCalls, hasLength(time));
      }
      expect(rig.auth.signOutCalls, 1);
    });

    testWidgets('a reason Retry cannot help offers none', (tester) async {
      for (final reason in [
        MenuFactsFailureReason.notConfigured,
        // The server will not try again before tomorrow.
        MenuFactsFailureReason.nothingRead,
      ]) {
        final rig = _Rig();
        rig.facts.result = MenuFactsFailed(reason);

        await rig.pump(tester);

        final notice = find.byKey(const ValueKey('menuFactsFailure'));
        expect(notice, findsOneWidget);
        expect(
          find.descendant(of: notice, matching: find.byType(TextButton)),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('Edit opens the preferences', (tester) async {
      final rig = _Rig();
      await rig.pump(tester);

      await tester.tap(find.text(_en.dietEditAction));
      await tester.pumpAndSettle();

      expect(rig.pushed, [dietPreferencesRoutePath]);
    });

    testWidgets('the waiter card carries the line and the safety sentence', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.pump(tester, size: const Size(390, 1600));
      final card = find.text(_en.dietShowWaiterCard).first;
      await tester.ensureVisible(card);

      await tester.tap(card);
      await tester.pumpAndSettle();

      expect(
        find.text(dietSafetyText(_en, {DietProfile.dairyFree})!),
        findsWidgets,
      );
    });

    for (final locale in const [Locale('en'), Locale('he')]) {
      testWidgets('fits a phone at twice the text size, dark, in '
          '${locale.languageCode}', (tester) async {
        await _Rig(
          profiles: {
            DietProfile.dairyFree,
            DietProfile.glutenFree,
            DietProfile.highProtein,
          },
        ).pump(
          tester,
          locale: locale,
          theme: AppTheme.dark(),
          textScale: 2,
          size: const Size(360, 5000),
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(DietFitBadge), findsOneWidget);
      });
    }
  });
}
