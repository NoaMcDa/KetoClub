import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/widgets.dart' show GlobalKey, NavigatorState;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ketoclub/di.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/app_check_token_provider.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/account/firebase_auth_service.dart';
import 'package:ketoclub/services/account/firebase_config.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_classifier_router.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/facts/kept_menu_facts_service.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/location/geolocator_location_service.dart';
import 'package:ketoclub/services/menu/backend/backend_menu_adapter.dart';
import 'package:ketoclub/services/menu/fallback_menu_adapter.dart';
import 'package:ketoclub/services/menu/menu_repository.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/menu/website/backend_website_fetcher.dart';
import 'package:ketoclub/services/menu/website/direct_website_fetcher.dart';
import 'package:ketoclub/services/place/backend_place_search_service.dart';
import 'package:ketoclub/services/place/fallback_place_search_service.dart';
import 'package:ketoclub/services/place/photon/photon_place_search_service.dart';
import 'package:ketoclub/services/platform/app_info.dart';
import 'package:ketoclub/services/platform/app_logger.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/services/platform/device_page_picker.dart';
import 'package:ketoclub/services/platform/external_link_opener.dart';
import 'package:ketoclub/services/platform/menu_sharer.dart';
import 'package:ketoclub/services/platform/qr_scanner.dart';
import 'package:ketoclub/services/platform/scan_budget.dart';
import 'package:ketoclub/services/platform/screen_brightness.dart';
import 'package:ketoclub/services/premium/entitlement.dart';
import 'package:ketoclub/services/premium/preview_entitlement.dart';
import 'package:ketoclub/services/storage/account_hint_store.dart';
import 'package:ketoclub/services/storage/notes_store.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/services/support/store_tip_store.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/widgets/mobile_qr_scanner.dart';

import 'fakes/fake_clock.dart';
import 'fakes/fake_connectivity.dart';
import 'fakes/fake_install_id_store.dart';
import 'fakes/fake_menu_classifier.dart';
import 'fakes/fake_platform_menu_adapter.dart';
import 'fakes/fake_tip_store.dart';

/// The backend address every "with a URL" case configures.
final Uri _base = Uri.parse('http://localhost:8000');

/// A client that records every request and answers none: each throws the
/// `ClientException` an unreachable backend produces.
final class _UnreachableNetwork {
  /// Every request, in order.
  final List<http.BaseRequest> requests = <http.BaseRequest>[];

  /// The client the services under test are built over.
  late final http.Client client = MockClient((request) async {
    requests.add(request);
    throw http.ClientException('unreachable', request.url);
  });

  /// The host and path of every request, in order.
  List<String> get targets => [
    for (final r in requests) '${r.url.host}${r.url.path}',
  ];
}

/// A one-dish menu to classify, in Hebrew: a language an engine answers
/// (D40).
final Menu _menu = Menu(
  venueRef: const VenueRef(source: MenuSource.wolt, platformId: 'inventa'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: <Dish>[
        Dish(
          id: 'd1',
          name: 'אנטריקוט',
          description: '',
          price: 98,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

void main() {
  group('buildDependencies', () {
    test('builds the production implementation of every service', () {
      // Act
      final dependencies = buildDependencies();

      // Assert
      expect(dependencies.menuRepository, isA<CachedMenuRepository>());
      expect(dependencies.menuClassifier, isA<RoutingMenuClassifier>());
      expect(dependencies.clock, isA<SystemClock>());
      expect(dependencies.logger, isA<DeveloperLogAppLogger>());
      expect(dependencies.settingsStore, isA<PrefsSettingsStore>());
      expect(dependencies.notesStore, isA<PrefsNotesStore>());
      // The test VM is not web, so the kIsWeb branch picks the device
      // implementation, not NoOpScreenBrightness.
      expect(dependencies.screenBrightness, isA<DeviceScreenBrightness>());
      expect(dependencies.connectivity, isA<DeviceConnectivity>());
      expect(dependencies.externalLinkOpener, isA<UrlLauncherLinkOpener>());
      expect(dependencies.appInfo, isA<DeviceAppInfo>());
      expect(dependencies.menuSharer, isA<SharePlusMenuSharer>());
      expect(dependencies.locationService, isA<GeolocatorLocationService>());
      // No backend URL in a test run: Photon alone (issue #449).
      expect(dependencies.placeSearchService, isA<PhotonPlaceSearchService>());
      // The scan path (issue #89, D32): with no backend nothing reads a
      // page, so the Scan tab says it is not available yet.
      expect(
        dependencies.scannedMenuClassifier,
        isA<UnavailableScannedMenuClassifier>(),
      );
      expect(dependencies.scannedPages, isA<ScannedPagesRegistry>());
      // The device page picker (issue #82).
      expect(dependencies.pagePicker, isA<DevicePagePicker>());
      // The QR camera scanner, off the web (issue #182).
      expect(dependencies.qrScanner, isA<MobileQrScanner>());
      expect(dependencies.qrScanner.isAvailable, isTrue);
      // The scan budget over the real JPEG downscaler (issue #298).
      expect(dependencies.scanBudget, isA<ScanBudget>());
      // The Recent list's on-device history (issue #307).
      expect(dependencies.visitHistory, isA<HiveVisitHistoryStore>());
      // The shared menu store, on a phone too (issue #312, D24 amending
      // D17). This test is built with no KETOCLUB_BACKEND_URL, so it has
      // no address and sends nothing.
      expect(dependencies.menuStoreClient, isA<BackendMenuStoreClient>());
      final menuStore = dependencies.menuStoreClient as BackendMenuStoreClient;
      expect(menuStore.baseUrl, isNull);
      expect(menuStore.isConfigured, isFalse);
      // No backend URL: nothing goes to a backend first (issue #331).
      expect(dependencies.backendConfigured, isFalse);
      // Accounts (D50): no Firebase defines in a test run, so no sign-in;
      // the account client has no backend, and the hint is preferences'.
      expect(dependencies.authService, isA<UnavailableAuthService>());
      expect(dependencies.accountClient, isA<BackendAccountClient>());
      expect(dependencies.accountClient.isConfigured, isFalse);
      expect(dependencies.accountHints, isA<PrefsAccountHintStore>());
    });

    test('performs no plugin I/O while building the graph', () {
      // Assert: this test runs with no plugin binding, so a constructor that
      // touched a platform channel — Hive.initFlutter, SharedPreferences,
      // connectivity — would throw MissingPluginException here. Plugin work
      // belongs in a closure invoked on first use, not in a constructor.
      // main_test.dart and the launch flow test depend on this too.
      expect(buildDependencies, returnsNormally);
    });
  });

  group('buildDependencies scan wiring (issue #89)', () {
    test('gives each dependency graph its own empty pages registry', () {
      // Act
      final first = buildDependencies().scannedPages;
      final second = buildDependencies().scannedPages;

      // Assert: nothing is carried over, and nothing is shared.
      expect(identical(first, second), isFalse);
      expect(
        first.get(const VenueRef(source: MenuSource.scan, platformId: 'a')),
        isNull,
      );
    });
  });

  group('QR scanner wiring (issue #182)', () {
    test('a browser gets the unavailable scanner, so the action is hidden', () {
      // Act
      final scanner = qrScannerFor(
        runsInBrowser: true,
        navigatorKey: GlobalKey<NavigatorState>(),
      );

      // Assert
      expect(scanner, isA<NoQrScanner>());
      expect(scanner.isAvailable, isFalse);
    });

    test('a phone gets the camera scanner', () {
      // Act
      final scanner = qrScannerFor(
        runsInBrowser: false,
        navigatorKey: GlobalKey<NavigatorState>(),
      );

      // Assert
      expect(scanner, isA<MobileQrScanner>());
      expect(scanner.isAvailable, isTrue);
    });

    test('hands the app the navigator key the scanner shows its page on', () {
      // Arrange: a GlobalKey reads the widgets binding.
      TestWidgetsFlutterBinding.ensureInitialized();

      // Act
      final dependencies = buildDependencies();

      // Assert: a key for MaterialApp, and a scanner whose page would land
      // on that navigator; scanning with nothing mounted is a null, not a
      // throw.
      expect(dependencies.navigatorKey, isNotNull);
      expect(dependencies.qrScanner.scan(), completion(isNull));
    });
  });

  group('websiteFetcherFor (architecture.md D19)', () {
    test('goes through the backend when a proxy base is set', () {
      // Act
      final fetcher = websiteFetcherFor(
        client: http.Client(),
        proxyBase: Uri.parse('http://localhost:8000'),
        installIdStore: FakeInstallIdStore(),
      );

      // Assert
      expect(fetcher, isA<BackendWebsiteFetcher>());
      expect(
        (fetcher as BackendWebsiteFetcher).proxyBase,
        Uri.parse('http://localhost:8000'),
      );
    });

    test('fetches the site directly with no proxy base', () {
      // Act
      final fetcher = websiteFetcherFor(
        client: http.Client(),
        proxyBase: null,
        installIdStore: FakeInstallIdStore(),
      );

      // Assert: the test VM is not a browser, so it names itself.
      expect(fetcher, isA<DirectWebsiteFetcher>());
      expect((fetcher as DirectWebsiteFetcher).runsInBrowser, isFalse);
    });
  });

  group('menuClassifierFor (architecture.md D32)', () {
    const consent = ClassificationOptions(estimationConsentGiven: true);

    test('with no backend sends nothing: every menu is the rule '
        "engine's, stamped notConfigured", () async {
      // Arrange
      final network = _UnreachableNetwork();
      final heuristic = FakeMenuClassifier();

      // Act
      final classifier = menuClassifierFor(
        backendBase: null,
        client: network.client,
        installIdStore: FakeInstallIdStore(),
        heuristic: heuristic,
        connectivity: FakeConnectivity(),
      );
      final result = await classifier.classify(_menu, options: consent);

      // Assert
      expect(classifier, isA<RoutingMenuClassifier>());
      expect(network.requests, isEmpty);
      expect(heuristic.calls, hasLength(1));
      expect(
        (result as MenuAnalysed).engine,
        const RulesEngine(reason: MenuAnalysisFailureReason.notConfigured),
      );
    });

    test('with a backend asks its classify route only, then the rule '
        'engine when it cannot be reached', () async {
      // Arrange
      final network = _UnreachableNetwork();
      final heuristic = FakeMenuClassifier();

      // Act
      final classifier = menuClassifierFor(
        backendBase: _base,
        client: network.client,
        installIdStore: FakeInstallIdStore(),
        heuristic: heuristic,
        connectivity: FakeConnectivity(),
      );
      final result = await classifier.classify(_menu, options: consent);

      // Assert: one request, to Komeet's server; none to any model host.
      expect(network.targets, <String>['localhost/v1/classify']);
      expect(heuristic.calls, hasLength(1));
      expect(
        (result as MenuAnalysed).engine,
        const RulesEngine(reason: MenuAnalysisFailureReason.backendUnreachable),
      );
    });
  });

  group('scannedClassifierFor (D15, D32)', () {
    final scan = ScannedMenu(
      pages: <ScannedPage>[
        ScannedPage(
          mimeType: ScannedPage.jpeg,
          bytes: Uint8List.fromList(<int>[1, 2, 3]),
        ),
      ],
    );
    const consent = ClassificationOptions(estimationConsentGiven: true);

    test('with no backend reads nothing and answers notConfigured', () async {
      // Arrange
      final network = _UnreachableNetwork();

      // Act
      final classifier = scannedClassifierFor(
        backendBase: null,
        client: network.client,
        installIdStore: FakeInstallIdStore(),
        connectivity: FakeConnectivity(),
      );
      final result = await classifier.classify(scan, options: consent);

      // Assert
      expect(classifier, isA<UnavailableScannedMenuClassifier>());
      expect(network.requests, isEmpty);
      expect(
        result,
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.notConfigured,
        ),
      );
    });

    test('with a backend asks its scan route only, with no device '
        'fallback', () async {
      // Arrange
      final network = _UnreachableNetwork();

      // Act
      final classifier = scannedClassifierFor(
        backendBase: _base,
        client: network.client,
        installIdStore: FakeInstallIdStore(),
        connectivity: FakeConnectivity(),
      );
      final result = await classifier.classify(scan, options: consent);

      // Assert
      expect(classifier, isA<RoutingScannedMenuClassifier>());
      expect(network.targets, <String>['localhost/v1/scan']);
      expect(
        result,
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.backendUnreachable,
        ),
      );
    });
  });

  group('placeSearchFor (issue #449, D28)', () {
    test('with no backend is Photon alone', () {
      // Act
      final service = placeSearchFor(
        backendBase: null,
        client: http.Client(),
        installIdStore: FakeInstallIdStore(),
      );

      // Assert
      expect(service, isA<PhotonPlaceSearchService>());
    });

    test('with a backend asks it first and Photon second, reading no '
        'install id while it is built', () {
      // Arrange
      final store = FakeInstallIdStore();

      // Act
      final service = placeSearchFor(
        backendBase: _base,
        client: http.Client(),
        installIdStore: store,
      );

      // Assert
      final fallback = service as FallbackPlaceSearchService;
      final primary = fallback.primary as BackendPlaceSearchService;
      expect(primary.baseUrl, _base);
      expect(fallback.fallback, isA<PhotonPlaceSearchService>());
      expect(store.calls, 0);
    });
  });

  group('websiteMenuAdapterFor (D19, D25, D39)', () {
    const websiteRef = VenueRef(
      source: MenuSource.website,
      platformId: 'https://bistro.example/menu',
    );
    late FakePlatformMenuAdapter direct;

    setUp(() {
      direct = FakePlatformMenuAdapter(source: MenuSource.website);
    });

    test('with no backend is the direct adapter itself', () {
      // Act
      final adapter = websiteMenuAdapterFor(
        backendBase: null,
        client: http.Client(),
        installIdStore: FakeInstallIdStore(),
        readOptions: () async => const ClassificationOptions(),
        direct: direct,
      );

      // Assert
      expect(identical(adapter, direct), isTrue);
    });

    test('with a backend puts the website route in front of the direct '
        'adapter, with the long timeout', () {
      // Act
      final adapter = websiteMenuAdapterFor(
        backendBase: _base,
        client: http.Client(),
        installIdStore: FakeInstallIdStore(),
        readOptions: () async => const ClassificationOptions(),
        direct: direct,
      );

      // Assert
      final chain = adapter as FallbackMenuAdapter;
      final primary = chain.primary as BackendMenuAdapter;
      expect(identical(chain.fallback, direct), isTrue);
      expect(primary.source, MenuSource.website);
      expect(primary.baseUrl, _base);
      expect(primary.timeout, backendMenuTimeout);
      // Longer than the backend's own 110 s analysis timeout.
      expect(backendMenuTimeout, greaterThan(const Duration(seconds: 110)));
    });

    test('the backend is asked only with the AI-analysis consent', () async {
      // Arrange
      var consent = false;
      final adapter = websiteMenuAdapterFor(
        backendBase: _base,
        client: http.Client(),
        installIdStore: FakeInstallIdStore(),
        readOptions: () async =>
            ClassificationOptions(estimationConsentGiven: consent),
        direct: direct,
      );
      final chain = adapter as FallbackMenuAdapter;

      // Act & Assert
      expect(await chain.usePrimary(), isFalse);
      consent = true;
      expect(await chain.usePrimary(), isTrue);
    });

    test('without consent a fetch never reaches the backend', () async {
      // Arrange
      final network = _UnreachableNetwork();
      final adapter = websiteMenuAdapterFor(
        backendBase: _base,
        client: network.client,
        installIdStore: FakeInstallIdStore(),
        readOptions: () async => const ClassificationOptions(),
        direct: direct,
      );

      // Act
      await adapter.fetch(websiteRef);

      // Assert
      expect(network.requests, isEmpty);
      expect(direct.fetchCalls, <VenueRef>[websiteRef]);
    });

    test('with consent an unreachable backend falls back to the direct '
        'adapter', () async {
      // Arrange
      final network = _UnreachableNetwork();
      direct.queueFailed(MenuFetchFailureReason.menuNotFound);
      final adapter = websiteMenuAdapterFor(
        backendBase: _base,
        client: network.client,
        installIdStore: FakeInstallIdStore(),
        readOptions: () async =>
            const ClassificationOptions(estimationConsentGiven: true),
        direct: direct,
      );

      // Act
      final result = await adapter.fetch(websiteRef);

      // Assert: the backend was tried, then the device's own reader.
      expect(network.targets, <String>['localhost/v1/website-menu']);
      expect(direct.fetchCalls, <VenueRef>[websiteRef]);
      expect(result, isA<MenuFetchFailed>());
    });
  });

  group('authServiceFor (architecture.md D50)', () {
    test('with no configuration offers no sign-in', () {
      final service = authServiceFor(
        config: null,
        runsInBrowser: false,
        platform: TargetPlatform.iOS,
        appleSignIn: true,
      );

      expect(service, isA<UnavailableAuthService>());
      expect(service.isConfigured, isFalse);
    });

    AuthService configured({required bool appleSignIn}) => authServiceFor(
      config: const FirebaseConfig(
        apiKey: 'key',
        appId: 'app',
        messagingSenderId: '1',
        projectId: 'ketoclub-test',
      ),
      runsInBrowser: true,
      platform: TargetPlatform.android,
      appleSignIn: appleSignIn,
    );

    test('with a configuration is Firebase, started by nothing yet', () {
      final service = configured(appleSignIn: false);

      expect(service, isA<FirebaseAuthService>());
      expect(service.isConfigured, isTrue);
      expect(service.providers, <SignInProvider>[SignInProvider.google]);
    });

    test('offers Apple only when the build setting is on (D70)', () {
      expect(kAppleSignInEnabled, isFalse);
      expect(configured(appleSignIn: true).providers, <SignInProvider>[
        SignInProvider.google,
        SignInProvider.apple,
      ]);
    });
  });

  group('appCheckTokenProviderFor (D52)', () {
    const base = FirebaseConfig(
      apiKey: 'key',
      appId: 'app',
      messagingSenderId: '1',
      projectId: 'ketoclub-test',
    );
    const phones = FirebaseConfig(
      apiKey: 'key',
      appId: 'app',
      messagingSenderId: '1',
      projectId: 'ketoclub-test',
      appCheck: true,
    );
    const web = FirebaseConfig(
      apiKey: 'key',
      appId: 'app',
      messagingSenderId: '1',
      projectId: 'ketoclub-test',
      appCheckWebSiteKey: 'site-key',
    );

    test('sends no token without a configuration or App Check', () async {
      for (final (config, browser) in <(FirebaseConfig?, bool)>[
        (null, false),
        (null, true),
        (base, false),
        (base, true),
        (phones, true),
        (web, false),
      ]) {
        final provider = appCheckTokenProviderFor(
          config: config,
          runsInBrowser: browser,
          debug: false,
        );

        expect(provider, isA<NoAppCheckTokenProvider>());
        expect(await provider.token(), isNull);
      }
    });

    test('is Firebase where App Check is on, started by nothing yet', () {
      final phone = appCheckTokenProviderFor(
        config: phones,
        runsInBrowser: false,
        debug: true,
      );
      final browser = appCheckTokenProviderFor(
        config: web,
        runsInBrowser: true,
        debug: false,
      );

      expect(phone, isA<FirebaseAppCheckTokenProvider>());
      expect((phone as FirebaseAppCheckTokenProvider).debug, isTrue);
      expect(browser, isA<FirebaseAppCheckTokenProvider>());
      expect((browser as FirebaseAppCheckTokenProvider).runsInBrowser, isTrue);
    });
  });

  group('mapFileUrl (D72)', () {
    test('a path is on the address of the page, whatever page is open', () {
      expect(
        mapFileUrl(
          '/map_restaurants.json',
          page: Uri.parse('https://web.example/menu/scan/1?a=b'),
        ),
        Uri.parse('https://web.example/map_restaurants.json'),
      );
    });

    test('a phone needs the whole https address', () {
      const address = 'https://web.example/map_restaurants.json';
      expect(mapFileUrl(address), Uri.parse(address));
      expect(mapFileUrl('/map_restaurants.json'), isNull);
      expect(
        mapFileUrl('http://web.example/m.json', releaseBuild: true),
        isNull,
      );
    });

    test('empty means no file, in a browser too', () {
      expect(mapFileUrl(''), isNull);
      expect(mapFileUrl('', page: Uri.parse('https://web.example/')), isNull);
    });
  });

  group('backendBaseUrl', () {
    test('returns the parsed base for an http url', () {
      // Act
      final base = backendBaseUrl('http://localhost:8000');

      // Assert
      expect(base, equals(Uri.parse('http://localhost:8000')));
    });

    test('returns the parsed base for an https url with a path', () {
      // Act
      final base = backendBaseUrl('https://api.example.test/ketoclub/');

      // Assert
      expect(base, equals(Uri.parse('https://api.example.test/ketoclub/')));
    });

    test('returns null for an empty value', () {
      // Act
      final base = backendBaseUrl('');

      // Assert
      expect(base, isNull);
    });

    test('returns null for a malformed or relative value', () {
      // Act & Assert
      expect(backendBaseUrl('not a url'), isNull);
      expect(backendBaseUrl('localhost:8000'), isNull);
      expect(backendBaseUrl('/relative/path'), isNull);
      expect(backendBaseUrl('http://'), isNull);
    });

    test('returns null for a non-http(s) scheme', () {
      // Act
      final base = backendBaseUrl('ftp://localhost:8000');

      // Assert
      expect(base, isNull);
    });

    test('a release build refuses http to a public host (#171)', () {
      // Act & Assert
      expect(
        backendBaseUrl('http://api.example.test', releaseBuild: true),
        isNull,
      );
      expect(
        backendBaseUrl('http://203.0.114.7:8080', releaseBuild: true),
        isNull,
      );
      expect(
        backendBaseUrl('http://[2a00:1450::1]:8080', releaseBuild: true),
        isNull,
      );
    });

    test('a release build keeps https to a public host', () {
      // Act
      final base = backendBaseUrl(
        'https://ketoclub-backend-123.me-west1.run.app',
        releaseBuild: true,
      );

      // Assert
      expect(
        base,
        equals(Uri.parse('https://ketoclub-backend-123.me-west1.run.app')),
      );
    });

    test('a release build keeps http on the local network (#99)', () {
      // Act & Assert
      for (final local in [
        'http://localhost:8000',
        'http://127.0.0.1:8000',
        'http://192.168.1.20:8000',
        'http://10.0.2.2:8000',
        'http://[::1]:8000',
        'http://laptop.local:8000',
        'http://devbox:8000',
      ]) {
        expect(
          backendBaseUrl(local, releaseBuild: true),
          equals(Uri.parse(local)),
          reason: local,
        );
      }
    });

    test('a debug or profile build keeps http to any host', () {
      // Act: tests run in debug mode, so kReleaseMode is false.
      final base = backendBaseUrl('http://api.example.test');

      // Assert
      expect(base, equals(Uri.parse('http://api.example.test')));
    });
  });

  group('menuProxyBase', () {
    test('returns the parsed base in a browser with a configured url', () {
      // Act
      final base = menuProxyBase(
        runsInBrowser: true,
        configured: 'http://localhost:8000',
      );

      // Assert
      expect(base, equals(Uri.parse('http://localhost:8000')));
    });

    test('returns null in a browser with no configured url', () {
      // Act
      final base = menuProxyBase(runsInBrowser: true, configured: '');

      // Assert
      expect(base, isNull);
    });

    test('returns null outside a browser even with a configured url', () {
      // Act: native HTTP has no CORS problem to route around, so a
      // mobile build never uses the proxy even if one is configured.
      final base = menuProxyBase(
        runsInBrowser: false,
        configured: 'http://localhost:8000',
      );

      // Assert
      expect(base, isNull);
    });

    test('returns null outside a browser with no configured url', () {
      // Act
      final base = menuProxyBase(runsInBrowser: false, configured: '');

      // Assert
      expect(base, isNull);
    });
  });

  group('Support Komeet wiring (issue #676, D51)', () {
    test('the test VM, a phone, sells tips in the store', () {
      // Act
      final jar = buildDependencies().tipJar;

      // Assert
      expect(jar, isNotNull);
      final channel = jar!.channel as StoreTipChannel;
      expect(channel.store, isA<StoreTipStore>());
    });

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      test('$platform sells tips in its store, whatever the URL says', () {
        // Arrange
        final store = FakeTipStore();

        // Act
        final jar = tipJarFor(
          runsInBrowser: false,
          platform: platform,
          configuredTipUrl: 'https://buymeacoffee.com/example',
          store: () => store,
        );

        // Assert: never an external tip link in an app (guideline 3.1.1).
        expect((jar!.channel as StoreTipChannel).store, same(store));
      });
    }

    test('a desktop build takes no tips and builds no store', () {
      // Arrange
      var built = 0;

      // Act
      final jar = tipJarFor(
        runsInBrowser: false,
        platform: TargetPlatform.linux,
        configuredTipUrl: '',
        store: () {
          built++;
          return FakeTipStore();
        },
      );

      // Assert
      expect(jar, isNull);
      expect(built, 0);
    });

    test('the web build links to the owner page once it is set', () {
      // Act
      final jar = tipJarFor(
        runsInBrowser: true,
        platform: TargetPlatform.android,
        configuredTipUrl: 'https://buymeacoffee.com/example',
        store: FakeTipStore.new,
      );

      // Assert
      expect(
        (jar!.channel as TipPageChannel).page,
        Uri.parse('https://buymeacoffee.com/example'),
      );
    });

    test('the web build takes no tips while the page is not set', () {
      // Act
      final jar = tipJarFor(
        runsInBrowser: true,
        platform: TargetPlatform.android,
        configuredTipUrl: '',
        store: FakeTipStore.new,
      );

      // Assert
      expect(jar, isNull);
    });

    test('tipPageUrl accepts only an https address with a host', () {
      expect(tipPageUrl(''), isNull);
      expect(tipPageUrl('http://buymeacoffee.com/example'), isNull);
      expect(tipPageUrl('buymeacoffee.com/example'), isNull);
      expect(tipPageUrl('https://'), isNull);
      expect(tipPageUrl('https://[broken'), isNull);
      expect(
        tipPageUrl('https://buymeacoffee.com/example'),
        Uri.parse('https://buymeacoffee.com/example'),
      );
    });
  });

  group('Komeet Premium wiring (issue #664, D53)', () {
    test('the production graph sells nothing unless the build asks', () {
      // KETOCLUB_PREMIUM is not defined in a test run.
      final entitlement = buildDependencies().entitlement;

      expect(entitlement, isA<NullEntitlement>());
      expect(entitlement.sellsPremium, isFalse);
    });

    test('entitlementFor gives the preview only for "preview"', () {
      expect(entitlementFor('preview'), isA<PreviewEntitlement>());
      expect(entitlementFor(' Preview '), isA<PreviewEntitlement>());
      for (final other in ['', 'on', 'store', 'true', 'previews']) {
        expect(entitlementFor(other), isA<NullEntitlement>(), reason: other);
      }
    });
  });

  group('dietary preferences wiring (D64)', () {
    test('the production graph does not offer them unless the build asks', () {
      // KETOCLUB_DIET_PREFERENCES is not defined in a test run.
      expect(buildDependencies().dietPreferencesEnabled, isFalse);
      expect(buildDependencies().menuFacts, isA<NoMenuFactsService>());
    });

    test('facts are read only with the preferences on and a backend', () {
      MenuFactsService wire({required bool enabled, Uri? backendBase}) =>
          menuFactsFor(
            provider: 'Example AI',
            enabled: enabled,
            backendBase: backendBase,
            client: _UnreachableNetwork().client,
            installIdStore: FakeInstallIdStore(),
            connectivity: FakeConnectivity(),
            clock: FakeClock(DateTime.utc(2026, 12, 22)),
          );
      final backend = Uri.parse('https://api.ketoclub.test');

      expect(wire(enabled: true), isA<NoMenuFactsService>());
      expect(
        wire(enabled: false, backendBase: backend),
        isA<NoMenuFactsService>(),
      );
      expect(
        wire(enabled: true, backendBase: backend),
        isA<KeptMenuFactsService>(),
      );
    });

    test('the privacy text names a company only where dishes go to it '
        '(issue #812)', () {
      final backend = Uri.parse('https://api.ketoclub.test');
      String? named(
        String configured, {
        bool enabled = true,
        Uri? backendBase,
      }) => factsProviderFor(
        enabled: enabled,
        backendBase: backendBase,
        configured: configured,
      );

      expect(named(' Example AI ', backendBase: backend), 'Example AI');
      expect(named('  ', backendBase: backend), isNull);
      expect(named('Example AI'), isNull);
      expect(named('Example AI', enabled: false, backendBase: backend), isNull);
      expect(buildDependencies().factsProvider, isNull);
    });

    test('with no company to name, no dish is sent to be read', () async {
      // Arrange
      final network = _UnreachableNetwork();
      final service = menuFactsFor(
        enabled: true,
        backendBase: Uri.parse('https://api.ketoclub.test'),
        provider: null,
        client: network.client,
        installIdStore: FakeInstallIdStore(),
        connectivity: FakeConnectivity(),
        clock: FakeClock(DateTime.utc(2026, 12, 23)),
      );

      // Act
      final result = await service.factsOf(
        Menu(
          venueRef: const VenueRef(source: MenuSource.scan, platformId: 'x'),
          currency: 'ILS',
          fetchedAt: DateTime.utc(2026, 12, 23),
          categories: const <MenuCategory>[
            MenuCategory(
              id: 'c',
              name: 'עיקריות',
              dishes: <Dish>[
                Dish(
                  id: 'd',
                  name: 'סטייק',
                  description: '',
                  price: 0,
                  options: <DishOption>[],
                ),
              ],
            ),
          ],
        ),
        consentGiven: true,
      );

      // Assert
      expect(
        result,
        const MenuFactsFailed(MenuFactsFailureReason.notConfigured),
      );
      expect(network.requests, isEmpty);
    });
  });
}
