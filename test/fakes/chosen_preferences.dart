import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';

import 'fake_settings_store.dart';

/// The preferences of someone who chose [profiles], in a build that offers
/// the choice (D64).
Future<DietPreferencesController> chosenPreferences(
  Set<DietProfile> profiles,
) async {
  final preferences = DietPreferencesController(
    FakeSettingsStore(),
    const NoVisitHistoryStore(),
    enabled: true,
  );
  await preferences.save(profiles);
  return preferences;
}
