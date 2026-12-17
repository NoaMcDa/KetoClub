// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/map_tile.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/map_cluster_bubble.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));
final AppLocalizations _he = lookupAppLocalizations(const Locale('he'));

Future<void> _pump(
  WidgetTester tester,
  MapCluster cluster, {
  VoidCallback? onTap,
  Locale locale = const Locale('en'),
}) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Scaffold(
      body: MapClusterBubble(cluster: cluster, onTap: onTap ?? () {}),
    ),
  ),
);

MapCluster _cluster(int count) =>
    MapCluster(cell: 'sv8wr', count: count, latitude: 32.08, longitude: 34.78);

void main() {
  group('mapClusterSize and mapClusterLabel (D48)', () {
    test('grow with the count, within their bounds', () {
      // Act and assert
      expect(mapClusterSize(1), mapClusterMinSize);
      expect(mapClusterSize(0), mapClusterMinSize);
      expect(mapClusterSize(10), greaterThan(mapClusterSize(2)));
      expect(mapClusterSize(1000), mapClusterMaxSize);
      expect(mapClusterSize(50000), mapClusterMaxSize);
    });

    test('print the count, or 999+ past it', () {
      // Act and assert
      expect(mapClusterLabel(14), '14');
      expect(mapClusterLabel(999), '999');
      expect(mapClusterLabel(1000), '999+');
    });
  });

  group('MapClusterBubble (D48)', () {
    testWidgets('prints its count and says it to a screen reader', (
      tester,
    ) async {
      // Arrange
      final handle = tester.ensureSemantics();
      var taps = 0;

      // Act
      await _pump(tester, _cluster(14), onTap: () => taps++);

      // Assert
      expect(find.text('14'), findsOneWidget);
      expect(find.bySemanticsLabel(_en.mapClusterSemantic(14)), findsOneWidget);
      expect(
        _en.mapClusterSemantic(14),
        '14 restaurants here. Zoom in to see them.',
      );
      expect(
        _en.mapClusterSemantic(1),
        '1 restaurant here. Zoom in to see it.',
      );

      // Act
      await tester.tap(find.text('14'));

      // Assert
      expect(taps, 1);
      handle.dispose();
    });

    testWidgets('is a button a keyboard can reach', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();

      // Act
      await _pump(tester, _cluster(3));

      // Assert
      expect(
        tester.getSemantics(find.bySemanticsLabel(_en.mapClusterSemantic(3))),
        matchesSemantics(
          label: _en.mapClusterSemantic(3),
          isButton: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('is labelled in Hebrew', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();

      // Act
      await _pump(tester, _cluster(2), locale: const Locale('he'));

      // Assert
      expect(find.bySemanticsLabel(_he.mapClusterSemantic(2)), findsOneWidget);
      expect(_he.mapClusterSemantic(2), startsWith('שתי מסעדות'));
      handle.dispose();
    });
  });
}
