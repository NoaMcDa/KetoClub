// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/app.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/screens/settings_screen.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';

import '../fakes/fake_app_dependencies.dart';

final AppLocalizations _en = AppLocalizationsEn();

void main() {
  group('Settings and My places (issue #655)', () {
    testWidgets('with only a liked place kept, Clear is offered, names My '
        'places, and empties it', (tester) async {
      // Arrange
      final fakes = FakeAppDependencies();
      fakes.myPlaces.seed(
        const PlaceMemory(
          ref: VenueRef(source: MenuSource.wolt, platformId: 'g'),
        ).withLiked(DateTime.utc(2026)),
      );
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(KetoClubApp(dependencies: fakes.dependencies));
      await tester.pumpAndSettle();
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushReplacementNamed(settingsRoutePath);
      await tester.pumpAndSettle();

      // Assert
      expect(find.text(_en.myPlacesSettingsSummary(1)), findsOneWidget);
      final clear = find.widgetWithText(TextButton, _en.settingsClearCache);
      expect(tester.widget<TextButton>(clear).onPressed, isNotNull);

      // Act
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(find.text(_en.settingsClearCacheConfirmBody), findsOneWidget);
      expect(_en.settingsClearCacheConfirmBody, contains('My places'));
      await tester.tap(find.byKey(clearCacheConfirmKey));
      await tester.pumpAndSettle();

      // Assert
      expect(await fakes.myPlaces.entries(), isEmpty);
      expect(find.text(_en.settingsCacheCleared), findsOneWidget);
      expect(find.text(_en.myPlacesSettingsSummary(1)), findsNothing);
      expect(tester.widget<TextButton>(clear).onPressed, isNull);
    });
  });
}
