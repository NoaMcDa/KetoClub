// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #651):
// a signed-in person scans a PDF menu, names its restaurant, picks the
// exact place and shares it. The real scan path, store client and account
// client run over scripted servers, so the upload carries what a build with
// a backend sends (D46, D62). Pasting is `name_place_paste_flow_test.dart`.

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
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/place/restaurant_search_service.dart';
import 'package:ketoclub/widgets/account_panel.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from, computed the
/// same way the app itself does.
final AppLocalizations _en = AppLocalizationsEn();

/// The place the restaurant search finds.
const RestaurantPlace _vitrina = RestaurantPlace(
  id: 'osm:node/42',
  name: 'Vitrina',
  address: 'Herzl 10, Tel Aviv',
  city: 'Tel Aviv',
  latitude: 32.0625,
  longitude: 34.7698,
);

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

/// The account and menu store routes, which refuse a request with no
/// account, as the real ones do (D62).
final class _Store {
  /// Every menu the store accepted, in order.
  final List<Map<String, Object?>> uploads = <Map<String, Object?>>[];

  late final http.Client client = MockClient((request) async {
    if (request.headers['Authorization'] != 'Bearer flow-token') {
      return _json({'reason': 'unauthorized', 'status_code': 401}, 401);
    }
    if (request.url.path == '/v1/me') {
      return _json({
        'nickname': null,
        'anonymous': true,
        'created_at': '2026-12-23T09:00:00Z',
      });
    }
    if (request.url.path == '/v1/menus' && request.method == 'POST') {
      uploads.add(jsonDecode(request.body) as Map<String, Object?>);
      return _json({'created': true, 'submission_count': 1}, 201);
    }
    return _json({'reason': 'notFound', 'status_code': 404}, 404);
  });

  static http.Response _json(Object body, [int status = 200]) =>
      http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: const {'content-type': 'application/json'},
      );
}

/// The widget keyed [key].
Finder _key(String key) => find.byKey(ValueKey<String>(key));

/// Gives the surface a phone-tall viewport, so a lazy `ListView` builds
/// everything (CLAUDE.md's traps); reset when the test ends.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Name the restaurant of a scan flow', () {
    testWidgets(
      'signed-in user scans a PDF, picks its restaurant and shares it',
      (tester) async {
        // Setup: a server that reads the PDF, and a store behind sign-in.
        _useTallSurface(tester);
        final base = Uri.parse('https://backend.flow.test');
        final auth = _GoogleAuth();
        final store = _Store();
        final scans = FlowScanServer()..enqueueRead(2);
        final fakes = FakeAppDependencies();
        wireScanServer(fakes, scans);
        fakes
          ..authService = auth
          ..accountClient = BackendAccountClient(
            client: store.client,
            baseUrl: base,
            authService: auth,
          )
          ..menuStoreOverride = BackendMenuStoreClient(
            client: store.client,
            baseUrl: base,
            logger: fakes.logger,
            authService: auth,
          );
        fakes.pagePicker.pdf = [
          ScannedPage(mimeType: ScannedPage.pdf, bytes: pdfBytes),
        ];
        fakes.restaurantSearchService.result = const RestaurantPlacesFound(
          <RestaurantPlace>[_vitrina],
        );
        await pumpApp(tester, fakes);

        // Act: sign in with Google.
        await tapAndSettle(tester, navDestination(_en.navSettings));
        await tester.scrollUntilVisible(
          find.byKey(accountSignInRowKey),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tapAndSettle(tester, find.byKey(accountSignInRowKey));
        await tapAndSettle(tester, find.byKey(signInGoogleKey));
        expect(find.text(_en.accountShownAnonymous), findsOneWidget);

        // Act: choose the PDF on the Scan tab and analyse it.
        await tapAndSettle(tester, navDestination(_en.navScan));
        await tapAndSettle(tester, find.text(_en.scanScreenModePages));
        await tapAndSettle(tester, find.text(_en.scanScreenActionChoosePdf));
        await tapAndSettle(
          tester,
          find.widgetWithText(FilledButton, _en.scanScreenAnalysePages),
        );

        // Assert: the PDF was read, the menu asks where it is from, and
        // nothing was shared yet.
        expect(scans.requests.single.pages.single.mimeType, ScannedPage.pdf);
        expect(find.byType(DishCard), findsNWidgets(2));
        expect(_key('namePlaceCard'), findsOneWidget);
        expect(store.uploads, isEmpty);

        // Act: name the restaurant, pick the place and share the menu.
        await tapAndSettle(tester, find.text(_en.namePlaceCardAction));
        await tester.enterText(_key('namePlaceName'), 'Vitrina');
        await tester.pump();
        await tapAndSettle(tester, _key('namePlaceSearch'));
        await tapAndSettle(tester, _key('namePlaceResult-osm:node/42'));
        await tapAndSettle(tester, _key('namePlaceSubmit'));

        // Assert: back on the menu, which says where it is.
        expect(fakes.restaurantSearchService.calls, ['Vitrina']);
        expect(find.text(_en.namePlaceDoneShared('Vitrina')), findsOneWidget);
        expect(
          find.text(_en.namePlaceCardShared('Vitrina, Herzl 10, Tel Aviv')),
          findsOneWidget,
        );

        // Assert: one upload, at the picked place and not at the scan's
        // fingerprint.
        final body = store.uploads.single;
        expect(body['source'], 'scan');
        expect(body['platform_id'], 'place/osm:node/42');
        expect(body['place_id'], 'osm:node/42');
        expect(body['venue_name'], 'Vitrina');
        expect(body['address'], 'Herzl 10, Tel Aviv');
        expect(body['latitude'], 32.0625);
        expect(body['longitude'], 34.7698);
      },
    );
  });
}
