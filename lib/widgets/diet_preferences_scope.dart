// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:provider/provider.dart';

/// The preferences restaurants are judged by in place of the keto score
/// (D64), rebuilding [context] when they change; null for keto alone, in a
/// build that does not offer the choice, and with no controller above.
Set<DietProfile>? watchDietPreferences(BuildContext context) {
  final profiles = context.watch<DietPreferencesController?>()?.profiles;
  return profiles != null && needsDishFacts(profiles) ? profiles : null;
}
