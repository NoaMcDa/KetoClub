import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_store_contract.dart';

/// The method channel the default `SharedPreferencesStorePlatform`
/// (`MethodChannelSharedPreferencesStore`) talks to. Mocked directly, and
/// only by the very first test below, so `SharedPreferences.getInstance`
/// resolves through a real (mocked) channel rather than the in-memory
/// store `SharedPreferences.setMockInitialValues` installs for every
/// later test in this file.
const MethodChannel _prefsChannel = MethodChannel(
  'plugins.flutter.io/shared_preferences',
);

/// A fresh [PrefsSettingsStore] whose loader is `SharedPreferences
/// .getInstance` over a freshly mocked, initially empty store.
PrefsSettingsStore _buildStore() {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  return PrefsSettingsStore(load: SharedPreferences.getInstance);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Runs first, and deliberately outside every group below: it is the
  // only test that must see the real (mocked) shared_preferences channel
  // rather than the in-memory store `SharedPreferences
  // .setMockInitialValues` swaps in for every other test in this file.
  test(
    'write completes without throwing when the platform rejects the value',
    () async {
      // Arrange: the load succeeds (a plain "getAll") but the persist
      // call fails, driving PrefsSettingsStore.write's second catch —
      // the one guarding the actual disk write, not the load.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_prefsChannel, (call) async {
            switch (call.method) {
              case 'getAll':
                return <String, Object>{};
              case 'setString':
                throw PlatformException(code: 'boom', message: 'disk full');
              default:
                throw MissingPluginException('Unhandled: ${call.method}');
            }
          });
      final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

      // Act & Assert
      await expectLater(store.write(const AppSettings()), completes);
    },
  );

  // Also runs before any `setMockInitialValues` call, for the same
  // reason as the test above — this one drives the write catch's other
  // branch, `on MissingPluginException`.
  test('write completes without throwing when no shared_preferences plugin '
      'is registered', () async {
    // Arrange
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_prefsChannel, (call) async {
          switch (call.method) {
            case 'getAll':
              return <String, Object>{};
            case 'setString':
              throw MissingPluginException('no plugin registered');
            default:
              throw MissingPluginException('Unhandled: ${call.method}');
          }
        });
    final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

    // Act & Assert
    await expectLater(store.write(const AppSettings()), completes);
  });

  runSettingsStoreContract('PrefsSettingsStore', _buildStore);

  group('PrefsSettingsStore', () {
    test('read returns defaults when the stored string is corrupt', () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.ketoclub_settings': 'not valid json{',
      });
      final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

      // Act
      final result = await store.read();

      // Assert: the defaults, but consent withheld (issue #281): the lost
      // value may have been a refusal.
      expect(result, equals(const AppSettings(estimationConsentGiven: false)));
    });

    test(
      'read returns defaults when the stored JSON is shaped wrong',
      () async {
        // Arrange
        SharedPreferences.setMockInitialValues(<String, Object>{
          'flutter.ketoclub_settings': '"just a string, not a map"',
        });
        final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

        // Act
        final result = await store.read();

        // Assert
        expect(
          result,
          equals(const AppSettings(estimationConsentGiven: false)),
        );
      },
    );

    test(
      'one unreadable field no longer resets the others (issue #281)',
      () async {
        // Arrange: a refusal, a language and a theme, with a bad filter.
        SharedPreferences.setMockInitialValues(<String, Object>{
          'flutter.ketoclub_settings':
              '{"languageTag":"he","filter":"bogus",'
              '"estimationConsentGiven":false,"themeMode":"dark"}',
        });
        final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

        // Act
        final result = await store.read();

        // Assert
        expect(result.estimationConsentGiven, isFalse);
        expect(result.languageTag, 'he');
        expect(result.themeMode, equals(AppThemeMode.dark));
        expect(result.filter, equals(MenuFilter.all));
      },
    );

    test('an install that persisted greenAndYellow before issue #35 changed '
        'the default and the Settings control still loads it without a '
        'crash', () async {
      // Arrange: the exact JSON shape `PrefsSettingsStore` wrote before
      // `AppSettings`'s default filter changed from greenAndYellow to
      // all, and before the Settings screen's control dropped
      // greenAndYellow as a choice — `MenuFilter.tryParse` still knows
      // the name (models/analysis.dart), so this must decode cleanly
      // rather than falling back to today's defaults.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.ketoclub_settings':
            '{"languageTag":null,"filter":"greenAndYellow",'
            '"estimationConsentGiven":false,"lastVenue":null}',
      });
      final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

      // Act
      final result = await store.read();

      // Assert: the persisted value survives, not today's default.
      expect(result.filter, equals(MenuFilter.greenAndYellow));
      expect(result.languageTag, isNull);
      expect(result.estimationConsentGiven, isFalse);
      expect(result.lastVenue, isNull);
    });

    test(
      'write then read round-trips languageTag and lastVenue as null',
      () async {
        // Arrange
        final store = _buildStore();
        await store.write(const AppSettings(languageTag: 'en'));

        // Act
        await store.write(const AppSettings());
        final result = await store.read();

        // Assert
        expect(result.languageTag, isNull);
        expect(result.lastVenue, isNull);
      },
    );

    test(
      'write then write replaces the settings rather than merging them',
      () async {
        // Arrange: the first write explicitly refuses consent so the
        // second write is seen to *replace* it, not merge with it. D16
        // (issue #167) flipped the default to true, so writing plain
        // defaults after this must read as true again.
        final store = _buildStore();
        await store.write(
          const AppSettings(
            languageTag: 'he',
            estimationConsentGiven: false,
            lastVenue: VenueRef(source: MenuSource.wolt, platformId: 'v1'),
          ),
        );

        // Act
        await store.write(const AppSettings(languageTag: 'en'));
        final result = await store.read();

        // Assert
        expect(result, equals(const AppSettings(languageTag: 'en')));
        expect(result.estimationConsentGiven, isTrue);
        expect(result.lastVenue, isNull);
      },
    );

    test('read returns defaults when the loader throws', () async {
      // Arrange
      final store = PrefsSettingsStore(
        load: () =>
            Future<SharedPreferences>.error(PlatformException(code: 'boom')),
      );

      // Act
      final result = await store.read();

      // Assert
      expect(result, equals(const AppSettings()));
    });

    test('read returns defaults when the loader throws no-plugin', () async {
      // Arrange
      final store = PrefsSettingsStore(
        load: () => Future<SharedPreferences>.error(
          MissingPluginException('no shared_preferences plugin'),
        ),
      );

      // Act
      final result = await store.read();

      // Assert
      expect(result, equals(const AppSettings()));
    });

    test('write completes without throwing when the loader throws', () async {
      // Arrange
      final store = PrefsSettingsStore(
        load: () => Future<SharedPreferences>.error(
          MissingPluginException('no shared_preferences plugin'),
        ),
      );

      // Act & Assert
      await expectLater(store.write(const AppSettings()), completes);
    });

    test(
      'the loader is invoked once across several read and write calls',
      () async {
        // Arrange
        SharedPreferences.setMockInitialValues(<String, Object>{});
        var loadCount = 0;
        final store = PrefsSettingsStore(
          load: () {
            loadCount++;
            return SharedPreferences.getInstance();
          },
        );

        // Act
        await store.read();
        await store.write(const AppSettings(languageTag: 'he'));
        await store.read();
        await store.write(const AppSettings(languageTag: 'en'));

        // Assert
        expect(loadCount, equals(1));
      },
    );

    test(
      'an install that persisted settings before issue #58 added themeMode '
      'decodes themeMode as system rather than failing the whole record',
      () async {
        // Arrange: the exact JSON shape PrefsSettingsStore wrote before
        // AppThemeMode existed — no "themeMode" key at all.
        SharedPreferences.setMockInitialValues(<String, Object>{
          'flutter.ketoclub_settings':
              '{"languageTag":"he","filter":"greenOnly",'
              '"estimationConsentGiven":true,"lastVenue":null}',
        });
        final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

        // Act
        final result = await store.read();

        // Assert: every pre-existing field survives, and the new field
        // defaults rather than invalidating the record.
        expect(result.themeMode, equals(AppThemeMode.system));
        expect(result.languageTag, equals('he'));
        expect(result.filter, equals(MenuFilter.greenOnly));
        expect(result.estimationConsentGiven, isTrue);
      },
    );

    test('read decodes an unrecognised themeMode as system rather than '
        "falling back to today's defaults for the whole record", () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.ketoclub_settings':
            '{"languageTag":"he","filter":"all",'
            '"estimationConsentGiven":false,"lastVenue":null,'
            '"themeMode":"sepia"}',
      });
      final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

      // Act
      final result = await store.read();

      // Assert
      expect(result.themeMode, equals(AppThemeMode.system));
      expect(result.languageTag, equals('he'));
    });

    test('a record an older build saved with the removed net-carb limit and '
        'dietary toggles reads without error, keeps every other field, and '
        'loses those keys on the next write', () async {
      // Arrange: the JSON shape written while the settings existed,
      // including values no longer readable as anything at all.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.ketoclub_settings':
            '{"languageTag":"he","filter":"greenOnly",'
            '"estimationConsentGiven":true,"lastVenue":null,'
            '"themeMode":"dark","netCarbLimitGrams":40,'
            '"seedOilFree":true,"dairyFree":"yes","carnivoreOnly":1}',
      });
      final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

      // Act
      final result = await store.read();
      await store.write(result);

      // Assert
      expect(
        result,
        equals(
          const AppSettings(
            languageTag: 'he',
            filter: MenuFilter.greenOnly,
            themeMode: AppThemeMode.dark,
          ),
        ),
      );
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('ketoclub_settings')!;
      for (final key in <String>[
        'netCarbLimitGrams',
        'seedOilFree',
        'dairyFree',
        'carnivoreOnly',
      ]) {
        expect(stored, isNot(contains(key)));
      }
    });

    test('AppSettings.tryFrom decodes a stored consent value of false as '
        'false, so an install that already refused before D16 keeps its '
        'refusal (issue #167)', () {
      // Act: the legacy JSON shape carrying a refusal.
      final decoded = AppSettings.tryFrom(<String, Object?>{
        'languageTag': null,
        'filter': 'all',
        'estimationConsentGiven': false,
        'lastVenue': null,
      });

      // Assert
      expect(decoded, isNotNull);
      expect(decoded!.estimationConsentGiven, isFalse);
    });

    test('AppSettings.tryFrom decodes a missing estimationConsentGiven key '
        'as the D16 default of true (issue #167), so an install so old it '
        'predates the field lands on the new default rather than being '
        'invalidated for the whole record', () {
      // Act
      final decoded = AppSettings.tryFrom(<String, Object?>{
        'languageTag': null,
        'filter': 'all',
        'lastVenue': null,
      });

      // Assert
      expect(decoded, isNotNull);
      expect(decoded!.estimationConsentGiven, isTrue);
    });

    test('AppSettings.tryFrom ignores the disclosureSeen key an older '
        'build wrote, and toJson no longer writes it (D42, issue #604)', () {
      // Act
      final decoded = AppSettings.tryFrom(<String, Object?>{
        'languageTag': null,
        'filter': 'all',
        'estimationConsentGiven': false,
        'lastVenue': null,
        'disclosureSeen': true,
      });

      // Assert: the refusal stays; the banner's key is gone.
      expect(decoded, equals(const AppSettings(estimationConsentGiven: false)));
      expect(decoded!.toJson().containsKey('disclosureSeen'), isFalse);
    });

    test('AppSettings.tryFrom round-trips discoveryPlaceId through toJson '
        'and back (issue #443)', () {
      // Arrange
      const settings = AppSettings(discoveryPlaceId: 'haifa');

      // Act
      final json = settings.toJson();
      final decoded = AppSettings.tryFrom(json);

      // Assert
      expect(json['discoveryPlaceId'], 'haifa');
      expect(decoded, equals(settings));
    });

    test('AppSettings.tryFrom reads a missing, empty or non-string '
        'discoveryPlaceId as null and keeps every other field (issue '
        '#443)', () {
      for (final raw in <Object?>[null, '', 7, true]) {
        // Act
        final decoded = AppSettings.tryFrom(<String, Object?>{
          'languageTag': 'he',
          'filter': 'all',
          'estimationConsentGiven': true,
          'lastVenue': null,
          // Left out altogether for null: the missing-key case.
          'discoveryPlaceId': ?raw,
        });

        // Assert
        expect(decoded, isNotNull, reason: '$raw');
        expect(decoded!.discoveryPlaceId, isNull, reason: '$raw');
        expect(decoded.languageTag, 'he', reason: '$raw');
      }
    });

    test('AppSettings.tryFrom round-trips discoveryStreet through toJson, '
        'storing its label and coordinates only (issue #449)', () {
      // Arrange
      const settings = AppSettings(
        discoveryStreet: StreetPlace(
          label: 'Herzl 10, Tel Aviv',
          city: 'Tel Aviv',
          latitude: 32.06,
          longitude: 34.77,
        ),
      );

      // Act
      final json = settings.toJson();
      final decoded = AppSettings.tryFrom(json);

      // Assert
      expect(json['discoveryStreet'], <String, Object?>{
        'label': 'Herzl 10, Tel Aviv',
        'latitude': 32.06,
        'longitude': 34.77,
      });
      expect(decoded!.discoveryStreet!.label, 'Herzl 10, Tel Aviv');
      expect(decoded.discoveryStreet!.latitude, 32.06);
      expect(decoded.discoveryStreet!.longitude, 34.77);
      expect(decoded.discoveryStreet!.city, isNull);
      expect(settings.toString(), isNot(contains('Herzl')));
    });

    test('AppSettings.tryFrom reads a missing or malformed discoveryStreet '
        'as null and keeps every other field (issue #449)', () {
      for (final raw in <Object?>[
        null,
        'Herzl 10',
        7,
        <String, Object?>{'label': '', 'latitude': 32.0, 'longitude': 34.7},
        <String, Object?>{'label': 'Herzl', 'latitude': '32', 'longitude': 34},
        <String, Object?>{'label': 'Herzl', 'latitude': 95.0, 'longitude': 34},
        <String, Object?>{'label': 'Herzl', 'latitude': 32.0},
      ]) {
        // Act
        final decoded = AppSettings.tryFrom(<String, Object?>{
          'languageTag': 'he',
          'filter': 'all',
          'estimationConsentGiven': true,
          'lastVenue': null,
          'discoveryStreet': ?raw,
        });

        // Assert
        expect(decoded, isNotNull, reason: '$raw');
        expect(decoded!.discoveryStreet, isNull, reason: '$raw');
        expect(decoded.languageTag, 'he', reason: '$raw');
      }
    });

    test('AppSettings.tryFrom keeps the city and drops the street when a '
        'record holds both (issue #449)', () {
      // Act
      final decoded = AppSettings.tryFrom(<String, Object?>{
        'filter': 'all',
        'discoveryPlaceId': 'haifa',
        'discoveryStreet': <String, Object?>{
          'label': 'Herzl 10, Tel Aviv',
          'latitude': 32.06,
          'longitude': 34.77,
        },
      });

      // Assert
      expect(decoded!.discoveryPlaceId, 'haifa');
      expect(decoded.discoveryStreet, isNull);
    });

    test('AppSettings.copyWith keeps discoveryStreet when it is omitted and '
        'clears it when null is passed (issue #449)', () {
      // Arrange
      const street = StreetPlace(label: 'Herzl', latitude: 32, longitude: 34);
      const settings = AppSettings(discoveryStreet: street);

      // Act
      final kept = settings.copyWith(languageTag: 'he');
      final cleared = settings.copyWith(discoveryStreet: null);

      // Assert
      expect(kept.discoveryStreet, street);
      expect(cleared.discoveryStreet, isNull);
      expect(settings, isNot(equals(cleared)));
      expect(settings.hashCode, isNot(cleared.hashCode));
    });

    test('AppSettings.copyWith keeps discoveryPlaceId when it is omitted '
        'and clears it when null is passed (issue #443)', () {
      // Arrange
      const settings = AppSettings(discoveryPlaceId: 'haifa');

      // Act
      final kept = settings.copyWith(languageTag: 'he');
      final cleared = settings.copyWith(discoveryPlaceId: null);
      final changed = settings.copyWith(discoveryPlaceId: 'eilat');

      // Assert
      expect(kept.discoveryPlaceId, 'haifa');
      expect(cleared.discoveryPlaceId, isNull);
      expect(changed.discoveryPlaceId, 'eilat');
      expect(settings, isNot(equals(cleared)));
      expect(settings.hashCode, isNot(cleared.hashCode));
      expect(settings.toString(), contains('haifa'));
    });

    test(
      'an install that persisted settings before issue #55 added '
      'lastFilter decodes lastFilter as null and keeps every other field',
      () async {
        // Arrange: the exact JSON shape PrefsSettingsStore wrote before
        // lastFilter existed — no "lastFilter" key at all.
        SharedPreferences.setMockInitialValues(<String, Object>{
          'flutter.ketoclub_settings':
              '{"languageTag":"he","filter":"greenOnly",'
              '"estimationConsentGiven":true,"lastVenue":null,'
              '"themeMode":"dark","netCarbLimitGrams":9}',
        });
        final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

        // Act
        final result = await store.read();

        // Assert
        expect(result.lastFilter, isNull);
        expect(result.themeMode, equals(AppThemeMode.dark));
        expect(result.languageTag, equals('he'));
        expect(result.filter, equals(MenuFilter.greenOnly));
      },
    );

    test('read decodes an unrecognised lastFilter as null rather than '
        "falling back to today's defaults for the whole record", () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.ketoclub_settings':
            '{"languageTag":"he","filter":"all",'
            '"estimationConsentGiven":false,"lastVenue":null,'
            '"lastFilter":"somethingUnknown"}',
      });
      final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

      // Act
      final result = await store.read();

      // Assert
      expect(result.lastFilter, isNull);
      expect(result.languageTag, equals('he'));
    });

    test('shareConfirmations reads as true when missing or unreadable, and '
        'round-trips false (D54)', () {
      // Act
      final missing = AppSettings.tryFrom(<String, Object?>{});
      final junk = AppSettings.tryFrom(<String, Object?>{
        'shareConfirmations': 'no',
      });
      final off = AppSettings.tryFrom(
        const AppSettings(shareConfirmations: false).toJson(),
      );

      // Assert
      expect(missing!.shareConfirmations, isTrue);
      expect(junk!.shareConfirmations, isTrue);
      expect(off!.shareConfirmations, isFalse);
      expect(off, isNot(const AppSettings()));
    });

    test('the answer about photographs is kept with its company, and reads '
        'as not asked when missing or unreadable (D107)', () {
      const asked = AppSettings(
        photosAskedAbout: 'Example AI',
        photosMayLeave: true,
      );
      final read = AppSettings.tryFrom(asked.toJson())!;
      expect(read, asked);
      expect(read.photosAnswerFor('Example AI'), isTrue);
      expect(read.photosAnswerFor('Other AI'), isNull);

      const plain = AppSettings();
      expect(plain.toJson().keys, isNot(contains('photosAskedAbout')));
      expect(plain, isNot(asked));
      final junk = AppSettings.tryFrom(<String, Object?>{
        'photosAskedAbout': 7,
        'photosMayLeave': 'true',
      })!;
      expect(junk.photosAnswerFor('Example AI'), isNull);
      expect(junk.photosMayLeave, isFalse);
    });

    test('dietProfiles reads as keto alone when missing, empty or '
        'unreadable, and drops only the names it does not know (D64)', () {
      // Act
      Set<DietProfile> read(Object? raw) =>
          AppSettings.tryFrom(<String, Object?>{'dietProfiles': raw})!
              .dietProfiles;

      // Assert
      for (final raw in <Object?>[
        null,
        'vegan',
        3,
        const <String, Object?>{'vegan': true},
        const <Object?>[],
        const <Object?>[1, null, 'carnivore'],
      ]) {
        expect(read(raw), const {DietProfile.keto}, reason: '$raw');
      }
      expect(AppSettings.tryFrom(<String, Object?>{})!.dietProfiles, const {
        DietProfile.keto,
      });
      expect(read(const <Object?>['vegan', 'carnivore', 7, 'low_carb']), const {
        DietProfile.lowCarb,
        DietProfile.vegan,
      });
    });

    test('dietProfiles is stored as wire names in enum order, never empty '
        '(D64)', () {
      // Arrange
      const chosen = AppSettings(
        dietProfiles: {
          DietProfile.wholeFood,
          DietProfile.dairyFree,
          DietProfile.keto,
        },
      );

      // Assert
      expect(chosen.toJson()['dietProfiles'], const [
        'keto',
        'dairy_free',
        'whole_food',
      ]);
      expect(
        const AppSettings(dietProfiles: {}).toJson()['dietProfiles'],
        const ['keto'],
      );
    });

    test('a record saved before the dietary preferences keeps every other '
        'field (D64)', () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.ketoclub_settings':
            '{"languageTag":"he","filter":"redOnly",'
            '"estimationConsentGiven":false,"lastVenue":null,'
            '"themeMode":"dark","discoveryPlaceId":"haifa",'
            '"shareConfirmations":false}',
      });
      final store = PrefsSettingsStore(load: SharedPreferences.getInstance);

      // Act
      final saved = await store.update(
        (latest) => latest.copyWith(dietProfiles: const {DietProfile.vegan}),
      );

      // Assert
      expect(
        saved,
        const AppSettings(
          languageTag: 'he',
          filter: MenuFilter.redOnly,
          estimationConsentGiven: false,
          themeMode: AppThemeMode.dark,
          discoveryPlaceId: 'haifa',
          shareConfirmations: false,
          dietProfiles: {DietProfile.vegan},
        ),
      );
      expect(await store.read(), saved);
    });

    test('equality and hashCode read dietProfiles whatever its order', () {
      // Arrange
      const one = AppSettings(
        dietProfiles: {DietProfile.keto, DietProfile.vegan},
      );
      const other = AppSettings(
        dietProfiles: {DietProfile.vegan, DietProfile.keto},
      );

      // Assert
      expect(one, other);
      expect(one.hashCode, other.hashCode);
      expect(one, isNot(const AppSettings()));
    });

    test('hasSaved counts a record it cannot read, and storage it cannot '
        'open, as saved, so no one is taken for new (D64)', () async {
      // Arrange
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.ketoclub_settings': 'not valid json{',
      });
      final corrupt = PrefsSettingsStore(load: SharedPreferences.getInstance);
      final broken = PrefsSettingsStore(
        load: () async => throw PlatformException(code: 'boom'),
      );

      // Assert
      expect(await corrupt.hasSaved(), isTrue);
      expect(await broken.hasSaved(), isTrue);
    });
  });
}
