import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/models/history_item.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/synced_history_stores.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/state/history_sync_controller.dart';

import '../fakes/fake_account_client.dart';
import '../fakes/fake_account_hint_store.dart';
import '../fakes/fake_auth_service.dart';
import '../fakes/fake_clock.dart';
import '../fakes/fake_history_client.dart';
import '../fakes/fake_history_journal.dart';
import '../fakes/fake_my_places_store.dart';
import '../fakes/fake_notes_store.dart';

const _grill = VenueRef(
  source: MenuSource.website,
  platformId: 'https://g.test',
);
const _cafe = VenueRef(
  source: MenuSource.website,
  platformId: 'https://c.test',
);
final _at = DateTime.utc(2026, 12, 24, 12);

/// One device: its own stores, journal and session.
final class _Device {
  new(FakeHistoryAccount account) : client = FakeHistoryClient(account) {
    sync = HistorySyncController(
      HistorySync(
        client: client,
        journal: journal,
        places: places,
        notes: notes,
      ),
      this.account,
      settle: const Duration(milliseconds: 1),
      onSecondDevice: () => secondDevice++,
    );
    addTearDown(sync.dispose);
  }

  final FakeHistoryClient client;
  final clock = FakeClock(_at);
  final journal = FakeHistoryJournal();
  late final places = SyncedMyPlacesStore(FakeMyPlacesStore(), journal, clock);
  late final notes = SyncedNotesStore(FakeNotesStore(), journal, clock);
  final accountClient = FakeAccountClient();
  final auth = FakeAuthService();
  final hints = FakeAccountHintStore();
  late final account = AccountController(
    auth: auth,
    client: accountClient,
    hints: hints,
  );
  late final HistorySyncController sync;
  int secondDevice = 0;

  Future<void> signIn() => account.signIn(SignInProvider.google);

  Future<void> like(VenueRef ref) =>
      places.update(ref, (memory) => memory.withLiked(clock.now()));

  Future<void> unlike(VenueRef ref) =>
      places.update(ref, (memory) => memory.withLiked(null));

  Future<Set<VenueRef>> liked() async => <VenueRef>{
    for (final memory in await places.entries())
      if (memory.liked) memory.ref,
  };

  /// Whatever was started on its own has ended.
  Future<void> settled() async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await pumpEventQueue();
  }
}

Future<_Device> _on(FakeHistoryAccount account) async {
  final device = _Device(account);
  await device.signIn();
  expect(await device.sync.turnOn(), isNull);
  return device;
}

void main() {
  late FakeHistoryAccount account;
  setUp(() => account = FakeHistoryAccount());

  group('switched off', () {
    test('nothing is read or sent, signed in or not', () async {
      final device = _Device(account);
      await device.sync.start();
      expect(device.auth.restoreCalls, 0);
      await device.signIn();
      await device.like(_grill);
      await device.notes.write(_grill, 'd1', 'Good.');
      await device.sync.flush();
      await device.settled();

      expect(device.sync.isOn, isFalse);
      expect(device.client.reads, 0);
      expect(device.client.sends, isEmpty);
    });

    test('it cannot be switched on signed out', () async {
      final device = _Device(account);

      expect(await device.sync.turnOn(), AccountFailureReason.signedOut);
      expect(device.client.sends, isEmpty);
    });
  });

  group('turnOn', () {
    test('sends what the device already keeps, and nothing else', () async {
      final device = _Device(account);
      await device.like(_grill);
      await device.notes.write(_grill, 'd1', 'Good.');
      await device.signIn();

      expect(await device.sync.turnOn(), isNull);

      expect(device.sync.isOn, isTrue);
      expect(device.sync.isUpToDate, isTrue);
      expect(account.items, hasLength(2));
      expect(await device.journal.pending(), isEmpty);
      expect(device.secondDevice, 0);
    });

    test('a failure leaves it off, with the reason', () async {
      final device = _Device(account);
      await device.signIn();
      device.client.failure = AccountFailureReason.backendUnreachable;

      expect(
        await device.sync.turnOn(),
        AccountFailureReason.backendUnreachable,
      );

      expect(device.sync.isOn, isFalse);
      expect(device.sync.failure, AccountFailureReason.backendUnreachable);
      expect(await device.journal.link(), isNull);
    });

    test('a pass that ended leaves it off', () async {
      final device = _Device(account);
      await device.signIn();
      device.client.sendFailure = AccountFailureReason.passRequired;

      expect(await device.sync.turnOn(), AccountFailureReason.passRequired);
      expect(device.sync.isOn, isFalse);
    });

    test('a second device gets both sides, and says so once', () async {
      final first = _Device(account);
      await first.like(_grill);
      await first.signIn();
      await first.sync.turnOn();
      final second = _Device(account);
      await second.like(_cafe);
      await second.signIn();
      var received = 0;
      second.sync.received.addListener(() => received++);

      await second.sync.turnOn();
      await first.sync.sync();

      expect(await second.liked(), {_grill, _cafe});
      expect(await first.liked(), {_grill, _cafe});
      expect(second.secondDevice, 1);
      expect(received, 1);
    });

    test("a note the account has wins over this device's old one", () async {
      final first = await _on(account);
      await first.notes.write(_grill, 'd1', 'New');
      await first.sync.sync();
      final second = _Device(account);
      await second.notes.write(_grill, 'd1', 'Old');
      await second.signIn();
      await second.sync.turnOn();

      expect(await second.notes.read(_grill, 'd1'), 'New');
    });
  });

  group('while it is on', () {
    test('a change goes out by itself, and a removal reaches the other '
        'device', () async {
      final first = await _on(account);
      final second = await _on(account);

      await first.like(_grill);
      await first.settled();
      await second.sync.sync();
      expect(await second.liked(), {_grill});

      second.clock.advance(const Duration(hours: 1));
      await second.unlike(_grill);
      await second.settled();
      await first.sync.sync();
      expect(await first.liked(), isEmpty);
    });

    test('flush sends a waiting change at once, and nothing else', () async {
      final device = await _on(account);
      final before = device.client.sends.length;
      await device.sync.flush();
      expect(device.client.sends, hasLength(before));

      await device.like(_grill);
      await device.sync.flush();

      expect(account.items, hasLength(1));
    });

    test('a change made during a sync is sent too', () async {
      final device = await _on(account);
      device.client.during = () async {
        device.client.during = null;
        await device.like(_grill);
      };

      await device.sync.sync();

      expect(account.items, hasLength(1));
      expect(await device.liked(), {_grill});
      expect(await device.journal.pending(), isEmpty);
    });

    test('a failure keeps the change, and the next sync sends it', () async {
      final device = await _on(account);
      device.client.failure = AccountFailureReason.timeout;
      await device.like(_grill);
      await device.sync.sync();
      expect(device.sync.isOn, isTrue);
      expect(device.sync.isUpToDate, isFalse);
      expect(device.sync.failure, AccountFailureReason.timeout);

      device.client.failure = null;
      await device.sync.sync();

      expect(account.items, hasLength(1));
      expect(device.sync.isUpToDate, isTrue);
    });

    test('many changes go in several requests', () async {
      final device = await _on(account);
      final before = device.client.sends.length;
      await device.journal.add([
        for (var i = 0; i < 1200; i++)
          HistoryItem(
            ref: _grill,
            kind: HistoryKind.note,
            key: 'd$i',
            changedAt: _at,
            note: 'n',
          ),
      ]);

      await device.sync.sync();

      expect(account.items, hasLength(1200));
      expect(device.client.sends.length, before + 2);
    });

    test('a copy that ran out is made again, and nothing is lost', () async {
      final device = await _on(account);
      await device.like(_grill);
      await device.sync.sync();
      account.lose();
      await device.like(_cafe);

      await device.sync.sync();

      expect(account.items, hasLength(2));
      expect(await device.liked(), {_grill, _cafe});
    });

    test('after a pass ended it only reads, and keeps what waits', () async {
      final first = await _on(account);
      final second = await _on(account);
      await first.like(_grill);
      await first.sync.sync();
      second.client.sendFailure = AccountFailureReason.passRequired;
      await second.like(_cafe);

      await second.sync.sync();

      expect(second.sync.isOn, isTrue);
      expect(second.sync.failure, AccountFailureReason.passRequired);
      expect(await second.liked(), {_grill, _cafe});
      expect(await second.journal.pending(), hasLength(1));
    });

    test('signing out pauses it, and signing in again goes on', () async {
      final device = await _on(account);
      await device.account.signOut();
      await device.like(_grill);
      await device.settled();
      expect(device.sync.isOn, isTrue);
      expect(account.items, isEmpty);

      await device.signIn();
      await device.settled();

      expect(account.items, hasLength(1));
    });

    test('start goes on for a session this device remembers', () async {
      final device = _Device(account);
      await device.journal.open();
      await device.like(_grill);
      device.auth.restorable = const AuthUser('u');
      await device.hints.setSignedIn(signedIn: true);

      await device.sync.start();

      expect(account.items, hasLength(1));
      expect(device.client.sends, hasLength(1));
      expect(device.client.reads, 0);
    });
  });

  group('another account on the device', () {
    for (final waiting in [true, false]) {
      test('switches it off and mixes nothing '
          '(${waiting ? 'a change waits' : 'nothing waits'})', () async {
        final device = await _on(account);
        await device.like(_grill);
        await device.sync.sync();
        final other = FakeHistoryAccount(mark: 'account-b')
          ..merge([
            HistoryItem(ref: _cafe, kind: HistoryKind.like, changedAt: _at),
          ]);
        device.client.account = other;
        if (waiting) {
          await device.places.update(
            _grill,
            (memory) => memory.withLiked(_at.add(const Duration(hours: 1))),
          );
        }

        await device.sync.sync();

        expect(device.sync.isOn, isFalse);
        expect(device.sync.failure, AccountFailureReason.otherAccount);
        expect(other.items, hasLength(1));
        expect(await device.liked(), {_grill});
      });
    }
  });

  group('turnOff', () {
    test('keeps the device and the copy', () async {
      final device = await _on(account);
      await device.like(_grill);
      await device.sync.sync();

      expect(await device.sync.turnOff(), isNull);
      await device.like(_cafe);
      await device.settled();

      expect(device.sync.isOn, isFalse);
      expect(await device.liked(), {_grill, _cafe});
      expect(account.items, hasLength(1));
      expect(device.client.deletions, 0);
    });

    test('with the copy, stops the other devices and keeps what they '
        'have', () async {
      final first = await _on(account);
      final second = await _on(account);
      await first.like(_grill);
      await first.sync.sync();
      await second.sync.sync();

      expect(await first.sync.turnOff(deleteCopy: true), isNull);
      await second.like(_cafe);
      await second.sync.sync();

      expect(account.items, isEmpty);
      expect(second.sync.isOn, isFalse);
      expect(second.sync.failure, isNull);
      expect(await second.liked(), {_grill, _cafe});
    });

    test('a copy that could not be deleted leaves it on', () async {
      final device = await _on(account);
      device.client.failure = AccountFailureReason.timeout;

      expect(
        await device.sync.turnOff(deleteCopy: true),
        AccountFailureReason.timeout,
      );
      expect(device.sync.isOn, isTrue);
    });

    test('deleting the account switches it off', () async {
      final device = await _on(account);

      expect(await device.account.deleteAccount(), isNull);
      await device.settled();

      expect(device.sync.isOn, isFalse);
      expect(await device.journal.link(), isNull);
    });
  });
}
