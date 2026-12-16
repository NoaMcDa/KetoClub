// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/skeletons.dart';

/// Pumps [child] inside a [MaterialApp] and a [Scaffold], the shape every
/// widget test in `test/widgets/` uses. [theme] defaults to null, the
/// bare-[MaterialApp] shape most of this file's tests use.
Future<void> _pump(WidgetTester tester, Widget child, {ThemeData? theme}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Scaffold(body: child),
    ),
  );
}

/// The first [DecoratedBox]'s fill colour under [finder] — every skeleton
/// in this file draws its blocks that way (issue #63).
Color _firstBlockColor(WidgetTester tester, Finder finder) {
  final decoration =
      tester
              .widget<DecoratedBox>(
                find
                    .descendant(of: finder, matching: find.byType(DecoratedBox))
                    .first,
              )
              .decoration
          as BoxDecoration;
  return decoration.color!;
}

void main() {
  group('DishCardSkeleton', () {
    for (final entry in {
      'light': AppTheme.light(),
      'dark': AppTheme.dark(),
    }.entries) {
      testWidgets('build renders on the ${entry.key} theme with no error', (
        tester,
      ) async {
        // Act
        await _pump(tester, const DishCardSkeleton(), theme: entry.value);

        // Assert: it builds on the theme's own card colour, never a
        // literal hex.
        expect(tester.takeException(), isNull);
        expect(
          _firstBlockColor(tester, find.byType(DishCardSkeleton)),
          entry.value.cardColor,
        );
      });
    }
  });

  testWidgets('a run of skeletons wrapped in one Semantics label reads as that '
      'label alone, since every skeleton excludes its own semantics — a '
      'screen reader hears the loading announcement once, not once per '
      'card', (tester) async {
    // Act
    await _pump(
      tester,
      Semantics(
        liveRegion: true,
        label: 'Loading',
        child: const Column(
          children: [DishCardSkeleton(), SavedEntrySkeleton()],
        ),
      ),
    );

    // Assert
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Column),
        matching: find.byType(ExcludeSemantics),
      ),
      findsNWidgets(2),
    );
  });
}
