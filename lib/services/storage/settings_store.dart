/// Why these implementations catch `Exception` rather than naming
/// `PlatformException` and `MissingPluginException`: those types live in
/// `package:flutter/services.dart`, and `services/` may import nothing from
/// Flutter beyond `foundation.dart` (architecture.md §5, enforced by
/// `test/architecture/import_rules_test.dart`). Both implement `Exception`,
/// and each method below promises never to throw across its boundary, so the
/// broad clause states the contract rather than widening it.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/place.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Marks "leave this field unchanged" in [AppSettings.copyWith], distinct
/// from any real value the field can hold, including `null`. There is no
/// public way to obtain this object, so a caller can never pass it by
/// accident.
const Object _unset = Object();

/// The app-level appearance choice (issue #58), kept free of
/// `package:flutter/material.dart`'s `ThemeMode` so `services/` never
/// imports it (architecture.md §5) — `state/` maps this to `ThemeMode` for
/// `MaterialApp.themeMode`.
enum AppThemeMode {
  /// Follows the platform brightness.
  system,

  /// Always light.
  light,

  /// Always dark.
  dark;

  /// The mode whose [name] equals [wire], or null when none does.
  ///
  /// Matches by string, never by ordinal, so reordering this enum cannot
  /// silently re-map cached data.
  static AppThemeMode? tryParse(String wire) {
    for (final mode in AppThemeMode.values) {
      if (mode.name == wire) return mode;
    }
    return null;
  }
}

/// The user's on-device preferences (architecture.md §6.4): UI language,
/// filter default, analysis consent, the last venue opened, the
/// appearance (issue #58), the last-used filter (issue #55), the place
/// chosen to look around on the Discovery screen: a city (issue #443) or a
/// street (issue #449), and the dietary preferences (D64).
///
/// The net-carb limit (issue #57) and the three "Your keto rules" toggles
/// (issue #56) were removed on the owner's decision of 2026-12-07: no
/// engine used the limit, and Keton ignores the toggles. Their keys
/// (`netCarbLimitGrams`, `seedOilFree`, `dairyFree`, `carnivoreOnly`) may
/// still be in a record an older build saved; [tryFrom] never reads them
/// and [toJson] no longer writes them, so the next save drops them. The
/// same goes for `disclosureSeen`, which remembered the first-launch
/// consent banner until the banner was removed (D42, issue #604).
@immutable
final class AppSettings {
  /// Creates settings. Every field defaults to the "nothing set yet"
  /// value a virgin store should read back.
  ///
  /// [estimationConsentGiven] defaults to true (D16, D42, issue #604):
  /// using the app accepts the terms of use, so analysis is on from a
  /// fresh install with no first-run prompt. A stored `false` still stays
  /// `false` — [tryFrom]'s round-trip pins that, so an install that turned
  /// analysis off, in Settings or with the banner an older build showed,
  /// keeps its refusal.
  const new({
    this.languageTag,
    this.filter = MenuFilter.all,
    this.estimationConsentGiven = true,
    this.lastVenue,
    this.themeMode = AppThemeMode.system,
    this.lastFilter,
    this.discoveryPlaceId,
    this.discoveryStreet,
    this.shareConfirmations = true,
    this.dietProfiles = defaultDietProfiles,
    this.photosAskedAbout,
    this.photosMayLeave = false,
  });

  /// The dietary preferences of a person who never chose any (D64): keto
  /// alone, what the app has always judged by.
  static const Set<DietProfile> defaultDietProfiles = <DietProfile>{
    DietProfile.keto,
  };

  /// Reads settings written by [toJson].
  ///
  /// Read field by field (issue #281): never throws and never gives up on
  /// the record. A missing or unreadable value falls back to its own
  /// default and every other field keeps its stored value, so an unknown
  /// [filter] name reads as [MenuFilter.all] and a [lastVenue] that
  /// [VenueRef.tryFrom] cannot read as null. **Consent fails closed:** a
  /// present [estimationConsentGiven] that is not a bool reads as false.
  /// [themeMode] (issue #58) decodes to [AppThemeMode.system] when missing
  /// or unrecognised.
  ///
  /// [lastFilter] (issue #55) follows the same "added later" rule as
  /// [themeMode]: a missing key, or one whose
  /// value [MenuFilter.tryParse] does not recognise, decodes to null —
  /// "no last-used filter yet" — rather than invalidating the record.
  ///
  /// [discoveryPlaceId] (issue #443) follows the same rule: a missing key,
  /// or a value that is not a non-empty string, decodes to null — "no
  /// place chosen".
  ///
  /// [discoveryStreet] (issue #449) follows it too: a missing key, or a
  /// value [StreetPlace.tryFrom] does not read, decodes to null. The two
  /// are never both set: a record holding both keeps the city and drops
  /// the street, since a city is the older and the cheaper choice to
  /// restore (it is never looked up again).
  ///
  /// [shareConfirmations] (issue #656, D54) reads as true when missing or
  /// not a bool: the switch starts on until the person turns it off.
  ///
  /// [dietProfiles] (D64) reads as [defaultDietProfiles] when missing, not
  /// a list, or left with no name this build knows; an unknown name is
  /// dropped and the others are kept.
  ///
  /// The keys of the removed net-carb limit and dietary toggles, and of
  /// the removed `disclosureSeen` (D42), are ignored, whatever they hold.
  static AppSettings? tryFrom(Map<String, Object?> json) {
    // Field by field (issue #281): one unreadable value falls back to its
    // own default and never resets the others.
    final rawFilter = json['filter'];
    final rawLastVenue = json['lastVenue'];
    final rawThemeMode = json['themeMode'];
    final rawLastFilter = json['lastFilter'];
    final rawPlaceId = json['discoveryPlaceId'];
    final discoveryPlaceId = rawPlaceId is String && rawPlaceId.isNotEmpty
        ? rawPlaceId
        : null;
    final rawStreet = json['discoveryStreet'];
    final discoveryStreet =
        discoveryPlaceId == null && rawStreet is Map<String, Object?>
        ? StreetPlace.tryFrom(rawStreet)
        : null;
    return AppSettings(
      languageTag: switch (json['languageTag']) {
        final String tag => tag,
        _ => null,
      },
      filter: rawFilter is String
          ? MenuFilter.tryParse(rawFilter) ?? MenuFilter.all
          : MenuFilter.all,
      estimationConsentGiven: _readConsent(json['estimationConsentGiven']),
      lastVenue: rawLastVenue is Map<String, Object?>
          ? VenueRef.tryFrom(rawLastVenue)
          : null,
      themeMode: rawThemeMode is String
          ? AppThemeMode.tryParse(rawThemeMode) ?? AppThemeMode.system
          : AppThemeMode.system,
      lastFilter: rawLastFilter is String
          ? MenuFilter.tryParse(rawLastFilter)
          : null,
      discoveryPlaceId: discoveryPlaceId,
      discoveryStreet: discoveryStreet,
      shareConfirmations: switch (json['shareConfirmations']) {
        final bool share => share,
        _ => true,
      },
      dietProfiles: _readDietProfiles(json['dietProfiles']),
      photosAskedAbout: switch (json['photosAskedAbout']) {
        final String company when company.isNotEmpty => company,
        _ => null,
      },
      photosMayLeave: json['photosMayLeave'] == true,
    );
  }

  /// [raw] as the stored preferences, in [DietProfile]'s order; see
  /// [tryFrom].
  static Set<DietProfile> _readDietProfiles(Object? raw) {
    if (raw is! List<Object?>) return defaultDietProfiles;
    final read = <DietProfile>{
      for (final profile in DietProfile.values)
        if (raw.contains(profile.wire)) profile,
    };
    return read.isEmpty ? defaultDietProfiles : read;
  }

  /// [raw] as the stored consent, failing closed (issue #281): a missing
  /// key is the D16 default of true (issue #167), a bool is itself, and a
  /// value that is present but cannot be read is false. A parse failure
  /// may withdraw consent, never grant it.
  static bool _readConsent(Object? raw) => switch (raw) {
    null => true,
    final bool given => given,
    _ => false,
  };

  /// The UI language, as a BCP-47 tag such as `"he"`. Null means "follow
  /// the device locale".
  final String? languageTag;

  /// Which verdicts the menu view keeps.
  final MenuFilter filter;

  /// Whether the user allows a menu's dish text, and the pages of a scan,
  /// to be sent to Komeet's server for analysis (the "Allow AI
  /// analysis" setting). The name predates that server and is kept: it is
  /// the key stored on every install.
  final bool estimationConsentGiven;

  /// The last venue opened, or null before any venue has been.
  final VenueRef? lastVenue;

  /// The appearance choice: system, light, or dark (issue #58).
  final AppThemeMode themeMode;

  /// The verdict filter most recently chosen on the menu screen (issue
  /// #55), or null before any has been chosen. Kept separate from
  /// [filter] — the *default* filter set on the Settings screen — so the
  /// two never fight: `MenuController.setFilter` writes this field, and
  /// `MenuController.open` restores it over [filter] when it is set and
  /// the menu opened is [lastVenue], the one it was chosen on, falling
  /// back to [filter] otherwise; opening any other menu clears it (issue
  /// #625).
  final MenuFilter? lastFilter;

  /// The id of the place the user chose to look around on the Discovery
  /// screen instead of the device's own position (issue #443) — a
  /// `KnownPlace.id` from `utils/known_places.dart` — or null when none is
  /// chosen.
  ///
  /// Only the id is stored, never coordinates: the list is the one source
  /// of where a place is. An id the list no longer holds is read back as
  /// it was written and simply not restored by `VenueSearchController`.
  final String? discoveryPlaceId;

  /// The street the user chose to look around on the Discovery screen
  /// (issue #449, architecture.md D28), or null when none is chosen.
  ///
  /// Stored as its label and coordinates only ([StreetPlace.toJson]),
  /// since a street, unlike a city, cannot be looked up again without
  /// sending the user's words to a geocoder. Never set together with
  /// [discoveryPlaceId]: `VenueSearchController` clears one whenever it
  /// writes the other, and [tryFrom] keeps only the city if both are
  /// found. It stays on the device: the only part of it that ever leaves
  /// is the latitude and longitude of the nearby search made around it.
  final StreetPlace? discoveryStreet;

  /// Whether "Share with other diners" starts on in "How was the dish?"
  /// (issue #656, D54, the owner's decision of 2026-12-16): on until the
  /// person turns it off, then the last choice they saved with.
  final bool shareConfirmations;

  /// The dietary preferences a dish has to fit, all of them (D64). Read
  /// and changed through `DietPreferencesController` only, which never
  /// saves none; an empty set is stored as [defaultDietProfiles].
  final Set<DietProfile> dietProfiles;

  /// The company the person was asked about, whether hard-to-read photographs
  /// may go to it (architecture.md D107); null before the question. Kept with
  /// the answer, so that a yes for one company is never a yes for another.
  final String? photosAskedAbout;

  /// The answer to that question. Read through [photosAnswerFor].
  final bool photosMayLeave;

  /// Whether photographs may go to [company]; null when the person was not
  /// asked about it.
  bool? photosAnswerFor(String company) =>
      photosAskedAbout == company ? photosMayLeave : null;

  /// Returns a copy with the given fields replaced.
  ///
  /// Omitting [languageTag], [lastVenue], [lastFilter],
  /// [discoveryPlaceId] or [discoveryStreet] leaves the current value in
  /// place; passing `null`
  /// explicitly for any of them clears it. This is done by defaulting each
  /// of them to a private
  /// sentinel distinct from `null`, so "not passed" and "passed null" can
  /// be told apart. [themeMode] has no such "clear it" meaning — it
  /// always names a real mode — so it uses the ordinary "omit to keep"
  /// default every other non-nullable field here would use.
  AppSettings copyWith({
    Object? languageTag = _unset,
    MenuFilter? filter,
    bool? estimationConsentGiven,
    Object? lastVenue = _unset,
    AppThemeMode? themeMode,
    Object? lastFilter = _unset,
    Object? discoveryPlaceId = _unset,
    Object? discoveryStreet = _unset,
    bool? shareConfirmations,
    Set<DietProfile>? dietProfiles,
    String? photosAskedAbout,
    bool? photosMayLeave,
  }) => AppSettings(
    languageTag: identical(languageTag, _unset)
        ? this.languageTag
        : languageTag as String?,
    filter: filter ?? this.filter,
    estimationConsentGiven:
        estimationConsentGiven ?? this.estimationConsentGiven,
    lastVenue: identical(lastVenue, _unset)
        ? this.lastVenue
        : lastVenue as VenueRef?,
    themeMode: themeMode ?? this.themeMode,
    lastFilter: identical(lastFilter, _unset)
        ? this.lastFilter
        : lastFilter as MenuFilter?,
    discoveryPlaceId: identical(discoveryPlaceId, _unset)
        ? this.discoveryPlaceId
        : discoveryPlaceId as String?,
    discoveryStreet: identical(discoveryStreet, _unset)
        ? this.discoveryStreet
        : discoveryStreet as StreetPlace?,
    shareConfirmations: shareConfirmations ?? this.shareConfirmations,
    dietProfiles: dietProfiles ?? this.dietProfiles,
    photosAskedAbout: photosAskedAbout ?? this.photosAskedAbout,
    photosMayLeave: photosMayLeave ?? this.photosMayLeave,
  );

  /// Writes a form [tryFrom] can read back.
  Map<String, Object?> toJson() => <String, Object?>{
    'languageTag': languageTag,
    'filter': filter.name,
    'estimationConsentGiven': estimationConsentGiven,
    'lastVenue': lastVenue?.toJson(),
    'themeMode': themeMode.name,
    'lastFilter': lastFilter?.name,
    'discoveryPlaceId': discoveryPlaceId,
    'discoveryStreet': discoveryStreet?.toJson(),
    'shareConfirmations': shareConfirmations,
    'dietProfiles': <String>[
      for (final profile in DietProfile.values)
        if ((dietProfiles.isEmpty ? defaultDietProfiles : dietProfiles)
            .contains(profile))
          profile.wire,
    ],
    if (photosAskedAbout != null) ...<String, Object?>{
      'photosAskedAbout': photosAskedAbout,
      'photosMayLeave': photosMayLeave,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.languageTag == languageTag &&
      other.filter == filter &&
      other.estimationConsentGiven == estimationConsentGiven &&
      other.lastVenue == lastVenue &&
      other.themeMode == themeMode &&
      other.lastFilter == lastFilter &&
      other.discoveryPlaceId == discoveryPlaceId &&
      other.discoveryStreet == discoveryStreet &&
      other.shareConfirmations == shareConfirmations &&
      setEquals(other.dietProfiles, dietProfiles) &&
      other.photosAskedAbout == photosAskedAbout &&
      other.photosMayLeave == photosMayLeave;

  @override
  int get hashCode => Object.hash(
    languageTag,
    filter,
    estimationConsentGiven,
    lastVenue,
    themeMode,
    lastFilter,
    discoveryPlaceId,
    discoveryStreet,
    shareConfirmations,
    Object.hashAllUnordered(dietProfiles),
    photosAskedAbout,
    photosMayLeave,
  );

  @override
  String toString() =>
      'AppSettings(lang: $languageTag, filter: $filter, '
      'consent: $estimationConsentGiven, themeMode: $themeMode, '
      'lastFilter: $lastFilter, '
      'discoveryPlace: $discoveryPlaceId, '
      'discoveryStreet: ${discoveryStreet != null}, '
      'shareConfirmations: $shareConfirmations, '
      'dietProfiles: ${dietProfiles.length}, '
      'photosMayLeave: $photosMayLeave)';
}

/// On-device storage for [AppSettings] (architecture.md §6.4). Backed by
/// `shared_preferences`.
abstract interface class SettingsStore {
  /// The stored settings, or [AppSettings] defaults when none have been
  /// saved, or when storage failed to read.
  ///
  /// Never null. Never throws.
  Future<AppSettings> read();

  /// Whether anything was ever saved on this install (D64): false only on
  /// a store known to hold nothing, which with an empty visit history is a
  /// fresh install. A record that cannot be read counts as one, and so
  /// does storage that cannot be opened, so nobody is mistaken for new.
  ///
  /// Never throws.
  Future<bool> hasSaved();

  /// Saves [settings], replacing any previously stored value.
  ///
  /// Replaces every field, so a [settings] read before another write
  /// lands undoes that write. A caller that changes some fields of what it
  /// read earlier uses [update] instead (issue #287).
  ///
  /// Never throws.
  Future<void> write(AppSettings settings);

  /// Applies [change] to the latest stored settings and saves the result,
  /// answering what was saved (issue #287): a read-modify-write, so a
  /// change to one field never reverts a field someone else wrote after
  /// the caller last read. An implementation runs one [update] at a time,
  /// in call order, so two overlapping updates both land.
  ///
  /// Never throws, unless [change] itself does.
  Future<AppSettings> update(AppSettings Function(AppSettings latest) change);
}

/// The shared_preferences key [AppSettings] is stored under, as one JSON
/// string written by [AppSettings.toJson] (architecture.md §6.4).
const String _settingsStorageKey = 'ketoclub_settings';

/// A [SettingsStore] over `shared_preferences`.
///
/// The loader passed to the constructor — `SharedPreferences.getInstance`
/// in `di.dart`, a test double elsewhere — is invoked lazily and at most
/// once: `di.dart` must not perform plugin I/O while building the
/// dependency graph — `buildDependencies()` runs from `main()` and from
/// tests that hold no plugin binding — so the resolved instance is
/// memoised the same way `HiveMenuCache` memoises its opened box.
final class PrefsSettingsStore implements SettingsStore {
  /// Creates a store whose backing preferences are obtained by calling
  /// [load] on first use.
  new({required this.load});

  /// Loads (or opens) the backing preferences. Invoked at most once; see
  /// [_preferences].
  final Future<SharedPreferences> Function() load;

  /// The preferences, once loaded. Holds the in-flight (or completed)
  /// future rather than a `SharedPreferences` directly, so nothing here
  /// touches preferences before [load] has actually run.
  Future<SharedPreferences>? _prefs;

  /// Returns the preferences, loading them via [load] on the first call
  /// and reusing that result on every later call.
  Future<SharedPreferences> _preferences() => _prefs ??= load();

  /// The last queued operation; each [read], [write] and [update] runs
  /// after it, so they settle one at a time and in call order.
  Future<void> _tail = Future<void>.value();

  /// Runs [task] after every operation queued before it.
  Future<T> _serialised<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    // A failed task (only a throwing `update` change can fail) must not
    // stall the queue behind it.
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// What a stored record that cannot be decoded at all reads as: the
  /// defaults with consent withheld (issue #281). The stored consent may
  /// have been a refusal, and a parse failure never grants it.
  static const AppSettings _unreadable = AppSettings(
    estimationConsentGiven: false,
  );

  @override
  Future<AppSettings> read() => _serialised(_read);

  @override
  Future<void> write(AppSettings settings) =>
      _serialised(() => _write(settings));

  @override
  Future<AppSettings> update(AppSettings Function(AppSettings latest) change) =>
      _serialised(() async {
        final next = change(await _read());
        await _write(next);
        return next;
      });

  @override
  Future<bool> hasSaved() => _serialised(() async {
    try {
      final prefs = await _preferences();
      return prefs.containsKey(_settingsStorageKey);
    } on Exception {
      return true;
    }
  });

  /// The stored settings; see [read].
  Future<AppSettings> _read() async {
    final SharedPreferences prefs;
    try {
      prefs = await _preferences();
      // A broken loader reads back as defaults (architecture.md §6.4).
    } on Exception {
      return const AppSettings();
    }
    final raw = prefs.getString(_settingsStorageKey);
    if (raw == null) return const AppSettings();
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return _unreadable;
    }
    if (decoded is! Map<String, Object?>) return _unreadable;
    return AppSettings.tryFrom(decoded) ?? _unreadable;
  }

  /// Saves [settings]; see [write].
  Future<void> _write(AppSettings settings) async {
    final SharedPreferences prefs;
    try {
      prefs = await _preferences();
      // A broken loader drops the write; never throws.
    } on Exception {
      return;
    }
    final value = jsonEncode(settings.toJson());
    try {
      await prefs.setString(_settingsStorageKey, value);
      // Drop the write; a broken channel degrades instead of throwing.
    } on Exception {
      // Nothing to do: the write above never landed.
    }
  }
}
