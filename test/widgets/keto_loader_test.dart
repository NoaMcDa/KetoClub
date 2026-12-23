// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/comet_landing.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/skeletons.dart';

/// The English strings a test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

/// The Hebrew strings.
final AppLocalizations _he = AppLocalizationsHe();

/// Pumps [child] in a localised, themed [MaterialApp], with reduced motion
/// when [reduceMotion].
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool reduceMotion = false,
  Locale locale = const Locale('en'),
  ThemeData? theme,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: page!,
      ),
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  group('KetoLoaderStrip (issue #451)', () {
    testWidgets('shows a small landing beside the status and the kitchen '
        'talk, on a card', (tester) async {
      // Act
      await _pump(tester, const KetoLoaderStrip(status: 'Asking the AI…'));

      // Assert
      expect(
        tester.getSize(find.byType(CometLanding)),
        const Size.square(KetoLoaderStrip.landingSize),
      );
      expect(find.byType(Card), findsOneWidget);
      final comet = tester.getCenter(find.byType(CometLanding));
      final status = tester.getCenter(find.text('Asking the AI…'));
      expect(status.dx, greaterThan(comet.dx));
      expect(find.byType(KitchenTalk), findsOneWidget);
    });

    testWidgets('is announced by its status alone', (tester) async {
      // Arrange
      final handle = tester.ensureSemantics();

      // Act
      await _pump(tester, const KetoLoaderStrip(status: 'Asking the AI…'));

      // Assert
      expect(find.bySemanticsLabel('Asking the AI…'), findsOneWidget);
      expect(find.bySemanticsLabel(_en.loadingTalkCarbs), findsNothing);
      handle.dispose();
    });

    testWidgets('puts the landing on the right in Hebrew', (tester) async {
      // Act
      await _pump(
        tester,
        const KetoLoaderStrip(status: 'שואלים את הבינה המלאכותית…'),
        locale: const Locale('he'),
      );

      // Assert
      final comet = tester.getCenter(find.byType(CometLanding));
      final status = tester.getCenter(find.text('שואלים את הבינה המלאכותית…'));
      expect(comet.dx, greaterThan(status.dx));
    });
  });

  group('KetoLoaderStrip once the wait is over (issue #578)', () {
    const short = 'Still checking the rest…';
    const long =
        'Finished checking every dish of this long menu and updated '
        'every verdict on it, so the counts above may have changed too.';

    /// The strip's height saying [status], keeping room for [reserve], in
    /// a column 360 wide at [scale].
    Future<double> heightOf(
      WidgetTester tester,
      String status,
      List<String> reserve, {
      IconData? icon,
      double scale = 1,
      Locale locale = const Locale('en'),
    }) async {
      await _pump(
        tester,
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: SizedBox(
            width: 360,
            child: KetoLoaderStrip(
              status: status,
              talk: false,
              icon: icon,
              reserve: reserve,
            ),
          ),
        ),
        reduceMotion: true,
        locale: locale,
      );
      return tester.getSize(find.byType(KetoLoaderStrip)).height;
    }

    testWidgets('an icon stands where the comet was', (tester) async {
      await _pump(
        tester,
        const KetoLoaderStrip(
          status: 'Done',
          talk: false,
          icon: Icons.check_circle_outline,
        ),
      );

      expect(find.byType(CometLanding), findsNothing);
      expect(
        tester.getSize(
          find
              .ancestor(
                of: find.byIcon(Icons.check_circle_outline),
                matching: find.byType(SizedBox),
              )
              .first,
        ),
        const Size.square(KetoLoaderStrip.landingSize),
      );
      // Nothing repeats once the wait is over.
      await tester.pumpAndSettle();
    });

    for (final scale in <double>[1, 2]) {
      testWidgets('keeps one height from its first text to its last, at '
          'text scale $scale', (tester) async {
        final waiting = await heightOf(tester, short, <String>[long]);
        final over = await heightOf(tester, long, <String>[
          short,
        ], icon: Icons.check_circle_outline);
        final alone = await heightOf(tester, short, const <String>[]);

        expect(over, waiting);
        // The room kept is the long text's, more than the short one needs.
        expect(waiting, greaterThan(alone));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('keeps one height in Hebrew, under a large text scale', (
      tester,
    ) async {
      final he = <String>[
        _he.menuImprovingLine,
        _he.menuImprovedNotice,
        _he.menuImproveStoppedNotice,
      ];
      final heights = <double>[
        for (final (i, status) in he.indexed)
          await heightOf(
            tester,
            status,
            he,
            icon: i == 0 ? null : Icons.info_outline,
            scale: 1.6,
            locale: const Locale('he'),
          ),
      ];

      expect(heights.toSet(), hasLength(1));
    });

    testWidgets('is announced by the status it shows', (tester) async {
      final handle = tester.ensureSemantics();

      await _pump(
        tester,
        const KetoLoaderStrip(
          status: 'Done',
          talk: false,
          icon: Icons.check_circle_outline,
          reserve: <String>['Waiting'],
        ),
      );

      expect(find.bySemanticsLabel('Done'), findsOneWidget);
      expect(find.bySemanticsLabel('Waiting'), findsNothing);
      expect(find.text('Waiting'), findsNothing);
      handle.dispose();
    });
  });

  group('KitchenTalk (issue #451)', () {
    testWidgets('moves to the next line every kitchenTalkPeriod and comes '
        'round again', (tester) async {
      // Arrange
      await _pump(tester, const KitchenTalk());
      final lines = KitchenTalk.linesOf(_en);
      expect(find.text(lines[0]), findsOneWidget);

      // Act + Assert: through every line and back to the first.
      for (var i = 1; i <= lines.length; i++) {
        await tester.pump(kitchenTalkPeriod);
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text(lines[i % lines.length]), findsOneWidget);
      }
    });

    testWidgets('shows the first line and never changes under reduced '
        'motion', (tester) async {
      // Arrange
      await _pump(tester, const KitchenTalk(), reduceMotion: true);

      // Act
      await tester.pump(kitchenTalkPeriod * 3);

      // Assert
      expect(find.text(_en.loadingTalkCarbs), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('speaks Hebrew under Hebrew', (tester) async {
      // Act
      await _pump(tester, const KitchenTalk(), locale: const Locale('he'));

      // Assert
      expect(find.text(_he.loadingTalkCarbs), findsOneWidget);
    });

    test('every line is distinct, in both languages', () {
      // Assert
      for (final l10n in [_en, _he]) {
        final lines = KitchenTalk.linesOf(l10n);
        expect(lines.toSet(), hasLength(lines.length));
        expect(lines, everyElement(isNotEmpty));
      }
    });

    testWidgets('stops its timer when it leaves the screen', (tester) async {
      // Arrange
      await _pump(tester, const KitchenTalk());

      // Act: replace it; a timer still pending would fail the test.
      await _pump(tester, const SizedBox());
      await tester.pump(kitchenTalkPeriod * 2);

      // Assert
      expect(find.byType(KitchenTalk), findsNothing);
    });
  });

  group('skeleton sweep (issue #451)', () {
    /// The sweep's band positions inside the first skeleton block.
    double bandX(WidgetTester tester) => tester
        .widget<Align>(
          find
              .descendant(
                of: find.byType(DishCardSkeleton),
                matching: find.byType(Align),
              )
              .first,
        )
        .alignment
        .resolve(Directionality.of(tester.element(find.byType(Scaffold))))
        .x;

    testWidgets('a light sweeps across the placeholder blocks', (tester) async {
      // Arrange
      await _pump(
        tester,
        const SizedBox(width: 350, child: DishCardSkeleton()),
      );
      final start = bandX(tester);

      // Act: a third of the way through a sweep.
      await tester.pump(skeletonSweepPeriod ~/ 3);

      // Assert: it has moved toward the reading end.
      expect(bandX(tester), greaterThan(start));
      expect(tester.binding.hasScheduledFrame, isTrue);
    });

    testWidgets('the sweep runs right to left in Hebrew', (tester) async {
      // Arrange
      await _pump(
        tester,
        const SizedBox(width: 350, child: DishCardSkeleton()),
        locale: const Locale('he'),
      );
      final start = bandX(tester);

      // Act
      await tester.pump(skeletonSweepPeriod ~/ 3);

      // Assert
      expect(bandX(tester), lessThan(start));
    });

    testWidgets('there is no sweep, and no frame, under reduced motion', (
      tester,
    ) async {
      // Act
      await _pump(
        tester,
        const SizedBox(width: 350, child: DishCardSkeleton()),
        reduceMotion: true,
      );
      await tester.pump(skeletonSweepPeriod);

      // Assert
      expect(
        find.descendant(
          of: find.byType(DishCardSkeleton),
          matching: find.byType(Align),
        ),
        findsNothing,
      );
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });
}
