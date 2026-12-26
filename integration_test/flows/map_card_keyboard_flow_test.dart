// Flow test (FLOW_TEST_CONVENTIONS.md; issue #933): a diner with no mouse
// opens a restaurant's card from its pin, walks out of it with Tab, and
// closes it with Escape.

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// Whether the focus is on a control inside a [T].
bool _focusIn<T extends Widget>() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<T>() !=
    null;

/// Presses Tab until the focus is inside a [T].
Future<void> _tabTo<T extends Widget>(WidgetTester tester) async {
  for (var press = 0; press < 30 && !_focusIn<T>(); press++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
  }
  expect(_focusIn<T>(), isTrue, reason: 'Tab never reached a $T');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Map card keyboard flow', () {
    testWidgets('user opens and closes a card with the keyboard alone', (
      tester,
    ) async {
      // Setup: narrow enough for one pane. A wide window lists the
      // restaurant beside the map too, in a card of its own.
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fakes = FakeAppDependencies()
        ..backendConfigured = true
        ..restaurantMapService = FlowFakeRestaurantMapService(
          restaurants: <Restaurant>[
            Restaurant(
              ref: const VenueRef(
                source: MenuSource.scan,
                platformId: 'example-grill',
              ),
              name: 'Example grill',
              latitude: 32.075,
              longitude: 34.78,
              score: 8.6,
              dishCount: 1,
              lastSeenAt: DateTime.utc(2026, 12),
            ),
          ],
        );
      await pumpApp(tester, fakes);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Act: to the pin, and open it.
      await _tabTo<MapPin>(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Assert: the card is open and has the focus.
      expect(find.byType(RestaurantCard), findsOneWidget);
      expect(find.text(_en.mapOpenMenu), findsOneWidget);
      expect(_focusIn<RestaurantCard>(), isTrue);

      // Act: Tab past its three buttons.
      for (var press = 0; press < 3; press++) {
        expect(_focusIn<RestaurantCard>(), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }

      // Assert: out of the card, which stays.
      expect(_focusIn<RestaurantCard>(), isFalse);
      expect(find.byType(RestaurantCard), findsOneWidget);

      // Act
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Assert
      expect(find.byType(RestaurantCard), findsNothing);

      // Act: open it once more, and close it from inside.
      await _tabTo<MapPin>(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_focusIn<RestaurantCard>(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Assert: closed, and the focus is on the pin again.
      expect(find.byType(RestaurantCard), findsNothing);
      expect(_focusIn<MapPin>(), isTrue);
    });
  });
}
