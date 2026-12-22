// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; D64): a
// person's dietary preferences in a build that offers them. A fresh install
// is asked before the map, picks two and lands on the map; the next launch
// goes straight there; Settings names the choice and changes it. A second
// install skips the question and keeps keto. A build that does not offer
// them is every other flow, which starts on the map.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/screens/map_screen.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/widgets/diet_preferences_card.dart';

import 'flow_support.dart';

final AppLocalizations _en = AppLocalizationsEn();

/// Brings [finder] into view and taps it: the page is longer than a phone.
Future<void> _reachAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tapAndSettle(tester, finder);
}

Future<void> _tapRow(WidgetTester tester, DietProfile profile) =>
    _reachAndTap(tester, find.byKey(dietProfileRowKey(profile)));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Dietary preferences flow (D64)', () {
    testWidgets('A new person picks two preferences before the map, finds '
        'them in Settings on the next launch, and changes one', (tester) async {
      // Setup
      final fakes = FakeAppDependencies()..dietPreferencesEnabled = true;

      // Step 1: The question comes before the map, with nothing ticked.
      await pumpApp(tester, fakes);
      expect(find.text(_en.dietPreferencesTitle), findsOneWidget);
      expect(find.byType(MapScreen), findsNothing);

      // Step 2: Two picks, one of which carries the safety wording.
      await _tapRow(tester, DietProfile.lowCarb);
      expect(find.byKey(dietSafetyNoticeKey), findsNothing);
      await _tapRow(tester, DietProfile.dairyFree);
      expect(find.text(_en.dietPreferencesPicked(2)), findsOneWidget);
      expect(find.byKey(dietSafetyNoticeKey), findsOneWidget);

      // Step 3: On to the map.
      await _reachAndTap(tester, find.byKey(dietPreferencesDoneKey));
      expect(find.byType(MapScreen), findsOneWidget);

      // Step 4: The next launch opens on the map.
      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester, fakes);
      expect(find.byType(MapScreen), findsOneWidget);
      expect(find.byType(DietPreferencesScreen), findsNothing);

      // Step 5: Settings names both and opens the picker with them ticked.
      await tapAndSettle(tester, navDestination(_en.navSettings));
      expect(find.text(_en.dietProfileLowCarb), findsOneWidget);
      expect(find.text(_en.dietProfileDairyFree), findsOneWidget);
      await tapAndSettle(tester, find.text(_en.settingsDietChange));
      expect(find.text(_en.dietPreferencesPicked(2)), findsOneWidget);

      // Step 6: One is cleared, and Save returns to Settings.
      await _tapRow(tester, DietProfile.dairyFree);
      await _reachAndTap(tester, find.byKey(dietPreferencesDoneKey));
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text(_en.dietProfileDairyFree), findsNothing);
      expect(find.text(_en.dietProfileLowCarb), findsOneWidget);
    });

    testWidgets('A new person who skips keeps keto and is not asked again', (
      tester,
    ) async {
      // Setup
      final fakes = FakeAppDependencies()..dietPreferencesEnabled = true;
      await pumpApp(tester, fakes);

      // Step 1: Skip.
      await _reachAndTap(tester, find.byKey(dietPreferencesSkipKey));
      expect(find.byType(MapScreen), findsOneWidget);

      // Step 2: The next launch opens on the map.
      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester, fakes);
      expect(find.byType(MapScreen), findsOneWidget);

      // Step 3: Settings says keto.
      await tapAndSettle(tester, navDestination(_en.navSettings));
      expect(
        find.descendant(
          of: find.byType(DietPreferencesCard),
          matching: find.text(_en.dietProfileKeto),
        ),
        findsOneWidget,
      );
    });
  });
}
