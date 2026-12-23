// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/models/menu_fit.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/saved_screen.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/state/my_places_controller.dart';
import 'package:ketoclub/state/saved_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:provider/provider.dart';

import '../fakes/chosen_preferences.dart';
import '../fakes/fake_clock.dart';
import '../fakes/fake_menu_facts_service.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_my_places_store.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: 'https://inventa.example.invalid',
);

final DateTime _now = DateTime.now().toUtc();

final Menu _menu = Menu(
  venueRef: _ref,
  venueName: 'Inventa',
  currency: 'ILS',
  fetchedAt: _now,
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: 'fish',
          name: 'דג בגריל',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
        Dish(
          id: 'salad',
          name: 'סלט עם פטה',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// The fish suits a dairy-free choice; the salad does without its cheese.
final MenuFactsRead _read = MenuFactsRead(
  menuFacts({
    'fish': dishFacts(groups: {FactGroup.fishSeafood: FactRole.core}),
    'salad': dishFacts(groups: {FactGroup.dairy: FactRole.removable}),
  }),
);

/// The Recent list of a menu opened under keto, with a keto score of 9.1
/// in its visit.
Future<
  ({
    SavedController controller,
    DietPreferencesController preferences,
    FakeMenuFactsService facts,
    FakeVisitHistoryStore history,
  })
>
_rig({
  Set<DietProfile> profiles = const <DietProfile>{DietProfile.dairyFree},
  MenuFactsResult? answer,
  bool cached = true,
}) async {
  final repository = FakeMenuRepository();
  if (cached) repository.seedCache(CachedMenu(menu: _menu));
  final history = FakeVisitHistoryStore(FakeClock(_now))
    ..seed(
      VisitEntry(
        ref: _ref,
        name: 'Inventa',
        firstOpenedAt: _now,
        lastOpenedAt: _now,
        openCount: 1,
        dishCount: 2,
        score: 9.1,
        greenCount: 2,
        yellowCount: 0,
        redCount: 0,
      ),
    );
  final facts = FakeMenuFactsService(answer ?? _read);
  final preferences = await chosenPreferences(profiles);
  final controller = SavedController(
    repository,
    history,
    FakeSettingsStore(),
    facts,
    preferences,
  );
  return (
    controller: controller,
    preferences: preferences,
    facts: facts,
    history: history,
  );
}

Future<void> _pump(
  WidgetTester tester,
  SavedController controller,
  DietPreferencesController preferences, {
  MyPlacesController? places,
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SavedController>.value(value: controller),
        ChangeNotifierProvider<DietPreferencesController>.value(
          value: preferences,
        ),
        if (places != null)
          ChangeNotifierProvider<MyPlacesController>.value(value: places),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const SavedScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Recent by the chosen preferences (D64)', () {
    test('counts a menu from the facts the device keeps, asking for none '
        'with consent', () async {
      final rig = await _rig();

      await rig.controller.load();

      expect(
        rig.controller.entries.single.fit,
        const FitCounts(suitable: 1, withChange: 1, notSuitable: 0),
      );
      expect(rig.facts.calls.single.consentGiven, isFalse);
    });

    test('follows a changed choice when the list is read again', () async {
      final rig = await _rig();
      await rig.controller.load();

      await rig.preferences.save({DietProfile.vegan});
      await rig.controller.load(showLoading: false);

      expect(
        rig.controller.entries.single.fit,
        const FitCounts(suitable: 0, withChange: 1, notSuitable: 1),
      );
    });

    test('keto alone asks for no facts at all', () async {
      final rig = await _rig(profiles: {DietProfile.keto});

      await rig.controller.load();

      expect(rig.controller.entries.single.fit, isNull);
      expect(rig.facts.calls, isEmpty);
    });

    test('a kept and a renamed row keep their counts', () async {
      final rig = await _rig();
      await rig.controller.load();

      await rig.controller.setPinned(_ref, pinned: true);
      await rig.controller.rename(_ref, name: 'New name', city: null);

      expect(rig.controller.entries.single.fit?.suitable, 1);
    });

    test('keto alone keeps the score of its visit while facts do not '
        'answer it', () async {
      final rig = await _rig(profiles: {DietProfile.keto});

      await rig.controller.load();

      expect(rig.controller.entries.single.score, 9.1);
      expect(rig.facts.calls, isEmpty);
    });

    test('keto alone is counted from the kept facts where they answer it, '
        'and from the visit where none are kept (D82)', () async {
      final rig = await _rig(profiles: {DietProfile.keto});
      rig.facts
        ..answersKeto = true
        ..result = MenuFactsRead(
          menuFacts({
            'fish': dishFacts(),
            'salad': dishFacts(carbFacts: {CarbFact.carbBody}),
          }),
        );

      await rig.controller.load();

      final entry = rig.controller.entries.single;
      expect(entry.score, 5);
      expect(entry.greenCount, 1);
      expect(entry.yellowCount, 0);
      expect(entry.redCount, 1);
      expect(entry.engine, isNull);
      expect(entry.fit, isNull);

      rig.facts.result = const MenuFactsFailed(
        MenuFactsFailureReason.consentWithheld,
      );
      await rig.controller.load();
      expect(rig.controller.entries.single.score, 9.1);
    });

    testWidgets("a liked place's card shows the score its Recent row shows "
        '(D82)', (tester) async {
      final rig = await _rig(profiles: {DietProfile.keto});
      rig.facts
        ..answersKeto = true
        ..result = MenuFactsRead(
          menuFacts({
            'fish': dishFacts(),
            'salad': dishFacts(carbFacts: {CarbFact.carbBody}),
          }),
        );
      final places = FakeMyPlacesStore()
        ..seed(const PlaceMemory(ref: _ref).withLiked(_now, name: 'Inventa'));

      await _pump(
        tester,
        rig.controller,
        rig.preferences,
        places: MyPlacesController(places, rig.history),
      );

      final badge = tester.widget<KetoScoreBadge>(find.byType(KetoScoreBadge));
      expect(find.text(_en.savedPlaceholderBody), findsNothing);
      expect(badge.score, 5);
    });

    testWidgets('a row shows what fits, and no keto number', (tester) async {
      final rig = await _rig();

      await _pump(tester, rig.controller, rig.preferences);

      expect(
        find.bySemanticsLabel(
          RegExp(RegExp.escape(_en.dietFitSemanticLabel(50))),
        ),
        findsWidgets,
      );
      expect(find.textContaining(_en.dietVerdictSuitable), findsOneWidget);
      expect(find.textContaining(_en.dietVerdictWithChange), findsOneWidget);
      expect(find.byType(KetoScoreBadge), findsNothing);
      expect(find.textContaining(_en.tileGreenLabel), findsNothing);
    });

    for (final (why, cached, answer) in <(String, bool, MenuFactsResult)>[
      (
        'no facts are kept',
        true,
        const MenuFactsFailed(MenuFactsFailureReason.consentWithheld),
      ),
      ('the menu is not on the device', false, _read),
    ]) {
      testWidgets('when $why the row says it was not checked', (tester) async {
        final rig = await _rig(cached: cached, answer: answer);

        await _pump(tester, rig.controller, rig.preferences);

        expect(find.text(_en.savedNotCheckedForYou), findsOneWidget);
        expect(find.byType(KetoScoreBadge), findsNothing);
      });
    }

    testWidgets('keto alone leaves the row as it was', (tester) async {
      final rig = await _rig(profiles: {DietProfile.keto});

      await _pump(tester, rig.controller, rig.preferences);

      expect(find.byType(KetoScoreBadge), findsOneWidget);
      expect(find.text(_en.savedNotCheckedForYou), findsNothing);
    });
  });
}
