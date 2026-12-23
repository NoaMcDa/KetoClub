import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/menu/backend/backend_menu_adapter.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/utils/constants.dart';

import '../../../fakes/fake_connectivity.dart';
import '../../../fakes/fake_install_id_store.dart';
import '../../../fakes/fake_transport_exceptions.dart';
import '../platform_menu_adapter_contract.dart';

/// The backend every adapter under test talks to.
final Uri _base = Uri.parse('http://localhost:8000');

/// The install id the fake store answers with.
const String _installId = '0123456789abcdef0123456789abcdef';

const VenueRef _woltRef = VenueRef(
  source: MenuSource.wolt,
  platformId: 'inventa',
);

const VenueRef _tenbisRef = VenueRef(
  source: MenuSource.tenbis,
  platformId: '12345',
);

const VenueRef _websiteRef = VenueRef(
  source: MenuSource.website,
  platformId: 'https://example.co.il/menu',
);

/// A menu for [ref] as the backend writes it.
Menu _menu(VenueRef ref) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 10, 1, 12),
  venueName: 'Inventa',
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: 'Entrecote',
          description: 'With a green salad',
          price: 9800,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

/// An analysis made under [options] at [schemaVersion].
MenuAnalysed _analysis({
  AnalysisOptionsSnapshot? options,
  int schemaVersion = MenuAnalysed.currentSchemaVersion,
}) => MenuAnalysed(
  dishes: const <AnalysedDish>[
    AnalysedDish(
      dishId: 'd1',
      name: 'Entrecote',
      verdict: DishVerdict.orderAsIs,
      why: 'Meat and salad.',
    ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '0.4'),
  analysedAt: DateTime.utc(2026, 10, 1, 12, 1),
  options: options,
  schemaVersion: schemaVersion,
);

/// A 200 body carrying [menu] and [analysis] (raw JSON when given).
String _okBody(Menu menu, {Object? analysis}) => jsonEncode(<String, Object?>{
  'menu': menu.toJson(),
  'analysis': analysis is MenuAnalysed ? analysis.toJson() : analysis,
});

/// An error body as the backend writes it.
String _errorBody(String reason, int status) =>
    jsonEncode(<String, Object?>{'reason': reason, 'status_code': status});

/// The default options, with the analysis consent a website read needs
/// (D73).
const ClassificationOptions _allowed = ClassificationOptions(
  estimationConsentGiven: true,
);

BackendMenuAdapter _adapter({
  required http.Client client,
  Uri? baseUrl,
  bool noBase = false,
  FakeInstallIdStore? installIdStore,
  ClassificationOptions options = _allowed,
  Duration timeout = const Duration(seconds: 25),
  Connectivity? connectivity,
}) => BackendMenuAdapter(
  client: client,
  baseUrl: noBase ? null : (baseUrl ?? _base),
  installIdStore: installIdStore ?? FakeInstallIdStore(installId: _installId),
  readOptions: () async => options,
  timeout: timeout,
  connectivity: connectivity,
);

/// A client that answers every request with a valid menu for the ref the
/// request names, for the shared contract suite.
http.Client _echoClient(VenueRef ref) =>
    MockClient((request) async => http.Response(_okBody(_menu(ref)), 200));

/// A client answering [status] with [body], recording each request.
MockClient _answering(
  String body,
  int status, [
  List<http.Request>? requests,
]) => MockClient((request) async {
  requests?.add(request);
  return http.Response(body, status);
});

void main() {
  runPlatformMenuAdapterContract(
    'BackendMenuAdapter (website)',
    () => _adapter(
      client: _echoClient(
        // The server's normalised ref differs: the adapter re-addresses.
        const VenueRef(
          source: MenuSource.website,
          platformId: 'https://example.co.il/menu/',
        ),
      ),
    ),
    refItHandles: _websiteRef,
    refItRejects: _woltRef,
  );

  group('canHandle', () {
    test('is true for a website ref only: never Wolt or 10bis (D39)', () {
      final adapter = _adapter(client: _echoClient(_websiteRef));
      expect(adapter.source, MenuSource.website);
      expect(adapter.canHandle(_websiteRef), isTrue);
      expect(adapter.canHandle(_woltRef), isFalse);
      expect(adapter.canHandle(_tenbisRef), isFalse);
    });

    test('is true with no backend too: the adapter then says why nothing '
        'was read (D73)', () {
      final adapter = _adapter(client: _echoClient(_websiteRef), noBase: true);
      expect(adapter.canHandle(_websiteRef), isTrue);
    });

    test('is false for a scan ref', () {
      const scanRef = VenueRef(source: MenuSource.scan, platformId: 'ab12');
      final adapter = _adapter(client: _echoClient(scanRef));
      expect(adapter.canHandle(scanRef), isFalse);
    });
  });

  group('fetch without I/O', () {
    test(
      'no backend: websiteNoServer, no request, no install id (D73)',
      () async {
        final requests = <http.Request>[];
        final store = FakeInstallIdStore();
        final adapter = _adapter(
          client: _answering('', 200, requests),
          noBase: true,
          installIdStore: store,
        );

        final result = await adapter.fetch(_websiteRef);

        expect(
          result,
          const MenuFetchFailed(reason: MenuFetchFailureReason.websiteNoServer),
        );
        expect(requests, isEmpty);
        expect(store.calls, 0);
      },
    );

    test('without the analysis consent: websiteNoConsent, no request, no '
        'install id (D73)', () async {
      final requests = <http.Request>[];
      final store = FakeInstallIdStore();
      final adapter = _adapter(
        client: _answering('', 200, requests),
        installIdStore: store,
        options: const ClassificationOptions(),
      );

      final result = await adapter.fetch(_websiteRef);

      expect(
        result,
        const MenuFetchFailed(reason: MenuFetchFailureReason.websiteNoConsent),
      );
      expect(requests, isEmpty);
      expect(store.calls, 0);
    });

    test('a ref of another source is unsupportedSource, no request', () async {
      final requests = <http.Request>[];
      final adapter = _adapter(client: _answering('', 200, requests));

      final result = await adapter.fetch(_tenbisRef);

      expect(
        result,
        const MenuFetchFailed(reason: MenuFetchFailureReason.unsupportedSource),
      );
      expect(requests, isEmpty);
    });

    test('a website ref that is not an http(s) URL is unsupported', () async {
      final requests = <http.Request>[];
      final adapter = _adapter(client: _answering('', 200, requests));

      final result = await adapter.fetch(
        const VenueRef(
          source: MenuSource.website,
          platformId: 'ftp://example.co.il/menu',
        ),
      );

      expect(
        result,
        const MenuFetchFailed(reason: MenuFetchFailureReason.unsupportedSource),
      );
      expect(requests, isEmpty);
    });
  });

  group('website route request', () {
    test('POSTs the URL and the options as camelCase JSON', () async {
      final requests = <http.Request>[];
      const options = ClassificationOptions(
        estimationConsentGiven: true,
        netCarbLimitGrams: 10,
        dietaryConstraints: <String>[carnivoreOnlyConstraint],
      );
      final adapter = _adapter(
        client: _answering(_okBody(_menu(_websiteRef)), 200, requests),
        baseUrl: Uri.parse('http://localhost:8000/'),
        options: options,
      );

      await adapter.fetch(_websiteRef);

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.toString(), 'http://localhost:8000/v1/website-menu');
      expect(request.headers['Content-Type'], startsWith('application/json'));
      expect(request.headers[BackendMenuAdapter.installIdHeader], _installId);
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(jsonDecode(request.body), <String, Object?>{
        'url': 'https://example.co.il/menu',
        'options': <String, Object?>{
          'netCarbLimitGrams': 10,
          'dietaryConstraints': <String>[carnivoreOnlyConstraint],
        },
      });
    });
  });

  group('a 200 answer', () {
    test('is the menu, re-addressed to the ref, not fromCache', () async {
      const serverRef = VenueRef(
        source: MenuSource.website,
        platformId: 'https://example.co.il/menu/',
      );
      final adapter = _adapter(
        client: _answering(_okBody(_menu(serverRef)), 200),
      );

      final result = await adapter.fetch(_websiteRef);

      expect(result, isA<MenuFetched>());
      final fetched = result as MenuFetched;
      expect(fetched.menu.venueRef, _websiteRef);
      expect(fetched.menu.venueName, 'Inventa');
      expect(fetched.menu.categories, _menu(serverRef).categories);
      expect(fetched.menu.fetchedAt, DateTime.utc(2026, 10, 1, 12));
      expect(fetched.fromCache, isFalse, reason: 'the server cache is fresh');
      expect(fetched.staleReason, isNull);
    });

    test('carries an analysis made under the same options', () async {
      const options = ClassificationOptions(
        estimationConsentGiven: true,
        netCarbLimitGrams: 8,
        dietaryConstraints: <String>[dairyFreeConstraint],
      );
      final analysis = _analysis(options: options.snapshot);
      final adapter = _adapter(
        client: _answering(
          _okBody(_menu(_websiteRef), analysis: analysis),
          200,
        ),
        options: options,
      );

      final result = await adapter.fetch(_websiteRef);

      expect((result as MenuFetched).analysis, analysis);
    });

    test('carries the dishes job named beside a kept analysis (D38)', () async {
      final body = jsonDecode(
        _okBody(_menu(_websiteRef), analysis: _analysis()),
      ) as Map<String, Object?>;
      String fetchWith(Map<String, Object?> improvement) =>
          jsonEncode(<String, Object?>{...body, 'improvement': improvement});

      final dishes = await _adapter(
        client: _answering(
          fetchWith(<String, Object?>{'id': 'job-4', 'kind': 'dishes'}),
          200,
        ),
      ).fetch(_websiteRef);
      final pages = await _adapter(
        client: _answering(fetchWith(<String, Object?>{'id': 'job-5'}), 200),
      ).fetch(_websiteRef);
      final dropped = await _adapter(
        client: _answering(
          fetchWith(<String, Object?>{'id': 'job-6', 'kind': 'dishes'}),
          200,
        ),
        // The analysis is dropped under other options, so is its job.
        options: const ClassificationOptions(
          estimationConsentGiven: true,
          netCarbLimitGrams: 12,
        ),
      ).fetch(_websiteRef);

      expect((dishes as MenuFetched).dishesJob, 'job-4');
      expect((pages as MenuFetched).dishesJob, isNull);
      expect((dropped as MenuFetched).dishesJob, isNull);
      expect(
        dishes,
        isNot(MenuFetched(menu: dishes.menu, analysis: dishes.analysis)),
      );
    });

    test('accepts an analysis with no options under the defaults', () async {
      final analysis = _analysis();
      final adapter = _adapter(
        client: _answering(
          _okBody(_menu(_websiteRef), analysis: analysis),
          200,
        ),
      );

      final result = await adapter.fetch(_websiteRef);

      expect((result as MenuFetched).analysis, analysis);
    });

    test('reads an analysis stamped with the Keton model engine '
        '(issue #514)', () async {
      // The engine as the wire carries it, not built in Dart.
      final raw = _analysis().toJson()
        ..['engine'] = <String, Object?>{
          'kind': 'model',
          'model': 'keton',
          'version': '0.4',
        };
      final adapter = _adapter(
        client: _answering(_okBody(_menu(_websiteRef), analysis: raw), 200),
      );

      final result = await adapter.fetch(_websiteRef);

      final analysis = (result as MenuFetched).analysis;
      expect(analysis, isNotNull);
      expect(
        analysis!.engine,
        const ModelEngine(model: 'keton', version: '0.4'),
      );
      expect(analysis.dishes, _analysis().dishes);
    });

    test('drops an analysis made under another limit', () async {
      final adapter = _adapter(
        client: _answering(
          _okBody(
            _menu(_websiteRef),
            analysis: _analysis(
              options: const AnalysisOptionsSnapshot(netCarbLimitGrams: 6),
            ),
          ),
          200,
        ),
        options: const ClassificationOptions(
          estimationConsentGiven: true,
          netCarbLimitGrams: 12,
        ),
      );

      final result = await adapter.fetch(_websiteRef);

      expect((result as MenuFetched).analysis, isNull);
      expect(result.menu.venueRef, _websiteRef);
    });

    test('drops an analysis made under other constraints', () async {
      final adapter = _adapter(
        client: _answering(
          _okBody(
            _menu(_websiteRef),
            analysis: _analysis(
              options: const AnalysisOptionsSnapshot(netCarbLimitGrams: 6),
            ),
          ),
          200,
        ),
        options: const ClassificationOptions(
          estimationConsentGiven: true,
          dietaryConstraints: <String>[seedOilFreeConstraint],
        ),
      );

      final result = await adapter.fetch(_websiteRef);

      expect((result as MenuFetched).analysis, isNull);
    });

    test('drops an analysis at another schema version', () async {
      final adapter = _adapter(
        client: _answering(
          _okBody(
            _menu(_websiteRef),
            analysis: _analysis(
              options: const ClassificationOptions().snapshot,
              schemaVersion: MenuAnalysed.currentSchemaVersion + 1,
            ),
          ),
          200,
        ),
      );

      final result = await adapter.fetch(_websiteRef);

      expect((result as MenuFetched).analysis, isNull);
    });

    test('drops an unreadable analysis but keeps the menu', () async {
      final adapter = _adapter(
        client: _answering(
          _okBody(
            _menu(_websiteRef),
            analysis: <String, Object?>{'dishes': 'nope'},
          ),
          200,
        ),
      );

      final result = await adapter.fetch(_websiteRef);

      expect(result, isA<MenuFetched>());
      expect((result as MenuFetched).analysis, isNull);
    });

    test('with a null analysis is the menu alone', () async {
      final adapter = _adapter(
        client: _answering(_okBody(_menu(_websiteRef)), 200),
      );

      final result = await adapter.fetch(_websiteRef);

      expect((result as MenuFetched).analysis, isNull);
    });

    test('with an unreadable menu is platformChanged', () async {
      final adapter = _adapter(
        client: _answering(
          jsonEncode(<String, Object?>{
            'menu': <String, Object?>{'venueRef': 'x'},
            'analysis': null,
          }),
          200,
        ),
      );

      expect(
        await adapter.fetch(_websiteRef),
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.platformChanged,
          statusCode: 200,
        ),
      );
    });

    test('that is not JSON is platformChanged', () async {
      final adapter = _adapter(client: _answering('<html>', 200));

      expect(
        await adapter.fetch(_websiteRef),
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.platformChanged,
          statusCode: 200,
        ),
      );
    });
  });

  group('no answer', () {
    test('no answer on a device that looks offline is offline, and still '
        'falls back to the device (issue #637)', () async {
      // Arrange
      final adapter = _adapter(
        client: MockClient((_) async => throw http.ClientException('down')),
        connectivity: FakeConnectivity(online: false),
      );

      // Act
      final result = await adapter.fetch(_websiteRef);

      // Assert
      expect(
        result,
        const MenuFetchFailed(reason: MenuFetchFailureReason.offline),
      );
    });

    test('no answer on a device that looks online is backendUnreachable '
        '(issue #637)', () async {
      // Arrange
      final adapter = _adapter(
        client: MockClient((_) async => throw http.ClientException('down')),
        connectivity: FakeConnectivity(),
      );

      // Act / Assert
      expect(
        await adapter.fetch(_websiteRef),
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.backendUnreachable,
        ),
      );
    });

    test('a ClientException is backendUnreachable', () async {
      final adapter = _adapter(
        client: MockClient((_) async => throw http.ClientException('down')),
      );

      expect(
        await adapter.fetch(_websiteRef),
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.backendUnreachable,
        ),
      );
    });

    test('a TLS handshake failure (#278) is backendUnreachable', () async {
      final adapter = _adapter(
        client: MockClient((_) async => throw const FakeHandshakeException()),
      );

      expect(
        await adapter.fetch(_websiteRef),
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.backendUnreachable,
        ),
      );
    });

    test('a timeout is backendUnreachable', () async {
      final never = Completer<http.Response>();
      final adapter = _adapter(
        client: MockClient((_) => never.future),
        timeout: const Duration(milliseconds: 10),
      );

      expect(
        await adapter.fetch(_websiteRef),
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.backendUnreachable,
        ),
      );
    });
  });

  group('website route errors', () {
    final cases = <(int, String?, MenuFetchFailureReason)>[
      (429, 'siteRateLimited', MenuFetchFailureReason.websiteRateLimited),
      (429, 'rateLimited', MenuFetchFailureReason.backendRateLimited),
      (404, 'menuNotFound', MenuFetchFailureReason.menuNotFound),
      (404, 'notFound', MenuFetchFailureReason.websitePageNotFound),
      (403, 'disallowedByRobots', MenuFetchFailureReason.disallowedByRobots),
      (403, 'aiReserved', MenuFetchFailureReason.disallowedByRobots),
      (422, 'jsOnlyPage', MenuFetchFailureReason.jsOnlyPage),
      (413, 'tooLarge', MenuFetchFailureReason.websiteTooLarge),
      (415, 'unsupportedContent', MenuFetchFailureReason.menuNotFound),
      (400, 'invalidUrl', MenuFetchFailureReason.unsupportedSource),
      (502, 'offline', MenuFetchFailureReason.websiteUnreachable),
      (504, 'timeout', MenuFetchFailureReason.websiteUnreachable),
      (502, 'upstreamStatus', MenuFetchFailureReason.websiteUnreachable),
      (502, 'siteRefused', MenuFetchFailureReason.websiteRefused),
      (502, 'notConfigured', MenuFetchFailureReason.websitePdfUnread),
      // A server error naming no reason of this route: the server answered
      // that it cannot work now (issue #608).
      (502, 'badResponse', MenuFetchFailureReason.backendUnavailable),
      (502, 'timeout', MenuFetchFailureReason.websiteUnreachable),
      (502, 'rateLimited', MenuFetchFailureReason.backendRateLimited),
      (422, 'noDishesFound', MenuFetchFailureReason.websitePdfUnread),
      // A PDF written in another script, Russian or Arabic (R5 T5).
      (422, 'otherLanguage', MenuFetchFailureReason.websitePdfUnread),
      (400, 'badResponse', MenuFetchFailureReason.backendUnreachable),
      (502, 'somethingNew', MenuFetchFailureReason.backendUnavailable),
      (404, null, MenuFetchFailureReason.backendUnreachable),
      (422, null, MenuFetchFailureReason.backendUnreachable),
      // A rate limit naming no reason of this route (issue #700).
      (429, null, MenuFetchFailureReason.backendRateLimited),
      (500, null, MenuFetchFailureReason.backendUnavailable),
      (503, null, MenuFetchFailureReason.backendUnavailable),
    ];
    for (final (status, wire, reason) in cases) {
      test('$status ${wire ?? '(no reason)'} is $reason', () async {
        final body = wire == null
            ? jsonEncode(<String, Object?>{'detail': 'Not Found'})
            : _errorBody(wire, status);
        final adapter = _adapter(client: _answering(body, status));

        expect(
          await adapter.fetch(_websiteRef),
          MenuFetchFailed(
            reason: reason,
            statusCode: status,
            pdfFailure: switch (wire) {
              _ when reason != MenuFetchFailureReason.websitePdfUnread => null,
              'noDishesFound' => MenuAnalysisFailureReason.noDishesFound,
              'otherLanguage' => MenuAnalysisFailureReason.otherLanguage,
              _ => MenuAnalysisFailureReason.notConfigured,
            },
          ),
        );
      });
    }

    test("a non-JSON server error (a proxy's page) is backendUnavailable: "
        'the server answered (issue #608)', () async {
      final adapter = _adapter(client: _answering('Bad Gateway', 502));

      expect(
        await adapter.fetch(_websiteRef),
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.backendUnavailable,
          statusCode: 502,
        ),
      );
    });

    test('an empty 503, as a server going down answers, is '
        'backendUnavailable (issue #608)', () async {
      final adapter = _adapter(client: _answering('{}', 503));

      expect(
        await adapter.fetch(_websiteRef),
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.backendUnavailable,
          statusCode: 503,
        ),
      );
    });

    test('a non-JSON 404 (no such route) is backendUnreachable', () async {
      final adapter = _adapter(client: _answering('Not Found', 404));

      expect(
        await adapter.fetch(_websiteRef),
        const MenuFetchFailed(
          reason: MenuFetchFailureReason.backendUnreachable,
          statusCode: 404,
        ),
      );
    });
  });
}
