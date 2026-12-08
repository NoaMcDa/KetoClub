import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/backend_menu_classifier.dart';
import 'package:ketoclub/services/classifier/scan_improvement_client.dart';

import '../../fakes/fake_install_id_store.dart';
import '../../fakes/fake_transport_exceptions.dart';

/// The backend base every test uses.
final Uri _base = Uri.parse('https://api.ketoclub.test');

/// The install id the fake store answers with.
const String _installId = '0123456789abcdef0123456789abcdef';

/// The job every test asks about.
const String _jobId = 'job-7f3a';

/// A better reading of a scan with two dishes, addressed to [source].
Menu _menu({MenuSource source = MenuSource.scan}) => Menu(
  venueRef: VenueRef(source: source, platformId: 'feedbeef'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12, 7),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'scanned',
      name: 'Scanned',
      dishes: <Dish>[
        Dish(
          id: 's1',
          name: 'Invented steak',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
        Dish(
          id: 's2',
          name: 'Invented salad',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// A green analysis of [menu], with one verdict for [extraDishId] too when
/// given, a dish the menu does not have.
MenuAnalysed _analysisOf(Menu menu, {String? extraDishId}) => MenuAnalysed(
  dishes: <AnalysedDish>[
    for (final dish in menu.allDishes)
      AnalysedDish(
        dishId: dish.id,
        name: dish.name,
        verdict: DishVerdict.orderAsIs,
        why: 'Placed by the server.',
      ),
    if (extraDishId != null)
      AnalysedDish(
        dishId: extraDishId,
        name: 'Ghost',
        verdict: DishVerdict.orderAsIs,
        why: 'Not on the menu.',
      ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '0.4'),
  analysedAt: DateTime.utc(2026, 12, 7),
  schemaVersion: 1,
);

/// A `done` answer carrying [menu] and [analysis].
Map<String, Object?> _doneWith(Menu menu, MenuAnalysed analysis) =>
    <String, Object?>{
      'state': 'done',
      'pagesDone': 2,
      'pagesTotal': 2,
      'keptFirst': false,
      'result': <String, Object?>{
        'menu': menu.toJson(),
        'analysis': analysis.toJson(),
      },
    };

/// A client whose server answers [body] (JSON-encoded unless a string)
/// with [status], recording each request into [requests] when given.
BackendScanImprovementClient _answering(
  Object body, {
  int status = 200,
  List<http.Request>? requests,
}) => BackendScanImprovementClient(
  client: MockClient((request) async {
    requests?.add(request);
    return http.Response(
      body is String ? body : jsonEncode(body),
      status,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }),
  baseUrl: _base,
  installIdStore: FakeInstallIdStore(installId: _installId),
);

void main() {
  group('BackendScanImprovementClient request', () {
    test('one GET to the job route with the install id only', () async {
      // Arrange
      final requests = <http.Request>[];
      final client = _answering(<String, Object?>{
        'state': 'queued',
        'pagesDone': 0,
        'pagesTotal': 2,
      }, requests: requests);

      // Act
      await client.check(_jobId);

      // Assert
      expect(requests, hasLength(1));
      final request = requests.single;
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        'https://api.ketoclub.test/v1/scan/improvements/job-7f3a',
      );
      expect(request.headers[backendInstallIdHeader], _installId);
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(request.body, isEmpty);
    });

    test('an id with a slash stays one path segment', () async {
      // Arrange
      final requests = <http.Request>[];
      final client = _answering(<String, Object?>{
        'state': 'failed',
      }, requests: requests);

      // Act
      await client.check('a/b');

      // Assert
      expect(requests.single.url.pathSegments.last, 'a/b');
      expect(requests.single.url.pathSegments, hasLength(4));
    });

    test('no backend: notConfigured, no request, no install id', () async {
      // Arrange
      var requests = 0;
      final store = FakeInstallIdStore();
      final client = BackendScanImprovementClient(
        client: MockClient((_) async {
          requests++;
          return http.Response('{}', 200);
        }),
        baseUrl: null,
        installIdStore: store,
      );

      // Act
      final status = await client.check(_jobId);

      // Assert
      expect(
        status,
        const ScanImprovementCheckFailed(
          reason: ScanImprovementCheckFailure.notConfigured,
        ),
      );
      expect(requests, 0);
      expect(store.calls, 0);
    });
  });

  group('BackendScanImprovementClient states', () {
    test('queued reads as pending, not running', () async {
      // Act
      final status = await _answering(<String, Object?>{
        'state': 'queued',
        'pagesDone': 0,
        'pagesTotal': 3,
      }).check(_jobId);

      // Assert
      expect(
        status,
        const ScanImprovementPending(
          running: false,
          pagesDone: 0,
          pagesTotal: 3,
        ),
      );
    });

    test('running reads as pending with its page counts', () async {
      // Act
      final status = await _answering(<String, Object?>{
        'state': 'running',
        'pagesDone': 1,
        'pagesTotal': 3,
      }).check(_jobId);

      // Assert
      expect(
        status,
        const ScanImprovementPending(
          running: true,
          pagesDone: 1,
          pagesTotal: 3,
        ),
      );
    });

    test('running with no page counts reads them as zero', () async {
      // Act
      final status = await _answering(<String, Object?>{'state': 'running'})
          .check(_jobId);

      // Assert
      expect(
        status,
        const ScanImprovementPending(
          running: true,
          pagesDone: 0,
          pagesTotal: 0,
        ),
      );
    });

    test('done with keptFirst is the first reading kept', () async {
      // Act
      final status = await _answering(<String, Object?>{
        'state': 'done',
        'pagesDone': 2,
        'pagesTotal': 2,
        'keptFirst': true,
      }).check(_jobId);

      // Assert
      expect(status, const ScanImprovementKeptFirst());
    });

    test('done with a result is the better reading', () async {
      // Arrange
      final menu = _menu();
      final analysis = _analysisOf(menu);

      // Act
      final status = await _answering(_doneWith(menu, analysis)).check(_jobId);

      // Assert
      expect(status, ScanImprovementImproved(menu: menu, analysis: analysis));
    });

    test('failed is the job failed', () async {
      // Act
      final status = await _answering(<String, Object?>{
        'state': 'failed',
        'pagesDone': 1,
        'pagesTotal': 2,
      }).check(_jobId);

      // Assert
      expect(status, const ScanImprovementJobFailed());
    });

    test('404 is a job the server does not know', () async {
      // Act
      final status = await _answering(<String, Object?>{
        'detail': 'Not Found',
      }, status: 404).check(_jobId);

      // Assert
      expect(status, const ScanImprovementUnknown());
    });
  });

  group('BackendScanImprovementClient failures', () {
    Future<void> expectFailure(
      ScanImprovementClient client,
      ScanImprovementCheckFailure reason,
    ) async {
      expect(
        await client.check(_jobId),
        ScanImprovementCheckFailed(reason: reason),
      );
    }

    test('429 is rateLimited', () async {
      await expectFailure(
        _answering(<String, Object?>{'reason': 'rateLimited'}, status: 429),
        ScanImprovementCheckFailure.rateLimited,
      );
    });

    test('500 and 503 are serverError', () async {
      await expectFailure(
        _answering('oops', status: 500),
        ScanImprovementCheckFailure.serverError,
      );
      await expectFailure(
        _answering(<String, Object?>{'reason': 'unavailable'}, status: 503),
        ScanImprovementCheckFailure.serverError,
      );
    });

    test('a body that is not JSON is badResponse', () async {
      await expectFailure(
        _answering('<html>'),
        ScanImprovementCheckFailure.badResponse,
      );
    });

    test('a JSON list is badResponse', () async {
      await expectFailure(
        _answering(<Object?>[1, 2]),
        ScanImprovementCheckFailure.badResponse,
      );
    });

    test('an unknown state is badResponse', () async {
      await expectFailure(
        _answering(<String, Object?>{'state': 'sleeping'}),
        ScanImprovementCheckFailure.badResponse,
      );
    });

    test('done with no keptFirst is badResponse', () async {
      await expectFailure(
        _answering(<String, Object?>{'state': 'done'}),
        ScanImprovementCheckFailure.badResponse,
      );
    });

    test('done, not kept, with no result is badResponse', () async {
      await expectFailure(
        _answering(<String, Object?>{'state': 'done', 'keptFirst': false}),
        ScanImprovementCheckFailure.badResponse,
      );
    });

    test('a result with no analysis is badResponse', () async {
      await expectFailure(
        _answering(<String, Object?>{
          'state': 'done',
          'keptFirst': false,
          'result': <String, Object?>{'menu': _menu().toJson()},
        }),
        ScanImprovementCheckFailure.badResponse,
      );
    });

    test('a result whose menu does not parse is badResponse', () async {
      await expectFailure(
        _answering(<String, Object?>{
          'state': 'done',
          'keptFirst': false,
          'result': <String, Object?>{
            'menu': <String, Object?>{'nope': true},
            'analysis': _analysisOf(_menu()).toJson(),
          },
        }),
        ScanImprovementCheckFailure.badResponse,
      );
    });

    test('a platform menu judged again (D38) is a result too', () async {
      // The second pass over a long menu's dishes answers on this route
      // with the menu it judged, whatever its source; the menu controller
      // checks it against the menu it shows.
      final menu = _menu(source: MenuSource.wolt);
      final analysis = _analysisOf(menu);

      final status = await _answering(_doneWith(menu, analysis)).check(_jobId);

      expect(status, ScanImprovementImproved(menu: menu, analysis: analysis));
    });

    test('a verdict naming a dish not on the menu is badResponse', () async {
      final menu = _menu();
      await expectFailure(
        _answering(_doneWith(menu, _analysisOf(menu, extraDishId: 'zz'))),
        ScanImprovementCheckFailure.badResponse,
      );
    });

    test('a transport exception is backendUnreachable', () async {
      final client = BackendScanImprovementClient(
        client: MockClient((_) async => throw http.ClientException('down')),
        baseUrl: _base,
        installIdStore: FakeInstallIdStore(installId: _installId),
      );
      await expectFailure(
        client,
        ScanImprovementCheckFailure.backendUnreachable,
      );
    });

    test('an exception IOClient lets through is backendUnreachable', () async {
      final client = BackendScanImprovementClient(
        client: MockClient((_) async => throw const FakeSocketException()),
        baseUrl: _base,
        installIdStore: FakeInstallIdStore(installId: _installId),
      );
      await expectFailure(
        client,
        ScanImprovementCheckFailure.backendUnreachable,
      );
    });

    test('a request past the timeout is timeout', () {
      fakeAsync((async) {
        // Arrange
        final never = Completer<http.Response>();
        final client = BackendScanImprovementClient(
          client: MockClient((_) => never.future),
          baseUrl: _base,
          installIdStore: FakeInstallIdStore(installId: _installId),
          timeout: const Duration(seconds: 5),
        );
        ScanImprovementStatus? status;

        // Act
        unawaited(client.check(_jobId).then((value) => status = value));
        async.elapse(const Duration(seconds: 6));

        // Assert
        expect(
          status,
          const ScanImprovementCheckFailed(
            reason: ScanImprovementCheckFailure.timeout,
          ),
        );
      });
    });

    test('every failure reason is its own', () {
      expect(
        ScanImprovementCheckFailure.values.toSet(),
        hasLength(ScanImprovementCheckFailure.values.length),
      );
      expect(ScanImprovementCheckFailure.values, hasLength(6));
    });
  });

  group('NoScanImprovementClient', () {
    test('answers notConfigured', () async {
      expect(
        await const NoScanImprovementClient().check(_jobId),
        const ScanImprovementCheckFailed(
          reason: ScanImprovementCheckFailure.notConfigured,
        ),
      );
    });
  });

  group('ScanImprovementStatus values', () {
    test('equal by value and named in toString', () {
      const pending = ScanImprovementPending(
        running: true,
        pagesDone: 1,
        pagesTotal: 2,
      );
      final menu = _menu();
      final analysis = _analysisOf(menu);
      final statuses = <ScanImprovementStatus>[
        pending,
        const ScanImprovementPending(
          running: false,
          pagesDone: 0,
          pagesTotal: 2,
        ),
        ScanImprovementImproved(menu: menu, analysis: analysis),
        const ScanImprovementKeptFirst(),
        const ScanImprovementJobFailed(),
        const ScanImprovementUnknown(),
        const ScanImprovementCheckFailed(
          reason: ScanImprovementCheckFailure.timeout,
        ),
      ];
      for (final (i, a) in statuses.indexed) {
        for (final (j, b) in statuses.indexed) {
          expect(a == b, i == j, reason: '$a vs $b');
        }
        expect(a.toString(), isNotEmpty);
      }
      expect(
        pending.hashCode,
        const ScanImprovementPending(
          running: true,
          pagesDone: 1,
          pagesTotal: 2,
        ).hashCode,
      );
      expect(pending.toString(), contains('running'));
      expect(
        ScanImprovementImproved(menu: menu, analysis: analysis).hashCode,
        ScanImprovementImproved(menu: menu, analysis: analysis).hashCode,
      );
      expect(
        const ScanImprovementKeptFirst().hashCode,
        const ScanImprovementKeptFirst().hashCode,
      );
      expect(
        const ScanImprovementJobFailed().hashCode,
        const ScanImprovementJobFailed().hashCode,
      );
      expect(
        const ScanImprovementUnknown().hashCode,
        const ScanImprovementUnknown().hashCode,
      );
      expect(
        const ScanImprovementCheckFailed(
          reason: ScanImprovementCheckFailure.timeout,
        ).hashCode,
        ScanImprovementCheckFailure.timeout.hashCode,
      );
    });
  });
}
