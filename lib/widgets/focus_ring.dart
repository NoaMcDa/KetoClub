// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Draws a visible ring around [child] while a keyboard user has focus
/// anywhere inside it (issue #264).
///
/// `InkWell`'s own focus highlight is a faint tint, easy to lose on a
/// tinted verdict tile or over a photo; this adds a solid outline in the
/// theme's primary colour. The ring shows only in the *traditional* focus
/// highlight mode, that is, once a key has been pressed: a mouse or touch
/// tap that happens to focus the same widget never leaves a ring behind.
///
/// It owns no focus node and takes no focus itself, so it changes neither
/// the tab order nor what activates the widget inside it.
class FocusRing extends StatefulWidget {
  /// Wraps [child], outlining it with [borderRadius] corners.
  const new({
    required this.child,
    required this.borderRadius,
    this.color,
    super.key,
  });

  /// The focusable widget the ring surrounds.
  final Widget child;

  /// The corner radius of the ring; match the child's own shape.
  final BorderRadius borderRadius;

  /// The ring's colour; the theme's primary colour when null.
  final Color? color;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  bool _hasFocus = false;

  bool get _visible =>
      _hasFocus &&
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _hasFocus = focused),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          border: _visible ? Border.all(color: color, width: 2) : null,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Outlines a segmented control's [child] label while a keyboard user has
/// the focus on its segment (issue #790).
///
/// The theme rings the whole control; this says which segment of it Enter
/// would press. It goes *inside* the segment, whose own button holds the
/// focus, and is drawn in the segment's text colour, so it reads on a
/// chosen segment's fill too. It is painted round the label, past its
/// bounds, and so moves nothing.
class FocusedSegmentLabel extends StatelessWidget {
  /// Wraps a segment's label, [child].
  const new({required this.child, super.key});

  /// The label.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final focused =
        (Focus.maybeOf(context)?.hasFocus ?? false) &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return CustomPaint(
      foregroundPainter: focused
          ? SegmentRingPainter(
              DefaultTextStyle.of(context).style.color ??
                  Theme.of(context).colorScheme.onSurface,
            )
          : null,
      child: child,
    );
  }
}

/// Paints [FocusedSegmentLabel]'s ring: 2px of [color], a few pixels
/// outside the label.
@visibleForTesting
class SegmentRingPainter extends CustomPainter {
  /// Paints in [color].
  const new(this.color);

  /// The ring's colour.
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).inflate(3),
        const Radius.circular(6),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(SegmentRingPainter oldDelegate) =>
      oldDelegate.color != color;
}
