// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_map/flutter_map.dart' show FlutterMap;
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/restaurant.dart';
import 'package:ketoclub/state/restaurant_map_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/map_tiles.dart';
import 'package:ketoclub/widgets/map_pin.dart';
import 'package:ketoclub/widgets/restaurant_map_view.dart';

import '../fakes/fake_restaurant_map_service.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// Pumps a [RestaurantMapView] of [restaurants] with [tiles].
Future<List<MapArea>> _pump(
  WidgetTester tester, {
  required List<Restaurant> restaurants,
  MapTileSource? tiles,
  Restaurant? selected,
  void Function(Restaurant)? onPinTap,
}) async {
  final areas = <MapArea>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: RestaurantMapView(
          restaurants: restaurants,
          selected: selected,
          tiles: tiles,
          point: null,
          moveGeneration: 0,
          initialCentre: mapDefaultCentre,
          initialZoom: mapDefaultZoom,
          placeZoom: mapPlaceZoom,
          onAreaChanged: (area, _) => areas.add(area),
          onPinTap: onPinTap ?? (_) {},
          onMapTap: () {},
        ),
      ),
    ),
  );
  await tester.pump();
  return areas;
}

void main() {
  group('RestaurantMapView (issue #653)', () {
    testWidgets('reports the area it shows once it is ready', (tester) async {
      // Act
      final areas = await _pump(tester, restaurants: const <Restaurant>[]);

      // Assert
      expect(areas, isNotEmpty);
      expect(areas.first.contains(32.08, 34.78), isTrue);
      expect(areas.first.west, lessThan(areas.first.east));
    });

    for (final pins in [0, 1, 3]) {
      testWidgets('its own keyboard stop is named the map, not its first of '
          '$pins pins (issue #703)', (tester) async {
        // Arrange
        final semantics = tester.ensureSemantics();
        await _pump(
          tester,
          restaurants: [
            for (var i = 0; i < pins; i++)
              sampleRestaurant('r$i', name: 'Grill $i', latitude: 32.0 + i / 2),
          ],
        );

        // Assert
        expect(
          tester.getSemantics(find.byType(FlutterMap)),
          isSemantics(
            label: _en.mapNavLabel,
            isFocusable: true,
            isButton: false,
            role: SemanticsRole.region,
          ),
        );
        expect(
          find.semantics.byPredicate(
            (node) =>
                node.label.startsWith('Grill 0') &&
                node.getSemanticsData().flagsCollection.isButton,
          ),
          pins == 0 ? findsNothing : findsOne,
        );
        semantics.dispose();
      });
    }

    testWidgets('credits the tiles it draws', (tester) async {
      // Act
      await _pump(
        tester,
        restaurants: const <Restaurant>[],
        tiles: MapTileSource.fromDefines(url: '', attribution: ''),
      );

      // Assert
      expect(find.text(defaultMapAttribution), findsOneWidget);
      // Else the © comes after the words in the Hebrew interface.
      expect(
        tester.widget<Text>(find.text(defaultMapAttribution)).textDirection,
        TextDirection.ltr,
      );
    });

    testWidgets('colours each pin by its score band', (tester) async {
      // Arrange
      final tapped = <Restaurant>[];
      final high = sampleRestaurant('high', score: 8.6);
      final low = sampleRestaurant(
        'low',
        score: 2.1,
        latitude: 32.8,
        longitude: 35,
      );
      final none = sampleRestaurant(
        'none',
        score: null,
        latitude: 31.77,
        longitude: 35.21,
      );

      // Act
      await _pump(
        tester,
        restaurants: [high, low, none],
        selected: high,
        onPinTap: tapped.add,
      );

      // Assert
      final context = tester.element(find.byType(MapPin).first);
      final verdicts = VerdictColors.of(context);
      Color fill(String text) => tester
          .widget<Material>(
            find
                .ancestor(of: find.text(text), matching: find.byType(Material))
                .first,
          )
          .color!;
      expect(fill('8.6'), verdicts.green.rail);
      expect(fill('2.1'), verdicts.red.rail);
      expect(find.text('–'), findsOneWidget);
      expect(
        find.bySemanticsLabel(_en.mapPinNoScoreSemantic('Place none')),
        findsOneWidget,
      );

      // Act
      await tester.tap(find.text('2.1'));

      // Assert
      expect(tapped.single, low);
    });
  });
}
