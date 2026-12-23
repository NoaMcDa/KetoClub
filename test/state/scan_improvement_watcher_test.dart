import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/scan_improvement_client.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/scan_improvement_watcher.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_settings_store.dart';

/// The followed menu's reference.
const VenueRef _first = VenueRef(source: MenuSource.scan, platformId: 'aa11');

/// Another menu's reference, with no job.
const VenueRef _other = VenueRef(source: MenuSource.scan, platformId: 'bb22');

/// When the scan was answered, and the clock's start.
final DateTime _answeredAt = DateTime.utc(2026, 12, 7, 12);

/// The menu, as the job answers it.
final Menu _judgedMenu = Menu(
  venueRef: _first,
  currency: 'ILS',
  fetchedAt: _answeredAt,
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
      ],
    ),
  ],
);

/// Its verdicts.
final MenuAnalysed _judgedAnalysis = MenuAnalysed(
  dishes: const <AnalysedDish>[
    AnalysedDish(
      dishId: 's1',
      name: 'Invented steak',
      verdict: DishVerdict.orderAsIs,
      why: 'why',
    ),
  ],
  unclassified: const <String>[],
  engine: const ModelEngine(model: 'keton', version: '0.4'),
  analysedAt: _answeredAt,
  schemaVersion: 1,
);

/// One photographed page.
final ScannedMenu _pages = ScannedMenu(
  pages: <ScannedPage>[
    ScannedPage(
      mimeType: ScannedPage.jpeg,
      bytes: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF]),
    ),
  ],
);

/// A client answering from [script] in turn (the last answer repeats),
/// counting the ids it was asked about.
final class _ScriptedClient implements ScanImprovementClient {
  new(this.script);

  final List<ScanImprovementStatus> script;
  final List<String> asked = <String>[];

  @override
  Future<ScanImprovementStatus> check(String id) async {
    asked.add(id);
    final index = asked.length - 1;
    return script[index < script.length ? index : script.length - 1];
  }
}

const ScanImprovementStatus _queued = ScanImprovementPending(running: false);

/// Everything one test needs.
final class _Rig {
  new(List<ScanImprovementStatus> script, {bool consent = true})
    : client = _ScriptedClient(script),
      settings = FakeSettingsStore(
        initial: AppSettings(estimationConsentGiven: consent),
      ) {
    registry
      ..put(_first, _pages)
      ..putImprovement(
        _first,
        PendingImprovement(id: 'job-1', since: _answeredAt),
      );
    watcher = ScanImprovementWatcher(
      client: client,
      clock: clock,
      settingsStore: settings,
      scannedPages: registry,
    );
  }

  final _ScriptedClient client;
  final FakeSettingsStore settings;
  final FakeClock clock = FakeClock(_answeredAt);
  final ScannedPagesRegistry registry = ScannedPagesRegistry();
  late final ScanImprovementWatcher watcher;
  final List<Menu> handed = <Menu>[];
  bool replaces = true;

  Future<bool> onImproved(Menu menu, MenuAnalysed analysis) async {
    handed.add(menu);
    return replaces;
  }

  void watch(FakeAsync async, {VenueRef ref = _first}) {
    unawaited(watcher.watch(ref, onImproved: onImproved));
    async.flushMicrotasks();
  }

  /// Lets [duration] pass on both the timers and the clock.
  void pass(FakeAsync async, Duration duration) {
    clock.advance(duration);
    async.elapse(duration);
  }
}

void main() {
  group('ScanImprovementWatcher', () {
    test('the poll and the longest wait are 20 s and 30 min', () {
      expect(scanImprovementPollInterval, const Duration(seconds: 20));
      expect(scanImprovementLongestWait, const Duration(minutes: 30));
    });

    test('no job for the menu: never asks, no line', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued]);

        // Nothing is asked before the menu is followed.
        expect(rig.client.asked, isEmpty);
        // Act
        rig
          ..watch(async, ref: _other)
          ..pass(async, const Duration(minutes: 5));

        // Assert
        expect(rig.client.asked, isEmpty);
        expect(rig.watcher.improving, isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('consent withheld: never asks, no line', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued], consent: false);

        // Nothing is asked before the menu is followed.
        expect(rig.client.asked, isEmpty);
        // Act
        rig
          ..watch(async)
          ..pass(async, const Duration(minutes: 5));

        // Assert
        expect(rig.client.asked, isEmpty);
        expect(rig.watcher.improving, isFalse);
      });
    });

    test('asks every 20 s while the job is queued or running', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[
          _queued,
          const ScanImprovementPending(running: true),
        ]);

        // Nothing is asked before the menu is followed.
        expect(rig.client.asked, isEmpty);
        // Act
        rig.watch(async);

        // Assert: the line shows at once, the first check waits 20 s.
        expect(rig.watcher.improving, isTrue);
        rig.pass(async, const Duration(seconds: 19));
        expect(rig.client.asked, isEmpty);
        rig.pass(async, const Duration(seconds: 1));
        expect(rig.client.asked, <String>['job-1']);
        rig.pass(async, const Duration(seconds: 40));
        expect(rig.client.asked, hasLength(3));
        expect(rig.watcher.improving, isTrue);
        rig.watcher.dispose();
      });
    });

    test('the judged menu is handed over once; the scan pages stay put', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[
          _queued,
          ScanImprovementImproved(menu: _judgedMenu, analysis: _judgedAnalysis),
        ]);
        var notified = 0;
        rig.watcher.addListener(() => notified++);

        // Act
        rig
          ..watch(async)
          ..pass(async, const Duration(minutes: 5));

        // Assert
        expect(rig.client.asked, hasLength(2));
        expect(rig.handed, <Menu>[_judgedMenu]);
        expect(rig.watcher.improving, isFalse);
        expect(rig.watcher.improved, isTrue);
        expect(rig.watcher.stopped, isFalse);
        expect(rig.registry.get(_first), _pages);
        expect(rig.registry.improvementFor(_first), isNull);
        expect(async.pendingTimers, isEmpty);
        expect(notified, greaterThan(0));
      });
    });

    test('verdicts that replaced nothing say nothing', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[
          ScanImprovementImproved(menu: _judgedMenu, analysis: _judgedAnalysis),
        ])..replaces = false;

        // Nothing is asked before the menu is followed.
        expect(rig.client.asked, isEmpty);
        // Act
        rig
          ..watch(async)
          ..pass(async, const Duration(seconds: 20));

        // Assert
        expect(rig.handed, hasLength(1));
        expect(rig.watcher.improved, isFalse);
        expect(rig.watcher.improving, isFalse);
        // Ended with the open menu unchanged (issue #578).
        expect(rig.watcher.stopped, isTrue);
      });
    });

    for (final (name, end) in <(String, ScanImprovementStatus)>[
      ('the first verdicts kept', const ScanImprovementKeptFirst()),
      ('a failed job', const ScanImprovementJobFailed()),
      ('an unknown job (404)', const ScanImprovementUnknown()),
      (
        'no backend',
        const ScanImprovementCheckFailed(
          reason: ScanImprovementCheckFailure.notConfigured,
        ),
      ),
      (
        'an answer it cannot read',
        const ScanImprovementCheckFailed(
          reason: ScanImprovementCheckFailure.badResponse,
        ),
      ),
    ]) {
      test('$name: the line goes, nothing else happens', () {
        fakeAsync((async) {
          // Arrange
          final rig = _Rig(<ScanImprovementStatus>[_queued, end]);

          // Nothing is asked before the menu is followed.
          expect(rig.client.asked, isEmpty);
          // Act
          rig
            ..watch(async)
            ..pass(async, const Duration(minutes: 5));

          // Assert
          expect(rig.client.asked, hasLength(2));
          expect(rig.handed, isEmpty);
          expect(rig.watcher.improving, isFalse);
          expect(rig.watcher.improved, isFalse);
          expect(rig.watcher.stopped, isTrue);
          expect(rig.registry.improvementFor(_first), isNull);
          expect(rig.registry.get(_first), _pages);
          expect(async.pendingTimers, isEmpty);
        });
      });
    }

    for (final reason in <ScanImprovementCheckFailure>[
      ScanImprovementCheckFailure.backendUnreachable,
      ScanImprovementCheckFailure.timeout,
      ScanImprovementCheckFailure.rateLimited,
      ScanImprovementCheckFailure.serverError,
    ]) {
      test('a passing failure ($reason) is asked again', () {
        fakeAsync((async) {
          // Arrange
          final rig = _Rig(<ScanImprovementStatus>[
            ScanImprovementCheckFailed(reason: reason),
            const ScanImprovementKeptFirst(),
          ]);

          // Nothing is asked before the menu is followed.
          expect(rig.client.asked, isEmpty);
          // Act
          rig
            ..watch(async)
            ..pass(async, const Duration(seconds: 20));

          // Assert
          expect(rig.watcher.improving, isTrue);
          rig.pass(async, const Duration(seconds: 20));
          expect(rig.client.asked, hasLength(2));
          expect(rig.watcher.improving, isFalse);
        });
      });
    }

    test('stops after the longest wait, counted from the answer', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued]);

        // Nothing is asked before the menu is followed.
        expect(rig.client.asked, isEmpty);
        // Act
        rig
          ..watch(async)
          ..pass(async, const Duration(minutes: 29, seconds: 40));

        // Assert
        expect(rig.watcher.improving, isTrue);
        expect(rig.watcher.stopped, isFalse);
        final asked = rig.client.asked.length;
        rig.pass(async, const Duration(seconds: 20));
        expect(rig.client.asked, hasLength(asked + 1));
        expect(rig.watcher.improving, isFalse);
        expect(rig.watcher.stopped, isTrue);
        expect(rig.registry.improvementFor(_first), isNull);
        rig.pass(async, const Duration(minutes: 5));
        expect(rig.client.asked, hasLength(asked + 1));
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a job already past the longest wait is never asked about', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued]);
        rig.clock.advance(const Duration(minutes: 31));

        // Act
        rig
          ..watch(async)
          ..pass(async, const Duration(minutes: 1));

        // Assert
        expect(rig.client.asked, isEmpty);
        expect(rig.watcher.improving, isFalse);
        expect(rig.registry.improvementFor(_first), isNull);
      });
    });

    test('closing the menu stops the polling and leaves no timer', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued])..watch(async);

        // Act
        rig.watcher.dispose();
        rig.pass(async, const Duration(minutes: 5));

        // Assert
        expect(rig.client.asked, isEmpty);
        expect(async.pendingTimers, isEmpty);
        // The job is still known, for when the menu is opened again.
        expect(rig.registry.improvementFor(_first), isNotNull);
      });
    });

    test('closed while a check is answering: nothing is applied', () {
      fakeAsync((async) {
        // Arrange
        final gate = Completer<ScanImprovementStatus>();
        final client = _GatedClient(gate.future);
        final registry = ScannedPagesRegistry()
          ..putImprovement(
            _first,
            PendingImprovement(id: 'job-1', since: _answeredAt),
          );
        final watcher = ScanImprovementWatcher(
          client: client,
          clock: FakeClock(_answeredAt),
          settingsStore: FakeSettingsStore(),
          scannedPages: registry,
        );
        var handed = 0;
        unawaited(
          watcher.watch(
            _first,
            onImproved: (_, _) async {
              handed++;
              return true;
            },
          ),
        );
        async.elapse(const Duration(seconds: 20));

        // Act
        watcher.dispose();
        gate.complete(
          ScanImprovementImproved(menu: _judgedMenu, analysis: _judgedAnalysis),
        );
        async.flushMicrotasks();

        // Assert
        expect(handed, 0);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('consent withdrawn while following: stops asking', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued])
          ..watch(async)
          ..pass(async, const Duration(seconds: 20));
        expect(rig.client.asked, hasLength(1));

        // Act
        unawaited(
          rig.settings.write(const AppSettings(estimationConsentGiven: false)),
        );
        rig.pass(async, const Duration(minutes: 2));

        // Assert
        expect(rig.client.asked, hasLength(1));
        expect(rig.watcher.improving, isFalse);
        // Not ended: the job may be followed again with consent (#578).
        expect(rig.watcher.stopped, isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a second watch is a no-op', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued])
          ..watch(async)
          ..watch(async);

        // Nothing is asked before the menu is followed.
        expect(rig.client.asked, isEmpty);
        // Act
        rig.pass(async, const Duration(seconds: 20));

        // Assert
        expect(rig.client.asked, hasLength(1));
        rig.watcher.dispose();
      });
    });

    test('watch after dispose does nothing', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued]);
        rig.watcher.dispose();

        // Act
        rig
          ..watch(async)
          ..pass(async, const Duration(minutes: 1));

        // Assert
        expect(rig.client.asked, isEmpty);
      });
    });
  });

  group('ScanImprovementWatcher and the job an open names (D38)', () {
    const wolt = VenueRef(source: MenuSource.wolt, platformId: 'long-menu');

    /// Follows the dishes job 'job-9' of the wolt menu.
    void watchDishes(_Rig rig, FakeAsync async) {
      unawaited(
        rig.watcher.watch(wolt, onImproved: rig.onImproved, dishesJob: 'job-9'),
      );
      async.flushMicrotasks();
    }

    test('follows the job the open named, and keeps it in the registry', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued]);

        // Act
        watchDishes(rig, async);
        rig.pass(async, const Duration(seconds: 20));

        // Assert
        expect(rig.watcher.improving, isTrue);
        expect(rig.client.asked, <String>['job-9']);
        expect(rig.registry.improvementFor(wolt)?.id, 'job-9');
        rig.watcher.dispose();
      });
    });

    test('a failed job: nothing handed over, the rules verdicts stay', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[
          const ScanImprovementJobFailed(),
        ]);

        // Act
        watchDishes(rig, async);
        rig.pass(async, const Duration(seconds: 20));

        // Assert
        expect(rig.handed, isEmpty);
        expect(rig.watcher.improving, isFalse);
        expect(rig.watcher.improved, isFalse);
        expect(rig.watcher.stopped, isTrue);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('no job named and none kept: nothing followed', () {
      fakeAsync((async) {
        final rig = _Rig(<ScanImprovementStatus>[_queued]);

        unawaited(rig.watcher.watch(wolt, onImproved: rig.onImproved));
        async.flushMicrotasks();
        rig.pass(async, const Duration(minutes: 1));

        expect(rig.client.asked, isEmpty);
      });
    });
  });
}

/// A client whose one answer waits for [answer].
final class _GatedClient implements ScanImprovementClient {
  new(this.answer);

  final Future<ScanImprovementStatus> answer;

  @override
  Future<ScanImprovementStatus> check(String id) => answer;
}
