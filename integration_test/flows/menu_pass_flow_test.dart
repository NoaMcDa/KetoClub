// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md D105, issue #903):
// the free taste of new menus and the pass. Someone who eats keto alone
// opens a menu the server does not know, signs in, and it is judged. Their
// next new menu is past the taste: the app says so and what stays free, and
// the device's own rules still judge it for keto. A code opens a pass, the
// menu is judged from its facts, and Settings says what is left. A menu the
// server knows is asked for without saying who asks.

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
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/classifier/heuristic_menu_classifier.dart';
import 'package:ketoclub/services/facts/backend_menu_facts_service.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/account_hint_store.dart';
import 'package:ketoclub/widgets/keto_score_badge.dart';
import 'package:ketoclub/widgets/pass_code_sheet.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';

import 'flow_support.dart';

final AppLocalizations _en = AppLocalizationsEn();

/// The only code the server knows.
const String _code = 'ABCD-EFGH-JKMN';

/// Three invented restaurants: one on the map, two nobody has read.
const String _known = 'https://known.example';
const String _first = 'https://first.example';
const String _second = 'https://second.example';

VenueRef _refOf(String site) =>
    VenueRef(source: MenuSource.website, platformId: site);

Menu _menuOf(String site) => Menu(
  venueRef: _refOf(site),
  venueName: 'Inventa',
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12, 24),
  categories: const <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: 'steak',
          name: 'סטייק אנטריקוט',
          description: '',
          price: 0,
          options: <DishOption>[],
        ),
      ],
    ),
  ],
);

final MenuFacts _facts = MenuFacts(
  model: 'flow-reader',
  dishes: <String, DishFacts>{
    'steak': DishFacts(
      itemType: DishItemType.dish,
      groups: <FactGroup, FactRole>{
        for (final group in FactGroup.values)
          group: group == FactGroup.meat ? FactRole.core : FactRole.none,
      },
      proteinLevel: ProteinLevel.high,
      carbLoad: CarbLoad.trace,
      carbFacts: const <CarbFact>{},
      carbFlags: const <CarbFlag>{},
    ),
  },
);

/// A sign-in that always succeeds as one user, with no window.
final class _FlowAuth implements AuthService {
  AuthUser? _current;

  @override
  bool get isConfigured => true;

  @override
  List<SignInProvider> get providers => const <SignInProvider>[
    SignInProvider.google,
  ];

  @override
  Future<AuthUser?> restore() async => _current;

  @override
  Future<void> prepare() async {}

  @override
  Future<SignInResult> signIn(SignInProvider provider) async =>
      SignedIn(_current = const AuthUser('flow-uid'));

  @override
  Future<void> signOut() async => _current = null;

  @override
  Future<IdTokenResult> idToken() async => _current == null
      ? const NoIdToken(AuthFailureReason.signedOut)
      : const IdToken('flow-token');
}

/// The hint, in memory.
final class _FlowHints implements AccountHintStore {
  bool _signedIn = false;

  @override
  Future<bool> wasSignedIn() async => _signedIn;

  @override
  Future<void> setSignedIn({required bool signedIn}) async =>
      _signedIn = signedIn;
}

/// A server that counts new menus, with a taste of one.
final class _FlowServer {
  final Set<String> _read = <String>{_known};
  int _taste = 1;
  int? _pass;

  /// Each request for a menu's facts: the site, and the token it carried.
  final List<(String, String?)> asked = <(String, String?)>[];

  late final http.Client client = MockClient((request) async {
    final bearer = request.headers['Authorization'];
    if (request.url.path == '/v1/facts') return _factsFor(request, bearer);
    if (bearer == null) return _json({'reason': 'unauthorized'}, 401);
    if (request.url.path == '/v1/me/pass') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      if (body['code'] != _code) {
        return _json({'reason': 'passCodeUnknown'}, 404);
      }
      _pass = 30;
    }
    return _json(_profile(), 200);
  });

  http.Response _factsFor(http.Request request, String? bearer) {
    final body = jsonDecode(request.body) as Map<String, Object?>;
    final menu = Menu.tryFrom(body['menu']! as Map<String, Object?>)!;
    final site = menu.venueRef.platformId;
    asked.add((site, bearer));
    if (!_read.contains(site)) {
      if (bearer == null) return _json({'reason': 'signInRequired'}, 401);
      final pass = _pass;
      if (pass != null) {
        _pass = pass - 1;
      } else if (_taste > 0) {
        _taste--;
      } else {
        return _json({'reason': 'tasteSpent'}, 403);
      }
      _read.add(site);
    }
    return _json({'facts': _facts.toJson()}, 200);
  }

  Map<String, Object?> _profile() => <String, Object?>{
    'nickname': null,
    'anonymous': true,
    'created_at': '2026-12-24T09:30:00Z',
    'menus': <String, Object?>{
      'limit': _pass == null ? 1 : 30,
      'left': _pass ?? _taste,
      'pass_until': _pass == null ? null : '2027-01-22',
      'again_on': null,
    },
  };

  static http.Response _json(Object body, int status) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: const <String, String>{'content-type': 'application/json'},
  );
}

/// Leaves the menu on screen and opens the one at [site].
Future<void> _openNext(WidgetTester tester, String site) async {
  await tester.pageBack();
  await tester.pumpAndSettle();
  await openLinkOnExplore(tester, site);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Free taste and pass flow (D105)', () {
    testWidgets('A person uses the taste, reads what stays free, enters a '
        'code and opens another menu', (tester) async {
      // Setup
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = _FlowAuth();
      final hints = _FlowHints();
      final server = _FlowServer();
      final base = Uri.parse(flowBackendUrl);
      final fakes = FakeAppDependencies()
        ..backendConfigured = true
        ..authService = auth
        ..accountHints = hints
        ..accountClient = BackendAccountClient(
          client: server.client,
          baseUrl: base,
          authService: auth,
        )
        ..menuFacts = BackendMenuFactsService(
          client: server.client,
          baseUrl: base,
          provider: 'Example AI',
          token: () => rememberedToken(auth, hints),
        );
      fakes.classifierOverride = HeuristicMenuClassifier(clock: fakes.clock);
      for (final site in [_known, _first, _second]) {
        fakes.repository.stub(_refOf(site), MenuFetched(menu: _menuOf(site)));
      }
      await fakes.settingsStore.update(
        (latest) => latest.copyWith(estimationConsentGiven: true),
      );
      await pumpAppOnExplore(tester, fakes);
      final notice = find.byKey(const ValueKey('menuFactsFailure'));

      // Step 1: A menu the server knows opens with no account.
      await openLinkOnExplore(tester, _known);
      expect(notice, findsNothing);
      expect(find.byType(KetoScoreBadge), findsOneWidget);
      expect(server.asked, [(_known, null)]);

      // Step 2: A new one takes an account; the device's rules answer keto.
      await _openNext(tester, _first);
      expect(find.text(_en.dietFactsSignInRequired), findsOneWidget);
      expect(find.byType(KetoScoreBadge), findsOneWidget);

      // Step 3: Signing in opens it with the taste.
      await tapAndSettle(tester, find.text(_en.accountSignInRow));
      await tapAndSettle(tester, find.byKey(signInGoogleKey));
      expect(notice, findsNothing);
      expect(server.asked.last, (_first, 'Bearer flow-token'));

      // Step 4: The next new menu is past the taste, and keto still has an
      // answer.
      await _openNext(tester, _second);
      expect(find.text(_en.dietFactsTasteSpent), findsOneWidget);
      expect(find.byType(KetoScoreBadge), findsOneWidget);

      // Step 5: A wrong code says so; the right one opens the menu.
      await tapAndSettle(tester, find.text(_en.passCodeAction));
      await tester.enterText(find.byKey(passCodeFieldKey), 'WRONG');
      await tapAndSettle(tester, find.byKey(passCodeOpenKey));
      expect(find.text(_en.accountFailurePassCodeUnknown), findsOneWidget);
      // A tap outside a field takes its focus away in a browser.
      await tapAndSettle(tester, find.byKey(passCodeFieldKey));
      await tester.enterText(find.byKey(passCodeFieldKey), _code);
      await tapAndSettle(tester, find.byKey(passCodeOpenKey));
      expect(notice, findsNothing);
      expect(server.asked.last, (_second, 'Bearer flow-token'));

      // Step 6: Settings says what is left and until when.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapAndSettle(tester, navDestination(_en.navSettings));
      expect(find.text(_en.menusLeftPass(29)), findsOneWidget);
      expect(find.text(_en.menusLeftPassUntil('Jan 22, 2027')), findsOneWidget);
    });
  });
}
