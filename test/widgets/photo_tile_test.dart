// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/widgets/photo_tile.dart';

/// Pumps [child] inside a bare [MaterialApp], the shape every widget test
/// in `test/widgets/` uses.
Future<void> _pump(WidgetTester tester, Widget child) {
  return tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
}

void main() {
  group('PhotoTile', () {
    testWidgets('build always shows the placeholder gradient and never an '
        'Image: KetoClub shows no platform photographs (D39)', (tester) async {
      // Act
      await _pump(tester, const PhotoTile(size: 72));

      // Assert
      expect(
        find.byKey(const ValueKey('photoTilePlaceholder')),
        findsOneWidget,
      );
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('build keeps its fixed size', (tester) async {
      // Act
      await _pump(
        tester,
        const Align(alignment: Alignment.topLeft, child: PhotoTile(size: 72)),
      );

      // Assert
      expect(tester.getSize(find.byType(PhotoTile)), const Size(72, 72));
    });

    testWidgets('a width of double.infinity fills the parent at [size] '
        'tall — the venue card banner, not a square', (tester) async {
      // Arrange: a Stack hands its child loose constraints, as the venue
      // card's does, so a square tile would not be stretched.
      await _pump(
        tester,
        const Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: Stack(
              children: [PhotoTile(size: 118, width: double.infinity)],
            ),
          ),
        ),
      );

      // Act
      final size = tester.getSize(find.byType(PhotoTile));

      // Assert
      expect(size, const Size(300, 118));
    });

    testWidgets('an infinite size fills a parent that fixes the height, as '
        "the grid card's AspectRatio does (issue #222)", (tester) async {
      // Arrange
      await _pump(
        tester,
        const Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: AspectRatio(
              aspectRatio: 3 / 2,
              child: PhotoTile(size: double.infinity, width: double.infinity),
            ),
          ),
        ),
      );

      // Act
      final size = tester.getSize(find.byType(PhotoTile));

      // Assert
      expect(size, const Size(300, 200));
    });
  });
}
