import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/backend_menu_classifier.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/utils/menu_language.dart';

import '../../fakes/fake_clock.dart';
import '../../fakes/fake_connectivity.dart';
import '../../fakes/fake_menu_classifier.dart';
import 'menu_classifier_contract.dart';

/// The venue every menu built by this file is addressed to.
const VenueRef _venueRef = VenueRef(
  source: MenuSource.wolt,
  platformId: 'router-test-venue',
);

/// A dish carrying [name] and nothing else, for tests that only care
/// about one piece of text.
Dish _dishNamed(String id, String name) =>
    Dish(id: id, name: name, description: '', price: 10, options: const []);

/// A menu addressed to [_venueRef] containing [dishes] in one category.
Menu _menuOf(List<Dish> dishes) => Menu(
  venueRef: _venueRef,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: [MenuCategory(id: 'cat-1', name: 'Mains', dishes: dishes)],
);

/// A trivially-valid completed analysis over [dishes], stamped
/// [ModelEngine] with [model].
MenuAnalysed _ketonAnalysis(List<Dish> dishes, {String model = 'keton'}) =>
    MenuAnalysed(
      dishes: [
        for (final dish in dishes)
          AnalysedDish(
            dishId: dish.id,
            name: dish.name,
            verdict: DishVerdict.orderAsIs,
            why: 'Keton verdict for a router test.',
          ),
      ],
      unclassified: const <String>[],
      engine: ModelEngine(model: model, version: '0.4'),
      analysedAt: DateTime.utc(2026),
    );

/// A trivially-valid completed analysis over [dishes], stamped
/// [RulesEngine] with [reason] — what `HeuristicMenuClassifier` would
/// return before the router re-stamps it.
MenuAnalysed _heuristicAnalysis(
  List<Dish> dishes, {
  MenuAnalysisFailureReason reason = MenuAnalysisFailureReason.notConfigured,
}) => MenuAnalysed(
  dishes: [
    for (final dish in dishes)
      AnalysedDish(
        dishId: dish.id,
        name: dish.name,
        verdict: DishVerdict.orderAsIs,
        why: 'Rules verdict for a router test.',
      ),
  ],
  unclassified: const <String>[],
  engine: RulesEngine(reason: reason),
  analysedAt: DateTime.utc(2026),
);

/// The reasons the router falls back to the heuristic for and re-stamps
/// with the exact same reason it received from the backend
/// (architecture.md §6.2, §10).
const List<MenuAnalysisFailureReason> _fallbackReasons =
    <MenuAnalysisFailureReason>[
      MenuAnalysisFailureReason.offline,
      MenuAnalysisFailureReason.timeout,
      MenuAnalysisFailureReason.rateLimited,
      MenuAnalysisFailureReason.badResponse,
      MenuAnalysisFailureReason.unavailable,
      MenuAnalysisFailureReason.tooLarge,
      MenuAnalysisFailureReason.backendUnreachable,
      MenuAnalysisFailureReason.notConfigured,
    ];

void main() {
  runMenuClassifierContract(
    'RoutingMenuClassifier',
    () => RoutingMenuClassifier(
      FakeMenuClassifier(),
      FakeMenuClassifier(),
      FakeConnectivity(),
    ),
  );

  group('the menu language decides the engine first (D40, #579)', () {
    test('only English and the other languages go unserved today', () {
      // Assert: Keton-en will take English out of this set.
      expect(unservedMenuLanguages, <MenuLanguage>{
        MenuLanguage.en,
        MenuLanguage.other,
      });
    });

    test('a Russian or an Arabic menu fails otherLanguage and no engine is '
        'asked (#632)', () async {
      // Arrange
      final server = FakeMenuClassifier();
      final heuristic = FakeMenuClassifier();
      final router = RoutingMenuClassifier(
        server,
        heuristic,
        FakeConnectivity(),
      );
      final russian = _menuOf([
        _dishNamed('dish-1', 'Греческий салат'),
        _dishNamed('dish-2', 'Шницель'),
      ]);
      final arabic = _menuOf([
        _dishNamed('dish-1', 'سلطة يونانية'),
        _dishNamed('dish-2', 'سلمون مشوي'),
      ]);

      // Act
      final results = [
        for (final menu in [russian, arabic])
          await router.classify(
            menu,
            options: const ClassificationOptions(estimationConsentGiven: true),
          ),
      ];

      // Assert
      const expected = MenuAnalysisFailed(
        reason: MenuAnalysisFailureReason.otherLanguage,
      );
      expect(results, [expected, expected]);
      expect(server.calls, isEmpty);
      expect(heuristic.calls, isEmpty);
    });

    test('a server that reads the menu as another language is not passed to '
        'the rules', () async {
      // Arrange
      final server = FakeMenuClassifier()
        ..respondWith(
          const MenuAnalysisFailed(
            reason: MenuAnalysisFailureReason.otherLanguage,
          ),
        );
      final heuristic = FakeMenuClassifier();
      final router = RoutingMenuClassifier(
        server,
        heuristic,
        FakeConnectivity(),
      );

      // Act
      final result = await router.classify(
        _menuOf([_dishNamed('dish-1', 'חומוס')]),
        options: const ClassificationOptions(estimationConsentGiven: true),
      );

      // Assert
      expect(
        result,
        const MenuAnalysisFailed(
          reason: MenuAnalysisFailureReason.otherLanguage,
        ),
      );
      expect(heuristic.calls, isEmpty);
    });

    test('an English menu fails unsupportedLanguage, whatever the consent, '
        'and no engine is asked', () async {
      // Arrange
      final server = FakeMenuClassifier();
      final heuristic = FakeMenuClassifier();
      final router = RoutingMenuClassifier(
        server,
        heuristic,
        FakeConnectivity(),
      );
      final menu = _menuOf([
        _dishNamed('dish-1', 'Grilled salmon'),
        _dishNamed('dish-2', 'Caesar salad'),
      ]);

      // Act
      final withConsent = await router.classify(
        menu,
        options: const ClassificationOptions(estimationConsentGiven: true),
      );
      final withoutConsent = await router.classify(menu);

      // Assert
      const expected = MenuAnalysisFailed(
        reason: MenuAnalysisFailureReason.unsupportedLanguage,
      );
      expect(withConsent, expected);
      expect(withoutConsent, expected);
      expect(server.calls, isEmpty);
      expect(heuristic.calls, isEmpty);
    });

    test('a Hebrew menu with English dish names goes to the server', () async {
      // Arrange
      final dishes = [
        _dishNamed('dish-1', 'סלמון על הגריל'),
        _dishNamed('dish-2', 'Caesar salad'),
        _dishNamed('dish-3', 'שניצל'),
      ];
      final served = _ketonAnalysis(dishes);
      final server = FakeMenuClassifier()..respondWith(served);
      final router = RoutingMenuClassifier(
        server,
        FakeMenuClassifier(),
        FakeConnectivity(),
      );

      // Act
      final result = await router.classify(
        _menuOf(dishes),
        options: const ClassificationOptions(estimationConsentGiven: true),
      );

      // Assert
      expect(result, served);
      expect(server.calls, hasLength(1));
    });

    group('a menu in Hebrew and English (#725)', () {
      final hebrew = [
        _dishNamed('h1', 'סטייק'),
        _dishNamed('h2', 'שניצל'),
        _dishNamed('h3', 'סלמון'),
      ];
      final english = [
        _dishNamed('l1', 'Steak'),
        _dishNamed('l2', 'Schnitzel'),
        _dishNamed('l3', 'Salmon'),
        _dishNamed('l4', 'Burger'),
      ];
      final menu = _menuOf([...hebrew, ...english]);
      const withheld = <String>['Steak', 'Schnitzel', 'Salmon', 'Burger'];

      test('is served, and goes to the server whole', () async {
        // Arrange: the server withholds the English copies itself.
        final served = _ketonAnalysis(hebrew);
        final server = FakeMenuClassifier()..respondWith(served);
        final router = RoutingMenuClassifier(
          server,
          FakeMenuClassifier(),
          FakeConnectivity(),
        );

        // Act
        final result = await router.classify(
          menu,
          options: const ClassificationOptions(estimationConsentGiven: true),
        );

        // Assert
        expect(unservedLanguageFailure(menu), isNull);
        expect(result, served);
        expect(server.calls.single.$1, menu);
      });

      test('the rules judge its Hebrew dishes only, and the English ones '
          'are unclassified', () async {
        // Arrange
        final heuristic = FakeMenuClassifier();
        final router = RoutingMenuClassifier(
          FakeMenuClassifier(),
          heuristic,
          FakeConnectivity(),
        );

        // Act: consent withheld, so the rules answer on the device.
        final result = await router.classify(menu) as MenuAnalysed;

        // Assert
        expect(heuristic.calls.single.$1.allDishes.map((dish) => dish.id), [
          'h1',
          'h2',
          'h3',
        ]);
        expect(result.dishes.map((dish) => dish.dishId), ['h1', 'h2', 'h3']);
        expect(result.unclassified, withheld);
        expect(
          result.engine,
          const RulesEngine(reason: MenuAnalysisFailureReason.consentWithheld),
        );
      });

      test('so do the rules a failed server falls back to', () async {
        // Arrange
        final heuristic = FakeMenuClassifier();
        final router = RoutingMenuClassifier(
          FakeMenuClassifier()..respondWith(
            const MenuAnalysisFailed(
              reason: MenuAnalysisFailureReason.backendUnreachable,
            ),
          ),
          heuristic,
          FakeConnectivity(),
        );

        // Act
        final result = await router.classify(
          menu,
          options: const ClassificationOptions(estimationConsentGiven: true),
        ) as MenuAnalysed;

        // Assert
        expect(result.dishes.map((dish) => dish.dishId), ['h1', 'h2', 'h3']);
        expect(result.unclassified, withheld);
      });

      test('so do the rules when the device is offline', () async {
        // Arrange
        final router = RoutingMenuClassifier(
          FakeMenuClassifier()..respondWith(
            const MenuAnalysisFailed(
              reason: MenuAnalysisFailureReason.backendUnreachable,
            ),
          ),
          FakeMenuClassifier(),
          FakeConnectivity(online: false),
        );

        // Act
        final result = await router.classify(
          menu,
          options: const ClassificationOptions(estimationConsentGiven: true),
        ) as MenuAnalysed;

        // Assert
        expect(result.unclassified, withheld);
        expect(
          result.engine,
          const RulesEngine(reason: MenuAnalysisFailureReason.offline),
        );
      });
    });

    test('unservedLanguageFailure is null for a menu an engine answers', () {
      // Arrange
      final hebrew = _menuOf([_dishNamed('dish-1', 'חומוס')]);
      final noLetters = _menuOf([_dishNamed('dish-1', '1/2')]);

      // Act + Assert
      expect(unservedLanguageFailure(hebrew), isNull);
      expect(unservedLanguageFailure(noLetters), isNull);
    });

    test('a server that reads the menu as unsupported is not passed to the '
        'rules', () async {
      // Arrange: the server's port disagreed with the device (D40).
      final server = FakeMenuClassifier()
        ..respondWith(
          const MenuAnalysisFailed(
            reason: MenuAnalysisFailureReason.unsupportedLanguage,
          ),
        );
      final heuristic = FakeMenuClassifier();
      final router = RoutingMenuClassifier(
        server,
        heuristic,
        FakeConnectivity(),
      );

      // Act
      final result = await router.classify(
        _menuOf([_dishNamed('dish-1', 'חומוס')]),
        options: const ClassificationOptions(estimationConsentGiven: true),
      );

      // Assert
      expect(
        result,
        const MenuAnalysisFailed(
          reason: MenuAnalysisFailureReason.unsupportedLanguage,
        ),
      );
      expect(heuristic.calls, isEmpty);
    });
  });

  group('RoutingMenuClassifier', () {
    test('classify given withheld consent returns the heuristic result '
        'stamped consentWithheld, and the server was never called', () async {
      // Arrange
      final server = FakeMenuClassifier();
      final heuristic = FakeMenuClassifier();
      final router = RoutingMenuClassifier(
        server,
        heuristic,
        FakeConnectivity(),
      );
      final menu = _menuOf([_dishNamed('dish-1', 'סלמון')]);

      // Act
      final result = await router.classify(menu);

      // Assert
      expect(server.calls, isEmpty);
      expect(heuristic.calls, hasLength(1));
      final analysed = result as MenuAnalysed;
      expect(
        analysed.engine,
        equals(
          const RulesEngine(reason: MenuAnalysisFailureReason.consentWithheld),
        ),
      );
    });

    test('classify given consent, with the server succeeding, returns '
        "the server's result stamped ModelEngine", () async {
      // Arrange
      final dishes = [_dishNamed('dish-1', 'סלמון')];
      final served = _ketonAnalysis(dishes, model: 'served-model');
      final server = FakeMenuClassifier()..respondWith(served);
      final heuristic = FakeMenuClassifier();
      final router = RoutingMenuClassifier(
        server,
        heuristic,
        FakeConnectivity(),
      );
      final menu = _menuOf(dishes);
      const options = ClassificationOptions(estimationConsentGiven: true);

      // Act
      final result = await router.classify(menu, options: options);

      // Assert
      expect(heuristic.calls, isEmpty);
      expect(server.calls, hasLength(1));
      expect(result, equals(served));
      final analysed = result as MenuAnalysed;
      expect(
        analysed.engine,
        equals(const ModelEngine(model: 'served-model', version: '0.4')),
      );
    });

    group(
      'classify given the server fails, falls back to the heuristic stamped '
      'with the same reason',
      () {
        for (final reason in _fallbackReasons) {
          test('for MenuAnalysisFailureReason.${reason.name}', () async {
            // Arrange
            final dishes = [_dishNamed('dish-1', 'סלמון')];
            final server = FakeMenuClassifier()
              ..respondWith(MenuAnalysisFailed(reason: reason));
            final heuristicResult = _heuristicAnalysis(dishes);
            final heuristic = FakeMenuClassifier()
              ..respondWith(heuristicResult);
            final router = RoutingMenuClassifier(
              server,
              heuristic,
              FakeConnectivity(),
            );
            final menu = _menuOf(dishes);
            const options = ClassificationOptions(estimationConsentGiven: true);

            // Act
            final result = await router.classify(menu, options: options);

            // Assert
            expect(heuristic.calls, hasLength(1));
            final analysed = result as MenuAnalysed;
            expect(analysed.dishes, equals(heuristicResult.dishes));
            expect(analysed.engine, equals(RulesEngine(reason: reason)));
          });
        }
      },
    );

    test('classify given the server fails with noDishesFound returns the '
        'failure unchanged, and the heuristic was never called', () async {
      // Arrange
      final server = FakeMenuClassifier()
        ..respondWith(
          const MenuAnalysisFailed(
            reason: MenuAnalysisFailureReason.noDishesFound,
          ),
        );
      final heuristic = FakeMenuClassifier();
      final router = RoutingMenuClassifier(
        server,
        heuristic,
        FakeConnectivity(),
      );
      final menu = _menuOf([_dishNamed('dish-1', 'סלמון')]);
      const options = ClassificationOptions(estimationConsentGiven: true);

      // Act
      final result = await router.classify(menu, options: options);

      // Assert
      expect(heuristic.calls, isEmpty);
      expect(
        result,
        equals(
          const MenuAnalysisFailed(
            reason: MenuAnalysisFailureReason.noDishesFound,
          ),
        ),
      );
    });

    test('re-stamping keeps the heuristic result a copy, not a rebuild: '
        'unclassified names survive too', () async {
      // Arrange
      final dishes = [_dishNamed('dish-1', 'סלמון')];
      final server = FakeMenuClassifier()
        ..respondWith(
          const MenuAnalysisFailed(reason: MenuAnalysisFailureReason.offline),
        );
      final heuristicResult = MenuAnalysed(
        dishes: const <AnalysedDish>[],
        unclassified: const ['סלמון'],
        engine: const RulesEngine(
          reason: MenuAnalysisFailureReason.notConfigured,
        ),
        analysedAt: DateTime.utc(2026),
      );
      final heuristic = FakeMenuClassifier()..respondWith(heuristicResult);
      final router = RoutingMenuClassifier(
        server,
        heuristic,
        FakeConnectivity(),
      );
      final menu = _menuOf(dishes);
      const options = ClassificationOptions(estimationConsentGiven: true);

      // Act
      final result = await router.classify(menu, options: options);

      // Assert
      final analysed = result as MenuAnalysed;
      expect(analysed.unclassified, equals(const ['סלמון']));
      expect(analysed.analysedAt, heuristicResult.analysedAt);
      expect(
        analysed.engine,
        equals(const RulesEngine(reason: MenuAnalysisFailureReason.offline)),
      );
    });

    test(
      'classify given the heuristic itself fails (defensive: it never '
      'does in the real implementation) returns that failure unre-stamped',
      () async {
        // Arrange: `HeuristicMenuClassifier` never returns
        // `MenuAnalysisFailed`, but the router degrades rather than
        // crashing on a bad cast if a `MenuClassifier` ever did.
        final server = FakeMenuClassifier();
        const heuristicFailure = MenuAnalysisFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
        );
        final heuristic = FakeMenuClassifier()..respondWith(heuristicFailure);
        final router = RoutingMenuClassifier(
          server,
          heuristic,
          FakeConnectivity(),
        );
        final menu = _menuOf([_dishNamed('dish-1', 'סלמון')]);

        // Act
        final result = await router.classify(menu);

        // Assert
        expect(result, equals(heuristicFailure));
      },
    );

    for (final reason in [
      MenuAnalysisFailureReason.backendUnreachable,
      MenuAnalysisFailureReason.timeout,
    ]) {
      test('a request with no answer (${reason.name}) from an offline device '
          'is the heuristic result stamped offline', () async {
        // Arrange
        final dishes = [_dishNamed('dish-1', 'סלמון')];
        final server = FakeMenuClassifier()
          ..respondWith(MenuAnalysisFailed(reason: reason));
        final heuristicResult = _heuristicAnalysis(dishes);
        final heuristic = FakeMenuClassifier()..respondWith(heuristicResult);
        final connectivity = FakeConnectivity(online: false);
        final router = RoutingMenuClassifier(server, heuristic, connectivity);
        const options = ClassificationOptions(estimationConsentGiven: true);

        // Act
        final result = await router.classify(_menuOf(dishes), options: options);

        // Assert
        expect(server.calls, hasLength(1));
        expect(heuristic.calls, hasLength(1));
        final analysed = result as MenuAnalysed;
        expect(analysed.dishes, equals(heuristicResult.dishes));
        expect(
          analysed.engine,
          equals(const RulesEngine(reason: MenuAnalysisFailureReason.offline)),
        );
      });
    }

    test('an answer is never preceded by a connectivity question, and an '
        'error the server sent keeps its own name offline', () async {
      // Arrange: a server that answers, whatever the device believes.
      final dishes = [_dishNamed('dish-1', 'סלמון')];
      final server = FakeMenuClassifier()
        ..respondWith(_heuristicAnalysis(dishes));
      final connectivity = FakeConnectivity(online: false);
      final router = RoutingMenuClassifier(
        server,
        FakeMenuClassifier(),
        connectivity,
      );
      const options = ClassificationOptions(estimationConsentGiven: true);

      // Act
      final answered = await router.classify(_menuOf(dishes), options: options);
      server.respondWith(
        const MenuAnalysisFailed(reason: MenuAnalysisFailureReason.unavailable),
      );
      final refused = await router.classify(_menuOf(dishes), options: options);

      // Assert
      expect(answered, equals(_heuristicAnalysis(dishes)));
      expect(connectivity.asked, 0);
      expect(
        (refused as MenuAnalysed).engine,
        const RulesEngine(reason: MenuAnalysisFailureReason.unavailable),
      );
    });

    test(
      'classify given withheld consent stamps consentWithheld even when the '
      'device is also offline: rule 1 is decided before the request',
      () async {
        // Arrange: connectivity reports offline too, so a stamp of
        // `offline` rather than `consentWithheld` would mean the request
        // was tried first — that is the only way to tell the two rules
        // apart from the outside.
        final server = FakeMenuClassifier();
        final heuristic = FakeMenuClassifier();
        final connectivity = FakeConnectivity(online: false);
        final router = RoutingMenuClassifier(server, heuristic, connectivity);
        final menu = _menuOf([_dishNamed('dish-1', 'סלמון')]);

        // Act
        final result = await router.classify(menu);

        // Assert
        final analysed = result as MenuAnalysed;
        expect(
          analysed.engine,
          equals(
            const RulesEngine(
              reason: MenuAnalysisFailureReason.consentWithheld,
            ),
          ),
        );
      },
    );

    test('classify given a call that already failed as offline returns the '
        'heuristic result stamped offline without asking the device', () async {
      // Arrange
      final dishes = [_dishNamed('dish-1', 'סלמון')];
      final server = FakeMenuClassifier()
        ..respondWith(
          const MenuAnalysisFailed(reason: MenuAnalysisFailureReason.offline),
        );
      final heuristicResult = _heuristicAnalysis(dishes);
      final heuristic = FakeMenuClassifier()..respondWith(heuristicResult);
      final connectivity = FakeConnectivity();
      final router = RoutingMenuClassifier(server, heuristic, connectivity);
      final menu = _menuOf(dishes);
      const options = ClassificationOptions(estimationConsentGiven: true);

      // Act
      final result = await router.classify(menu, options: options);

      // Assert
      expect(server.calls, hasLength(1));
      expect(connectivity.asked, 0);
      expect(heuristic.calls, hasLength(1));
      final analysed = result as MenuAnalysed;
      expect(
        analysed.engine,
        equals(const RulesEngine(reason: MenuAnalysisFailureReason.offline)),
      );
    });

    test('every reason is either a fallback reason above, noDishesFound, '
        "unsupportedLanguage, otherLanguage, or the router's own "
        'consentWithheld', () {
      // Arrange
      final covered = <MenuAnalysisFailureReason>{
        ..._fallbackReasons,
        MenuAnalysisFailureReason.noDishesFound,
        MenuAnalysisFailureReason.unsupportedLanguage,
        MenuAnalysisFailureReason.otherLanguage,
        MenuAnalysisFailureReason.consentWithheld,
      };

      // Act & Assert
      expect(covered, equals(MenuAnalysisFailureReason.values.toSet()));
    });
  });

  group('RoutingMenuClassifier engine announcements (issues #65, #528)', () {
    late List<http.Request> requests;
    late Future<http.Response> Function(http.Request request) server;
    late FakeConnectivity connectivity;
    late RoutingMenuClassifier router;
    late List<ClassifyingEngine> heard;
    late Menu menu;

    setUp(() {
      // The real engines, not fakes: each announces itself (or, for the
      // backend, deliberately does not), and these tests pin that the
      // router's choice reaches a listener that way.
      requests = <http.Request>[];
      server = (_) async => throw http.ClientException('no server');
      connectivity = FakeConnectivity();
      final clock = FakeClock(DateTime.utc(2026));
      router = RoutingMenuClassifier(
        BackendMenuClassifier(
          client: MockClient((request) {
            requests.add(request);
            return server(request);
          }),
          baseUrl: Uri.parse('https://api.ketoclub.test'),
        ),
        HeuristicMenuClassifier(clock: clock),
        connectivity,
      );
      heard = <ClassifyingEngine>[];
      menu = _menuOf([_dishNamed('dish-1', 'סלמון')]);
    });

    test('classify with consent withheld announces only the rules', () async {
      // Arrange
      final options = ClassificationOptions(onEngineStarted: heard.add);

      // Act
      await router.classify(menu, options: options);

      // Assert
      expect(heard, equals([ClassifyingEngine.rules]));
      expect(requests, isEmpty);
    });

    test('classify with consent while offline announces only the rules, '
        'after the one request that failed', () async {
      // Arrange
      connectivity.online = false;
      final options = ClassificationOptions(
        estimationConsentGiven: true,
        onEngineStarted: heard.add,
      );

      // Act
      await router.classify(menu, options: options);

      // Assert
      expect(heard, equals([ClassifyingEngine.rules]));
      expect(requests, hasLength(1));
    });

    test('classify with consent and a backend answer announces nothing: '
        "only the reply's stamp says which engine placed the dishes", () async {
      // Arrange: the server answers with Keton's stamp.
      server = (_) async => http.Response(
        jsonEncode(<String, Object?>{
          'analysis': MenuAnalysed(
            dishes: const <AnalysedDish>[
              AnalysedDish(
                dishId: 'dish-1',
                name: 'סלמון',
                verdict: DishVerdict.orderAsIs,
                why: 'Keton placed it.',
              ),
            ],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'keton', version: '0.4'),
            analysedAt: DateTime.utc(2026),
          ).toJson(),
        }),
        200,
        // The dish name is Hebrew, which Latin-1 cannot carry.
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
      final options = ClassificationOptions(
        estimationConsentGiven: true,
        onEngineStarted: heard.add,
      );

      // Act
      final result = await router.classify(menu, options: options);

      // Assert
      expect(requests, hasLength(1));
      expect(heard, isEmpty);
      expect(
        (result as MenuAnalysed).engine,
        equals(const ModelEngine(model: 'keton', version: '0.4')),
      );
    });

    test('classify with consent and an unreachable backend announces only '
        'the rules it fell back to', () async {
      // Arrange: [server] throws, as an unreachable server does.
      final options = ClassificationOptions(
        estimationConsentGiven: true,
        onEngineStarted: heard.add,
      );

      // Act
      final result = await router.classify(menu, options: options);

      // Assert
      expect(requests, hasLength(1));
      expect(heard, equals([ClassifyingEngine.rules]));
      expect(
        (result as MenuAnalysed).engine,
        equals(
          const RulesEngine(
            reason: MenuAnalysisFailureReason.backendUnreachable,
          ),
        ),
      );
    });
  });
}
