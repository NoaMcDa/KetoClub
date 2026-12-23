import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/settings_store.dart';

/// Asserts the [SettingsStore] contract against the implementation
/// [build] returns. Call this from each implementation's own test file —
/// including the fake — passing a factory that returns a fresh, virgin
/// instance on every call (architecture.md §18.1, Liskov).
void runSettingsStoreContract(String name, SettingsStore Function() build) {
  group('$name (SettingsStore contract)', () {
    test('read on a virgin store returns AppSettings defaults', () async {
      final store = build();

      expect(await store.read(), equals(const AppSettings()));
    });

    test('read on a virgin store never returns null', () async {
      final store = build();

      final result = await store.read();

      expect(result, isNotNull);
      expect(result, isA<AppSettings>());
    });

    test('hasSaved is false on a virgin store, even once read, and true '
        'after a write or an update (D64)', () async {
      final written = build();
      final updated = build();

      await written.read();
      expect(await written.hasSaved(), isFalse);
      expect(await updated.hasSaved(), isFalse);

      await written.write(const AppSettings());
      await updated.update((latest) => latest);
      expect(await written.hasSaved(), isTrue);
      expect(await updated.hasSaved(), isTrue);
    });

    test('write then read round-trips the dietary preferences (D64)', () async {
      final store = build();
      const chosen = {DietProfile.vegan, DietProfile.lowCarb};

      expect((await store.read()).dietProfiles, {DietProfile.keto});
      await store.write(const AppSettings(dietProfiles: chosen));

      expect((await store.read()).dietProfiles, chosen);
    });

    test('write then read round-trips the written settings', () async {
      final store = build();
      const settings = AppSettings(
        languageTag: 'he',
        filter: MenuFilter.greenOnly,
        estimationConsentGiven: false,
        lastVenue: VenueRef(source: MenuSource.wolt, platformId: 'v1'),
        themeMode: AppThemeMode.dark,
        lastFilter: MenuFilter.yellowOnly,
        discoveryPlaceId: 'haifa',
      );

      await store.write(settings);

      expect(await store.read(), equals(settings));
    });

    test('write then read round-trips the chosen place, and its removal '
        '(issue #443)', () async {
      final store = build();

      await store.write(const AppSettings(discoveryPlaceId: 'tel-aviv'));
      expect((await store.read()).discoveryPlaceId, equals('tel-aviv'));

      await store.write((await store.read()).copyWith(discoveryPlaceId: null));
      expect((await store.read()).discoveryPlaceId, isNull);
    });

    test('write then read round-trips a chosen street, and a city '
        'replacing it (issue #449)', () async {
      final store = build();
      const street = StreetPlace(
        label: 'Herzl 10, Tel Aviv',
        latitude: 32.0625697,
        longitude: 34.7698648,
      );

      await store.write(const AppSettings(discoveryStreet: street));
      final read = await store.read();
      expect(read.discoveryStreet, equals(street));
      expect(read.discoveryPlaceId, isNull);

      await store.write(
        read.copyWith(discoveryPlaceId: 'haifa', discoveryStreet: null),
      );
      final replaced = await store.read();
      expect(replaced.discoveryPlaceId, 'haifa');
      expect(replaced.discoveryStreet, isNull);
    });

    test(
      'write then read round-trips every MenuFilter as lastFilter',
      () async {
        final store = build();

        for (final filter in MenuFilter.values) {
          await store.write(AppSettings(lastFilter: filter));

          expect((await store.read()).lastFilter, equals(filter));
        }
      },
    );

    test('write then read round-trips lastFilter as null when unset', () async {
      final store = build();

      await store.write(const AppSettings(lastFilter: MenuFilter.redOnly));
      await store.write(const AppSettings());

      expect((await store.read()).lastFilter, isNull);
    });

    test('write then read round-trips every AppThemeMode value', () async {
      final store = build();

      for (final mode in AppThemeMode.values) {
        await store.write(AppSettings(themeMode: mode));

        expect((await store.read()).themeMode, equals(mode));
      }
    });

    test('write then read round-trips settings at their defaults', () async {
      final store = build();

      await store.write(const AppSettings());

      expect(await store.read(), equals(const AppSettings()));
    });

    test('write then write replaces the settings, not merges them', () async {
      final store = build();

      await store.write(const AppSettings(languageTag: 'he'));
      await store.write(const AppSettings(languageTag: 'en'));

      expect((await store.read()).languageTag, equals('en'));
    });

    test('read never throws', () async {
      final store = build();

      await expectLater(store.read(), completes);
    });

    test('write never throws', () async {
      final store = build();

      await expectLater(store.write(const AppSettings()), completes);
    });

    test('update applies the change to the latest stored settings, not to '
        'an older snapshot (issue #287)', () async {
      // Arrange: a snapshot is read, then consent is withdrawn elsewhere.
      final store = build();
      final snapshot = await store.read();
      await store.write(snapshot.copyWith(estimationConsentGiven: false));

      // Act: the snapshot's holder changes only its own field.
      final saved = await store.update(
        (latest) => latest.copyWith(themeMode: AppThemeMode.dark),
      );

      // Assert: the withdrawal survives, and update answers what it saved.
      final result = await store.read();
      expect(result.estimationConsentGiven, isFalse);
      expect(result.themeMode, AppThemeMode.dark);
      expect(saved, equals(result));
    });

    test('two overlapping updates both land (issue #287)', () async {
      final store = build();
      const venue = VenueRef(source: MenuSource.wolt, platformId: 'v1');

      await Future.wait(<Future<AppSettings>>[
        store.update((latest) => latest.copyWith(lastVenue: venue)),
        store.update(
          (latest) => latest.copyWith(lastFilter: MenuFilter.greenOnly),
        ),
      ]);

      final result = await store.read();
      expect(result.lastVenue, equals(venue));
      expect(result.lastFilter, equals(MenuFilter.greenOnly));
    });

    test('update never throws when the change does not', () async {
      final store = build();

      await expectLater(store.update((latest) => latest), completes);
    });
  });
}
