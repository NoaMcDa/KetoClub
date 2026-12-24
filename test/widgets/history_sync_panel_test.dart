// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/synced_history_stores.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/account_panel.dart';
import 'package:ketoclub/widgets/history_sync_panel.dart';
import 'package:provider/provider.dart';

import '../fakes/fake_account_client.dart';
import '../fakes/fake_account_hint_store.dart';
import '../fakes/fake_auth_service.dart';
import '../fakes/fake_clock.dart';
import '../fakes/fake_history_client.dart';
import '../fakes/fake_history_journal.dart';
import '../fakes/fake_my_places_store.dart';
import '../fakes/fake_notes_store.dart';

const _ref = VenueRef(source: MenuSource.website, platformId: 'https://g.test');
final AppLocalizations _en = AppLocalizationsEn();

typedef _Rig = ({
  AccountController account,
  HistorySyncController sync,
  FakeHistoryClient client,
  FakeHistoryAccount server,
  SyncedMyPlacesStore places,
});

_Rig _rig() {
  final account = AccountController(
    auth: FakeAuthService(),
    client: FakeAccountClient(),
    hints: FakeAccountHintStore(),
  );
  final server = FakeHistoryAccount();
  final client = FakeHistoryClient(server);
  final journal = FakeHistoryJournal();
  final clock = FakeClock(DateTime.utc(2026, 12, 24));
  final places = SyncedMyPlacesStore(FakeMyPlacesStore(), journal, clock);
  final sync = HistorySyncController(
    HistorySync(
      client: client,
      journal: journal,
      places: places,
      notes: SyncedNotesStore(FakeNotesStore(), journal, clock),
    ),
    account,
  );
  addTearDown(sync.dispose);
  return (
    account: account,
    sync: sync,
    client: client,
    server: server,
    places: places,
  );
}

Future<void> _pump(
  WidgetTester tester,
  _Rig rig, {
  bool offered = true,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AccountController>.value(value: rig.account),
        if (offered)
          ChangeNotifierProvider<HistorySyncController>.value(value: rig.sync),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: SingleChildScrollView(
            child: Column(children: [AccountPanel(), HistorySyncPanel()]),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

void main() {
  group('HistorySyncPanel', () {
    testWidgets('a build that does not offer it shows nothing', (tester) async {
      final rig = _rig();
      await rig.account.signIn(SignInProvider.google);
      await _pump(tester, rig, offered: false);

      expect(find.byKey(historySyncSwitchKey), findsNothing);
      await _tap(tester, accountDeleteKey);
      expect(find.text(_en.accountDeleteConfirmBody), findsOneWidget);
    });

    testWidgets('signed out there is no switch, and with the sync on it says '
        'that it waits', (tester) async {
      final rig = _rig();
      await _pump(tester, rig);
      expect(find.byKey(historySyncSwitchKey), findsNothing);
      expect(find.text(_en.historySyncPaused), findsNothing);

      await rig.account.signIn(SignInProvider.google);
      await rig.sync.turnOn();
      await rig.account.signOut();
      await tester.pumpAndSettle();

      expect(find.text(_en.historySyncPaused), findsOneWidget);
    });

    testWidgets('it is off, says what is sent, and a tap switches it on', (
      tester,
    ) async {
      final rig = _rig();
      await rig.account.signIn(SignInProvider.google);
      await rig.sync.start();
      await _pump(tester, rig);

      final control = find.byKey(historySyncSwitchKey);
      expect(tester.widget<SwitchListTile>(control).value, isFalse);
      expect(find.text(_en.historySyncWhat), findsOneWidget);
      expect(find.text(_en.historySyncMedical), findsOneWidget);
      expect(rig.client.sends, isEmpty);

      await _tap(tester, historySyncSwitchKey);

      expect(tester.widget<SwitchListTile>(control).value, isTrue);
      expect(find.text(_en.historySyncDone), findsOneWidget);
      expect(find.byKey(historySyncDeleteRowKey), findsNothing);
    });

    testWidgets('a failure is said, and it stays off', (tester) async {
      final rig = _rig();
      await rig.account.signIn(SignInProvider.google);
      rig.client.failure = AccountFailureReason.passRequired;
      await _pump(tester, rig);

      await _tap(tester, historySyncSwitchKey);

      expect(find.text(_en.accountFailurePassRequired), findsOneWidget);
      expect(rig.sync.isOn, isFalse);
    });

    testWidgets('switching off asks: cancel changes nothing, and off keeps '
        'the copy', (tester) async {
      final rig = _rig();
      await rig.account.signIn(SignInProvider.google);
      await rig.sync.turnOn();
      await _pump(tester, rig);

      await _tap(tester, historySyncSwitchKey);
      expect(find.text(_en.historySyncOffBody), findsOneWidget);
      await tester.tap(find.text(_en.actionCancel));
      await tester.pumpAndSettle();
      expect(rig.sync.isOn, isTrue);

      await _tap(tester, historySyncSwitchKey);
      await _tap(tester, historySyncOffKey);
      expect(rig.sync.isOn, isFalse);
      expect(rig.client.deletions, 0);
      expect(rig.server.copyId, isNotNull);
    });

    testWidgets('switching off can delete the copy, and so can the row '
        'afterwards', (tester) async {
      final rig = _rig();
      await rig.account.signIn(SignInProvider.google);
      await rig.sync.turnOn();
      await _pump(tester, rig);

      await _tap(tester, historySyncSwitchKey);
      await _tap(tester, historySyncDeleteKey);
      expect(rig.client.deletions, 1);
      expect(find.text(_en.historySyncCopyDeleted), findsOneWidget);

      await _tap(tester, historySyncDeleteRowKey);
      expect(find.text(_en.historySyncDeleteCopyBody), findsOneWidget);
      await _tap(tester, historySyncDeleteKey);
      expect(rig.client.deletions, 2);
      expect(rig.server.copyId, isNull);
    });

    testWidgets('deleting the account says the copy goes too, and switches '
        'it off', (tester) async {
      final rig = _rig();
      await rig.account.signIn(SignInProvider.google);
      await rig.sync.turnOn();
      await _pump(tester, rig);

      await _tap(tester, accountDeleteKey);
      expect(
        find.textContaining(_en.historySyncAccountDeleteNote),
        findsOneWidget,
      );
      await _tap(tester, accountDeleteConfirmKey);

      expect(rig.sync.isOn, isFalse);
      expect(find.text(_en.historySyncPaused), findsNothing);
    });

    testWidgets('it fits a narrow phone in Hebrew at twice the text size', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(320, 1400)
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final rig = _rig();
      await rig.account.signIn(SignInProvider.google);
      await rig.places.update(
        _ref,
        (memory) => memory.withLiked(DateTime.utc(2026)),
      );
      await rig.sync.turnOn();
      await _pump(tester, rig, locale: const Locale('he'));

      await _tap(tester, historySyncSwitchKey);

      expect(find.text(AppLocalizationsHe().historySyncOffTitle), findsOne);
      expect(tester.takeException(), isNull);
    });
  });
}
