import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/backend_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/utils/constants.dart';

import '../../fakes/fake_transport_exceptions.dart';
import 'menu_classifier_contract.dart';

/// The backend base every test uses unless it is exercising the URL
/// composition itself.
final Uri _base = Uri.parse('https://api.ketoclub.test');

/// When the fake server says it analysed a menu.
final DateTime _analysedAt = DateTime.utc(2026, 10, 8, 12);

/// A two-dish menu, the one most tests send.
final Menu _menu = Menu(
  venueRef: const VenueRef(source: MenuSource.wolt, platformId: 'inventa'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 10, 8),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'mains',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: 'Grilled Salmon',
          description: 'With lemon butter.',
          price: 68,
          options: <DishOption>[],
        ),
        Dish(
          id: 'd2',
          name: 'Steak and fries',
          description: 'With fries.',
          price: 92,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// Options that differ from the defaults in every verdict-shaping field.
const ClassificationOptions _steered = ClassificationOptions(
  estimationConsentGiven: true,
  netCarbLimitGrams: 9,
  dietaryConstraints: <String>[dairyFreeConstraint],
);

/// An analysis of [menu]'s dishes, every one green, made by [engine]
/// under [options].
MenuAnalysed _analysisOf(
  Menu menu, {
  AnalysisOptionsSnapshot? options,
  AnalysisEngine engine = const ModelEngine(model: 'keton', version: '0.4'),
}) => MenuAnalysed(
  dishes: <AnalysedDish>[
    for (final dish in menu.allDishes)
      AnalysedDish(
        dishId: dish.id,
        name: dish.name,
        verdict: DishVerdict.orderAsIs,
        why: 'The server placed it.',
      ),
  ],
  unclassified: const <String>[],
  engine: engine,
  analysedAt: _analysedAt,
  options: options,
  schemaVersion: MenuAnalysed.currentSchemaVersion,
);

/// A fake server's handler that analyses whatever menu it is sent, under
/// the options it is sent, as `POST /v1/classify` does.
Future<http.Response> _echo(http.Request request) async {
  final body = jsonDecode(request.body) as Map<String, Object?>;
  final menu = Menu.tryFrom(body['menu']! as Map<String, Object?>)!;
  final options = AnalysisOptionsSnapshot.tryFrom(
    body['options']! as Map<String, Object?>,
  );
  return http.Response(
    jsonEncode(<String, Object?>{
      'analysis': _analysisOf(menu, options: options).toJson(),
    }),
    200,
  );
}

/// A fake server answering through [_echo].
MockClient _echoServer() => MockClient(_echo);

/// A backend error body naming [reason] with [statusCode].
String _errorBody(String reason, int statusCode) =>
    jsonEncode(<String, Object?>{'reason': reason, 'status_code': statusCode});

/// Builds a classifier over [transport].
BackendMenuClassifier _build(
  http.Client transport, {
  Uri? baseUrl,
  bool noBase = false,
  Duration timeout = const Duration(seconds: 120),
}) => BackendMenuClassifier(
  client: transport,
  baseUrl: noBase ? null : (baseUrl ?? _base),
  timeout: timeout,
);

/// Builds a classifier whose server always answers [body] with [status].
BackendMenuClassifier _answering(String body, int status) =>
    _build(MockClient((_) async => http.Response(body, status)));

/// A classifier whose transport records every request into [requests]
/// and answers through [_echoServer].
BackendMenuClassifier _recording(List<http.Request> requests, {Uri? baseUrl}) {
  return _build(
    MockClient((request) async {
      requests.add(request);
      return await _echo(request);
    }),
    baseUrl: baseUrl,
  );
}

void main() {
  runMenuClassifierContract(
    'BackendMenuClassifier',
    () => _build(_echoServer()),
  );
  runMenuClassifierContract(
    'BackendMenuClassifier (not configured)',
    () => _build(_echoServer(), noBase: true),
  );

  group('BackendMenuClassifier with no backend', () {
    test('answers notConfigured without any I/O or announcement', () async {
      // Arrange
      var requests = 0;
      final heard = <ClassifyingEngine>[];
      final classifier = _build(
        MockClient((_) async {
          requests++;
          return http.Response('{}', 200);
        }),
        noBase: true,
      );

      // Act
      final result = await classifier.classify(
        _menu,
        options: ClassificationOptions(onEngineStarted: heard.add),
      );

      // Assert
      expect(
        result,
        equals(
          const MenuAnalysisFailed(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
        ),
      );
      expect(requests, equals(0));
      expect(heard, isEmpty);
    });
  });

  group('BackendMenuClassifier request', () {
    test('posts once to {base}/v1/classify', () async {
      // Arrange
      final requests = <http.Request>[];
      final classifier = _recording(requests);

      // Act
      await classifier.classify(_menu, options: _steered);

      // Assert
      expect(requests, hasLength(1));
      expect(requests.single.method, equals('POST'));
      expect(
        requests.single.url,
        equals(Uri.parse('https://api.ketoclub.test/v1/classify')),
      );
    });

    test('keeps a base path and drops a trailing slash', () async {
      // Arrange
      final requests = <http.Request>[];
      final classifier = _recording(
        requests,
        baseUrl: Uri.parse('https://api.ketoclub.test/prefix/'),
      );

      // Act
      await classifier.classify(_menu);

      // Assert
      expect(
        requests.single.url,
        equals(Uri.parse('https://api.ketoclub.test/prefix/v1/classify')),
      );
    });

    test('the body is exactly {menu, options}, menu as Menu.toJson', () async {
      // Arrange
      final requests = <http.Request>[];
      final classifier = _recording(requests);

      // Act
      await classifier.classify(_menu, options: _steered);

      // Assert
      final body = jsonDecode(requests.single.body) as Map<String, Object?>;
      expect(body.keys, unorderedEquals(<String>['menu', 'options']));
      expect(body['menu'], equals(jsonDecode(jsonEncode(_menu.toJson()))));
      expect(
        body['options'],
        equals(<String, Object?>{
          'netCarbLimitGrams': 9,
          'dietaryConstraints': <Object?>[dairyFreeConstraint],
        }),
      );
    });

    test('the default options are sent as the 6 g limit and no '
        'constraints', () async {
      // Arrange
      final requests = <http.Request>[];
      final classifier = _recording(requests);

      // Act
      await classifier.classify(_menu);

      // Assert
      final body = jsonDecode(requests.single.body) as Map<String, Object?>;
      expect(
        body['options'],
        equals(<String, Object?>{
          'netCarbLimitGrams': defaultNetCarbLimitGrams,
          'dietaryConstraints': <Object?>[],
        }),
      );
    });

    test('sends the JSON content type and never '
        'Authorization', () async {
      // Arrange
      final requests = <http.Request>[];
      final classifier = _recording(requests);

      // Act
      await classifier.classify(_menu);

      // Assert
      final headers = requests.single.headers;
      expect(headers['Content-Type'], startsWith('application/json'));
      expect(
        headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('authorization')),
      );
    });

    test(
      'announces no engine, neither while the request is in flight nor '
      'after it resolves: only the reply names the engine (issue #528)',
      () async {
        // Arrange
        final heard = <ClassifyingEngine>[];
        final gate = Completer<http.Response>();
        var requests = 0;
        final classifier = _build(
          MockClient((_) {
            requests++;
            return gate.future;
          }),
        );

        // Act
        final pending = classifier.classify(
          _menu,
          options: ClassificationOptions(onEngineStarted: heard.add),
        );
        await Future<void>.delayed(Duration.zero);

        // Assert: the request is on its way, and nothing was announced.
        expect(requests, equals(1));
        expect(heard, isEmpty);
        gate.complete(http.Response('{}', 200));
        await pending;
        expect(heard, isEmpty);
      },
    );
  });

  group('BackendMenuClassifier success', () {
    test("returns the server's Keton analysis", () async {
      // Arrange
      final served = _analysisOf(_menu, options: _steered.snapshot);
      final classifier = _answering(
        jsonEncode(<String, Object?>{'analysis': served.toJson()}),
        200,
      );

      // Act
      final result = await classifier.classify(_menu, options: _steered);

      // Assert
      expect(result, equals(served));
    });

    test('returns a rules-stamped analysis as it came, not as a '
        'failure', () async {
      // Arrange: Keton could not answer on the server, so it ran its own
      // rules.
      final served = _analysisOf(
        _menu,
        options: _steered.snapshot,
        engine: const RulesEngine(reason: MenuAnalysisFailureReason.offline),
      );
      final classifier = _answering(
        jsonEncode(<String, Object?>{'analysis': served.toJson()}),
        200,
      );

      // Act
      final result = await classifier.classify(_menu, options: _steered);

      // Assert
      expect(result, equals(served));
      expect(
        (result as MenuAnalysed).engine,
        equals(const RulesEngine(reason: MenuAnalysisFailureReason.offline)),
      );
    });

    test('reads an analysis stamped with the Keton model engine '
        '(issue #514)', () async {
      // Arrange: the engine as the wire carries it, not built in Dart.
      final served = _analysisOf(_menu, options: _steered.snapshot).toJson()
        ..['engine'] = <String, Object?>{
          'kind': 'model',
          'model': 'keton',
          'version': '0.4',
        };
      final classifier = _answering(
        jsonEncode(<String, Object?>{'analysis': served}),
        200,
      );

      // Act
      final result = await classifier.classify(_menu, options: _steered);

      // Assert
      expect(result, isA<MenuAnalysed>());
      expect(
        (result as MenuAnalysed).engine,
        equals(const ModelEngine(model: 'keton', version: '0.4')),
      );
      expect(result.dishes, hasLength(2));
    });

    final unreadable = <String, String>{
      'a non-JSON body': 'not json',
      'a JSON array': '[]',
      'no analysis key': '{}',
      'a null analysis': '{"analysis": null}',
      'an analysis that is not an object': '{"analysis": "green"}',
      'a malformed analysis': '{"analysis": {"dishes": 3}}',
      'an analysis naming a dish the menu lacks': jsonEncode(<String, Object?>{
        'analysis': MenuAnalysed(
          dishes: const <AnalysedDish>[
            AnalysedDish(
              dishId: 'invented',
              name: 'Invented',
              verdict: DishVerdict.orderAsIs,
              why: 'Made up.',
            ),
          ],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'm', version: '0.4'),
          analysedAt: _analysedAt,
        ).toJson(),
      }),
    };
    for (final MapEntry(key: label, value: body) in unreadable.entries) {
      test('a 200 with $label is badResponse', () async {
        // Arrange
        final classifier = _answering(body, 200);

        // Act
        final result = await classifier.classify(_menu);

        // Assert
        expect(
          result,
          equals(
            const MenuAnalysisFailed(
              reason: MenuAnalysisFailureReason.badResponse,
            ),
          ),
        );
      });
    }
  });

  group('BackendMenuClassifier second pass (D38)', () {
    /// Classifies [_menu] against a server answering [extra] beside a
    /// Keton analysis, and answers the job ids the observer heard.
    Future<(MenuAnalysis, List<String>)> heard(
      Map<String, Object?> extra, {
      int status = 200,
    }) async {
      final heard = <String>[];
      final served = _analysisOf(_menu, options: _steered.snapshot);
      final classifier = _answering(
        jsonEncode(<String, Object?>{'analysis': served.toJson(), ...extra}),
        status,
      );
      final options = ClassificationOptions(
        estimationConsentGiven: true,
        netCarbLimitGrams: 9,
        dietaryConstraints: const <String>[dairyFreeConstraint],
        onDishesJobQueued: heard.add,
      );
      final result = await classifier.classify(_menu, options: options);
      return (result, heard);
    }

    test('a dishes job is told to the observer, the analysis returned '
        'as it came', () async {
      final (result, jobs) = await heard(<String, Object?>{
        'improvement': <String, Object?>{
          'id': 'job-7',
          'state': 'queued',
          'kind': 'dishes',
        },
      });

      expect(result, _analysisOf(_menu, options: _steered.snapshot));
      expect(jobs, <String>['job-7']);
    });

    test('no ticket, or one that is not a dishes job, tells nothing', () async {
      final (_, none) = await heard(const <String, Object?>{});
      final (_, pages) = await heard(<String, Object?>{
        'improvement': <String, Object?>{'id': 'job-8', 'state': 'queued'},
      });
      final (_, broken) = await heard(<String, Object?>{
        'improvement': <String, Object?>{'id': '', 'kind': 'dishes'},
      });

      expect(none, isEmpty);
      expect(pages, isEmpty);
      expect(broken, isEmpty);
    });

    test('an answer this client refuses tells nothing', () async {
      final (result, jobs) = await heard(<String, Object?>{
        'improvement': <String, Object?>{'id': 'job-9', 'kind': 'dishes'},
      }, status: 503);

      expect(result, isA<MenuAnalysisFailed>());
      expect(jobs, isEmpty);
    });

    test('the observer takes no part in equality', () {
      expect(
        ClassificationOptions(onDishesJobQueued: (_) {}),
        const ClassificationOptions(),
      );
    });
  });

  group('BackendMenuClassifier error bodies', () {
    const named = <(String, int, MenuAnalysisFailureReason)>[
      ('notConfigured', 503, MenuAnalysisFailureReason.notConfigured),
      ('offline', 502, MenuAnalysisFailureReason.offline),
      ('timeout', 504, MenuAnalysisFailureReason.timeout),
      ('rateLimited', 429, MenuAnalysisFailureReason.rateLimited),
      ('badResponse', 502, MenuAnalysisFailureReason.badResponse),
      // A 400 is a refused request whatever it names (issue #471).
      ('badResponse', 400, MenuAnalysisFailureReason.backendUnreachable),
      ('unavailable', 503, MenuAnalysisFailureReason.unavailable),
      ('noDishesFound', 422, MenuAnalysisFailureReason.noDishesFound),
      // A 413 is the server's answer, never "could not be reached" (D35).
      ('tooLarge', 413, MenuAnalysisFailureReason.tooLarge),
      ('payloadTooLarge', 413, MenuAnalysisFailureReason.tooLarge),
      ('somethingElse', 413, MenuAnalysisFailureReason.tooLarge),
    ];
    for (final (name, status, reason) in named) {
      test('$status $name maps to $reason', () async {
        // Arrange
        final classifier = _answering(_errorBody(name, status), status);

        // Act
        final result = await classifier.classify(_menu);

        // Assert
        expect(result, equals(MenuAnalysisFailed(reason: reason)));
      });
    }

    // A server error naming nothing this client trusts: the server answered
    // that it cannot work now, which is not "could not be reached" (issue
    // #608). The router answers it with the rules, as it does an
    // unreachable server.
    final serverErrors = <String, (String, int)>{
      'an unknown name': (_errorBody('somethingNew', 500), 500),
      'client-only backendUnreachable': (
        _errorBody('backendUnreachable', 502),
        502,
      ),
      'a non-string reason': ('{"reason": 7, "status_code": 500}', 500),
      'a non-JSON body': ('<html>Bad gateway</html>', 502),
      'an empty 503': ('{}', 503),
    };
    for (final MapEntry(key: label, value: (body, status))
        in serverErrors.entries) {
      test('$label at $status is unavailable (issue #608)', () async {
        // Arrange
        final classifier = _answering(body, status);

        // Act
        final result = await classifier.classify(_menu);

        // Assert
        expect(
          result,
          equals(
            const MenuAnalysisFailed(
              reason: MenuAnalysisFailureReason.unavailable,
            ),
          ),
        );
      });
    }

    final untrusted = <String, (String, int)>{
      'client-only consentWithheld': (_errorBody('consentWithheld', 400), 400),
      'the retired apiKeyMissing': (_errorBody('apiKeyMissing', 400), 400),
      'the retired apiKeyRejected': (_errorBody('apiKeyRejected', 400), 400),
      "FastAPI's 422 detail": (
        jsonEncode(<String, Object?>{
          'detail': <Object?>[
            <String, Object?>{'type': 'missing', 'loc': <Object?>[]},
          ],
        }),
        422,
      ),
      'a non-JSON 404': ('<html>Not Found</html>', 404),
      'a missing route (404 detail)': ('{"detail": "Not Found"}', 404),
      'a 404 naming a wire reason': (_errorBody('badResponse', 404), 404),
    };
    for (final MapEntry(key: label, value: (body, status))
        in untrusted.entries) {
      test('$label is backendUnreachable, so the device engine runs '
          '(issue #471)', () async {
        // Arrange
        final classifier = _answering(body, status);

        // Act
        final result = await classifier.classify(_menu);

        // Assert
        expect(
          result,
          equals(
            const MenuAnalysisFailed(
              reason: MenuAnalysisFailureReason.backendUnreachable,
            ),
          ),
        );
      });
    }

    test('a failure carries no text from the error body', () async {
      // Arrange
      const secret = 'upstream-said-something-private';
      final classifier = _answering(
        jsonEncode(<String, Object?>{
          'reason': 'rateLimited',
          'status_code': 429,
          'extra': secret,
        }),
        429,
      );

      // Act
      final result = await classifier.classify(_menu);

      // Assert
      expect(result, isA<MenuAnalysisFailed>());
      expect((result as MenuAnalysisFailed).detail, isNull);
      expect(result.toString(), isNot(contains(secret)));
    });
  });

  group('BackendMenuClassifier transport failures', () {
    for (final error in <Exception>[
      const FakeHandshakeException(),
      const FakeSocketException(),
      const FormatException('half a body'),
    ]) {
      test('a $error from the transport is backendUnreachable, never a '
          'throw (issue #278)', () async {
        // Arrange
        final classifier = _build(MockClient((request) async => throw error));

        // Act
        final result = await classifier.classify(_menu);

        // Assert
        expect(
          result,
          equals(
            const MenuAnalysisFailed(
              reason: MenuAnalysisFailureReason.backendUnreachable,
            ),
          ),
        );
      });
    }

    test('a ClientException is backendUnreachable, never offline', () async {
      // Arrange
      final classifier = _build(
        MockClient((request) async {
          throw http.ClientException('Connection refused', request.url);
        }),
      );

      // Act
      final result = await classifier.classify(_menu);

      // Assert
      expect(
        result,
        equals(
          const MenuAnalysisFailed(
            reason: MenuAnalysisFailureReason.backendUnreachable,
          ),
        ),
      );
    });

    test('a TimeoutException from the transport is timeout', () async {
      // Arrange
      final classifier = _build(
        MockClient((_) async {
          throw TimeoutException('slow');
        }),
      );

      // Act
      final result = await classifier.classify(_menu);

      // Assert
      expect(
        result,
        equals(
          const MenuAnalysisFailed(reason: MenuAnalysisFailureReason.timeout),
        ),
      );
    });

    test('a request exceeding the timeout is timeout', () {
      fakeAsync((async) {
        // Arrange
        final classifier = _build(
          MockClient((_) => Completer<http.Response>().future),
          timeout: const Duration(seconds: 30),
        );
        MenuAnalysis? result;

        // Act
        unawaited(classifier.classify(_menu).then((value) => result = value));
        async.elapse(const Duration(seconds: 29));

        // Assert
        expect(result, isNull);
        async.elapse(const Duration(seconds: 1));
        expect(
          result,
          equals(
            const MenuAnalysisFailed(reason: MenuAnalysisFailureReason.timeout),
          ),
        );
      });
    });

    test('a silent server is left after the wait for a menu of its size, long '
        'before the two minutes of a scan (#934)', () {
      fakeAsync((async) {
        // Arrange
        final menu = _menu;
        final wait = ketoAnswerWait(menu.allDishes.length);
        MenuAnalysis? result;
        unawaited(
          BackendMenuClassifier(
            client: MockClient((_) => Completer<http.Response>().future),
            baseUrl: _base,
          ).classify(menu).then((analysis) => result = analysis),
        );

        // Act & assert
        async.elapse(wait - const Duration(seconds: 1));
        expect(result, isNull);
        async.elapse(const Duration(seconds: 1));
        expect(
          result,
          const MenuAnalysisFailed(reason: MenuAnalysisFailureReason.timeout),
        );
      });
    });

    test('ketoAnswerWait grows with the dishes Keton reads, and stops', () {
      expect(ketoAnswerWait(0), const Duration(seconds: 15));
      expect(ketoAnswerWait(10), const Duration(seconds: 19));
      expect(ketoAnswerWait(60), const Duration(seconds: 39));
      expect(ketoAnswerWait(110), const Duration(seconds: 59));
      expect(ketoAnswerWait(1000), const Duration(seconds: 59));
      expect(ketoAnswerWait(1000), lessThan(analysisRequestTimeout));
    });
  });

  group('the shared wire helpers', () {
    test('backendRouteUri joins with or without a trailing slash', () {
      expect(
        backendRouteUri(Uri.parse('http://localhost:8000'), '/v1/x'),
        equals(Uri.parse('http://localhost:8000/v1/x')),
      );
      expect(
        backendRouteUri(Uri.parse('http://localhost:8000/'), '/v1/x'),
        equals(Uri.parse('http://localhost:8000/v1/x')),
      );
    });

    test('backendFailureReasonFrom trusts only the wire reasons', () {
      for (final reason in MenuAnalysisFailureReason.values) {
        final mapped = backendFailureReasonFrom(<String, Object?>{
          'reason': reason.name,
        }, statusCode: 502);
        final wire = <MenuAnalysisFailureReason>{
          MenuAnalysisFailureReason.tooLarge,
          MenuAnalysisFailureReason.notConfigured,
          MenuAnalysisFailureReason.offline,
          MenuAnalysisFailureReason.timeout,
          MenuAnalysisFailureReason.rateLimited,
          MenuAnalysisFailureReason.badResponse,
          MenuAnalysisFailureReason.unavailable,
          MenuAnalysisFailureReason.noDishesFound,
          MenuAnalysisFailureReason.unsupportedLanguage,
          MenuAnalysisFailureReason.otherLanguage,
        };
        // A name it does not trust, at a server error, is the server
        // saying it cannot work now (issue #608).
        expect(
          mapped,
          equals(
            wire.contains(reason)
                ? reason
                : MenuAnalysisFailureReason.unavailable,
          ),
          reason: reason.name,
        );
      }
      // The server answered an error with no reason it trusts (issue
      // #608): unavailable, never "could not be reached".
      for (final status in <int>[500, 502, 503, 504]) {
        expect(
          backendFailureReasonFrom(null, statusCode: status),
          equals(MenuAnalysisFailureReason.unavailable),
          reason: '$status',
        );
        expect(
          backendFailureReasonFrom(<String, Object?>{}, statusCode: status),
          equals(MenuAnalysisFailureReason.unavailable),
          reason: '$status {}',
        );
      }
      // Any other status naming no trusted reason did not serve the
      // request at all (issue #471).
      for (final status in <int>[401, 409, 422]) {
        expect(
          backendFailureReasonFrom(<String, Object?>{
            'detail': 'x',
          }, statusCode: status),
          equals(MenuAnalysisFailureReason.backendUnreachable),
          reason: '$status',
        );
      }
      expect(
        backendFailureReasonFrom(null, statusCode: 413),
        equals(MenuAnalysisFailureReason.tooLarge),
      );
      // A menu in a language no engine answers yet (D40) is the server's
      // 422, an answer the fallback chain does not pass on.
      expect(
        backendFailureReasonFrom(<String, Object?>{
          'reason': 'unsupportedLanguage',
        }, statusCode: 422),
        equals(MenuAnalysisFailureReason.unsupportedLanguage),
      );
      // Neither Hebrew nor English (#632): its own 422, its own copy.
      expect(
        backendFailureReasonFrom(<String, Object?>{
          'reason': 'otherLanguage',
        }, statusCode: 422),
        equals(MenuAnalysisFailureReason.otherLanguage),
      );
      for (final status in <int>[400, 404]) {
        expect(
          backendFailureReasonFrom(<String, Object?>{
            'reason': 'rateLimited',
          }, statusCode: status),
          equals(MenuAnalysisFailureReason.backendUnreachable),
          reason: '$status',
        );
      }
    });

    test('decodeBackendBody reads JSON and answers null for anything '
        'else', () {
      expect(
        decodeBackendBody(http.Response('{"a": 1}', 200)),
        equals(<String, Object?>{'a': 1}),
      );
      expect(decodeBackendBody(http.Response('nope', 200)), isNull);
      expect(
        decodeBackendBody(
          http.Response.bytes(
            <int>[0xff, 0xfe],
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          ),
        ),
        isNull,
      );
    });
  });
}
