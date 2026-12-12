import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/scan_improvement_client.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/state/scan_improvement_watcher.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_settings_store.dart';

/// The first reading's reference.
const VenueRef _first = VenueRef(source: MenuSource.scan, platformId: 'aa11');

/// The better reading's reference.
const VenueRef _better = VenueRef(source: MenuSource.scan, platformId: 'bb22');

/// When the scan was answered, and the clock's start.
final DateTime _answeredAt = DateTime.utc(2026, 12, 7, 12);

/// The better reading's menu.
final Menu _betterMenu = Menu(
  venueRef: _better,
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

/// The better reading's analysis.
final MenuAnalysed _betterAnalysis = MenuAnalysed(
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

const ScanImprovementStatus _queued = ScanImprovementPending(
  running: false,
  pagesDone: 0,
  pagesTotal: 1,
);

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

    test('no improvement for the scan: never asks, no line', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued]);

        // Nothing is asked before the menu is followed.
        expect(rig.client.asked, isEmpty);
        // Act
        rig
          ..watch(async, ref: _better)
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
          const ScanImprovementPending(
            running: true,
            pagesDone: 0,
            pagesTotal: 1,
          ),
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

    test('a better reading is handed over once, with its pages moved', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[
          _queued,
          ScanImprovementImproved(menu: _betterMenu, analysis: _betterAnalysis),
        ]);
        var notified = 0;
        rig.watcher.addListener(() => notified++);

        // Act
        rig
          ..watch(async)
          ..pass(async, const Duration(minutes: 5));

        // Assert
        expect(rig.client.asked, hasLength(2));
        expect(rig.handed, <Menu>[_betterMenu]);
        expect(rig.watcher.improving, isFalse);
        expect(rig.watcher.improved, isTrue);
        expect(rig.watcher.stopped, isFalse);
        expect(rig.registry.get(_better), _pages);
        expect(rig.registry.get(_first), isNull);
        expect(rig.registry.improvementFor(_first), isNull);
        expect(async.pendingTimers, isEmpty);
        expect(notified, greaterThan(0));
      });
    });

    test('a better reading that replaced nothing says nothing', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[
          ScanImprovementImproved(menu: _betterMenu, analysis: _betterAnalysis),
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
      ('the first reading kept', const ScanImprovementKeptFirst()),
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

    test('stops after the longest wait, counted from the scan', () {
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
          ScanImprovementImproved(menu: _betterMenu, analysis: _betterAnalysis),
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

  group('ScanImprovementWatcher and the second pass (D38)', () {
    const wolt = VenueRef(source: MenuSource.wolt, platformId: 'long-menu');
    final judged = Menu(
      venueRef: wolt,
      currency: 'ILS',
      fetchedAt: _answeredAt,
      categories: _betterMenu.categories,
    );

    /// Follows the dishes job 'job-9' of the wolt menu.
    void watchDishes(_Rig rig, FakeAsync async) {
      unawaited(
        rig.watcher.watch(wolt, onImproved: rig.onImproved, dishesJob: 'job-9'),
      );
      async.flushMicrotasks();
    }

    test('follows the job the open named, and says it judges dishes', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[_queued]);

        // Act
        watchDishes(rig, async);
        rig.pass(async, const Duration(seconds: 20));

        // Assert
        expect(rig.watcher.improving, isTrue);
        expect(rig.watcher.judgesDishes, isTrue);
        expect(rig.client.asked, <String>['job-9']);
        expect(rig.registry.improvementFor(wolt)?.kind, ImprovementKind.dishes);
        rig.watcher.dispose();
      });
    });

    test('the judged menu is handed over; the scan pages stay put', () {
      fakeAsync((async) {
        // Arrange
        final rig = _Rig(<ScanImprovementStatus>[
          ScanImprovementImproved(menu: judged, analysis: _betterAnalysis),
        ]);

        // Act
        watchDishes(rig, async);
        rig.pass(async, const Duration(seconds: 20));

        // Assert
        expect(rig.handed, <Menu>[judged]);
        expect(rig.watcher.improved, isTrue);
        expect(rig.watcher.improving, isFalse);
        expect(rig.registry.improvementFor(wolt), isNull);
        // Another scan's pages were never touched.
        expect(rig.registry.get(_first), isNotNull);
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
        expect(rig.watcher.judgesDishes, isTrue);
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
        expect(rig.watcher.kind, isNull);
        expect(rig.watcher.judgesDishes, isFalse);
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
