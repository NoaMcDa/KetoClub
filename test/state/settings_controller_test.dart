import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/menu/platform_menu_adapter.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/settings_controller.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_my_places_store.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

/// A history that notes how many repository clears had happened when
/// [clear] ran, so a test can pin the order of the two clears. Every other
/// method is forwarded to a [FakeVisitHistoryStore].
final class _OrderRecordingHistory implements VisitHistoryStore {
  new(this.repository);

  final FakeMenuRepository repository;
  final FakeVisitHistoryStore inner = FakeVisitHistoryStore(
    FakeClock(DateTime.utc(2026)),
  );

  /// The repository's clear count at each [clear] call.
  final List<int> repositoryClearsAtClear = <int>[];

  @override
  Future<List<VisitEntry>> entries() => inner.entries();

  @override
  Future<void> clear() {
    repositoryClearsAtClear.add(repository.clearCacheCallCount);
    return inner.clear();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('SettingsController', () {
    late FakeSettingsStore settings;
    late FakeMenuRepository repository;
    late SettingsController controller;

    setUp(() {
      settings = FakeSettingsStore();
      repository = FakeMenuRepository();
      controller = SettingsController(settings, repository);
    });

    test('initial state before load has the defaults', () async {
      // Arrange: settings seeded before load() is ever called.
      await settings.write(
        const AppSettings(languageTag: 'he', estimationConsentGiven: false),
      );
      final freshController = SettingsController(settings, repository);

      // Act / Assert: nothing has been read yet. consentGiven starts at
      // the D16 default (true, issue #167), languageTag/filter at
      // AppSettings defaults.
      expect(freshController.consentGiven, isTrue);
      expect(freshController.languageTag, isNull);
      expect(freshController.filter, MenuFilter.all);
      expect(freshController.isBusy, isFalse);
    });

    test('a fresh install (defaults) has consent on: using the app '
        'accepts the terms (D16, D42, issue #604)', () async {
      // Act / Assert: before and after reading a virgin store.
      expect(controller.consentGiven, isTrue);
      await controller.load();
      expect(controller.consentGiven, isTrue);
    });

    test('load populates consentGiven languageTag and filter', () async {
      // Arrange
      await settings.write(
        const AppSettings(
          languageTag: 'he',
          filter: MenuFilter.greenOnly,
          estimationConsentGiven: false,
        ),
      );

      // Act
      await controller.load();

      // Assert: the seeded refusal wins over the D16 default (issue
      // #167).
      expect(controller.consentGiven, isFalse);
      expect(controller.languageTag, 'he');
      expect(controller.filter, MenuFilter.greenOnly);
    });

    test('load toggles isBusy true then false', () async {
      // Arrange
      final states = <bool>[];
      controller.addListener(() => states.add(controller.isBusy));

      // Act
      await controller.load();

      // Assert
      expect(states, [true, false]);
      expect(controller.isBusy, isFalse);
    });

    test(
      'setConsent persists consent without clobbering a prior filter',
      () async {
        // Arrange
        await controller.setFilter(MenuFilter.greenOnly);

        // Act
        await controller.setConsent(given: true);

        // Assert: the filter set first survives the consent write second.
        expect(controller.filter, MenuFilter.greenOnly);
        expect(controller.consentGiven, isTrue);
        expect((await settings.read()).filter, MenuFilter.greenOnly);
        expect((await settings.read()).estimationConsentGiven, isTrue);
      },
    );

    test(
      'setLanguage persists language without clobbering prior consent',
      () async {
        // Arrange
        await controller.setConsent(given: true);

        // Act
        await controller.setLanguage('he');

        // Assert: the consent set first survives the language write second.
        expect(controller.consentGiven, isTrue);
        expect(controller.languageTag, 'he');
        expect((await settings.read()).estimationConsentGiven, isTrue);
        expect((await settings.read()).languageTag, 'he');
      },
    );

    test(
      'setFilter persists filter without clobbering prior language',
      () async {
        // Arrange
        await controller.setLanguage('en');

        // Act
        await controller.setFilter(MenuFilter.all);

        // Assert: the language set first survives the filter write second.
        expect(controller.languageTag, 'en');
        expect(controller.filter, MenuFilter.all);
        expect((await settings.read()).languageTag, 'en');
        expect((await settings.read()).filter, MenuFilter.all);
      },
    );

    test('setLanguage with null clears a previously set tag', () async {
      // Arrange
      await controller.setLanguage('he');
      expect(controller.languageTag, 'he');

      // Act
      await controller.setLanguage(null);

      // Assert
      expect(controller.languageTag, isNull);
      expect((await settings.read()).languageTag, isNull);
    });

    test(
      'setThemeMode persists the mode without clobbering prior language',
      () async {
        // Arrange
        await controller.setLanguage('he');

        // Act
        await controller.setThemeMode(AppThemeMode.dark);

        // Assert: the language set first survives the mode write second.
        expect(controller.languageTag, 'he');
        expect(controller.themeMode, AppThemeMode.dark);
        expect((await settings.read()).languageTag, 'he');
        expect((await settings.read()).themeMode, AppThemeMode.dark);
      },
    );

    test('setThemeMode toggles isBusy true then false', () async {
      // Arrange
      final states = <bool>[];
      controller.addListener(() => states.add(controller.isBusy));

      // Act
      await controller.setThemeMode(AppThemeMode.light);

      // Assert
      expect(states, [true, false]);
    });

    test('load populates themeMode', () async {
      // Arrange
      await settings.write(const AppSettings(themeMode: AppThemeMode.dark));

      // Act
      await controller.load();

      // Assert
      expect(controller.themeMode, equals(AppThemeMode.dark));
    });

    test(
      'load counts the Recent list, not the raw cache (issue #488)',
      () async {
        // Arrange: two quick-score cache entries nobody opened, one visit.
        const refA = VenueRef(source: MenuSource.wolt, platformId: 'a');
        const refB = VenueRef(source: MenuSource.wolt, platformId: 'b');
        final fetchedA = await repository.load(refA) as MenuFetched;
        final fetchedB = await repository.load(refB) as MenuFetched;
        repository
          ..seedCache(CachedMenu(menu: fetchedA.menu))
          ..seedCache(CachedMenu(menu: fetchedB.menu));
        final history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)));
        await history.recordVisit(refA);
        final withHistory = SettingsController(settings, repository, history);

        // Act
        await withHistory.load();

        // Assert
        expect(withHistory.recentMenuCount, equals(1));
      },
    );

    test('clearCache also empties My places, counts it again and says '
        'there is nothing left to clear (issue #655)', () async {
      // Arrange
      final myPlaces = FakeMyPlacesStore()
        ..seed(
          const PlaceMemory(
            ref: VenueRef(source: MenuSource.wolt, platformId: 'a'),
          ).withLiked(DateTime.utc(2026)),
        );
      final withPlaces = SettingsController(
        settings,
        repository,
        const NoVisitHistoryStore(),
        myPlaces,
      );
      await withPlaces.load();
      expect(withPlaces.myPlacesCount, 1);
      expect(withPlaces.recentMenuCount, 0);
      expect(withPlaces.hasHistory, isTrue);

      // Act
      await withPlaces.clearCache();

      // Assert
      expect(myPlaces.clearCallCount, 1);
      expect(withPlaces.myPlacesCount, 0);
      expect(withPlaces.hasHistory, isFalse);
    });

    test('clearCache delegates to the repository', () async {
      // Act
      await controller.clearCache();

      // Assert
      expect(repository.clearCacheCallCount, 1);
    });

    test('clearCache clears the visit history once, after the repository '
        '(issue #314)', () async {
      // Arrange
      final history = _OrderRecordingHistory(repository);
      final withHistory = SettingsController(settings, repository, history);

      // Act
      await withHistory.clearCache();

      // Assert: one clear, made when the repository had cleared once.
      expect(history.inner.clearCallCount, 1);
      expect(history.repositoryClearsAtClear, [1]);
      expect(repository.clearCacheCallCount, 1);
    });

    test('clearCache resets lastVenue and lastFilter without clobbering '
        'other settings (issue #55)', () async {
      // Arrange
      await settings.write(
        const AppSettings(
          languageTag: 'he',
          lastVenue: VenueRef(source: MenuSource.wolt, platformId: 'v1'),
          lastFilter: MenuFilter.redOnly,
        ),
      );
      await controller.load();

      // Act
      await controller.clearCache();

      // Assert
      final stored = await settings.read();
      expect(stored.lastVenue, isNull);
      expect(stored.lastFilter, isNull);
      expect(stored.languageTag, 'he');
    });

    test('clearCache refreshes recentMenuCount to 0', () async {
      // Arrange
      const ref = VenueRef(source: MenuSource.wolt, platformId: 'a');
      final fetched = await repository.load(ref) as MenuFetched;
      repository.seedCache(CachedMenu(menu: fetched.menu));
      final history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)));
      await history.recordVisit(ref);
      controller = SettingsController(settings, repository, history);
      await controller.load();
      expect(controller.recentMenuCount, equals(1));

      // Act
      await controller.clearCache();

      // Assert
      expect(controller.recentMenuCount, equals(0));
    });

    test('setConsent toggles isBusy true then false', () async {
      // Arrange
      final states = <bool>[];
      controller.addListener(() => states.add(controller.isBusy));

      // Act
      await controller.setConsent(given: true);

      // Assert
      expect(states, [true, false]);
    });

    test('clearCache notifies listeners exactly twice', () async {
      // Arrange
      var count = 0;
      controller.addListener(() => count++);

      // Act
      await controller.clearCache();

      // Assert
      expect(count, 2);
    });

    test('a setter changes only its own field, never reverting what was '
        'written since load (issue #287)', () async {
      // Arrange: Settings loaded, then a venue opened, a filter and a
      // place chosen elsewhere, and consent withdrawn.
      await controller.load();
      const venue = VenueRef(source: MenuSource.wolt, platformId: 'v1');
      await settings.write(
        const AppSettings(
          lastVenue: venue,
          lastFilter: MenuFilter.greenOnly,
          estimationConsentGiven: false,
          discoveryPlaceId: 'haifa',
        ),
      );

      // Act
      await controller.setThemeMode(AppThemeMode.dark);
      await controller.setFilter(MenuFilter.redOnly);

      // Assert
      final stored = await settings.read();
      expect(stored.lastVenue, venue);
      expect(stored.lastFilter, MenuFilter.greenOnly);
      expect(stored.estimationConsentGiven, isFalse);
      expect(stored.discoveryPlaceId, 'haifa');
      expect(stored.themeMode, AppThemeMode.dark);
      expect(stored.filter, MenuFilter.redOnly);
      // The controller now holds what was saved.
      expect(controller.consentGiven, isFalse);
    });
  });
}
