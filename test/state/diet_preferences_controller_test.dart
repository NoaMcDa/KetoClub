import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

const Set<DietProfile> _keto = {DietProfile.keto};

/// A menu opened once on this device.
final VisitEntry _visit = VisitEntry(
  ref: const VenueRef(source: MenuSource.scan, platformId: 'abc'),
  firstOpenedAt: DateTime.utc(2026),
  lastOpenedAt: DateTime.utc(2026),
  openCount: 1,
);

DietPreferencesController _controller(
  SettingsStore store, {
  FakeVisitHistoryStore? history,
  bool enabled = true,
}) {
  final controller = DietPreferencesController(
    store,
    history ?? FakeVisitHistoryStore(FakeClock(DateTime.utc(2026))),
    enabled: enabled,
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group('DietPreferencesController (D64)', () {
    test(
      'profiles is keto alone before load, then the stored choice',
      () async {
        // Arrange
        final controller = _controller(
          FakeSettingsStore(
            initial: const AppSettings(dietProfiles: {DietProfile.vegan}),
          ),
        );
        var notified = 0;
        controller.addListener(() => notified++);
        expect(controller.profiles, _keto);

        // Act
        await controller.load();

        // Assert
        expect(controller.profiles, const {DietProfile.vegan});
        expect(notified, 1);
      },
    );

    test(
      'load of the default choice notifies nobody and writes nothing',
      () async {
        // Arrange
        final store = FakeSettingsStore();
        final controller = _controller(store);
        var notified = 0;
        controller.addListener(() => notified++);

        // Act
        await controller.load();

        // Assert
        expect(notified, 0);
        expect(store.writeCallCount, 0);
      },
    );

    test('save keeps the choice in enum order, tells listeners, and leaves '
        'every other setting as another screen last wrote it', () async {
      // Arrange
      final store = FakeSettingsStore();
      final controller = _controller(store);
      await controller.load();
      await store.write(const AppSettings(languageTag: 'he'));
      var notified = 0;
      controller.addListener(() => notified++);

      // Act
      final saved = await controller.save({
        DietProfile.paleo,
        DietProfile.lowCarb,
      });

      // Assert
      expect(saved, isTrue);
      expect(controller.profiles.toList(), const [
        DietProfile.lowCarb,
        DietProfile.paleo,
      ]);
      expect(notified, 1);
      expect(
        await store.read(),
        const AppSettings(
          languageTag: 'he',
          dietProfiles: {DietProfile.lowCarb, DietProfile.paleo},
        ),
      );
    });

    test('save refuses an empty choice and changes nothing', () async {
      // Arrange
      final store = FakeSettingsStore();
      final controller = _controller(store);

      // Act
      final saved = await controller.save(const {});

      // Assert
      expect(saved, isFalse);
      expect(controller.profiles, _keto);
      expect(store.writeCallCount, 0);
    });

    test('the choice cannot be changed from outside', () async {
      // Arrange
      final controller = _controller(FakeSettingsStore());
      final mine = {DietProfile.vegan};
      await controller.save(mine);

      // Act
      mine.add(DietProfile.keto);

      // Assert
      expect(controller.profiles, const {DietProfile.vegan});
      expect(
        () => controller.profiles.add(DietProfile.keto),
        throwsUnsupportedError,
      );
    });

    test('needsFirstChoice only on a fresh install, until saved', () async {
      // Arrange
      final controller = _controller(FakeSettingsStore());
      expect(await controller.needsFirstChoice(), isTrue);

      // Act
      await controller.save({DietProfile.vegan});

      // Assert
      expect(await controller.needsFirstChoice(), isFalse);
    });

    test('skipFirstChoice keeps keto and is not asked again', () async {
      // Arrange
      final store = FakeSettingsStore();
      final controller = _controller(store);

      // Act
      await controller.skipFirstChoice();

      // Assert
      expect(controller.profiles, _keto);
      expect((await store.read()).dietProfiles, _keto);
      expect(await controller.needsFirstChoice(), isFalse);
    });

    test('an install with any saved setting, or any opened menu, is never '
        'asked', () async {
      // Arrange
      final settled = _controller(
        FakeSettingsStore(initial: const AppSettings(languageTag: 'en')),
      );
      final history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)))
        ..seed(_visit);
      final visited = _controller(FakeSettingsStore(), history: history);

      // Assert
      expect(await settled.needsFirstChoice(), isFalse);
      expect(await visited.needsFirstChoice(), isFalse);
      expect(visited.profiles, _keto);
    });

    test('a build that does not offer the preferences stays on keto '
        'whatever is stored, and asks and saves nothing', () async {
      // Arrange
      final store = FakeSettingsStore(
        initial: const AppSettings(dietProfiles: {DietProfile.vegan}),
      );
      final controller = _controller(store, enabled: false);

      // Act
      await controller.load();
      final saved = await controller.save({DietProfile.paleo});

      // Assert
      expect(controller.profiles, _keto);
      expect(saved, isFalse);
      expect(store.writeCallCount, 0);
      expect(
        await _controller(
          FakeSettingsStore(),
          enabled: false,
        ).needsFirstChoice(),
        isFalse,
      );
    });
  });
}
