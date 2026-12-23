// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/loader_colors.dart';
import 'package:ketoclub/widgets/comet_landing.dart' show loaderMotionReduced;

/// How long one sweep across a placeholder block takes, rest included
/// (the loading-states design canvas, issue #451).
const Duration skeletonSweepPeriod = Duration(milliseconds: 2200);

/// The share of [skeletonSweepPeriod] the highlight spends crossing the
/// block; for the rest it is off the block, so the sweep reads as a pulse
/// rather than a blur.
const double _sweepCrossing = 0.72;

/// One rounded rectangle of [color] — the shared building block every
/// skeleton in this file is made of — with a soft highlight sweeping
/// across it (issue #451), so a placeholder reads as "loading", not
/// "empty".
///
/// Issue #63 left these static ("no shimmer package is pulled in just to
/// draw a loading card"). The sweep needs no package either: one
/// gradient band in the theme's [LoaderColors.sweep], moved by an
/// [AnimationController], from the reading side (right to left in
/// Hebrew). With reduced motion the block is the static two-tone
/// placeholder it was.
class _SkeletonBlock extends StatefulWidget {
  const new({
    required this.color,
    required this.height,
    this.width,
    this.radius = 6,
  });

  /// This block's fill colour — always a theme or `AppTokens` surface
  /// read by the widget that builds it, never a literal hex, so both
  /// themes stay correct with no colour wiring of this file's own.
  final Color color;

  /// This block's fixed height.
  final double height;

  /// This block's fixed width, or null to fill whatever the parent (an
  /// [Expanded], or a bounded [Column]) gives it.
  final double? width;

  /// This block's corner radius.
  final double radius;

  @override
  State<_SkeletonBlock> createState() => _SkeletonBlockState();
}

class _SkeletonBlockState extends State<_SkeletonBlock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: skeletonSweepPeriod,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loaderMotionReduced(context)) {
      _sweep.stop();
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.radius);
    final block = DecoratedBox(
      decoration: BoxDecoration(color: widget.color, borderRadius: radius),
    );
    final Widget child;
    if (loaderMotionReduced(context)) {
      child = block;
    } else {
      final highlight = LoaderColors.of(context).sweep;
      final ltr = Directionality.of(context) == TextDirection.ltr;
      child = ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            block,
            AnimatedBuilder(
              animation: _sweep,
              builder: (context, _) {
                final crossed = (_sweep.value / _sweepCrossing).clamp(0.0, 1.0);
                // A band 40% of the block wide, from fully off one edge
                // (-2.4) to fully off the other (2.4).
                final x = -2.4 + 4.8 * Curves.easeInOut.transform(crossed);
                return Align(
                  alignment: Alignment(ltr ? x : -x, 0),
                  child: FractionallySizedBox(
                    widthFactor: 0.4,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            highlight.withValues(alpha: 0),
                            highlight,
                            highlight.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      );
    }
    return SizedBox(width: widget.width, height: widget.height, child: child);
  }
}

/// A placeholder shaped like `DishCard` (issue #63): a status-badge-
/// sized bar, two text bars for the name and description, a price-sized
/// bar, and the trailing 72×72 photo tile `DishCard` itself uses (it
/// exports no constant for that size, so this file states it again).
///
/// The Menu screen shows a run of these in place of its old "Reading the
/// menu…" text while `LoadPhase.fetching` has no menu yet
/// (`phase2_discovery_research.md` §8.2); `LoadPhase.classifying` and its
/// two engine phases keep `AnalysisProgressRow` instead (issue #65),
/// since by then the menu itself is already on screen. Purely
/// decorative: this widget's own [ExcludeSemantics] keeps every block out
/// of the semantics tree, because the screen that shows a run of them
/// names what is loading once, rather than each card announcing itself.
class DishCardSkeleton extends StatelessWidget {
  /// Creates one dish-card-shaped placeholder.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = NeutralSurfaces.of(context).surface2;
    final bar = theme.dividerColor;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.cardColor,
            border: Border.all(color: theme.dividerColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SkeletonBlock(
                        color: bar,
                        height: 16,
                        width: 64,
                        radius: 8,
                      ),
                      const SizedBox(height: 8),
                      _SkeletonBlock(
                        color: bar,
                        height: 16,
                        width: double.infinity,
                      ),
                      const SizedBox(height: 6),
                      _SkeletonBlock(color: bar, height: 12, width: 160),
                      const SizedBox(height: 10),
                      _SkeletonBlock(color: bar, height: 14, width: 60),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _SkeletonBlock(color: base, height: 72, width: 72, radius: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A placeholder shaped like the Saved tab's own entry tile
/// (issue #63): a title bar, then two shorter bars where the source line
/// and the dish count sit — the same rows `_SavedEntryTile` draws, minus
/// the photo tile it also has none of.
///
/// The Saved tab shows a run of these while `SavedController.isLoading`
/// is true. See [DishCardSkeleton] for why this widget excludes its own
/// semantics rather than each one announcing itself.
class SavedEntrySkeleton extends StatelessWidget {
  /// Creates one saved-entry-shaped placeholder.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final bar = Theme.of(context).dividerColor;
    return ExcludeSemantics(
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SkeletonBlock(color: bar, height: 16, width: 160),
              const SizedBox(height: 10),
              _SkeletonBlock(color: bar, height: 12, width: 130),
              const SizedBox(height: 8),
              _SkeletonBlock(color: bar, height: 12, width: 90),
            ],
          ),
        ),
      ),
    );
  }
}
