import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The parts a [MapOverlayLayout] places.
enum _Part { controls, notice, buttons, card }

/// Places what lies over the map so that nothing covers the search and
/// nothing leaves the screen (issue #933): the [controls] at the top, the
/// [notice] under them, and the [buttons] over the [card] at the bottom.
///
/// The notice and the card get the height that is left and scroll within
/// it. On a phone held sideways ([beside]) there is hardly any, so they
/// take a column of their own at the end of the line.
///
/// The gaps between the parts belong to the map: a drag there moves it.
class MapOverlayLayout extends StatelessWidget {
  /// Creates the layout.
  const new({
    required this.controls,
    required this.buttons,
    required this.beside,
    this.notice,
    this.card,
    super.key,
  });

  /// The search field and the chips.
  final Widget controls;

  /// The row with the List button and the location button.
  final Widget buttons;

  /// What the map has to say, or null. It scrolls when it is too tall.
  final Widget? notice;

  /// The selected restaurant's card, or null. It is given the greatest
  /// height it may take, and scrolls by itself.
  final Widget? card;

  /// Whether the notice and the card stand beside the rest; see
  /// [isBeside].
  final bool beside;

  /// Whether a map of [size] is a phone's held sideways: too low for the
  /// card under the search, and wide enough for the card beside it.
  static bool isBeside(Size size) => size.height < 420 && size.width >= 540;

  @override
  Widget build(BuildContext context) {
    final notice = this.notice;
    final card = this.card;
    return CustomMultiChildLayout(
      delegate: _OverlayDelegate(
        beside: beside,
        textDirection: Directionality.of(context),
      ),
      children: [
        if (notice != null)
          LayoutId(
            id: _Part.notice,
            child: SingleChildScrollView(primary: false, child: notice),
          ),
        LayoutId(id: _Part.buttons, child: buttons),
        if (card != null) LayoutId(id: _Part.card, child: card),
        // Last, and so on top: whatever the height, the search is free.
        LayoutId(
          id: _Part.controls,
          child: SingleChildScrollView(primary: false, child: controls),
        ),
      ],
    );
  }
}

class _OverlayDelegate extends MultiChildLayoutDelegate {
  new({required this.beside, required this.textDirection});

  final bool beside;
  final TextDirection textDirection;

  /// The space between two parts.
  static const double _gap = 8;

  /// The widest a card or a notice gets.
  static const double _maxWidth = 560;

  /// The least a card gets, where the keyboard leaves no room for one.
  static const double _cardMinHeight = 120;

  /// Lays [part] out in a width of up to [width], [atTop] or at the bottom
  /// edge [y], centred between [left] and [left] + [width]; its height.
  double _place(
    _Part part, {
    required double left,
    required double y,
    required double width,
    required double maxHeight,
    bool atTop = false,
  }) {
    final wide = math.min(width, _maxWidth);
    final size = layoutChild(
      part,
      BoxConstraints.tightFor(width: wide)
          .copyWith(minHeight: 0, maxHeight: math.max(0, maxHeight)),
    );
    positionChild(
      part,
      Offset(left + (width - wide) / 2, atTop ? y : y - size.height),
    );
    return size.height;
  }

  @override
  void performLayout(Size size) {
    final hasCard = hasChild(_Part.card);
    final hasNotice = hasChild(_Part.notice);
    final side = beside && (hasCard || hasNotice)
        ? (size.width / 2).clamp(280, 400).toDouble()
        : 0.0;
    final main = side == 0 ? size.width : size.width - side - 12;
    final rtl = textDirection == TextDirection.rtl;
    final mainLeft = rtl ? size.width - main : 0.0;

    final row = BoxConstraints.tightFor(width: main)
        .copyWith(minHeight: 0, maxHeight: size.height);
    final controls = layoutChild(_Part.controls, row);
    positionChild(_Part.controls, Offset(mainLeft, 0));
    final buttons = layoutChild(_Part.buttons, row);

    if (side > 0) {
      positionChild(
        _Part.buttons,
        Offset(mainLeft, size.height - buttons.height),
      );
      final sideLeft = rtl ? 0.0 : size.width - side;
      if (hasCard) {
        _place(
          _Part.card,
          left: sideLeft,
          y: size.height,
          width: side,
          maxHeight: size.height,
        );
      }
      if (hasNotice) {
        _place(
          _Part.notice,
          left: sideLeft,
          y: 0,
          width: side,
          maxHeight: hasCard ? 0 : size.height,
          atTop: true,
        );
      }
      return;
    }

    final top = controls.height + _gap;
    var bottom = size.height;
    if (hasCard) {
      final left = bottom - top - buttons.height - _gap;
      bottom -=
          _place(
            _Part.card,
            left: 0,
            y: bottom,
            width: size.width,
            maxHeight: math.max(left, _cardMinHeight),
          ) +
          _gap;
    }
    bottom -= buttons.height;
    positionChild(_Part.buttons, Offset(0, bottom));
    if (hasNotice) {
      _place(
        _Part.notice,
        left: 0,
        y: top,
        width: size.width,
        maxHeight: bottom - _gap - top,
        atTop: true,
      );
    }
  }

  @override
  bool shouldRelayout(_OverlayDelegate oldDelegate) =>
      beside != oldDelegate.beside ||
      textDirection != oldDelegate.textDirection;
}
