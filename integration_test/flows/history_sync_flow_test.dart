// Flow test (FLOW_TEST_CONVENTIONS.md; architecture.md D104, issue #658): a
// person likes a restaurant on one device, switches the sync on in Settings,
// signs in on a second device, switches it on there and sees the restaurant
// in My places. Clearing that device leaves the account's copy. Until the
// switch, nothing of it is sent. The requests go through the real
// BackendHistoryClient to a faked `/v1/me/history`.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/services/account/account_client.dart';
import 'package:ketoclub/services/account/auth_service.dart';
import 'package:ketoclub/services/account/history_client.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/history_journal.dart';
import 'package:ketoclub/services/storage/synced_history_stores.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/widgets/account_panel.dart';
import 'package:ketoclub/widgets/history_sync_panel.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';

import 'flow_support.dart';

const String _siteUrl = 'https://example-grill.example';
const VenueRef _ref = VenueRef(
  source: MenuSource.website,
  platformId: _siteUrl,
);
const String _historyPath = '/v1/me/history';

final AppLocalizations _en = AppLocalizationsEn();

/// A sign-in that always succeeds as one user, with no window.
final class _FlowAuth implements AuthService {
  AuthUser? _current;

  @override
  bool get isConfigured => true;

  @override
  List<SignInProvider> get providers => const [SignInProvider.google];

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

/// What is still to send, in memory.
final class _FlowJournal implements HistoryJournal {
  final StreamController<void> _additions = StreamController<void>.broadcast();
  final Map<String, HistoryItem> _items = <String, HistoryItem>{};
  HistoryLink? _link;

  @override
  Stream<void> get additions => _additions.stream;

  @override
  Future<HistoryLink?> link() async => _link;

  @override
  Future<void> open() async => _link = const HistoryLink();

  @override
  Future<void> remember(HistoryLink link) async => _link = link;

  @override
  Future<void> close() async {
    _items.clear();
    _link = null;
  }

  @override
  Future<Map<String, HistoryItem>> pending() async => Map.of(_items);

  @override
  Future<void> add(Iterable<HistoryItem> items) async {
    if (_link == null || items.isEmpty) return;
    for (final item in items) {
      _items[item.id] = item;
    }
    _additions.add(null);
  }

  @override
  Future<void> sent(Iterable<HistoryItem> items) async =>
      _items.removeWhere((_, kept) => items.contains(kept));
}

/// The account's routes, one account in memory.
final class _FlowServer {
  final Map<String, Object?> items = <String, Object?>{};
  final List<http.Request> requests = <http.Request>[];

  late final http.Client client = MockClient((request) async {
    requests.add(request);
    if (request.headers['Authorization'] != 'Bearer flow-token') {
      return http.Response('', 401);
    }
    if (request.url.path == '/v1/me') {
      return _json(<String, Object?>{
        'nickname': null,
        'anonymous': true,
        'created_at': '2026-12-13T09:30:00Z',
      });
    }
    if (request.url.path != _historyPath) return http.Response('', 404);
    if (request.method == 'POST') {
      final body =
          jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, Object?>;
      for (final change in body['changes']! as List<Object?>) {
        final item = change! as Map<String, Object?>;
        items['${item['platformId']} ${item['kind']} ${item['key']}'] = item;
      }
    }
    return _json(<String, Object?>{
      'account': 'flow-account',
      'copy_id': 'flow-copy',
      'stopped': false,
      'items': items.values.toList(),
    });
  });

  int get historyRequests =>
      requests.where((request) => request.url.path == _historyPath).length;

  static http.Response _json(Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
}

/// One device of the person, over [server].
FakeAppDependencies _device(_FlowServer server) {
  final fakes = FakeAppDependencies();
  final auth = _FlowAuth();
  final base = Uri.parse('https://backend.flow.test');
  final journal = _FlowJournal();
  return fakes
    ..backendConfigured = true
    ..authService = auth
    ..accountClient = BackendAccountClient(
      client: server.client,
      baseUrl: base,
      authService: auth,
    )
    ..historySync = HistorySync(
      client: BackendHistoryClient(
        client: server.client,
        baseUrl: base,
        authService: auth,
      ),
      journal: journal,
      places: SyncedMyPlacesStore(fakes.myPlaces, journal, fakes.clock),
      notes: SyncedNotesStore(fakes.notesStore, journal, fakes.clock),
    );
}

Future<void> _signInFromSettings(WidgetTester tester) async {
  await tapAndSettle(tester, navDestination(_en.navSettings));
  await tester.ensureVisible(find.byKey(accountSignInRowKey));
  await tapAndSettle(tester, find.byKey(accountSignInRowKey));
  await tapAndSettle(tester, find.byKey(signInGoogleKey));
}

Future<void> _switchSyncOn(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(historySyncSwitchKey));
  await tester.pumpAndSettle();
  expect(find.text(_en.historySyncWhat), findsOneWidget);
  await tapAndSettle(tester, find.byKey(historySyncSwitchKey));
  expect(find.text(_en.historySyncDone), findsOneWidget);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('History sync flow (issue #658)', () {
    testWidgets('a restaurant liked on one device is in My places on the '
        'next, and nothing is sent before the switch', (tester) async {
      // Setup
      final server = _FlowServer();
      final first = _device(server);
      first.repository.stub(
        _ref,
        MenuFetched(
          menu: Menu(
            venueRef: _ref,
            currency: 'ILS',
            fetchedAt: DateTime.utc(2026),
            venueName: 'Example grill',
            categories: const [],
          ),
        ),
      );
      await pumpAppOnExplore(tester, first);

      // Act: like the restaurant, then sign in.
      await enterText(tester, _siteUrl);
      await tapAndSettle(tester, find.byTooltip(_en.venueSearchOpenLink));
      await tapAndSettle(tester, find.byTooltip(_en.myPlacesLikeAction));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _signInFromSettings(tester);

      // Assert: nothing of it was sent.
      expect(server.historyRequests, 0);

      // Act: switch the sync on.
      await _switchSyncOn(tester);

      // Assert: the restaurant is in the account, with its name.
      final item = server.items.values.single! as Map<String, Object?>;
      expect(item['kind'], 'like');
      expect(item['placeName'], 'Example grill');

      // Act: the second device, new to all of it.
      final second = _device(server);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await pumpApp(tester, second);
      await _signInFromSettings(tester);
      await _switchSyncOn(tester);
      await tapAndSettle(tester, navDestination(_en.navSaved));

      // Assert: it is there, and the page says where it is kept.
      expect(find.text('Example grill'), findsOneWidget);
      expect(find.text(_en.myPlacesIntroSynced), findsOneWidget);

      // Act: clear the saved menus on this device.
      await tapAndSettle(tester, navDestination(_en.navSettings));
      await tester.ensureVisible(find.text(_en.settingsClearCache));
      await tapAndSettle(tester, find.text(_en.settingsClearCache));
      expect(find.textContaining(_en.historySyncClearNote), findsOneWidget);
      await tapAndSettle(tester, find.byKey(clearCacheConfirmKey));

      // Assert: this device is empty with the sync off, and the account
      // still has the restaurant.
      expect(await second.historySync!.places.entries(), isEmpty);
      expect(await second.historySync!.journal.link(), isNull);
      expect(server.items, hasLength(1));
    });
  });
}
