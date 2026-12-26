// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #656):
// confirm a dish and see the count. A person pastes a menu, names its
// restaurant and puts it on the map; the menu then shows how many diners
// shared what worked there. They say a dish worked, turn on "Share with
// other diners", and the dish and the restaurant show the new counts. A
// second share of the same dish counts nothing. The real
// `BackendDishConfirmationClient` talks to a scripted backend that counts
// as the real one does: one install, once.

import 'dart:convert';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/services/community/dish_confirmation_client.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/utils/text_normaliser.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/dish_feedback_sheet.dart';

import 'flow_support.dart';

final AppLocalizations _en = AppLocalizationsEn();

/// A pasted menu in Hebrew, a language an engine answers (D40), so it can
/// be shared.
const String _pasted =
    'סטייק בחמאת עשבים 42\n'
    'סלט ירוק עם טונה 38';

/// The place the restaurant search finds.
const RestaurantPlace _vitrina = RestaurantPlace(
  id: 'osm:node/42',
  name: 'Vitrina',
  address: 'Herzl 10, Tel Aviv',
  city: 'Tel Aviv',
  latitude: 32.0625,
  longitude: 34.7698,
);

/// The backend the client is pointed at; never reached, [_Backend] answers.
final Uri _backend = Uri.parse('http://backend.flow.test');

/// Komeet's confirmation routes, counted in memory as the backend does:
/// a dish once per install, a restaurant's diners once per install.
final class _Backend {
  /// Starts with [earlierDiners] diners who shared at Vitrina before.
  new({required this.earlierDiners});

  /// The diners who shared at Vitrina before this flow.
  final int earlierDiners;

  /// Every request the app sent, in order.
  final List<http.Request> requests = <http.Request>[];

  final Map<(String, String), int> _dishes = <(String, String), int>{};
  final Set<String> _marks = <String>{};

  int get _restaurantDiners =>
      earlierDiners + (_marks.any((m) => m.startsWith('restaurant')) ? 1 : 0);

  late final http.Client client = MockClient((request) async {
    requests.add(request);
    // Refused rather than asserted here: an expect inside a handler would
    // run in the middle of the test's own pumpAndSettle. The install id goes
    // with the confirmation alone (D74).
    final namesInstall = request.headers.containsKey('X-KetoClub-Install-Id');
    if (namesInstall != (request.method == 'POST') ||
        request.headers.containsKey('Authorization')) {
      return http.Response('{}', 400);
    }
    final path = request.url.pathSegments.join('/');
    if (request.method == 'GET' &&
        path == 'v1/confirmations/scan/place/osm:node/42') {
      return http.Response(
        jsonEncode(<String, Object?>{
          'diners': _restaurantDiners,
          'dishes': <Object?>[
            for (final MapEntry(key: (category, name), value: diners)
                in _dishes.entries)
              <String, Object?>{
                'category': category,
                'name': name,
                'diners': diners,
              },
          ],
        }),
        200,
      );
    }
    if (request.method == 'POST' && path == 'v1/confirmations') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      if (body['source'] != 'scan' ||
          body['platform_id'] != 'place/osm:node/42') {
        return http.Response('{"reason": "restaurantNotFound"}', 404);
      }
      final key = (
        TextNormaliser.normalise(body['category']! as String),
        TextNormaliser.normalise(body['dish']! as String),
      );
      final counted = _marks.add('dish:$key');
      if (counted) {
        _marks.add('restaurant');
        _dishes[key] = (_dishes[key] ?? 0) + 1;
      }
      return http.Response(
        jsonEncode(<String, Object?>{
          'counted': counted,
          'diners': _dishes[key],
          'restaurant_diners': _restaurantDiners,
        }),
        counted ? 201 : 200,
      );
    }
    return http.Response('{"detail": "Not Found"}', 404);
  });
}

/// The widget keyed [key].
Finder _key(String key) => find.byKey(ValueKey(key));

/// Gives the surface a phone-tall viewport, so a lazy `ListView` builds
/// everything (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Takes away the snack bar on screen, so the next one shows at once.
Future<void> _clearSnackBars(WidgetTester tester) async {
  ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last))
      .clearSnackBars();
  await tester.pumpAndSettle();
}

/// Says the first dish worked and shares it: from its "How was it?"
/// action the first time, from its "Worked for you" row once [marked].
Future<void> _shareFirstDish(WidgetTester tester, {bool marked = false}) async {
  await _clearSnackBars(tester);
  await tapAndSettle(
    tester,
    marked
        ? find.text(_en.myPlacesDishWorked).first
        : find.byTooltip(_en.myPlacesFeedbackAction).first,
  );
  await tapAndSettle(tester, find.byKey(dishFeedbackWorkedKey));
  // The share switch starts on (D54): Save shares.
  await tester.ensureVisible(find.byKey(dishFeedbackShareKey));
  expect(
    tester.widget<SwitchListTile>(find.byKey(dishFeedbackShareKey)).value,
    isTrue,
  );
  await tester.ensureVisible(find.text(_en.myPlacesFeedbackSave));
  await tapAndSettle(tester, find.text(_en.myPlacesFeedbackSave));
}

/// An install over [backend] whose person chose [profiles], in a build that
/// offers the preferences.
Future<FakeAppDependencies> _install(
  _Backend backend,
  Set<DietProfile> profiles,
) async {
  final fakes = FakeAppDependencies()
    ..dietPreferencesEnabled = true
    ..menuFacts = const _EveryDishSuits()
    ..dishConfirmations = BackendDishConfirmationClient(
      client: backend.client,
      baseUrl: _backend,
      installIdStore: FlowFakeInstallIdStore(),
      logger: FlowFakeAppLogger(),
    );
  fakes.restaurantSearchService.result = const RestaurantPlacesFound(
    <RestaurantPlace>[_vitrina],
  );
  await fakes.settingsStore.write(AppSettings(dietProfiles: profiles));
  return fakes;
}

/// Finds nothing in any dish that a preference avoids; answers keto too.
final class _EveryDishSuits implements MenuFactsService {
  const new();

  @override
  bool get answersKeto => true;

  @override
  Future<MenuFactsResult> factsOf(
    Menu menu, {
    required bool consentGiven,
  }) async => MenuFactsRead(
    MenuFacts(
      model: 'flow-reader',
      dishes: <String, DishFacts>{
        for (final dish in menu.allDishes)
          dish.id: DishFacts(
            itemType: DishItemType.dish,
            groups: <FactGroup, FactRole>{
              for (final group in FactGroup.values) group: FactRole.none,
            },
            proteinLevel: ProteinLevel.high,
            carbLoad: CarbLoad.trace,
            carbFacts: const <CarbFact>{},
            carbFlags: const <CarbFlag>{},
          ),
      },
    ),
  );
}

/// Pastes the menu, names it after [_vitrina] and puts it on the map.
Future<void> _putOnMap(WidgetTester tester) async {
  await tapAndSettle(tester, navDestination(_en.navScan));
  await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
  await enterText(tester, _pasted);
  await tapAndSettle(
    tester,
    find.widgetWithText(FilledButton, _en.scanAnalyse),
  );
  await tapAndSettle(tester, find.text(_en.namePlaceCardAction));
  await tester.enterText(_key('namePlaceName'), 'Vitrina');
  await tester.pump();
  await tapAndSettle(tester, _key('namePlaceSearch'));
  await tapAndSettle(tester, _key('namePlaceResult-osm:node/42'));
  await tapAndSettle(tester, _key('namePlaceSubmit'));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Dish confirmation flow (issue #656)', () {
    testWidgets('user puts a menu on the map, confirms a dish that worked '
        'and sees the count; a second share counts nothing', (tester) async {
      // Setup
      _useTallSurface(tester);
      final backend = _Backend(earlierDiners: 1);
      final fakes = FakeAppDependencies()
        ..dishConfirmations = BackendDishConfirmationClient(
          client: backend.client,
          baseUrl: _backend,
          installIdStore: FlowFakeInstallIdStore(),
          logger: FlowFakeAppLogger(),
        );
      fakes.restaurantSearchService.result = const RestaurantPlacesFound(
        <RestaurantPlace>[_vitrina],
      );
      await pumpApp(tester, fakes);

      // Act: paste the menu.
      await tapAndSettle(tester, navDestination(_en.navScan));
      await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
      await enterText(tester, _pasted);
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, _en.scanAnalyse),
      );
      expect(find.byType(DishCard), findsNWidgets(2));

      // Assert: a menu kept to the person names nothing to the server,
      // and its sheet has no share switch.
      expect(backend.requests, isEmpty);
      await tapAndSettle(
        tester,
        find.byTooltip(_en.myPlacesFeedbackAction).first,
      );
      expect(find.byKey(dishFeedbackShareKey), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Act: name the restaurant and put the menu on the map.
      await tapAndSettle(tester, find.text(_en.namePlaceCardAction));
      await tester.enterText(_key('namePlaceName'), 'Vitrina');
      await tester.pump();
      await tapAndSettle(tester, _key('namePlaceSearch'));
      await tapAndSettle(tester, _key('namePlaceResult-osm:node/42'));
      await tapAndSettle(tester, _key('namePlaceSubmit'));

      // Assert: the menu shows the diner who shared before.
      expect(backend.requests.single.method, 'GET');
      expect(find.text(_en.menuConfirmedDiners(1)), findsOneWidget);
      expect(find.byKey(const ValueKey('dishCardConfirmations')), findsNothing);

      // Act: the first dish worked; share it.
      await _shareFirstDish(tester);

      // Assert: counted, and both counts moved.
      expect(find.text(_en.dishConfirmCounted), findsOneWidget);
      expect(find.text(_en.dishConfirmedCount(1)), findsOneWidget);
      expect(find.text(_en.menuConfirmedDiners(2)), findsOneWidget);
      final post = backend.requests.last;
      expect(post.method, 'POST');
      expect(post.headers.containsKey('Authorization'), isFalse);
      expect(jsonDecode(post.body), containsPair('source', 'scan'));
      expect(
        jsonDecode(post.body),
        containsPair('platform_id', 'place/osm:node/42'),
      );
      expect(post.body, isNot(contains(FlowFakeInstallIdStore.fixedId)));

      // Act: share the same dish again.
      await _shareFirstDish(tester, marked: true);

      // Assert: it counts once.
      expect(find.text(_en.dishConfirmRepeat), findsOneWidget);
      expect(find.text(_en.dishConfirmedCount(1)), findsOneWidget);
      expect(find.text(_en.menuConfirmedDiners(2)), findsOneWidget);
    });

    testWidgets('a keto diner confirms a dish; a vegan opens the same menu, '
        'sees no count and sends none (issue #929, D110)', (tester) async {
      // Setup: a diner who eats keto alone.
      _useTallSurface(tester);
      final backend = _Backend(earlierDiners: 0);
      await pumpApp(tester, await _install(backend, {DietProfile.keto}));
      await _putOnMap(tester);

      // Act
      await _shareFirstDish(tester);

      // Assert
      expect(find.text(_en.dishConfirmedCount(1)), findsOneWidget);
      expect(find.text(_en.menuConfirmedDiners(1)), findsOneWidget);

      // Act: another install, whose person is vegan.
      final before = backend.requests.length;
      await tester.pumpWidget(const SizedBox());
      final vegan = await _install(backend, {DietProfile.vegan});
      await pumpApp(tester, vegan);
      await _putOnMap(tester);

      // Assert: the same menu on the map, with no count anywhere.
      expect(find.byType(DishCard), findsNWidgets(2));
      expect(find.byKey(const ValueKey('dishCardConfirmations')), findsNothing);
      expect(find.byKey(const ValueKey('menuSharedDiners')), findsNothing);

      // Act: the vegan says it worked too.
      await _clearSnackBars(tester);
      await tapAndSettle(
        tester,
        find.byTooltip(_en.myPlacesFeedbackAction).first,
      );
      await tapAndSettle(tester, find.byKey(dishFeedbackWorkedKey));
      expect(find.byKey(dishFeedbackShareKey), findsNothing);
      await tester.ensureVisible(find.text(_en.myPlacesFeedbackSave));
      await tapAndSettle(tester, find.text(_en.myPlacesFeedbackSave));

      // Assert: kept on the device, and the server was told nothing.
      expect(find.text(_en.myPlacesDishWorked), findsWidgets);
      expect(backend.requests, hasLength(before));
    });
  });
}
