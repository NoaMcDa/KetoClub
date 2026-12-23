// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/widgets/restaurant_card.dart';

void main() {
  testWidgets('the tiles are one height when a label takes two lines', (
    tester,
  ) async {
    // Arrange: narrow enough that "With changes" wraps and "Skip" does not.
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              child: RestaurantCountTiles(
                counts: RestaurantCounts(
                  green: 3,
                  yellow: 3,
                  hiddenCarbYellow: 0,
                  red: 8,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Act
    double heightOf(Finder tile) => tester.getSize(tile).height;
    final tiles = find.descendant(
      of: find.byType(RestaurantCountTiles),
      matching: find.byType(Container),
    );
    final labels = find.descendant(
      of: find.byType(RestaurantCountTiles),
      matching: find.byType(Text),
    );

    // Assert
    expect(tiles, findsNWidgets(3));
    expect(
      {for (var i = 0; i < 6; i++) heightOf(labels.at(i))}.length,
      greaterThan(2),
      reason: 'one label must wrap for this test to say anything',
    );
    expect({for (var i = 0; i < 3; i++) heightOf(tiles.at(i))}, hasLength(1));
  });
}
