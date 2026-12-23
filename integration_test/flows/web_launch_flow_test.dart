// Flow test (FLOW_TEST_CONVENTIONS.md; issues #829, #830): the web launch.
//
// The contributor's whole route on one screen after another: sign in with
// Google, share a pasted menu, find it on the map, report it, and the
// owner's approval that takes it off. The sign-in window is a fake; every
// request goes through the app's real clients to a small server in this
// file, which answers as the backend does. The server's own half is
// `backend/tests/test_launch_route.py`.
//
// And a web build offers nothing that only a store can sell: no Premium,
// and a link in place of the in-app tips.

import 'dart:convert';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/di.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/moderation_screen.dart';
import 'package:ketoclub/screens/restaurant_screen.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/screens/support_screen.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/community/moderation_client.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';
import 'package:ketoclub/services/restaurant/backend_map_tile_client.dart';
import 'package:ketoclub/services/restaurant/backend_restaurant_map_service.dart';
import 'package:ketoclub/services/restaurant/cached_map_tile_service.dart';
import 'package:ketoclub/services/storage/map_tile_cache.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/utils/geohash.dart';
import 'package:ketoclub/widgets/account_panel.dart';
import 'package:ketoclub/widgets/map_cluster_bubble.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/premium_gate.dart';
import 'package:ketoclub/widgets/report_sheet.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// A pasted menu in Hebrew, a language an engine answers (D40).
const String _pasted =
    'סטייק בחמאת עשבים 42\n'
    'סלט ירוק עם טונה 38';

/// The restaurant the menu came from, in central Tel Aviv.
const RestaurantPlace _place = RestaurantPlace(
  id: 'osm:node/42',
  name: 'Example grill',
  address: 'Herzl 10, Tel Aviv',
  city: 'Tel Aviv',
  latitude: 32.0625,
  longitude: 34.7698,
);

const String _adminToken = 'an-operator-token-of-at-least-32-characters';

/// A Google sign-in that succeeds, with no window.
final class _GoogleAuth implements AuthService {
  AuthUser? _user;

  @override
  bool get isConfigured => true;

  @override
  List<SignInProvider> get providers => const [SignInProvider.google];

  @override
  Future<AuthUser?> restore() async => _user;

  @override
  Future<void> prepare() async {}

  @override
  Future<SignInResult> signIn(SignInProvider provider) async =>
      SignedIn(_user = const AuthUser('flow-uid'));

  @override
  Future<void> signOut() async => _user = null;

  @override
  Future<IdTokenResult> idToken() async => _user == null
      ? const NoIdToken(AuthFailureReason.signedOut)
      : const IdToken('flow-token');
}

/// The map's cells on the device, in memory: what the Hive box does.
final class _MemoryTileCache implements MapTileCache {
  final Map<String, CachedTile> _tiles = <String, CachedTile>{};

  @override
  Future<CachedTile?> read(String key) async => _tiles[key];

  @override
  Future<void> write(String key, CachedTile tile) async => _tiles[key] = tile;

  @override
  Future<void> clear() async => _tiles.clear();
}

/// Komeet's backend, as far as this journey goes: one restaurant at most,
/// one report at most, answered in the shapes of the real routes.
final class _Server {
  /// The upload on the map, or null.
  Map<String, Object?>? shared;

  /// The report waiting for the owner, or null.
  String? reportReason;

  late final http.Client client = MockClient((request) async {
    final path = request.url.path;
    final account = request.headers['Authorization'];
    if (path == '/v1/me') {
      return account == 'Bearer flow-token'
          ? _json({
              'nickname': null,
              'anonymous': true,
              'created_at': '2026-12-23T09:00:00Z',
            })
          : _refused(401, 'unauthorized');
    }
    if (path == '/v1/menus' && request.method == 'POST') {
      if (account != 'Bearer flow-token') return _refused(401, 'unauthorized');
      shared = jsonDecode(request.body) as Map<String, Object?>;
      return _json({'created': true, 'submission_count': 1}, 201);
    }
    if (path.startsWith('/v1/map/')) return _cell(request.url.pathSegments);
    if (path.startsWith('/v1/restaurants/')) {
      return shared == null
          ? _refused(404, 'restaurantNotFound')
          : _json({..._summary, 'menu': shared!['menu'], 'analysis': null});
    }
    if (path == '/v1/reports') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      reportReason = body['reason']! as String;
      return _json({'received': true}, 202);
    }
    if (path.startsWith('/v1/admin/')) {
      if (account != 'Bearer $_adminToken') {
        return _refused(401, 'unauthorized');
      }
      if (path == '/v1/admin/queue') {
        return _json({
          'items': [if (reportReason != null) _report('pending')],
          'more': false,
          'review_hours': 48,
        });
      }
      if (path == '/v1/admin/contributions/report_1/review') {
        expect(jsonDecode(request.body), containsPair('action', 'approve'));
        final decided = _report('approved');
        shared = null;
        reportReason = null;
        return _json(decided);
      }
    }
    return _refused(404, 'notFound');
  });

  Map<String, Object?> get _summary => <String, Object?>{
    'source': shared!['source'],
    'platform_id': shared!['platform_id'],
    'name': shared!['venue_name'],
    'city': shared!['city'],
    'address': shared!['address'],
    'place_id': shared!['place_id'],
    'latitude': shared!['latitude'],
    'longitude': shared!['longitude'],
    'score': 7.5,
    'counts': {'green': 1, 'yellow': 1, 'hidden_carb_yellow': 0, 'red': 0},
    'dish_count': 2,
    'last_seen_at': '2026-12-23T09:00:00Z',
  };

  Map<String, Object?> _report(String status) => <String, Object?>{
    'id': 'report_1',
    'kind': 'restaurantReport',
    'status': status,
    'restaurant': {
      'source': shared!['source'],
      'platform_id': shared!['platform_id'],
    },
    'content': {'name': shared!['venue_name']},
    'author': null,
    'from_account': false,
    'author_trusted': false,
    'flagged': false,
    'reports': 1,
    'report_reasons': {reportReason: 1},
    'queued_at': '2026-12-23T09:00:00Z',
    'due_at': '2026-12-25T09:00:00Z',
    'overdue': false,
  };

  /// `/v1/map/tiles/{cell}` or `/v1/map/clusters/{cell}`.
  http.Response _cell(List<String> path) {
    final cell = path.last;
    final here =
        shared != null &&
        geohashEncode(_place.latitude, _place.longitude, 5).startsWith(cell);
    final at = {'lat': _place.latitude, 'lng': _place.longitude};
    return _json({
      'cell': cell,
      if (path[2] == 'tiles')
        'pins': [
          if (here)
            {
              ...at,
              'id': 'place_${Uri.encodeComponent(_place.id)}',
              'name': _place.name,
              'score': 7.5,
              'green': 1,
              'source': 'scan',
            },
        ]
      else
        'clusters': [
          if (here)
            {
              ...at,
              'cell': geohashEncode(_place.latitude, _place.longitude, 5),
              'count': 1,
            },
        ],
    });
  }

  static http.Response _refused(int status, String reason) =>
      _json({'reason': reason, 'status_code': status}, status);

  static http.Response _json(Object body, [int status = 200]) =>
      http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: const {'content-type': 'application/json'},
      );
}

/// The app as `di.dart` builds it with a backend, over [server].
FakeAppDependencies _fakesOver(_Server server) {
  final base = Uri.parse('https://backend.flow.test');
  final installId = FlowFakeInstallIdStore();
  final auth = _GoogleAuth();
  final fakes = FakeAppDependencies();
  fakes.restaurantSearchService.result = const RestaurantPlacesFound(
    <RestaurantPlace>[_place],
  );
  return fakes
    ..backendConfigured = true
    ..authService = auth
    ..accountClient = BackendAccountClient(
      client: server.client,
      baseUrl: base,
      authService: auth,
      installIdStore: installId,
    )
    ..menuStoreOverride = BackendMenuStoreClient(
      client: server.client,
      baseUrl: base,
      installIdStore: installId,
      logger: fakes.logger,
      authService: auth,
    )
    ..restaurantMapService = BackendRestaurantMapService(
      client: server.client,
      baseUrl: base,
      installIdStore: installId,
    )
    ..mapTileService = CachedMapTileService(
      client: BackendMapTileClient(
        client: server.client,
        baseUrl: base,
        installIdStore: installId,
      ),
      cache: _MemoryTileCache(),
      clock: fakes.clock,
    )
    ..reportClient = BackendReportClient(
      client: server.client,
      baseUrl: base,
      installIdStore: installId,
      authService: auth,
    )
    ..moderationClient = BackendModerationClient(
      client: server.client,
      baseUrl: base,
    );
}

/// A phone-shaped, tall surface, so the lists build whole; reset after.
void _usePhoneSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// The widget keyed [key].
Finder _key(String key) => find.byKey(ValueKey<String>(key));

/// Lets the map rest and its reads arrive.
Future<void> _rest(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

/// Takes away the snack bar on screen, so it covers nothing.
Future<void> _clearSnackBar(WidgetTester tester) async {
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
      .removeCurrentSnackBar();
  await tester.pumpAndSettle();
}

/// Opens the Map tab.
Future<void> _openMap(WidgetTester tester) async {
  await tapAndSettle(tester, navDestination(_en.mapNavLabel));
  await _rest(tester);
  expect(find.byType(MapScreen), findsOneWidget);
}

/// Opens [row] of Settings.
Future<void> _openSettingsRow(WidgetTester tester, Finder row) async {
  await tester.scrollUntilVisible(
    row,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Web launch flow', () {
    testWidgets('sign in, share a menu, see it on the map, report it, and the '
        'owner takes it off', (tester) async {
      // Setup: the map is read first, and is empty.
      _usePhoneSurface(tester);
      final server = _Server();
      await pumpApp(tester, _fakesOver(server));
      await _rest(tester);
      expect(find.byType(MapClusterBubble), findsNothing);

      // Act: sign in with Google.
      await tapAndSettle(tester, navDestination(_en.navSettings));
      await _openSettingsRow(tester, find.byKey(accountSignInRowKey));
      await tapAndSettle(tester, find.byKey(accountSignInRowKey));
      await tapAndSettle(tester, find.byKey(signInGoogleKey));
      expect(find.text(_en.accountShownAnonymous), findsOneWidget);

      // Act: paste a menu, name its restaurant and share it.
      await tapAndSettle(tester, navDestination(_en.navScan));
      await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
      await enterText(tester, _pasted);
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, _en.scanAnalyse),
      );
      await tapAndSettle(tester, find.text(_en.namePlaceCardAction));
      await tester.enterText(_key('namePlaceName'), _place.name);
      await tester.pump();
      await tapAndSettle(tester, _key('namePlaceSearch'));
      await tapAndSettle(tester, _key('namePlaceResult-${_place.id}'));
      await tapAndSettle(tester, _key('namePlaceSubmit'));

      // Assert: the server took it.
      expect(find.text(_en.namePlaceDoneShared(_place.name)), findsOneWidget);
      expect(server.shared?['platform_id'], 'place/${_place.id}');

      // Assert: it is on the map at once, though the device read these very
      // streets a moment ago.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _openMap(tester);
      expect(find.byType(MapClusterBubble), findsOneWidget);

      // Act: zoom in, open its page and report it. In a browser the "on the
      // map" message is still up, over the card's buttons.
      await _clearSnackBar(tester);
      await tester.tap(find.byType(MapClusterBubble));
      await _rest(tester);
      await tapAndSettle(tester, find.byType(MapPin));
      await tapAndSettle(tester, find.text(_en.mapAboutPlace));
      await tester.ensureVisible(find.byKey(restaurantReportKey));
      await tapAndSettle(tester, find.byKey(restaurantReportKey));
      await tapAndSettle(tester, _key('report-reason-closed'));
      await tester.ensureVisible(find.byKey(reportSendKey));
      await tapAndSettle(tester, find.byKey(reportSendKey));

      // Assert: received, and still on the map while it waits.
      expect(find.text(_en.reportSent), findsOneWidget);
      expect(server.reportReason, 'closed');
      expect(server.shared, isNotNull);

      // Act: the owner opens the queue and approves.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(MapPin), findsOneWidget);
      await tapAndSettle(tester, navDestination(_en.navSettings));
      await _openSettingsRow(tester, find.byKey(aboutVersionKey));
      await tester.longPress(find.byKey(aboutVersionKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(moderationTokenKey), _adminToken);
      await tester.pump();
      await tapAndSettle(tester, find.byKey(moderationUnlockKey));
      expect(find.text(_place.name), findsOneWidget);
      await tapAndSettle(tester, _key('moderation-approve-report_1'));
      await tapAndSettle(tester, find.byKey(moderationConfirmKey));

      // Assert: decided, and gone from the map at once.
      expect(find.text(_en.moderationEmpty), findsOneWidget);
      expect(server.shared, isNull);
      await _openMap(tester);
      expect(find.byType(MapPin), findsNothing);
      expect(find.byType(MapClusterBubble), findsNothing);
    });

    testWidgets('a web build offers nothing that only a store can sell', (
      tester,
    ) async {
      // Setup: what `di.dart` gives a browser, even when the build was asked
      // for the Premium preview.
      _usePhoneSurface(tester);
      final fakes = _fakesOver(_Server())
        ..entitlement = entitlementFor(
          'preview',
          runsInBrowser: true,
          released: false,
        )
        ..tipJar = tipJarFor(
          runsInBrowser: true,
          platform: TargetPlatform.iOS,
          configuredTipUrl: 'https://tips.example.com/komeet',
          store: () => throw StateError('a browser has no store'),
        );
      await pumpApp(tester, fakes);
      await _rest(tester);

      // Assert: no filter of the map is Premium's.
      await tapAndSettle(tester, find.text(_en.mapFiltersButton).first);
      expect(find.text(_en.mapFiltersTitle), findsOneWidget);
      expect(find.byType(PremiumMark), findsNothing);
      expect(find.textContaining('Premium'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Assert: Settings sells nothing.
      await tapAndSettle(tester, navDestination(_en.navSettings));
      await _openSettingsRow(tester, find.byKey(aboutVersionKey));
      expect(find.byKey(settingsPremiumKey, skipOffstage: false), findsNothing);
      expect(find.textContaining('Premium', skipOffstage: false), findsNothing);

      // Act: open Support Komeet.
      await tapAndSettle(tester, find.text(_en.supportTitle));

      // Assert: a link to the tip page, and no in-app tip.
      expect(find.byKey(supportWebButtonKey), findsOneWidget);
      for (final size in TipSize.values) {
        expect(find.byKey(supportTipKey(size)), findsNothing);
      }
    });
  });
}
