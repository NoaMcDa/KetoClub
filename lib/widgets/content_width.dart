import 'dart:math' as math;

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// The widest a screen's content column grows, in logical pixels (issue
/// #221).
///
/// Every screen was drawn on a 390px artboard. Past this width a venue
/// photo turns into a letterbox strip and a button spans the monitor, so
/// the content stops here and the window's extra width is left as the
/// screen's own background on both sides.
const double contentMaxWidth = 680;

/// Centres [child] horizontally and caps its width at [maxWidth]
/// (architecture.md §6.6, issue #221).
///
/// Every screen body sits inside one of these, just inside its
/// `Scaffold`, so the `Scaffold`'s background and app bar stay full-bleed
/// on a wide web window and only the content column is capped. At phone
/// width, or any width up to [maxWidth], [child] fills the whole width and
/// is given the same height constraints it would be given without this
/// widget, so nothing on a phone moves.
///
/// The child is pinned to the top, not centred vertically as a plain
/// `Center` would: a `Scaffold` body is given loose height constraints,
/// so a short scroll view sizes itself to its content, and a `Center`
/// would float it halfway down the screen.
class ContentWidth extends StatelessWidget {
  /// Caps [child] at [maxWidth], which defaults to [contentMaxWidth].
  const new({required this.child, this.maxWidth = contentMaxWidth, super.key});

  /// The screen body being capped.
  final Widget child;

  /// The widest [child] is laid out, in logical pixels.
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        // A tight width: without it a child that sizes to its content
        // would shrink and drift to the centre instead of filling the
        // column.
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

/// A screen's [AppBar], lined up with the [ContentWidth] column under it
/// (issue #593).
///
/// A bare [AppBar] spans the window, so on a wide web window its title sat
/// at the window's edge, hundreds of pixels from the capped column, and the
/// menu's Back and actions sat at opposite edges of a 1440px screen. This
/// insets the whole bar by the same margin [ContentWidth] leaves on each
/// side, so the leading button, the title and the actions sit over the
/// column. The inset is painted in the bar's own background colour, so the
/// bar still reads as full-bleed. At phone width, or any width up to the
/// cap, the inset is zero and [appBar] is returned unchanged.
class ContentAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// Lines [appBar] up with a column [maxWidth] wide, or, when
  /// [maxWidthFor] is given, as wide as it answers for the bar's width (the
  /// menu's column widens at its two-pane breakpoint).
  const new({
    required this.appBar,
    this.maxWidth = contentMaxWidth,
    this.maxWidthFor,
    super.key,
  });

  /// The bar itself: leading, title and actions as on a phone.
  final AppBar appBar;

  /// The width of the column the bar lines up with, when [maxWidthFor] is
  /// null.
  final double maxWidth;

  /// The column's width for a window as wide as the argument, when it
  /// depends on it.
  final double Function(double width)? maxWidthFor;

  @override
  Size get preferredSize => appBar.preferredSize;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final column = maxWidthFor?.call(width) ?? maxWidth;
        final inset = math.max(0, (width - column) / 2).toDouble();
        if (inset == 0) return appBar;
        final theme = Theme.of(context);
        return ColoredBox(
          color:
              appBar.backgroundColor ??
              theme.appBarTheme.backgroundColor ??
              theme.colorScheme.surface,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: appBar,
          ),
        );
      },
    );
  }
}
