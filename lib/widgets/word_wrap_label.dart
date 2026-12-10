import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Joins a hyphen to the letter after it, so a line never breaks inside a
/// hyphenated word ("as-is", "ו-PDF"): U+2060 WORD JOINER, drawn as
/// nothing.
const String _wordJoiner = '⁠';

/// [text] as a [WordWrapLabel] draws it: each hyphen inside a word joined
/// to the letter after it. A test finds a label's text by it.
String hyphensJoined(String text) =>
    text.replaceAllMapped(RegExp(r'-(?=\S)'), (_) => '-$_wordJoiner');

/// A short label that wraps only between words (R5 T16).
///
/// Text wraps inside a word when the word alone is wider than its line,
/// which at a large text size broke a narrow segment's Hebrew label in
/// the middle ("להזמי / ן") and a tile's "ORDER AS-IS" after its hyphen.
/// This label is laid out at least as wide as its longest word, hyphens
/// included, and when that is wider than the room it has, the whole
/// label is drawn smaller to fit: it still wraps, but only between words.
///
/// [style] is merged over the ambient [DefaultTextStyle], as [Text]'s is,
/// and the device's text size applies.
class WordWrapLabel extends StatelessWidget {
  /// Creates a label showing [text].
  const new(this.text, {this.style, this.textAlign, super.key});

  /// The label.
  final String text;

  /// The label's style over the ambient one; null for the ambient one.
  final TextStyle? style;

  /// How the label's lines are aligned; null for the ambient alignment.
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final ambient = DefaultTextStyle.of(context);
    final effective = ambient.style.merge(style);
    final joined = hyphensJoined(text);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    var longestWord = 0.0;
    for (final word in joined.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      painter
        ..text = TextSpan(text: word, style: effective)
        ..layout();
      longestWord = math.max(longestWord, painter.width);
    }
    painter.dispose();
    return _WordFit(
      minWidth: longestWord.ceilToDouble(),
      child: Text(
        joined,
        style: style,
        textAlign: textAlign,
        // Read as written, without the joiners.
        semanticsLabel: joined == text ? null : text,
      ),
    );
  }
}

/// Lays [child] out at least [minWidth] wide, scaled down to the width it
/// is given when that is narrower.
class _WordFit extends SingleChildRenderObjectWidget {
  const new({required this.minWidth, required super.child});

  /// The width of the label's longest word.
  final double minWidth;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWordFit(minWidth);

  @override
  void updateRenderObject(BuildContext context, _RenderWordFit renderObject) {
    renderObject.minWidth = minWidth;
  }
}

class _RenderWordFit extends RenderProxyBox {
  new(this._minWidth);

  double _minWidth;

  /// The width below which the label is scaled rather than wrapped.
  double get minWidth => _minWidth;
  set minWidth(double value) {
    if (value == _minWidth) return;
    _minWidth = value;
    markNeedsLayout();
  }

  /// How much the child is drawn smaller: 1 when it fits.
  double _scale = 1;

  /// The scale for [maxWidth] of room.
  double _scaleFor(double maxWidth) =>
      maxWidth < _minWidth ? maxWidth / _minWidth : 1;

  /// The constraints the child is laid out with inside [constraints], at
  /// [scale].
  BoxConstraints _childConstraints(BoxConstraints constraints, double scale) {
    if (scale == 1) return constraints;
    return BoxConstraints(
      minWidth: _minWidth,
      maxWidth: _minWidth,
      maxHeight: constraints.maxHeight / scale,
    );
  }

  Size _sizeFor(BoxConstraints constraints, Size childSize, double scale) =>
      constraints.constrain(childSize * scale);

  @override
  double computeMinIntrinsicHeight(double width) {
    final scale = _scaleFor(width);
    return (child?.getMinIntrinsicHeight(width / scale) ?? 0) * scale;
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final scale = _scaleFor(width);
    return (child?.getMaxIntrinsicHeight(width / scale) ?? 0) * scale;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final scale = _scaleFor(constraints.maxWidth);
    final childSize = child.getDryLayout(_childConstraints(constraints, scale));
    return _sizeFor(constraints, childSize, scale);
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    _scale = _scaleFor(constraints.maxWidth);
    child.layout(_childConstraints(constraints, _scale), parentUsesSize: true);
    size = _sizeFor(constraints, child.size, _scale);
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final distance = super.computeDistanceToActualBaseline(baseline);
    return distance == null ? null : distance * _scale;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (_scale == 1) {
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.diagonal3Values(_scale, _scale, 1),
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    return result.addWithPaintTransform(
      transform: Matrix4.diagonal3Values(_scale, _scale, 1),
      position: position,
      hitTest: (result, position) => child.hitTest(result, position: position),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.scaleByDouble(_scale, _scale, 1, 1);
  }
}
