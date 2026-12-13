/// Why these implementations catch `Exception` rather than naming
/// `PlatformException` and `MissingPluginException`: those types live in
/// `package:flutter/services.dart`, and `services/` may import nothing from
/// Flutter beyond `foundation.dart` (architecture.md §5, enforced by
/// `test/architecture/import_rules_test.dart`). Both implement `Exception`,
/// and each method below promises never to throw across its boundary, so the
/// broad clause states the contract rather than widening it.
library;

import 'package:shared_preferences/shared_preferences.dart';

/// Whether the app has made its one unprompted offer of Support KetoClub on
/// this device (issue #676, architecture.md D51).
///
/// The app offers a tip on its own exactly once: a small card the first
/// time the person marks a dish "worked for me". The card marks the offer
/// made when it appears, and a tip marks it too, so after either the card
/// never comes back. Nothing else is kept, and nothing leaves the device.
abstract interface class SupportOfferStore {
  /// Whether the offer has been made. Never throws: a store that cannot be
  /// read answers true, since an offer shown twice is worse than one never
  /// shown.
  Future<bool> offered();

  /// Records that the offer has been made. Never throws.
  Future<void> markOffered();
}

/// A [SupportOfferStore] for a build with no tip jar, and the default in
/// tests: the offer always counts as made, so the card never appears, and
/// nothing is written.
final class NoSupportOfferStore implements SupportOfferStore {
  /// Creates the store.
  const new();

  @override
  Future<bool> offered() async => true;

  @override
  Future<void> markOffered() async {}
}

/// The shared_preferences key the offer is remembered under.
const String supportOfferedStorageKey = 'ketoclub_support_offered';

/// A [SupportOfferStore] over `shared_preferences`.
///
/// The loader passed to the constructor — `SharedPreferences.getInstance`
/// in `di.dart`, a test double elsewhere — is invoked lazily and at most
/// once: `di.dart` must not perform plugin I/O while building the
/// dependency graph, so the resolved instance is memoised the same way
/// `PrefsSettingsStore` memoises it.
final class PrefsSupportOfferStore implements SupportOfferStore {
  /// Creates a store whose backing preferences are obtained by calling
  /// [load] on first use.
  new({required this.load});

  /// Loads (or opens) the backing preferences. Invoked at most once.
  final Future<SharedPreferences> Function() load;

  /// The preferences, once loaded.
  Future<SharedPreferences>? _prefs;

  /// Returns the preferences, loading them via [load] on the first call
  /// and reusing that result on every later call.
  Future<SharedPreferences> _preferences() => _prefs ??= load();

  @override
  Future<bool> offered() async {
    try {
      final prefs = await _preferences();
      // Any value but a stored false counts as made, so a corrupt entry
      // never brings the card back.
      final stored = prefs.get(supportOfferedStorageKey);
      return stored != null && stored != false;
      // Fails closed: an unreadable store never shows the card again.
    } on Exception {
      return true;
    }
  }

  @override
  Future<void> markOffered() async {
    try {
      final prefs = await _preferences();
      await prefs.setBool(supportOfferedStorageKey, true);
      // A broken channel drops the write; never throws.
    } on Exception {
      // Nothing to do: the write never landed.
    }
  }
}
