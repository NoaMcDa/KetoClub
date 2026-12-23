import 'package:flutter/foundation.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';

/// The person's dietary preferences (D64), app-wide: the one place the
/// choice is read and changed, provided above the navigator by
/// `KetoClubApp` as the locale and the appearance are.
///
/// Unlike those two it writes its own field as well as reading it, since
/// the choice has two doors (the first run and Settings) and one rule: it
/// is never empty. Each save goes through [SettingsStore.update], so it
/// reverts nothing another screen wrote.
///
/// In a build that does not offer the preferences ([enabled] false) it is
/// always keto alone, whatever is stored, and reads and writes nothing, so
/// a caller never has to ask about the flag itself.
///
/// Never throws.
final class DietPreferencesController extends ChangeNotifier {
  /// Creates a controller over the settings and, for [needsFirstChoice],
  /// the visit history. Neither is touched before [load].
  new(this._settings, this._history, {required this.enabled});

  final SettingsStore _settings;
  final VisitHistoryStore _history;

  /// Whether this build offers the preferences.
  final bool enabled;

  Set<DietProfile> _profiles = AppSettings.defaultDietProfiles;

  /// The chosen preferences, in [DietProfile]'s order; never empty. Keto
  /// alone until [load] has read the store. A dish has to fit all of them.
  Set<DietProfile> get profiles => _profiles;

  /// Reads the stored choice. Called once from `KetoClubApp`.
  Future<void> load() async {
    if (!enabled) return;
    _adopt((await _settings.read()).dietProfiles);
  }

  /// Saves [profiles] as the choice, answering whether it did: an empty
  /// choice is refused and changes nothing.
  Future<bool> save(Set<DietProfile> profiles) async {
    if (!enabled || profiles.isEmpty) return false;
    final ordered = Set<DietProfile>.unmodifiable(<DietProfile>[
      for (final profile in DietProfile.values)
        if (profiles.contains(profile)) profile,
    ]);
    await _settings.update((latest) => latest.copyWith(dietProfiles: ordered));
    _adopt(ordered);
    return true;
  }

  /// Whether to ask for the preferences before the map: only on a fresh
  /// install, one with no saved settings and no menu ever opened. [save]
  /// and [skipFirstChoice] both save settings, so it is asked once.
  Future<bool> needsFirstChoice() async {
    if (!enabled || await _settings.hasSaved()) return false;
    return (await _history.entries()).isEmpty;
  }

  /// Leaves the first choice for later: keto alone is saved, so it is not
  /// asked again.
  Future<void> skipFirstChoice() async {
    await save(AppSettings.defaultDietProfiles);
  }

  void _adopt(Set<DietProfile> profiles) {
    if (setEquals(profiles, _profiles)) return;
    _profiles = profiles;
    notifyListeners();
  }
}
