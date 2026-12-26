import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/backend_scanned_menu_classifier.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/utils/constants.dart';

import '../../fakes/fake_transport_exceptions.dart';
import 'scanned_menu_classifier_contract.dart';

/// The backend base every test uses unless it is exercising the URL
/// composition itself.
final Uri _base = Uri.parse('https://api.ketoclub.test');

/// When the fake server says it read a scan.
final DateTime _readAt = DateTime.utc(2026, 10, 8, 12);

/// A JPEG photograph and a PDF, in that order.
final ScannedMenu _twoPages = ScannedMenu(
  pages: <ScannedPage>[
    ScannedPage(
      mimeType: ScannedPage.jpeg,
      bytes: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x00]),
    ),
    ScannedPage(
      mimeType: ScannedPage.pdf,
      bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 menu')),
    ),
  ],
);

/// Options that differ from the defaults in every verdict-shaping field.
const ClassificationOptions _steered = ClassificationOptions(
  estimationConsentGiven: true,
  netCarbLimitGrams: 9,
  dietaryConstraints: <String>[dairyFreeConstraint],
);

/// The menu a server reads from [pageCount] pages: one dish per page,
/// addressed to [source].
Menu _menuOf(int pageCount, {MenuSource source = MenuSource.scan}) => Menu(
  venueRef: VenueRef(source: source, platformId: 'a1b2c3d4'),
  currency: 'ILS',
  fetchedAt: _readAt,
  categories: <MenuCategory>[
    MenuCategory(
      id: 'scanned',
      name: 'Scanned',
      dishes: <Dish>[
        for (var i = 1; i <= pageCount; i++)
          Dish(
            id: 's$i',
            name: 'Dish on page $i',
            description: '',
            price: 0,
            options: const <DishOption>[],
            page: i,
          ),
      ],
    ),
  ],
);

/// An analysis of [menu]'s dishes, every one green, under [options],
/// stamped [engine].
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
  analysedAt: _readAt,
  options: options,
  schemaVersion: 1,
);

/// The success body `POST /v1/scan` answers for [menu] and [analysis].
String _readBody(Menu menu, MenuAnalysed analysis) => jsonEncode(
  <String, Object?>{'menu': menu.toJson(), 'analysis': analysis.toJson()},
);

/// A fake server's handler that reads one dish per page it is sent, under
/// the options it is sent, as `POST /v1/scan` does.
Future<http.Response> _echo(http.Request request) async {
  final body = jsonDecode(request.body) as Map<String, Object?>;
  final pages = body['pages']! as List<Object?>;
  final options = AnalysisOptionsSnapshot.tryFrom(
    body['options']! as Map<String, Object?>,
  );
  final menu = _menuOf(pages.length);
  return http.Response(
    _readBody(menu, _analysisOf(menu, options: options)),
    200,
  );
}

/// A backend error body naming [reason] with [statusCode].
String _errorBody(String reason, int statusCode) =>
    jsonEncode(<String, Object?>{'reason': reason, 'status_code': statusCode});

/// Builds a classifier over [transport].
BackendScannedMenuClassifier _build(
  http.Client transport, {
  Uri? baseUrl,
  bool noBase = false,
  String? photosProvider,
  Duration timeout = const Duration(seconds: 120),
}) => BackendScannedMenuClassifier(
  client: transport,
  baseUrl: noBase ? null : (baseUrl ?? _base),
  timeout: timeout,
  photosProvider: photosProvider == null ? null : () async => photosProvider,
);

/// Builds a classifier whose server always answers [body] with [status].
BackendScannedMenuClassifier _answering(String body, int status) =>
    _build(MockClient((_) async => http.Response(body, status)));

/// A classifier whose transport records every request into [requests]
/// and answers through [_echo].
BackendScannedMenuClassifier _recording(
  List<http.Request> requests, {
  Uri? baseUrl,
}) => _build(
  MockClient((request) async {
    requests.add(request);
    return await _echo(request);
  }),
  baseUrl: baseUrl,
);

/// Classifies [_twoPages] with the default options.
Future<ScannedMenuResult> _classify(BackendScannedMenuClassifier classifier) =>
    classifier.classify(_twoPages, options: const ClassificationOptions());

void main() {
  runScannedMenuClassifierContract(
    'BackendScannedMenuClassifier',
    () => _build(MockClient(_echo)),
  );
  runScannedMenuClassifierContract(
    'BackendScannedMenuClassifier (not configured)',
    () => _build(MockClient(_echo), noBase: true),
  );

  group('BackendScannedMenuClassifier without a request', () {
    test('no backend: notConfigured, no I/O, no announcement', () async {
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
        _twoPages,
        options: ClassificationOptions(onEngineStarted: heard.add),
      );

      // Assert
      expect(
        result,
        equals(
          const ScannedMenuFailed(
            reason: MenuAnalysisFailureReason.notConfigured,
          ),
        ),
      );
      expect(requests, equals(0));
      expect(heard, isEmpty);
    });

    test('an empty scan: noDishesFound, no I/O, no announcement', () async {
      // Arrange
      var requests = 0;
      final heard = <ClassifyingEngine>[];
      final classifier = _build(
        MockClient((_) async {
          requests++;
          return http.Response('{}', 200);
        }),
      );

      // Act
      final result = await classifier.classify(
        ScannedMenu(pages: const <ScannedPage>[]),
        options: ClassificationOptions(onEngineStarted: heard.add),
      );

      // Assert
      expect(
        result,
        equals(
          const ScannedMenuFailed(
            reason: MenuAnalysisFailureReason.noDishesFound,
          ),
        ),
      );
      expect(requests, equals(0));
      expect(heard, isEmpty);
    });
  });

  group('BackendScannedMenuClassifier request', () {
    test('posts all pages once to {base}/v1/scan', () async {
      // Arrange
      final requests = <http.Request>[];
      final classifier = _recording(
        requests,
        baseUrl: Uri.parse('https://api.ketoclub.test/'),
      );

      // Act
      await _classify(classifier);

      // Assert
      expect(requests, hasLength(1));
      expect(requests.single.method, equals('POST'));
      expect(
        requests.single.url,
        equals(Uri.parse('https://api.ketoclub.test/v1/scan')),
      );
    });

    test('the body is exactly {pages, options}, each page {mimeType, '
        'data} in base64, in order', () async {
      // Arrange
      final requests = <http.Request>[];
      final classifier = _recording(requests);

      // Act
      await classifier.classify(_twoPages, options: _steered);

      // Assert
      final body = jsonDecode(requests.single.body) as Map<String, Object?>;
      expect(body.keys, unorderedEquals(<String>['pages', 'options']));
      expect(
        body['pages'],
        equals(<Object?>[
          <String, Object?>{
            'mimeType': 'image/jpeg',
            'data': base64Encode(_twoPages.pages[0].bytes),
          },
          <String, Object?>{
            'mimeType': 'application/pdf',
            'data': base64Encode(_twoPages.pages[1].bytes),
          },
        ]),
      );
      expect(
        body['options'],
        equals(<String, Object?>{
          'netCarbLimitGrams': 9,
          'dietaryConstraints': <Object?>[dairyFreeConstraint],
        }),
      );
    });

    test('the body names the company the app says receives the photographs, '
        'and nothing else is new (D107)', () async {
      // Arrange
      final requests = <http.Request>[];
      final classifier = _build(
        MockClient((request) async {
          requests.add(request);
          return await _echo(request);
        }),
        photosProvider: 'Example AI',
      );

      // Act
      await classifier.classify(_twoPages, options: _steered);

      // Assert
      final body = jsonDecode(requests.single.body) as Map<String, Object?>;
      expect(
        body.keys,
        unorderedEquals(<String>['pages', 'options', 'provider']),
      );
      expect(body['provider'], 'Example AI');
    });

    test('sends the JSON content type and never '
        'Authorization', () async {
      // Arrange
      final requests = <http.Request>[];
      final classifier = _recording(requests);

      // Act
      await _classify(classifier);

      // Assert
      final headers = requests.single.headers;
      expect(headers['Content-Type'], startsWith('application/json'));
      expect(
        headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('authorization')),
      );
    });

    test('announces no engine: the server answers for the reader and '
        'Keton together', () async {
      // Arrange
      final heard = <ClassifyingEngine>[];
      final gate = Completer<http.Response>();
      final classifier = _build(MockClient((_) => gate.future));

      // Act
      final pending = classifier.classify(
        _twoPages,
        options: ClassificationOptions(onEngineStarted: heard.add),
      );

      // Assert
      expect(heard, isEmpty);
      gate.complete(http.Response('{}', 200));
      await pending;
      expect(heard, isEmpty);
    });
  });

  group('BackendScannedMenuClassifier success', () {
    test("returns the server's menu and analysis as one read", () async {
      // Arrange
      final menu = _menuOf(2);
      final analysis = _analysisOf(menu, options: _steered.snapshot);
      final classifier = _answering(_readBody(menu, analysis), 200);

      // Act
      final result = await classifier.classify(_twoPages, options: _steered);

      // Assert
      expect(result, isA<ScannedMenuRead>());
      final read = result as ScannedMenuRead;
      expect(read.analysis, equals(analysis));
      expect(read.menu.toJson(), equals(menu.toJson()));
      expect(read.menu.allDishes.map((dish) => dish.page), equals(<int>[1, 2]));
      // No `tooSmallPages` from the server: no page is too small.
      expect(read.tooSmallPages, isEmpty);
    });

    test('carries the pages the server found too small (#565)', () async {
      // Arrange
      final menu = _menuOf(2);
      final analysis = _analysisOf(menu);
      final body = jsonEncode(<String, Object?>{
        'menu': menu.toJson(),
        'analysis': analysis.toJson(),
        'tooSmallPages': <int>[2],
      });

      // Act
      final result = await _classify(_answering(body, 200));

      // Assert
      expect(result, isA<ScannedMenuRead>());
      final read = result as ScannedMenuRead;
      expect(read.tooSmallPages, equals(<int>[2]));
      expect(read.menu.allDishes, hasLength(2));
      expect(
        read,
        equals(
          ScannedMenuRead(
            menu: read.menu,
            analysis: read.analysis,
            tooSmallPages: const <int>[2],
          ),
        ),
      );
      expect(
        read,
        isNot(equals(ScannedMenuRead(menu: read.menu, analysis: analysis))),
      );
    });

    test('carries the pages nothing was read from (#565)', () async {
      // Arrange
      final menu = _menuOf(1);
      final body = jsonEncode(<String, Object?>{
        'menu': menu.toJson(),
        'analysis': _analysisOf(menu).toJson(),
        'unreadPages': <int>[2],
      });

      // Act
      final result = await _classify(_answering(body, 200));

      // Assert
      final read = result as ScannedMenuRead;
      expect(read.unreadPages, equals(<int>[2]));
      expect(read.tooSmallPages, isEmpty);
      expect(
        read,
        isNot(
          equals(ScannedMenuRead(menu: read.menu, analysis: read.analysis)),
        ),
      );
      expect(
        read.hashCode,
        ScannedMenuRead(
          menu: read.menu,
          analysis: read.analysis,
          unreadPages: const <int>[2],
        ).hashCode,
      );
    });

    test('carries the pages a dish may be missing from (D106)', () async {
      // Arrange
      final menu = _menuOf(1);
      final body = jsonEncode(<String, Object?>{
        'menu': menu.toJson(),
        'analysis': _analysisOf(menu).toJson(),
        'doubtfulPages': <int>[1, 9],
      });

      // Act
      final result = await _classify(_answering(body, 200));

      // Assert
      final read = result as ScannedMenuRead;
      expect(read.doubtfulPages, equals(<int>[1]));
      expect(
        read,
        isNot(
          equals(ScannedMenuRead(menu: read.menu, analysis: read.analysis)),
        ),
      );
      expect(
        read.hashCode,
        ScannedMenuRead(
          menu: read.menu,
          analysis: read.analysis,
          doubtfulPages: const <int>[1],
        ).hashCode,
      );
    });

    test('a page list keeps the pages of the scan, ascending, once', () {
      // Assert
      expect(
        BackendScannedMenuClassifier.scanPagesFrom(<Object?>[
          3,
          1,
          3,
          0,
          7,
          -1,
          '2',
          2.0,
          null,
        ], 3),
        equals(<int>[1, 3]),
      );
      for (final raw in <Object?>[null, 'page 2', 2, <String, Object?>{}]) {
        expect(BackendScannedMenuClassifier.scanPagesFrom(raw, 3), isEmpty);
      }
    });

    // D33 (#506, #507): the server reads the pages itself and classifies
    // them like a paste, so a 200 may carry Keton's analysis or its rules'.
    const engines = <String, AnalysisEngine>{
      "Keton's analysis": ModelEngine(model: 'keton', version: '0.4'),
      "the server's rules": RulesEngine(
        reason: MenuAnalysisFailureReason.rateLimited,
      ),
    };
    for (final MapEntry(key: label, value: engine) in engines.entries) {
      test('a 200 with $label is a read, kept as stamped', () async {
        // Arrange
        final menu = _menuOf(2);
        final analysis = _analysisOf(menu, engine: engine);
        final classifier = _answering(_readBody(menu, analysis), 200);

        // Act
        final result = await _classify(classifier);

        // Assert
        expect(result, isA<ScannedMenuRead>());
        expect((result as ScannedMenuRead).analysis.engine, equals(engine));
        expect(result.menu.allDishes.map((dish) => dish.page), [1, 2]);
      });
    }

    final menu = _menuOf(2);
    final analysis = _analysisOf(menu);
    final unreadable = <String, String>{
      'a non-JSON body': 'not json',
      'a JSON array': '[]',
      'no menu': jsonEncode(<String, Object?>{'analysis': analysis.toJson()}),
      'no analysis': jsonEncode(<String, Object?>{'menu': menu.toJson()}),
      'a malformed menu': jsonEncode(<String, Object?>{
        'menu': <String, Object?>{'venueRef': 3},
        'analysis': analysis.toJson(),
      }),
      'a malformed analysis': jsonEncode(<String, Object?>{
        'menu': menu.toJson(),
        'analysis': <String, Object?>{'dishes': 'none'},
      }),
      'a menu not addressed to a scan': _readBody(
        _menuOf(2, source: MenuSource.wolt),
        analysis,
      ),
      'an analysis naming a dish the menu lacks': _readBody(
        _menuOf(1),
        analysis,
      ),
    };
    for (final MapEntry(key: label, value: body) in unreadable.entries) {
      test('a 200 with $label is badResponse', () async {
        // Arrange
        final classifier = _answering(body, 200);

        // Act
        final result = await _classify(classifier);

        // Assert
        expect(
          result,
          equals(
            const ScannedMenuFailed(
              reason: MenuAnalysisFailureReason.badResponse,
            ),
          ),
        );
      });
    }
  });

  group('BackendScannedMenuClassifier error bodies', () {
    const named = <(String, int, MenuAnalysisFailureReason)>[
      ('notConfigured', 503, MenuAnalysisFailureReason.notConfigured),
      ('offline', 502, MenuAnalysisFailureReason.offline),
      ('timeout', 504, MenuAnalysisFailureReason.timeout),
      ('rateLimited', 429, MenuAnalysisFailureReason.rateLimited),
      ('badResponse', 502, MenuAnalysisFailureReason.badResponse),
      ('unavailable', 503, MenuAnalysisFailureReason.unavailable),
      ('noDishesFound', 422, MenuAnalysisFailureReason.noDishesFound),
      // Pages in English, or in another script such as a Russian PDF
      // (D40, #632, R5 T5): the notice, not "check the photos".
      (
        'unsupportedLanguage',
        422,
        MenuAnalysisFailureReason.unsupportedLanguage,
      ),
      ('otherLanguage', 422, MenuAnalysisFailureReason.otherLanguage),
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
        final result = await _classify(classifier);

        // Assert
        expect(result, equals(ScannedMenuFailed(reason: reason)));
      });
    }

    test('422 tooSmall is noDishesFound with its problem and the pages it '
        'names, within the scan (#588)', () async {
      // Arrange: page 7 is no page of a two-page scan.
      final classifier = _answering(
        jsonEncode(<String, Object?>{
          'reason': 'tooSmall',
          'status_code': 422,
          'tooSmallPages': <int>[2, 7],
          'unreadPages': <int>[1],
        }),
        422,
      );

      // Act
      final result = await _classify(classifier);

      // Assert
      expect(
        result,
        equals(
          const ScannedMenuFailed(
            reason: MenuAnalysisFailureReason.noDishesFound,
            problem: ScanReadProblem.tooSmall,
            tooSmallPages: <int>[2],
            unreadPages: <int>[1],
          ),
        ),
      );
      expect(result.toString(), contains('tooSmall'));
    });

    test('422 noText is noDishesFound with its problem (#588)', () async {
      // Arrange
      final classifier = _answering(_errorBody('noText', 422), 422);

      // Act
      final result = await _classify(classifier);

      // Assert
      expect(
        result,
        equals(
          const ScannedMenuFailed(
            reason: MenuAnalysisFailureReason.noDishesFound,
            problem: ScanReadProblem.noText,
          ),
        ),
      );
      expect(
        result,
        isNot(
          equals(
            const ScannedMenuFailed(
              reason: MenuAnalysisFailureReason.noDishesFound,
            ),
          ),
        ),
      );
    });

    for (final (said, problem) in <(Object?, ScanReadProblem?)>[
      (true, ScanReadProblem.notAMenu),
      (null, null),
      ('yes', null),
    ]) {
      test(
        '422 noDishesFound with notAMenu $said is $problem (D111)',
        () async {
          // Arrange
          final classifier = _answering(
            jsonEncode(<String, Object?>{
              'reason': 'noDishesFound',
              'status_code': 422,
              'notAMenu': ?said,
            }),
            422,
          );

          // Act
          final result = await _classify(classifier);

          // Assert
          expect(
            result,
            equals(
              ScannedMenuFailed(
                reason: MenuAnalysisFailureReason.noDishesFound,
                problem: problem,
              ),
            ),
          );
        },
      );
    }

    test('tooSmall on a status other than 422 is not a read problem: at a '
        'server error, the server is unavailable (issue #608)', () async {
      // Arrange
      final classifier = _answering(_errorBody('tooSmall', 502), 502);

      // Act
      final result = await _classify(classifier);

      // Assert
      expect(
        result,
        equals(
          const ScannedMenuFailed(
            reason: MenuAnalysisFailureReason.unavailable,
          ),
        ),
      );
    });

    // A server error naming nothing this client trusts: the server answered
    // that it cannot work now, never "could not be reached" (issue #608).
    // The Scan tab offers a retry for both.
    final serverErrors = <String, (String, int)>{
      'client-only backendUnreachable': (
        _errorBody('backendUnreachable', 502),
        502,
      ),
      'a non-JSON body': ('<html>Bad gateway</html>', 502),
      'an empty 503': ('{}', 503),
    };
    for (final MapEntry(key: label, value: (body, status))
        in serverErrors.entries) {
      test('$label at $status is unavailable (issue #608)', () async {
        // Arrange
        final classifier = _answering(body, status);

        // Act
        final result = await _classify(classifier);

        // Assert
        expect(
          result,
          equals(
            const ScannedMenuFailed(
              reason: MenuAnalysisFailureReason.unavailable,
            ),
          ),
        );
      });
    }

    final untrusted = <String, (String, int)>{
      "FastAPI's 422 detail": ('{"detail": []}', 422),
      'a non-JSON 404': ('<html>Not Found</html>', 404),
      'a missing route (404 detail)': ('{"detail": "Not Found"}', 404),
      'a refused request (400)': (_errorBody('badResponse', 400), 400),
    };
    for (final MapEntry(key: label, value: (body, status))
        in untrusted.entries) {
      test('$label is backendUnreachable, so the device reads the pages '
          '(issue #471)', () async {
        // Arrange
        final classifier = _answering(body, status);

        // Act
        final result = await _classify(classifier);

        // Assert
        expect(
          result,
          equals(
            const ScannedMenuFailed(
              reason: MenuAnalysisFailureReason.backendUnreachable,
            ),
          ),
        );
      });
    }
  });

  group('BackendScannedMenuClassifier transport failures', () {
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
        final result = await _classify(classifier);

        // Assert
        expect(
          result,
          equals(
            const ScannedMenuFailed(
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
      final result = await _classify(classifier);

      // Assert
      expect(
        result,
        equals(
          const ScannedMenuFailed(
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
      final result = await _classify(classifier);

      // Assert
      expect(
        result,
        equals(
          const ScannedMenuFailed(reason: MenuAnalysisFailureReason.timeout),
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
        ScannedMenuResult? result;

        // Act
        unawaited(_classify(classifier).then((value) => result = value));
        async.elapse(const Duration(seconds: 29));

        // Assert
        expect(result, isNull);
        async.elapse(const Duration(seconds: 1));
        expect(
          result,
          equals(
            const ScannedMenuFailed(reason: MenuAnalysisFailureReason.timeout),
          ),
        );
      });
    });

    test('the default timeout is the analysis request budget', () {
      // Arrange & Act
      final classifier = BackendScannedMenuClassifier(
        client: MockClient(_echo),
        baseUrl: _base,
      );

      // Assert
      expect(classifier.timeout, equals(analysisRequestTimeout));
      expect(classifier.baseUrl, equals(_base));
    });
  });
  group('BackendScannedMenuClassifier improvement (issue #568)', () {
    /// A success body for a one-page read, with [improvement] beside it
    /// when given.
    String bodyWith(Object? improvement) {
      final menu = _menuOf(1);
      return jsonEncode(<String, Object?>{
        'menu': menu.toJson(),
        'analysis': _analysisOf(menu).toJson(),
        'improvement': ?improvement,
      });
    }

    test('no improvement field: the read names none', () async {
      // Act
      final result = await _classify(_answering(bodyWith(null), 200));

      // Assert
      expect((result as ScannedMenuRead).improvement, isNull);
    });

    test('an improvement field: the read carries its id', () async {
      // Act
      final result = await _classify(
        _answering(
          bodyWith(<String, Object?>{
            'id': 'job-1',
            'state': 'queued',
            'kind': 'dishes',
          }),
          200,
        ),
      );

      // Assert
      expect(
        (result as ScannedMenuRead).improvement,
        const ScanImprovementTicket(id: 'job-1'),
      );
    });

    test('an improvement this app cannot follow is ignored', () async {
      for (final bad in <Object>[
        'job-1',
        <String, Object?>{'state': 'queued'},
        <String, Object?>{'id': '  ', 'kind': 'dishes'},
        <String, Object?>{'id': 7, 'kind': 'dishes'},
        <String, Object?>{'id': 'job-1', 'state': 'queued'},
        <String, Object?>{'id': 'job-1', 'kind': 'something new'},
      ]) {
        // Act
        final result = await _classify(_answering(bodyWith(bad), 200));

        // Assert
        expect(result, isA<ScannedMenuRead>(), reason: '$bad');
        expect((result as ScannedMenuRead).improvement, isNull);
      }
    });

    test('a ticket is equal by id and named in toString', () {
      const ticket = ScanImprovementTicket(id: 'job-1');
      expect(ticket, const ScanImprovementTicket(id: 'job-1'));
      expect(
        ticket.hashCode,
        const ScanImprovementTicket(id: 'job-1').hashCode,
      );
      expect(ticket, isNot(const ScanImprovementTicket(id: 'job-2')));
      expect(ticket.toString(), 'ScanImprovementTicket(job-1)');
      final menu = _menuOf(1);
      final analysis = _analysisOf(menu);
      expect(
        ScannedMenuRead(menu: menu, analysis: analysis, improvement: ticket),
        isNot(ScannedMenuRead(menu: menu, analysis: analysis)),
      );
    });
  });
}
