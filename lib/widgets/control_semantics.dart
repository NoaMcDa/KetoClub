import 'package:flutter/foundation.dart';
// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// The one semantics node of a control whose own semantics are replaced by
/// a hand-written label, which also says where the keyboard focus is (issue
/// #642).
///
/// A control that should be announced as one thing ("With changes: 3", not
/// an icon, a number and a word) wraps its `InkWell` or button in a
/// `Semantics` that excludes its children. That hides the tap action with
/// them, which is why every such node declares `onTap` itself (issue #285),
/// and it hides the focus too: the `Focus` inside the `InkWell` is what
/// tells the tree "this node can take the focus" and "it has it now". With
/// those gone, a browser gives the node no `tabindex` and never moves its
/// own focus to it, so a screen-reader user who presses Tab hears the
/// control before it while Enter acts on this one.
///
/// This widget is that `Semantics` with the focus put back: the node is
/// focusable when [focusable], is focused while the keyboard focus is
/// anywhere inside [child], and a screen reader that moves its focus to
/// the node moves the keyboard focus to the control inside. It owns a
/// focus node only to listen with: it takes no focus itself and changes
/// neither the tab order nor what activates the control.
class ControlSemantics extends StatefulWidget {
  /// Announces [child] as one node labelled [label].
  const new({
    required this.label,
    required this.child,
    this.onTap,
    this.hint,
    this.button = true,
    this.container = false,
    this.enabled,
    this.selected,
    this.expanded,
    this.toggled,
    bool? focusable,
    super.key,
  }) : focusable = focusable ?? onTap != null;

  /// What a screen reader says for the control.
  final String label;

  /// What activating the control does, said after [label]; null for none.
  final String? hint;

  /// Whether the node is announced as a button.
  final bool button;

  /// Whether the node is always one of its own, never folded into the
  /// node around it.
  final bool container;

  /// Whether the control can be used; null says nothing about it.
  final bool? enabled;

  /// Whether the control is the selected one of a set; null for a control
  /// that is not part of one.
  final bool? selected;

  /// Whether the control's disclosure is open; null for a control that
  /// discloses nothing.
  final bool? expanded;

  /// Whether the control is switched on; null for a control that is not a
  /// toggle.
  final bool? toggled;

  /// The tap a screen reader's activation performs: the same callback as
  /// the control inside, whose own is hidden with its semantics. Null for
  /// a disabled control, or for one that is read and not pressed.
  final VoidCallback? onTap;

  /// Whether something inside [child] can take the keyboard focus. Defaults
  /// to whether there is an [onTap]: a disabled `InkWell` takes none.
  final bool focusable;

  /// The control: an `InkWell`, a button or a chip, usually in a
  /// `FocusRing`.
  final Widget child;

  @override
  State<ControlSemantics> createState() => _ControlSemanticsState();
}

class _ControlSemanticsState extends State<ControlSemantics> {
  /// Listens for focus anywhere inside the control; never focused itself.
  final FocusNode _listener = FocusNode(
    debugLabel: 'ControlSemantics',
    canRequestFocus: false,
    skipTraversal: true,
  );

  bool _focused = false;

  @override
  void initState() {
    super.initState();
    // A control built around a node that already has the focus (one
    // focus node handed from one widget to another, as the dish card's
    // note control is) hears no focus change, so the first frame reads
    // where the focus is.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _listener.hasFocus != _focused) {
        setState(() => _focused = _listener.hasFocus);
      }
    });
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  /// Gives the keyboard focus to the control inside: a screen reader moved
  /// its own focus to this node.
  void _takeFocus() {
    for (final node in _listener.traversalDescendants) {
      node.requestFocus();
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final focusable = widget.focusable;
    return Focus(
      focusNode: _listener,
      // The node below says where the focus is; a second, empty one from
      // this listener would say it is nowhere.
      includeSemantics: false,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: Semantics(
        container: widget.container,
        button: widget.button ? true : null,
        enabled: widget.enabled,
        selected: widget.selected,
        expanded: widget.expanded,
        toggled: widget.toggled,
        label: widget.label,
        hint: widget.hint,
        onTap: widget.onTap,
        focusable: focusable ? true : null,
        focused: focusable ? _focused : null,
        // As `Focus` does for its own node, iOS aside (flutter/flutter
        // issue 150030).
        onFocus: focusable && defaultTargetPlatform != TargetPlatform.iOS
            ? _takeFocus
            : null,
        excludeSemantics: true,
        child: widget.child,
      ),
    );
  }
}
