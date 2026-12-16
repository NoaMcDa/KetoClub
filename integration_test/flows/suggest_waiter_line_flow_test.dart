// Flow test (FLOW_TEST_CONVENTIONS.md; issues #660, #662): a diner opens a
// restaurant's page from the map, taps "Suggest a change", signs in when
// asked, suggests a better waiter line for one dish, and finds it waiting
// for review under Settings' "My suggestions". The sign-in is a fake (no
// Firebase, no provider window); the suggestion goes through the real
// BackendSuggestionClient to a faked backend, so the flow also proves
// what reaches the server: the ID token and the install id on the
// signed-in calls, and never the token on the restaurant page's read.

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
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/my_suggestions_screen.dart';
import 'package:ketoclub/screens/restaurant_screen.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/services/storage/account_hint_store.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';
import 'package:ketoclub/widgets/suggest_sheet.dart';

import 'flow_support.dart';

final AppLocalizations _en = AppLocalizationsEn();

final Uri _backend = Uri.parse('https://backend.flow.test');

/// The restaurant the diner suggests a line for.
const VenueRef _grillRef = VenueRef(
  source: MenuSource.scan,
  platformId: 'suggest-flow-grill',
);

/// The dish the line is for.
const String _dishName = 'Ribeye with fries';

/// The line the diner suggests.
const String _line = 'Salad instead of fries, please';

final Restaurant _grill = Restaurant(
  ref: _grillRef,
  name: 'Example grill',
  city: 'Tel Aviv',
  latitude: 32.08,
  longitude: 34.78,
  score: 8.6,
  counts: const RestaurantCounts(
    green: 3,
    yellow: 2,
    hiddenCarbYellow: 0,
    red: 1,
  ),
  dishCount: 6,
  lastSeenAt: DateTime.utc(2026, 12),
);

RestaurantDetail _grillDetail() => RestaurantDetail(
  restaurant: _grill,
  menu: Menu(
    venueRef: _grillRef,
    currency: 'ILS',
    fetchedAt: DateTime.utc(2026, 12),
    venueName: 'Example grill',
    categories: const <MenuCategory>[
      MenuCategory(
        id: 'mains',
        name: 'Mains',
        dishes: <Dish>[
          Dish(
            id: 'd1',
            name: _dishName,
            description: '',
            price: 98,
            options: <DishOption>[],
          ),
        ],
      ),
    ],
  ),
  analysis: null,
);

/// A sign-in that always succeeds as one user, with no window.
final class _FlowAuth implements AuthService {
  AuthUser? current;

  @override
  bool get isConfigured => true;

  @override
  List<SignInProvider> get providers => const <SignInProvider>[
    SignInProvider.google,
  ];

  @override
  Future<AuthUser?> restore() async => current;

  @override
  Future<void> prepare() async {}

  @override
  Future<SignInResult> signIn(SignInProvider provider) async =>
      SignedIn(current = const AuthUser('flow-uid'));

  @override
  Future<void> signOut() async => current = null;

  @override
  Future<IdTokenResult> idToken() async => current == null
      ? const NoIdToken(AuthFailureReason.signedOut)
      : const IdToken('flow-token');
}

/// The hint, in memory.
final class _FlowHints implements AccountHintStore {
  bool signedIn = false;

  @override
  Future<bool> wasSignedIn() async => signedIn;

  @override
  Future<void> setSignedIn({required bool signedIn}) async =>
      this.signedIn = signedIn;
}

/// `/v1/me` and `/v1/suggestions` as the backend answers them, in memory.
final class _FlowServer {
  final List<Map<String, Object?>> suggestions = <Map<String, Object?>>[];
  final List<http.Request> requests = <http.Request>[];

  late final http.Client client = MockClient((request) async {
    requests.add(request);
    final signedIn = request.headers['Authorization'] == 'Bearer flow-token';
    switch ((request.method, request.url.path)) {
      case ('GET', '/v1/me'):
        if (!signedIn) return _json(<String, Object?>{}, 401);
        return _json(<String, Object?>{
          'nickname': null,
          'anonymous': true,
          'created_at': '2026-12-13T09:30:00Z',
        }, 200);
      case ('GET', '/v1/suggestions'):
        return _json(<String, Object?>{
          'waiter_lines': <Object?>[],
          'outdated': null,
        }, 200);
      case ('POST', '/v1/suggestions'):
        if (!signedIn) return _json(<String, Object?>{}, 401);
        final body = jsonDecode(request.body) as Map<String, Object?>;
        final made = <String, Object?>{
          'id': 'flow-suggestion-${suggestions.length + 1}',
          'kind': body['kind'],
          'status': 'pending',
          'restaurant': body['restaurant'],
          'content': body['content'],
          'created_at': '2026-12-16T09:00:00Z',
          'reviewed_at': null,
        };
        suggestions.insert(0, made);
        return _json(made, 201);
      case ('GET', '/v1/suggestions/mine'):
        if (!signedIn) return _json(<String, Object?>{}, 401);
        return _json(<String, Object?>{'suggestions': suggestions}, 200);
    }
    return http.Response('', 404);
  });

  static http.Response _json(Object body, int status) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: const <String, String>{'content-type': 'application/json'},
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Suggest a change flow', () {
    testWidgets('user suggests a waiter line and sees it pending', (
      tester,
    ) async {
      // Setup
      final auth = _FlowAuth();
      final server = _FlowServer();
      final fakes = FakeAppDependencies()
        ..backendConfigured = true
        ..restaurantMapService = FlowFakeRestaurantMapService(
          restaurants: <Restaurant>[_grill],
          details: <VenueRef, RestaurantDetail>{_grillRef: _grillDetail()},
        )
        ..authService = auth
        ..accountHints = _FlowHints()
        ..accountClient = BackendAccountClient(
          client: server.client,
          baseUrl: _backend,
          authService: auth,
          installIdStore: FlowFakeInstallIdStore(),
        )
        ..suggestionClient = BackendSuggestionClient(
          client: server.client,
          baseUrl: _backend,
          authService: auth,
          installIdStore: FlowFakeInstallIdStore(),
        );
      await pumpApp(tester, fakes);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Act: open the restaurant's page from its pin.
      await tapAndSettle(
        tester,
        find.descendant(of: find.byType(MapPin), matching: find.text('8.6')),
      );
      await tapAndSettle(tester, find.text(_en.mapAboutPlace).first);
      expect(find.byType(RestaurantScreen), findsOneWidget);

      // Act: suggest a change, signed out.
      await tester.ensureVisible(find.byKey(restaurantSuggestKey));
      await tapAndSettle(tester, find.byKey(restaurantSuggestKey));

      // Assert: asked to sign in first; nothing sent yet.
      expect(find.byType(SignInSheet), findsOneWidget);
      expect(server.requests.where((r) => r.method == 'POST'), isEmpty);

      // Act: sign in; the suggest sheet follows.
      await tapAndSettle(tester, find.byKey(signInGoogleKey));
      expect(find.byType(SuggestSheet), findsOneWidget);

      // Act: a better line for the ribeye.
      await tapAndSettle(tester, find.byKey(suggestDishKey));
      await tapAndSettle(tester, find.text(_dishName).last);
      await tester.enterText(find.byKey(suggestTextKey), _line);
      await tester.pumpAndSettle();
      await tapAndSettle(tester, find.byKey(suggestSendKey));

      // Assert: received, with the token and the install id.
      expect(find.byType(SuggestSheet), findsNothing);
      expect(find.text(_en.suggestSent), findsOneWidget);
      final post = server.requests.singleWhere((r) => r.method == 'POST');
      expect(post.headers['Authorization'], 'Bearer flow-token');
      expect(
        post.headers['X-KetoClub-Install-Id'],
        FlowFakeInstallIdStore.fixedId,
      );
      expect(jsonDecode(post.body), <String, Object?>{
        'kind': 'waiterLine',
        'restaurant': <String, Object?>{
          'source': 'scan',
          'platform_id': _grillRef.platformId,
        },
        'content': <String, Object?>{
          'dish_id': 'd1',
          'dish_name': _dishName,
          'text': _line,
        },
      });
      // The page's public read never carries the token.
      final read = server.requests.firstWhere(
        (r) => r.method == 'GET' && r.url.path == '/v1/suggestions',
      );
      expect(read.headers.containsKey('Authorization'), isFalse);

      // Act: back to the map, then Settings, My suggestions.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapAndSettle(tester, navDestination(_en.navSettings));
      await tester.scrollUntilVisible(
        find.byKey(mySuggestionsRowKey),
        200,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tapAndSettle(tester, find.byKey(mySuggestionsRowKey));

      // Assert: waiting for review.
      expect(find.byType(MySuggestionsScreen), findsOneWidget);
      expect(find.text(_en.suggestKindWaiterLine), findsOneWidget);
      expect(find.text('$_dishName: $_line'), findsOneWidget);
      expect(find.text(_en.mySuggestionStatusPending), findsOneWidget);
    });
  });
}
