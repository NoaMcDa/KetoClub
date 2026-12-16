// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Builds a popup menu button whose menu, when opened from the keyboard,
/// puts the focus on its first item (R5 T13).
///
/// Flutter's popup menu gives its route the focus but no item in it, so
/// a menu opened with Enter showed no item focused, a screen reader
/// announced nothing, and the arrow keys moved nowhere until Tab reached
/// an item. Opened with a mouse or a finger the menu is left as it was:
/// a focused first item would look like a hovered one.
///
/// [builder] builds the button; it is handed `focusFirst`, which the
/// button's `itemBuilder` wraps around its first item's child. Whether
/// the menu was opened from the keyboard is read when the items are
/// built, as the menu opens: the button itself had the keyboard focus.
class KeyboardMenuFocus extends StatefulWidget {
  /// Creates the wrapper around the button [builder] builds.
  const new({required this.builder, super.key});

  /// Builds the popup menu button, given the function that marks its
  /// first item's child.
  final Widget Function(
    BuildContext context,
    Widget Function(Widget child) focusFirst,
  )
  builder;

  @override
  State<KeyboardMenuFocus> createState() => _KeyboardMenuFocusState();
}

class _KeyboardMenuFocusState extends State<KeyboardMenuFocus> {
  /// Listens for the focus on the button; never focused itself.
  final FocusNode _listener = FocusNode(
    debugLabel: 'KeyboardMenuFocus',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  Widget _focusFirst(Widget child) =>
      _listener.hasFocus ? _FocusOnMount(child: child) : child;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _listener,
    includeSemantics: false,
    child: widget.builder(context, _focusFirst),
  );
}

/// Gives the keyboard focus, once it is first laid out, to the control
/// that holds [child]: the menu item's own `InkWell`.
class _FocusOnMount extends StatefulWidget {
  const new({required this.child});

  /// The item's content.
  final Widget child;

  @override
  State<_FocusOnMount> createState() => _FocusOnMountState();
}

class _FocusOnMountState extends State<_FocusOnMount> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Focus.maybeOf(context)?.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
