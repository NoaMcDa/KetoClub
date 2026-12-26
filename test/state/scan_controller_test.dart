import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/scanned_menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/services/classifier/scanned_menu_classifier.dart';
import 'package:ketoclub/services/platform/image_downscaler.dart';
import 'package:ketoclub/services/platform/pdf/pdf_shrinker.dart';
import 'package:ketoclub/services/platform/qr_scanner.dart';
import 'package:ketoclub/services/platform/scan_budget.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/venue/qr_payload_router.dart';
import 'package:ketoclub/state/scan_controller.dart';
import 'package:ketoclub/state/scanned_pages_registry.dart';
import 'package:ketoclub/utils/constants.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_qr_scanner.dart';
import '../fakes/fake_scanned_menu_classifier.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_transport_exceptions.dart';

final DateTime _epoch = DateTime.utc(2026, 9, 29, 12);

void main() {
  group('ScanController', () {
    late FakeMenuRepository repository;
    late FakeClock clock;
    late FakeScannedMenuClassifier classifier;
    late FakeSettingsStore settings;
    late ScanController controller;

    setUp(() {
      repository = FakeMenuRepository();
      clock = FakeClock(_epoch);
      classifier = FakeScannedMenuClassifier();
      settings = FakeSettingsStore();
      controller = ScanController(
        classifier: classifier,
        repository: repository,
        clock: clock,
        settingsStore: settings,
      );
    });

    tearDown(() => controller.dispose());

    test('the paste flow never calls the scanned-menu classifier', () async {
      // Arrange
      controller.text = 'Steak';

      // Act
      await controller.submitPaste();

      // Assert
      expect(classifier.calls, isEmpty);
    });

    test('starts empty and cannot analyse', () {
      expect(controller.text, isEmpty);
      expect(controller.canAnalyse, isFalse);
      expect(controller.emptyPaste, isFalse);
      expect(controller.isSubmitting, isFalse);
    });

    test('canAnalyse needs text other than whitespace', () {
      // Act & Assert
      controller.text = '   \n  ';
      expect(controller.canAnalyse, isFalse);
      controller.text = 'Steak';
      expect(controller.canAnalyse, isTrue);
    });

    test('setting the text notifies listeners once per change', () {
      // Arrange
      var notified = 0;

      // Act
      controller
        ..addListener(() => notified++)
        ..text = 'Steak'
        ..text = 'Steak';

      // Assert
      expect(notified, 1);
    });

    test(
      'submitPaste stores the parsed menu and returns its scan ref',
      () async {
        // Arrange
        controller.text = 'Grilled salmon 68\nCaesar salad';

        // Act
        final ref = await controller.submitPaste();

        // Assert
        expect(ref, isNotNull);
        expect(ref!.source, MenuSource.scan);
        expect(repository.storedMenus, hasLength(1));
        expect(repository.storedMenus.single.venueRef, ref);
        expect(repository.storedMenus.single.fetchedAt, _epoch);
        expect(controller.emptyPaste, isFalse);
        expect(controller.isSubmitting, isFalse);
      },
    );

    test('submitPaste passes the uncategorised category name on', () async {
      // Arrange
      controller.text = 'Steak\nSalmon';

      // Act
      await controller.submitPaste(uncategorisedName: 'תפריט שהודבק');

      // Assert
      expect(
        repository.storedMenus.single.categories.single.name,
        'תפריט שהודבק',
      );
    });

    test('the same text pasted twice gives the same ref', () async {
      // Arrange
      controller.text = 'Steak\nSalmon';
      final first = await controller.submitPaste();
      clock.advance(const Duration(days: 1));

      // Act
      final second = await controller.submitPaste();

      // Assert
      expect(second, first);
    });

    test(
      'submitPaste of text with no dish stores nothing and flags it',
      () async {
        // Arrange
        controller.text = '45 ₪\n12';

        // Act
        final ref = await controller.submitPaste();

        // Assert
        expect(ref, isNull);
        expect(controller.emptyPaste, isTrue);
        expect(repository.storedMenus, isEmpty);
      },
    );

    for (final word in <String>['hello', 'https://example.com']) {
      test('submitPaste of the one word "$word" stores nothing and flags it '
          '(#580)', () async {
        // Arrange
        controller.text = word;

        // Act
        final ref = await controller.submitPaste();

        // Assert
        expect(ref, isNull);
        expect(controller.emptyPaste, isTrue);
        expect(repository.storedMenus, isEmpty);
      });
    }

    group('pastedLink (#580)', () {
      final links = <String, VenueRef>{
        'https://cafe-noir.example/menu': const VenueRef(
          source: MenuSource.website,
          platformId: 'https://cafe-noir.example/menu',
        ),
        '  www.cafe.co.il  \n': const VenueRef(
          source: MenuSource.website,
          platformId: 'https://www.cafe.co.il',
        ),
        'Our menu: https://cafe.co.il/menu.': const VenueRef(
          source: MenuSource.website,
          platformId: 'https://cafe.co.il/menu',
        ),
        'https://wolt.com/he/isr/tel-aviv/restaurant/inventa': const VenueRef(
          source: MenuSource.wolt,
          platformId: 'inventa',
        ),
      };
      for (final MapEntry(key: text, value: ref) in links.entries) {
        test('is the venue "${text.trim()}" links to', () {
          // Act
          controller.text = text;

          // Assert
          expect(controller.pastedLink, ref);
        });
      }

      for (final text in <String>[
        '',
        'Steak 89',
        'hello',
        'vitrina-lilinblum',
        '123456',
        'https://cafe.co.il\nHummus 32',
        'Hummus 32 www.cafe.co.il',
      ]) {
        test('is null for ${text.isEmpty ? 'empty text' : '"$text"'}', () {
          // Act
          controller.text = text;

          // Assert
          expect(controller.pastedLink, isNull);
        });
      }

      test('follows the text as it is edited', () {
        // Act & Assert
        controller.text = 'https://cafe.co.il';
        expect(controller.pastedLink, isNotNull);
        controller.text = 'https://cafe.co.il\nHummus 32';
        expect(controller.pastedLink, isNull);
      });
    });

    test('editing the text clears the empty-paste flag', () async {
      // Arrange
      controller.text = '45 ₪';
      await controller.submitPaste();
      expect(controller.emptyPaste, isTrue);

      // Act
      controller.text = '45 ₪ x';

      // Assert
      expect(controller.emptyPaste, isFalse);
    });

    test('submitPaste with blank text does nothing', () async {
      // Act
      final ref = await controller.submitPaste();

      // Assert
      expect(ref, isNull);
      expect(controller.emptyPaste, isFalse);
      expect(repository.storedMenus, isEmpty);
    });

    test('does not notify after dispose when a store finishes late', () async {
      // Arrange
      final slow = ScanController(
        classifier: classifier,
        repository: repository,
        clock: clock,
        settingsStore: settings,
      )..text = 'Steak\nSalmon';

      // Act: dispose while the store is still in flight.
      final pending = slow.submitPaste();
      slow.dispose();

      // Assert: completing must not throw "used after dispose".
      expect(await pending, isNotNull);
    });
  });

  group('ScanController pages', () {
    late FakeMenuRepository repository;
    late FakeScannedMenuClassifier classifier;
    late FakeSettingsStore settings;
    late ScanController controller;

    ScannedPage page([int bytes = 4]) =>
        ScannedPage(mimeType: ScannedPage.jpeg, bytes: Uint8List(bytes));

    // [count] distinct pages, so equality does not collapse them.
    List<ScannedPage> distinct(int count) => [
      for (var i = 0; i < count; i++)
        ScannedPage(
          mimeType: ScannedPage.jpeg,
          bytes: Uint8List.fromList([i, 1, 2]),
        ),
    ];

    setUp(() {
      repository = FakeMenuRepository();
      classifier = FakeScannedMenuClassifier();
      settings = FakeSettingsStore();
      controller = ScanController(
        classifier: classifier,
        repository: repository,
        clock: FakeClock(_epoch),
        settingsStore: settings,
      );
    });

    tearDown(() => controller.dispose());

    test('a classifier that throws still clears analysing, so the Scan tab '
        'is never stuck (issue #278)', () async {
      // Arrange
      final gate = Completer<void>();
      classifier.gate = gate.future;
      controller.addPages(distinct(1));
      var notified = 0;
      controller.addListener(() => notified++);
      final pending = controller.analysePages();
      await pumpEventQueue();
      expect(controller.analysing, isTrue);

      // Act
      gate.completeError(const FakeHandshakeException());

      // Assert
      await expectLater(pending, throwsA(isA<FakeHandshakeException>()));
      expect(controller.analysing, isFalse);
      expect(controller.canAnalysePages, isTrue);
      expect(notified, 2);
    });

    test('starts with no pages and cannot analyse them', () {
      expect(controller.pages, isEmpty);
      expect(controller.atPageCap, isFalse);
      expect(controller.canAnalysePages, isFalse);
      expect(controller.analysing, isFalse);
      expect(controller.lastFailure, isNull);
    });

    test('addPages keeps the order and notifies once', () {
      // Arrange
      var notified = 0;
      controller.addListener(() => notified++);
      final first = distinct(3);

      // Act
      final rejection = controller.addPages(first);

      // Assert
      expect(rejection, isNull);
      expect(controller.pages, first);
      expect(controller.canAnalysePages, isTrue);
      expect(notified, 1);
    });

    test('the pages list cannot be modified from outside', () {
      controller.addPages(distinct(1));

      expect(() => controller.pages.add(page()), throwsUnsupportedError);
    });

    test('adding nothing does not notify', () {
      var notified = 0;
      controller
        ..addListener(() => notified++)
        ..addPages(const <ScannedPage>[]);

      expect(notified, 0);
    });

    test('a page of exactly maxScanPageBytes is accepted', () {
      final rejection = controller.addPages([page(maxScanPageBytes)]);

      expect(rejection, isNull);
      expect(controller.pages, hasLength(1));
    });

    test('a page over maxScanPageBytes is rejected with its own reason', () {
      // Act
      final rejection = controller.addPages([page(maxScanPageBytes + 1)]);

      // Assert
      expect(rejection, ScanPageRejection.pageTooLarge);
      expect(controller.pages, isEmpty);
    });

    test('an oversize page keeps the pages before it and drops the rest', () {
      // Arrange
      final ok = distinct(2);

      // Act
      final rejection = controller.addPages([
        ...ok,
        page(maxScanPageBytes + 1),
        ...distinct(1),
      ]);

      // Assert
      expect(rejection, ScanPageRejection.pageTooLarge);
      expect(controller.pages, ok);
    });

    test('maxScanPages pages fill the cap, one more is rejected', () {
      // Arrange
      final full = distinct(maxScanPages);

      // Act
      final fits = controller.addPages(full);
      final overflow = controller.addPages([page(9)]);

      // Assert
      expect(fits, isNull);
      expect(controller.atPageCap, isTrue);
      expect(overflow, ScanPageRejection.tooManyPages);
      expect(controller.pages, full);
    });

    test('a batch that crosses the cap keeps what fits', () {
      // Arrange
      controller.addPages(distinct(maxScanPages - 1));

      // Act
      final rejection = controller.addPages(distinct(3));

      // Assert
      expect(rejection, ScanPageRejection.tooManyPages);
      expect(controller.pages, hasLength(maxScanPages));
    });

    test('removePageAt removes that page and frees the cap', () {
      // Arrange
      final full = distinct(maxScanPages);
      controller
        ..addPages(full)
        // Act
        ..removePageAt(0);

      // Assert
      expect(controller.pages, full.sublist(1));
      expect(controller.atPageCap, isFalse);
    });

    test('clearPages removes every page and frees the cap (#614)', () {
      // Arrange
      var notified = 0;
      controller
        ..addPages(distinct(maxScanPages))
        ..addListener(() => notified++)
        // Act
        ..clearPages();

      // Assert
      expect(controller.pages, isEmpty);
      expect(controller.atPageCap, isFalse);
      expect(notified, 1);

      // Act: with no page there is nothing to clear, nor to notify.
      controller.clearPages();

      // Assert
      expect(notified, 1);
    });

    test('removePageAt ignores an index out of range', () {
      var notified = 0;
      controller
        ..addPages(distinct(1))
        ..addListener(() => notified++)
        ..removePageAt(-1)
        ..removePageAt(1);

      expect(controller.pages, hasLength(1));
      expect(notified, 0);
    });

    test('movePage forward puts the page at the target index', () {
      // Arrange
      final p = distinct(3);
      controller
        ..addPages(p)
        // Act
        ..movePage(0, 2);

      // Assert
      expect(controller.pages, [p[1], p[2], p[0]]);
    });

    test('movePage backward puts the page at the target index', () {
      final p = distinct(3);
      controller
        ..addPages(p)
        ..movePage(2, 0);

      expect(controller.pages, [p[2], p[0], p[1]]);
    });

    test('movePage notifies and clears lastFailure', () async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.timeout),
      );
      controller.addPages(distinct(2));
      await controller.analysePages();
      expect(controller.lastFailure, isNotNull);
      var notified = 0;
      controller
        ..addListener(() => notified++)
        // Act
        ..movePage(0, 1);

      // Assert
      expect(controller.lastFailure, isNull);
      expect(notified, 1);
    });

    test('movePage ignores same, out-of-range and negative indexes', () {
      final p = distinct(2);
      var notified = 0;
      controller
        ..addPages(p)
        ..addListener(() => notified++)
        ..movePage(1, 1)
        ..movePage(-1, 0)
        ..movePage(0, -1)
        ..movePage(2, 0)
        ..movePage(0, 2);

      expect(controller.pages, p);
      expect(notified, 0);
    });

    test('analysePages sends the pages in the moved order', () async {
      // Arrange
      final p = distinct(3);
      controller
        ..addPages(p)
        ..movePage(2, 0);

      // Act
      await controller.analysePages();

      // Assert
      expect(classifier.calls.single.$1.pages, [p[2], p[0], p[1]]);
    });

    test('analysePages with no pages does nothing', () async {
      expect(await controller.analysePages(), isNull);
      expect(classifier.calls, isEmpty);
    });

    test('analysePages classifies all pages in one call, stores the menu '
        'and its analysis and returns the ref', () async {
      // Arrange
      final scanned = distinct(3);
      controller.addPages(scanned);

      // Act
      final ref = await controller.analysePages();

      // Assert
      expect(classifier.calls, hasLength(1));
      expect(classifier.calls.single.$1.pages, scanned);
      final stored = repository.storedMenus.single;
      expect(ref, stored.venueRef);
      expect(ref!.source, MenuSource.scan);
      expect(repository.savedAnalyses.single.ref, ref);
      expect(repository.savedAnalyses.single.analysis, isA<MenuAnalysed>());
      expect(controller.lastFailure, isNull);
      expect(controller.analysing, isFalse);
    });

    test('the pages survive a successful analysis', () async {
      controller.addPages(distinct(2));

      await controller.analysePages();

      expect(controller.pages, hasLength(2));
    });

    test('the options carry the stored consent and the defaults for the '
        'rest', () async {
      // Arrange
      await settings.write(const AppSettings(estimationConsentGiven: false));
      controller.addPages(distinct(1));

      // Act
      await controller.analysePages();

      // Assert
      final options = classifier.calls.single.$2;
      expect(options.estimationConsentGiven, isFalse);
      expect(options.netCarbLimitGrams, defaultNetCarbLimitGrams);
      expect(options.dietaryConstraints, isEmpty);
    });

    test('movePage during an analysis does nothing', () async {
      // Arrange
      final gate = Completer<void>();
      classifier.gate = gate.future;
      final p = distinct(2);
      controller.addPages(p);
      final pending = controller.analysePages();
      await pumpEventQueue();

      // Act
      controller.movePage(0, 1);

      // Assert
      expect(controller.pages, p);
      gate.complete();
      await pending;
    });

    test('analysing is true while the classifier is reading', () async {
      // Arrange
      final gate = Completer<void>();
      classifier.gate = gate.future;
      controller.addPages(distinct(1));

      // Act
      final pending = controller.analysePages();
      await pumpEventQueue();

      // Assert: mid-flight the pages are locked and a second call is a no-op.
      expect(controller.analysing, isTrue);
      expect(controller.canAnalysePages, isFalse);
      expect(controller.addPages(distinct(1)), isNull);
      expect(controller.pages, hasLength(1));
      controller.removePageAt(0);
      expect(controller.pages, hasLength(1));
      expect(await controller.analysePages(), isNull);
      gate.complete();
      expect(await pending, isNotNull);
      expect(controller.analysing, isFalse);
      expect(classifier.calls, hasLength(1));
    });

    test(
      'a failure sets lastFailure, stores nothing and keeps the pages',
      () async {
        // Arrange
        classifier.respondWith(
          const ScannedMenuFailed(reason: MenuAnalysisFailureReason.timeout),
        );
        final scanned = distinct(2);
        controller.addPages(scanned);

        // Act
        final ref = await controller.analysePages();

        // Assert
        expect(ref, isNull);
        expect(controller.lastFailure, MenuAnalysisFailureReason.timeout);
        expect(controller.pages, scanned);
        expect(repository.storedMenus, isEmpty);
        expect(repository.savedAnalyses, isEmpty);
        expect(controller.canAnalysePages, isTrue);
      },
    );

    group('with a pages registry', () {
      late ScannedPagesRegistry registry;
      late ScanController registered;

      setUp(() {
        registry = ScannedPagesRegistry();
        registered = ScanController(
          classifier: classifier,
          repository: repository,
          clock: FakeClock(_epoch),
          settingsStore: settings,
          pagesRegistry: registry,
        );
      });

      tearDown(() => registered.dispose());

      test('a successful read puts the pages under the returned ref', () async {
        // Arrange
        final scanned = distinct(3);
        registered.addPages(scanned);

        // Act
        final ref = await registered.analysePages();

        // Assert: exactly the pages the classifier read, so the menu
        // screen's "View pages" shows what the model saw.
        expect(ref, isNotNull);
        expect(registry.get(ref!), ScannedMenu(pages: scanned));
        expect(registry.get(ref), classifier.calls.single.$1);
      });

      test('the pages the server found too small go with the scan '
          '(#565)', () async {
        // Arrange
        classifier.respondWith(
          ScannedMenuRead(
            menu: Menu(
              venueRef: const VenueRef(
                source: MenuSource.scan,
                platformId: 'small',
              ),
              currency: 'ILS',
              fetchedAt: _epoch,
              categories: const <MenuCategory>[],
            ),
            analysis: MenuAnalysed(
              dishes: const <AnalysedDish>[],
              unclassified: const <String>[],
              engine: const ModelEngine(model: 'keton', version: '0.4'),
              analysedAt: _epoch,
              options: const ClassificationOptions().snapshot,
            ),
            tooSmallPages: const <int>[2],
            unreadPages: const <int>[1],
            doubtfulPages: const <int>[2],
          ),
        );
        registered.addPages(distinct(2));

        // Act
        final ref = await registered.analysePages();

        // Assert
        expect(registry.tooSmallPages(ref!), <int>[2]);
        expect(registry.unreadPages(ref), <int>[1]);
        expect(registry.doubtfulPages(ref), <int>[2]);
      });

      test('editing the pages afterwards leaves the registered scan', () async {
        // Arrange
        final scanned = distinct(2);
        registered.addPages(scanned);
        final ref = await registered.analysePages();

        // Act
        registered
          ..removePageAt(0)
          ..addPages(distinct(4).sublist(3));

        // Assert
        expect(registry.get(ref!)!.pages, scanned);
      });

      test('a failure puts nothing in the registry', () async {
        // Arrange
        classifier.respondWith(
          const ScannedMenuFailed(reason: MenuAnalysisFailureReason.offline),
        );
        registered.addPages(distinct(2));

        // Act
        final ref = await registered.analysePages();

        // Assert: the ref the fake's first read would have used holds
        // nothing.
        expect(ref, isNull);
        expect(
          registry.get(
            const VenueRef(source: MenuSource.scan, platformId: 'fake-scan-1'),
          ),
          isNull,
        );
      });

      test('a read with no improvement puts none (issue #568)', () async {
        // Arrange
        registered.addPages(distinct(1));

        // Act
        final ref = await registered.analysePages();

        // Assert
        expect(registry.improvementFor(ref!), isNull);
      });

      test('a read naming an improvement puts it beside the pages, stamped '
          'with the time (issue #568)', () async {
        // Arrange
        final menu = Menu(
          venueRef: const VenueRef(source: MenuSource.scan, platformId: 'f1'),
          currency: 'ILS',
          fetchedAt: _epoch,
          categories: const <MenuCategory>[],
        );
        classifier.respondWith(
          ScannedMenuRead(
            menu: menu,
            analysis: MenuAnalysed(
              dishes: const <AnalysedDish>[],
              unclassified: const <String>[],
              engine: const ModelEngine(model: 'keton', version: '0.4'),
              analysedAt: _epoch,
            ),
            improvement: const ScanImprovementTicket(id: 'job-9'),
          ),
        );
        registered.addPages(distinct(1));

        // Act
        final ref = await registered.analysePages();

        // Assert
        expect(ref, menu.venueRef);
        expect(
          registry.improvementFor(ref!),
          PendingImprovement(id: 'job-9', since: _epoch),
        );
        expect(registry.get(ref), isNotNull);
      });
    });

    test('retry calls the classifier again with the same pages and clears '
        'the failure on success', () async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.offline),
      );
      controller.addPages(distinct(2));
      await controller.analysePages();

      // Act: the network is back.
      classifier.respondWith(
        ScannedMenuRead(
          menu: Menu(
            venueRef: const VenueRef(
              source: MenuSource.scan,
              platformId: 'retry',
            ),
            currency: 'ILS',
            fetchedAt: _epoch,
            categories: const <MenuCategory>[],
          ),
          analysis: MenuAnalysed(
            dishes: const <AnalysedDish>[],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'keton', version: '0.4'),
            analysedAt: _epoch,
            options: const ClassificationOptions().snapshot,
          ),
        ),
      );
      final ref = await controller.analysePages();

      // Assert
      expect(classifier.calls, hasLength(2));
      expect(classifier.calls.last.$1, classifier.calls.first.$1);
      expect(ref?.platformId, 'retry');
      expect(controller.lastFailure, isNull);
    });

    test('changing the pages clears a stale failure', () async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.badResponse),
      );
      controller.addPages(distinct(2));
      await controller.analysePages();

      // Act
      controller.removePageAt(0);

      // Assert
      expect(controller.lastFailure, isNull);
    });

    test('scanFailureRemedy offers a retry only where one can help '
        '(issue #587)', () {
      expect(
        {
          for (final reason in MenuAnalysisFailureReason.values)
            reason: scanFailureRemedy(reason),
        },
        {
          MenuAnalysisFailureReason.notConfigured: ScanFailureRemedy.pasteText,
          MenuAnalysisFailureReason.offline: ScanFailureRemedy.retry,
          MenuAnalysisFailureReason.timeout: ScanFailureRemedy.retry,
          MenuAnalysisFailureReason.rateLimited: ScanFailureRemedy.retry,
          MenuAnalysisFailureReason.badResponse: ScanFailureRemedy.retry,
          MenuAnalysisFailureReason.noDishesFound: ScanFailureRemedy.otherPages,
          MenuAnalysisFailureReason.backendUnreachable: ScanFailureRemedy.retry,
          MenuAnalysisFailureReason.consentWithheld: ScanFailureRemedy.settings,
          MenuAnalysisFailureReason.unavailable: ScanFailureRemedy.retry,
          MenuAnalysisFailureReason.tooLarge: ScanFailureRemedy.otherPages,
          MenuAnalysisFailureReason.unsupportedLanguage:
              ScanFailureRemedy.otherPages,
          MenuAnalysisFailureReason.otherLanguage: ScanFailureRemedy.otherPages,
        },
      );
    });

    for (final reason in MenuAnalysisFailureReason.values) {
      test('after $reason the pages can be sent again only if a retry can '
          'help, until they change (issue #587)', () async {
        // Arrange
        classifier.respondWith(ScannedMenuFailed(reason: reason));
        controller.addPages(distinct(2));

        // Act
        await controller.analysePages();

        // Assert
        final retries = scanFailureRemedy(reason) == ScanFailureRemedy.retry;
        expect(controller.lastFailureRemedy, scanFailureRemedy(reason));
        expect(controller.canAnalysePages, retries);
        controller.movePage(0, 1);
        expect(controller.canAnalysePages, isTrue);
      });
    }

    test(
      'clearFailure lets the pages be sent again and keeps the marks',
      () async {
        // Arrange
        classifier.respondWith(
          const ScannedMenuFailed(
            reason: MenuAnalysisFailureReason.noDishesFound,
            problem: ScanReadProblem.tooSmall,
            tooSmallPages: [1],
          ),
        );
        controller.addPages(distinct(1));
        await controller.analysePages();
        expect(controller.canAnalysePages, isFalse);
        var notified = 0;

        // Act: the second call has nothing left to clear.
        controller
          ..addListener(() => notified++)
          ..clearFailure()
          ..clearFailure();

        // Assert
        expect(controller.lastFailure, isNull);
        expect(controller.lastFailureProblem, isNull);
        expect(controller.canAnalysePages, isTrue);
        expect(controller.markOf(0), ScanPageMark.tooSmall);
        expect(notified, 1);
      },
    );

    test('a failure the server explained keeps its problem and marks the '
        'pages it named (issue #588)', () async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.tooSmall,
          tooSmallPages: [2, 9],
          unreadPages: [3],
        ),
      );
      controller.addPages(distinct(3));

      // Act
      await controller.analysePages();

      // Assert: page 9 is not one of these, so it marks nothing.
      expect(controller.lastFailure, MenuAnalysisFailureReason.noDishesFound);
      expect(controller.lastFailureProblem, ScanReadProblem.tooSmall);
      expect(
        [for (var i = -1; i <= 3; i++) controller.markOf(i)],
        [null, null, ScanPageMark.tooSmall, ScanPageMark.unread, null],
      );
    });

    test("a read marks the pages it named, for the menu screen's Take "
        'again (issue #588)', () async {
      // Arrange
      classifier.respondWith(
        ScannedMenuRead(
          menu: Menu(
            venueRef: const VenueRef(source: MenuSource.scan, platformId: 'm'),
            currency: 'ILS',
            fetchedAt: _epoch,
            categories: const <MenuCategory>[],
          ),
          analysis: MenuAnalysed(
            dishes: const <AnalysedDish>[],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'keton', version: '0.4'),
            analysedAt: _epoch,
          ),
          tooSmallPages: const <int>[1],
          unreadPages: const <int>[2],
        ),
      );
      controller.addPages(distinct(2));

      // Act
      await controller.analysePages();

      // Assert
      expect(controller.markOf(0), ScanPageMark.tooSmall);
      expect(controller.markOf(1), ScanPageMark.unread);
    });

    test('a mark follows its page, goes with it, and every mark is cleared '
        'by the next analysis (issue #588)', () async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.noDishesFound,
          problem: ScanReadProblem.tooSmall,
          tooSmallPages: [1],
          unreadPages: [3],
        ),
      );
      controller.addPages(distinct(3));
      await controller.analysePages();

      // Act: page 1 moves to the end, then the unread page is removed.
      controller.movePage(0, 2);

      // Assert
      expect(controller.markOf(2), ScanPageMark.tooSmall);
      expect(controller.markOf(1), ScanPageMark.unread);

      // Act
      controller.removePageAt(1);

      // Assert
      expect(controller.markOf(0), isNull);
      expect(controller.markOf(1), ScanPageMark.tooSmall);

      // Act: analysed again, the server names nothing.
      classifier.respondWith(
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.timeout),
      );
      await controller.analysePages();

      // Assert
      expect(controller.markOf(0), isNull);
      expect(controller.markOf(1), isNull);
    });

    test('does not notify after dispose when analysis finishes late', () async {
      // Arrange
      final gate = Completer<void>();
      classifier.gate = gate.future;
      final slow = ScanController(
        classifier: classifier,
        repository: repository,
        clock: FakeClock(_epoch),
        settingsStore: settings,
      )..addPages(distinct(1));

      // Act
      final pending = slow.analysePages();
      await pumpEventQueue();
      slow.dispose();
      gate.complete();

      // Assert
      expect(await pending, isNotNull);
    });
  });

  group('ScanController page limit and PDF shrink (D35)', () {
    late FakeMenuRepository repository;
    late FakeScannedMenuClassifier classifier;
    late ScannedPagesRegistry registry;
    late _TargetDownscaler downscaler;
    late _GatedPdfShrinker shrinker;
    late ScanController controller;

    ScannedPage sized(int bytes, {int seed = 0, String? mime}) => ScannedPage(
      mimeType: mime ?? ScannedPage.jpeg,
      bytes: Uint8List.fromList(
        List<int>.generate(bytes, (i) => (i + seed) & 0xff),
      ),
    );

    setUp(() {
      repository = FakeMenuRepository();
      classifier = FakeScannedMenuClassifier();
      registry = ScannedPagesRegistry();
      downscaler = _TargetDownscaler();
      shrinker = _GatedPdfShrinker();
      controller = ScanController(
        classifier: classifier,
        repository: repository,
        clock: FakeClock(_epoch),
        settingsStore: FakeSettingsStore(),
        pagesRegistry: registry,
        scanBudget: ScanBudget(
          downscaler: downscaler,
          pdfShrinker: shrinker,
          pageBytes: 4096,
        ),
      );
    });

    tearDown(() => controller.dispose());

    test('pages under the limit are sent as they were added', () async {
      // Arrange: six pages, each under the limit, together far over it.
      final originals = [for (var i = 0; i < 6; i++) sized(4000, seed: i)];
      expect(await controller.addPickedPages(originals), isNull);

      // Act
      final ref = await controller.analysePages();

      // Assert: nothing was shrunk for the sake of a total.
      expect(ref, isNotNull);
      expect(downscaler.calls, 0);
      final sent = classifier.calls.single.$1;
      expect(sent.pages, originals);
      expect(identical(registry.get(ref!), sent), isTrue);
    });

    test('a picked PDF over the limit is shrunk before it is added, and '
        'the screen is told while it is', () async {
      // Arrange
      final pdf = sized(9000, mime: ScannedPage.pdf);
      final seen = <bool>[];
      controller.addListener(() => seen.add(controller.shrinkingPdf));

      // Act
      final pending = controller.addPickedPages([pdf]);
      await pumpEventQueue();
      final during = (controller.shrinkingPdf, controller.canAnalysePages);
      shrinker.release();
      final rejection = await pending;

      // Assert
      expect(during, (true, false));
      expect(rejection, isNull);
      expect(controller.shrinkingPdf, isFalse);
      expect(seen, containsAllInOrder(<bool>[true, false]));
      expect(controller.pages.single.isPdf, isTrue);
      expect(controller.pages.single.bytes.length, 2048);
      expect(controller.shrinkLosses, isEmpty);
      expect(shrinker.calls.single, 4096);
    });

    test('a shrink that left pages out is kept per page until that page '
        'is removed', () async {
      // Arrange
      const report = PdfShrinkReport(
        pageCount: 40,
        pagesSent: 30,
        pagesOverPageCap: 10,
      );
      shrinker
        ..report = report
        ..release();

      // Act
      await controller.addPickedPages([
        sized(100, seed: 1),
        sized(9000, mime: ScannedPage.pdf),
      ]);

      // Assert
      expect(controller.shrinkLosses, [report]);
      controller.movePage(1, 0);
      expect(controller.shrinkLosses, [report]);
      controller.removePageAt(0);
      expect(controller.shrinkLosses, isEmpty);
    });

    test('a PDF that cannot be shrunk is refused, keeping the pages before '
        'it', () async {
      // Arrange
      shrinker
        ..result = const PdfNotShrunk(readable: true)
        ..release();
      final first = sized(100);

      // Act
      final rejection = await controller.addPickedPages([
        first,
        sized(9000, mime: ScannedPage.pdf),
        sized(100, seed: 2),
      ]);

      // Assert
      expect(rejection, ScanPageRejection.pdfNotShrunk);
      expect(controller.pages, [first]);
    });

    test('an image over the limit is re-encoded, and one that cannot be '
        'is refused', () async {
      // Arrange
      final stuck = ScanController(
        classifier: classifier,
        repository: repository,
        clock: FakeClock(_epoch),
        settingsStore: FakeSettingsStore(),
        scanBudget: ScanBudget(downscaler: _StuckDownscaler(), pageBytes: 10),
      );
      addTearDown(stuck.dispose);

      // Act
      final fitted = await controller.addPickedPages([sized(9000)]);
      final refused = await stuck.addPickedPages([sized(9000)]);

      // Assert
      expect(fitted, isNull);
      expect(controller.pages.single.bytes.length, 4096);
      expect(refused, ScanPageRejection.pageTooLarge);
      expect(stuck.pages, isEmpty);
    });

    test('pages past the cap are not shrunk and answer tooManyPages', () async {
      // Arrange
      controller.addPages([
        for (var i = 0; i < maxScanPages - 1; i++) sized(10, seed: i),
      ]);

      // Act
      final rejection = await controller.addPickedPages([
        sized(10, seed: 9),
        sized(9000, mime: ScannedPage.pdf),
      ]);

      // Assert
      expect(rejection, ScanPageRejection.tooManyPages);
      expect(controller.pages, hasLength(maxScanPages));
      expect(shrinker.calls, isEmpty);
    });

    test('the default budget refuses a PDF over the limit', () async {
      // Arrange: the controller built with no scanBudget.
      final plain = ScanController(
        classifier: classifier,
        repository: repository,
        clock: FakeClock(_epoch),
        settingsStore: FakeSettingsStore(),
      );
      addTearDown(plain.dispose);

      // Act
      final rejection = await plain.addPickedPages([
        sized(maxScanPageBytes + 1, mime: ScannedPage.pdf),
      ]);

      // Assert
      expect(rejection, ScanPageRejection.pdfNotShrunk);
      expect(plain.pages, isEmpty);
    });

    test('a page that no longer fits when sent sets pagesTooLarge and '
        'sends nothing', () async {
      // Arrange: added under maxScanPageBytes, checked against a smaller
      // limit by a budget that cannot shrink it.
      final stuck = ScanController(
        classifier: classifier,
        repository: repository,
        clock: FakeClock(_epoch),
        settingsStore: FakeSettingsStore(),
        scanBudget: ScanBudget(downscaler: _StuckDownscaler(), pageBytes: 10),
      )..addPages([sized(1024)]);
      addTearDown(stuck.dispose);

      // Act
      final ref = await stuck.analysePages();

      // Assert
      expect(ref, isNull);
      expect(stuck.pagesTooLarge, isTrue);
      expect(stuck.lastFailure, isNull);
      expect(classifier.calls, isEmpty);
      // Sending the same pages again cannot help (issue #587).
      expect(stuck.canAnalysePages, isFalse);
      stuck.addPages([sized(4, seed: 9)]);
      expect(stuck.pagesTooLarge, isFalse);
      expect(stuck.canAnalysePages, isTrue);
    });

    test('a call while a shrink is in flight does nothing', () async {
      // Arrange
      final pending = controller.addPickedPages([
        sized(9000, mime: ScannedPage.pdf),
      ]);
      await pumpEventQueue();

      // Act
      final second = await controller.addPickedPages([sized(10)]);
      shrinker.release();
      await pending;

      // Assert
      expect(second, isNull);
      expect(controller.pages, hasLength(1));
    });
  });

  group('ScanController QR codes (issue #182)', () {
    late FakeQrScanner scanner;
    late ScanController controller;

    ScanController build(QrScanner qrScanner) => ScanController(
      classifier: FakeScannedMenuClassifier(),
      repository: FakeMenuRepository(),
      clock: FakeClock(_epoch),
      settingsStore: FakeSettingsStore(),
      qrScanner: qrScanner,
    );

    setUp(() {
      scanner = FakeQrScanner();
      controller = build(scanner);
    });

    tearDown(() => controller.dispose());

    test('is unavailable, and scans nothing, without a scanner', () async {
      // Arrange
      final bare = ScanController(
        classifier: FakeScannedMenuClassifier(),
        repository: FakeMenuRepository(),
        clock: FakeClock(_epoch),
        settingsStore: FakeSettingsStore(),
      );
      addTearDown(bare.dispose);

      // Assert
      expect(bare.qrAvailable, isFalse);
      expect(await bare.scanQr(), isNull);
      expect(bare.qrNotice, isNull);
    });

    test('reports the scanner availability', () {
      expect(controller.qrAvailable, isTrue);
      expect(build(FakeQrScanner(available: false)).qrAvailable, isFalse);
    });

    test('a cancelled scan answers null and leaves no notice', () async {
      // Arrange: nothing queued, so the scanner answers null.

      // Act
      final venue = await controller.scanQr();

      // Assert
      expect(venue, isNull);
      expect(controller.qrNotice, isNull);
      expect(controller.qrScanning, isFalse);
      expect(scanner.scanCallCount, 1);
    });

    test('a Wolt code answers the venue to open', () async {
      // Arrange
      scanner.queuePayload(
        'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina-lilinblum',
      );

      // Act
      final venue = await controller.scanQr();

      // Assert
      expect(
        venue?.ref,
        const VenueRef(
          source: MenuSource.wolt,
          platformId: 'vitrina-lilinblum',
        ),
      );
      expect(controller.qrNotice, isNull);
    });

    test('a website or PDF code answers a website venue', () async {
      // Arrange
      scanner.queuePayload('https://static.rest.co.il/1/29092026/menu.pdf');

      // Act
      final venue = await controller.scanQr();

      // Assert
      expect(venue?.ref.source, MenuSource.website);
    });

    test(
      'a Tabit code answers null and keeps the unsupported notice',
      () async {
        // Arrange
        scanner.queuePayload(
          'https://tabitisrael.co.il/tabit-order?siteName=x',
        );

        // Act
        final venue = await controller.scanQr();

        // Assert
        expect(venue, isNull);
        expect(controller.qrNotice, const QrUnsupportedSource('Tabit'));
      },
    );

    test('an Instagram code answers null and asks for a photograph', () async {
      // Arrange
      scanner.queuePayload('https://www.instagram.com/cafe.noa');

      // Act
      final venue = await controller.scanQr();

      // Assert
      expect(venue, isNull);
      expect(controller.qrNotice, const QrPhotographInstead());
    });

    test('a payload that is not a URL asks for a photograph', () async {
      // Arrange
      scanner.queuePayload('Table 12');

      // Act
      await controller.scanQr();

      // Assert
      expect(controller.qrNotice, const QrPhotographInstead());
    });

    test('the next scan clears the previous notice', () async {
      // Arrange
      scanner
        ..queuePayload('Table 12')
        ..queuePayload(null);
      await controller.scanQr();
      expect(controller.qrNotice, isNotNull);

      // Act
      await controller.scanQr();

      // Assert
      expect(controller.qrNotice, isNull);
    });

    test('editing the paste or adding pages clears the notice', () async {
      // Arrange
      scanner
        ..queuePayload('Table 12')
        ..queuePayload('Table 13');
      await controller.scanQr();

      // Act & Assert
      controller.text = 'Steak';
      expect(controller.qrNotice, isNull);

      await controller.scanQr();
      expect(controller.qrNotice, isNotNull);
      controller.addPages(<ScannedPage>[
        ScannedPage(
          mimeType: ScannedPage.jpeg,
          bytes: Uint8List.fromList(<int>[1, 2, 3]),
        ),
      ]);
      expect(controller.qrNotice, isNull);
    });

    test(
      'is scanning while the camera is open, and ignores a second',
      () async {
        // Arrange
        final gate = Completer<String?>();
        final slow = _GatedQrScanner(gate.future);
        final gated = build(slow);
        addTearDown(gated.dispose);

        // Act
        final first = gated.scanQr();
        final second = await gated.scanQr();

        // Assert
        expect(gated.qrScanning, isTrue);
        expect(second, isNull);
        expect(slow.scanCallCount, 1);

        gate.complete('https://wolt.com/en/isr/tel-aviv/restaurant/a-b');
        expect(await first, isNotNull);
        expect(gated.qrScanning, isFalse);
      },
    );

    test('does not notify after dispose when the camera closes late', () async {
      // Arrange
      final gate = Completer<String?>();
      final slow = build(_GatedQrScanner(gate.future));

      // Act
      final pending = slow.scanQr();
      slow.dispose();
      gate.complete(null);

      // Assert
      expect(await pending, isNull);
    });
  });

  group('ScanController across visits to the tab (D112)', () {
    late FakeScannedMenuClassifier classifier;
    late FakeSettingsStore settings;
    late ScanController controller;

    final page = ScannedPage(
      mimeType: ScannedPage.jpeg,
      bytes: Uint8List.fromList([1, 2, 3]),
    );

    setUp(() {
      classifier = FakeScannedMenuClassifier();
      settings = FakeSettingsStore();
      controller = ScanController(
        classifier: classifier,
        repository: FakeMenuRepository(),
        clock: FakeClock(_epoch),
        settingsStore: settings,
      );
    });

    tearDown(() => controller.dispose());

    test('a new visit keeps what was not sent, and the way in', () {
      // Arrange
      controller
        ..addPages([page])
        ..text = 'סלמון 89'
        ..website = 'cafe.example'
        ..mode = ScanMode.website
        // Act
        ..startVisit();

      // Assert
      expect(controller.pages, [page]);
      expect(controller.text, 'סלמון 89');
      expect(controller.website, 'cafe.example');
      expect(controller.mode, ScanMode.website);
    });

    test('a menu waits to be taken, once, and only then do its pages '
        'leave', () async {
      // Arrange
      controller.addPages([page]);

      // Act: the scan ends while nobody looks.
      final ref = await controller.analysePages();
      controller.startVisit();

      // Assert: the menu waits with its pages.
      expect(ref, isNotNull);
      expect(controller.hasReadyMenu, isTrue);
      expect(controller.pages, [page]);
      expect(controller.takeReadyMenu(), ref);
      expect(controller.takeReadyMenu(), isNull);

      // Act: the next visit is for another restaurant.
      controller.startVisit();
      expect(controller.pages, isEmpty);
    });

    test('pages changed after a menu are kept: they were not sent', () async {
      // Arrange
      controller.addPages([page]);
      await controller.analysePages();
      controller
        ..takeReadyMenu()
        ..addPages([page])
        // Act
        ..startVisit();

      // Assert
      expect(controller.pages, hasLength(2));
    });

    test('a failure and its pages are there on the next visit', () async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(reason: MenuAnalysisFailureReason.timeout),
      );
      controller.addPages([page]);

      // Act
      await controller.analysePages();
      controller.startVisit();

      // Assert
      expect(controller.lastFailure, MenuAnalysisFailureReason.timeout);
      expect(controller.hasReadyMenu, isFalse);
      expect(controller.pages, [page]);
    });

    test('a text and an address that led to a menu leave, and the first way '
        'in is shown', () async {
      // Arrange
      controller
        ..mode = ScanMode.paste
        ..text = 'סלמון 89';
      await controller.submitPaste();
      controller
        ..takeReadyMenu()
        ..website = 'cafe.example'
        ..websiteOpened()
        // Act
        ..startVisit();

      // Assert
      expect(controller.text, isEmpty);
      expect(controller.website, isEmpty);
      expect(controller.mode, ScanMode.pages);
    });

    test('pages refused for lack of consent can be sent once it is given in '
        'Settings', () async {
      // Arrange
      classifier.respondWith(
        const ScannedMenuFailed(
          reason: MenuAnalysisFailureReason.consentWithheld,
        ),
      );
      controller.addPages([page]);
      await controller.analysePages();
      expect(controller.canAnalysePages, isFalse);
      await settings.update(
        (latest) => latest.copyWith(estimationConsentGiven: true),
      );

      // Act
      controller.startVisit();
      await pumpEventQueue();

      // Assert
      expect(controller.canAnalysePages, isTrue);
    });
  });
}

/// A [QrScanner] that answers when its [gate] completes.
final class _GatedQrScanner implements QrScanner {
  new(this.gate);

  final Future<String?> gate;
  int scanCallCount = 0;

  @override
  bool get isAvailable => true;

  @override
  Future<String?> scan() {
    scanCallCount++;
    return gate;
  }
}

/// A downscaler that answers a JPEG of exactly the target it was given,
/// counting its [downscaleTo] calls.
final class _TargetDownscaler implements ImageDownscaler {
  int calls = 0;

  @override
  Future<ScannedPage> downscale(ScannedPage page) async => page;

  @override
  Future<ScannedPage> downscaleTo(
    ScannedPage page, {
    required int targetBytes,
  }) async {
    calls++;
    if (page.bytes.length <= targetBytes) return page;
    return ScannedPage(
      mimeType: ScannedPage.jpeg,
      bytes: Uint8List.fromList(
        List<int>.generate(targetBytes, (i) => (i * 7 + calls) & 0xff),
      ),
    );
  }
}

/// A PDF shrinker that holds every call until [release], then answers
/// [result], or a PDF of half the target carrying [report].
final class _GatedPdfShrinker implements PdfShrinker {
  final Completer<void> _gate = Completer<void>();

  /// What a held call answers instead of a shrunk PDF, when set.
  PdfShrinkResult? result;

  /// The report a shrunk PDF carries.
  PdfShrinkReport report = const PdfShrinkReport(pageCount: 3, pagesSent: 3);

  /// The target of every call, in order.
  final List<int> calls = <int>[];

  /// Lets every held and later call answer.
  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<PdfShrinkResult> shrink(
    Uint8List pdf, {
    required int targetBytes,
  }) async {
    calls.add(targetBytes);
    await _gate.future;
    return result ?? PdfShrunk(Uint8List(targetBytes ~/ 2), report);
  }
}

/// A downscaler that never shrinks a page, whatever the target.
final class _StuckDownscaler implements ImageDownscaler {
  @override
  Future<ScannedPage> downscale(ScannedPage page) async => page;

  @override
  Future<ScannedPage> downscaleTo(
    ScannedPage page, {
    required int targetBytes,
  }) async => page;
}
