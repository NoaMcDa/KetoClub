import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide MenuController;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/paywall_history_store.dart';
import 'package:ketoclub/state/menu_controller.dart';
import 'package:ketoclub/state/place_memory_controller.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/utils/paywall_milestones.dart';
import 'package:ketoclub/widgets/premium_gate.dart';
import 'package:ketoclub/widgets/premium_prompts.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_entitlement.dart';
import '../fakes/fake_external_link_opener.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_my_places_store.dart';
import '../fakes/fake_notes_store.dart';
import '../fakes/fake_settings_store.dart';

final AppLocalizations _en = AppLocalizationsEn();

const VenueRef _ref = VenueRef(source: MenuSource.wolt, platformId: 'grill');

/// The app's controller over [entitlement], keeping [history], on [clock].
PremiumController _premium(
  WidgetTester tester,
  FakeEntitlement entitlement,
  MemoryPaywallHistoryStore history,
  FakeClock clock,
) {
  final controller = PremiumController(
    entitlement,
    history: history,
    clock: clock,
  );
  addTearDown(controller.dispose);
  return controller;
}

/// Pumps [child] in an app whose routes record what was pushed and with
/// which arguments, under [premium] when given.
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  PremiumController? premium,
  List<Object?>? pushed,
}) {
  final app = MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    onGenerateRoute: (settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) {
        if (settings.name == '/') return Scaffold(body: child);
        pushed?.add(settings.arguments);
        return Text('pushed:${settings.name}');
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

/// Lets the controllers' reads and writes finish, frame by frame.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late FakeClock clock;
  late MemoryPaywallHistoryStore history;
  late FakeExternalLinkOpener opener;

  setUp(() {
    clock = FakeClock(DateTime(2027, 3, 1, 12));
    history = MemoryPaywallHistoryStore();
    opener = FakeExternalLinkOpener();
  });

  group('PremiumPromptHost (D53, 2026-12-17)', () {
    testWidgets('with no controller it only shows its child', (tester) async {
      await _pump(
        tester,
        PremiumPromptHost(linkOpener: opener, child: const Text('map')),
      );
      await tester.pumpAndSettle();

      expect(find.text('map'), findsOneWidget);
    });

    testWidgets('a waiting milestone opens the paywall once, for it', (
      tester,
    ) async {
      // Arrange
      history.history = PaywallPolicy.reach(
        PaywallHistory.empty,
        PaywallMilestone.offlineMenuFailure,
      );
      final premium = _premium(tester, FakeEntitlement(), history, clock);
      final pushed = <Object?>[];

      // Act
      await _pump(
        tester,
        PremiumPromptHost(linkOpener: opener, child: const Text('map')),
        premium: premium,
        pushed: pushed,
      );
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('pushed:$premiumRoutePath'), findsOneWidget);
      expect(pushed, [PaywallMilestone.offlineMenuFailure]);
      expect(history.history.shown, {PaywallMilestone.offlineMenuFailure});
    });

    testWidgets('a build that sells nothing opens nothing', (tester) async {
      history.history = PaywallPolicy.reach(
        PaywallHistory.empty,
        PaywallMilestone.offlineMenuFailure,
      );
      final premium = _premium(
        tester,
        FakeEntitlement(sellsPremium: false),
        history,
        clock,
      );

      await _pump(
        tester,
        PremiumPromptHost(linkOpener: opener, child: const Text('map')),
        premium: premium,
      );
      await tester.pumpAndSettle();

      expect(find.text('map'), findsOneWidget);
      expect(find.textContaining('pushed:'), findsNothing);
    });

    testWidgets('a trial ending is a reminder, with the store page a tap '
        'away', (tester) async {
      // Arrange
      final entitlement = FakeEntitlement()
        ..refreshResult = const PremiumActive()
        ..subscription = PremiumSubscription(
          plan: PremiumPlan.yearly,
          renewsAt: clock.now().add(const Duration(days: 1)),
          inTrial: true,
        );
      final premium = _premium(tester, entitlement, history, clock);

      // Act
      await _pump(
        tester,
        PremiumPromptHost(linkOpener: opener, child: const Text('map')),
        premium: premium,
      );
      await tester.pumpAndSettle();

      // Assert: the date and the price it will charge.
      final date = premiumDate(_en, clock.now().add(const Duration(days: 1)));
      expect(find.text(_en.premiumReminderTrialTitle(date)), findsOneWidget);
      expect(find.textContaining('49.90'), findsOneWidget);

      // Act: manage the subscription.
      await tester.tap(find.byKey(premiumReminderManageKey));
      await tester.pumpAndSettle();

      // Assert: the store's own page (the test platform is Android).
      expect(opener.openCalls.single.host, 'play.google.com');
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('a yearly renewal reminder closes with "Got it"', (
      tester,
    ) async {
      final entitlement = FakeEntitlement()
        ..refreshResult = const PremiumActive()
        ..subscription = PremiumSubscription(
          plan: PremiumPlan.yearly,
          renewsAt: clock.now().add(const Duration(days: 40)),
          inTrial: false,
        );
      final premium = _premium(tester, entitlement, history, clock);

      await _pump(
        tester,
        PremiumPromptHost(linkOpener: opener, child: const Text('map')),
        premium: premium,
      );
      await tester.pumpAndSettle();
      final date = premiumDate(_en, clock.now().add(const Duration(days: 40)));
      expect(find.text(_en.premiumReminderRenewalTitle(date)), findsOneWidget);

      await tester.tap(find.byKey(premiumReminderDismissKey));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(opener.openCalls, isEmpty);
    });

    testWidgets('says so when the store page cannot open', (tester) async {
      // Arrange
      opener.answer = false;
      final premium = _premium(
        tester,
        FakeEntitlement()
          ..refreshResult = const PremiumActive()
          ..subscription = PremiumSubscription(
            plan: PremiumPlan.yearly,
            renewsAt: clock.now().add(const Duration(days: 1)),
            inTrial: true,
          ),
        history,
        clock,
      );
      await _pump(
        tester,
        PremiumPromptHost(linkOpener: opener, child: const Text('map')),
        premium: premium,
      );
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.byKey(premiumReminderManageKey));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.premiumManageFailed), findsOneWidget);
    });
  });

  group('PremiumQuietDay', () {
    testWidgets('records the day the Support page showed', (tester) async {
      final premium = _premium(tester, FakeEntitlement(), history, clock);

      await _pump(
        tester,
        const PremiumQuietDay(child: Text('support')),
        premium: premium,
      );
      await tester.pumpAndSettle();

      expect(find.text('support'), findsOneWidget);
      expect(history.history.tipDay, dayOf(clock.now()));
    });
  });

  group('PremiumMenuMilestones', () {
    late FakeMenuRepository repository;
    late FakeMyPlacesStore places;

    setUp(() {
      repository = FakeMenuRepository();
      places = FakeMyPlacesStore();
    });

    Future<(MenuController, PlaceMemoryController)> pumpMenu(
      WidgetTester tester,
      PremiumController premium,
    ) async {
      final menu = MenuController(
        repository,
        FakeMenuClassifier(),
        FakeSettingsStore(),
        FakeNotesStore(),
      );
      final memory = PlaceMemoryController(places, clock);
      addTearDown(menu.dispose);
      addTearDown(memory.dispose);
      await _pump(
        tester,
        MultiProvider(
          providers: [
            ChangeNotifierProvider<MenuController>.value(value: menu),
            ChangeNotifierProvider<PlaceMemoryController>.value(value: memory),
          ],
          child: PremiumMenuMilestones(
            key: UniqueKey(),
            myPlaces: places,
            child: const Text('menu'),
          ),
        ),
        premium: premium,
      );
      return (menu, memory);
    }

    testWidgets('an opened menu counts its day; an offline failure is a '
        'milestone', (tester) async {
      // Arrange
      final premium = _premium(tester, FakeEntitlement(), history, clock);
      repository.stub(
        _ref,
        MenuFetched(
          menu: Menu(
            venueRef: _ref,
            currency: 'ILS',
            fetchedAt: clock.now(),
            categories: const <MenuCategory>[],
          ),
        ),
      );
      const offlineRef = VenueRef(source: MenuSource.wolt, platformId: 'off');
      repository.stub(
        offlineRef,
        const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
      );

      // Act: one menu opens, a second fails offline.
      final (menu, _) = await pumpMenu(tester, premium);
      unawaited(menu.open(_ref));
      await _settle(tester);
      final days = history.history.menuDays;
      await tester.pumpWidget(const SizedBox());
      final (offline, _) = await pumpMenu(tester, premium);
      unawaited(offline.open(offlineRef));
      await _settle(tester);

      // Assert
      expect(days, {dayOf(clock.now())});
      expect(history.history.reached, {PaywallMilestone.offlineMenuFailure});
    });

    testWidgets('the fifth liked restaurant is a milestone', (tester) async {
      // Arrange: four liked already.
      for (var i = 0; i < 4; i++) {
        places.seed(
          PlaceMemory(
            ref: VenueRef(source: MenuSource.wolt, platformId: 'p$i'),
            likedAt: clock.now(),
          ),
        );
      }
      final premium = _premium(tester, FakeEntitlement(), history, clock);
      final (_, memory) = await pumpMenu(tester, premium);
      unawaited(memory.load(_ref));
      await _settle(tester);

      // Act
      unawaited(memory.toggleLiked(name: 'Grill'));
      await _settle(tester);
      await tester.pumpAndSettle();

      // Assert
      expect(history.history.reached, {PaywallMilestone.fifthSavedPlace});
    });

    testWidgets('the fourth liked restaurant is not', (tester) async {
      places.seed(
        PlaceMemory(
          ref: const VenueRef(source: MenuSource.wolt, platformId: 'p0'),
          likedAt: clock.now(),
        ),
      );
      final premium = _premium(tester, FakeEntitlement(), history, clock);
      final (_, memory) = await pumpMenu(tester, premium);
      unawaited(memory.load(_ref));
      await _settle(tester);

      unawaited(memory.toggleLiked(name: 'Grill'));
      await _settle(tester);

      expect(history.history.reached, isEmpty);
    });
  });
}
