// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// The widest a modal sheet grows, in logical pixels.
///
/// On a phone the screen is narrower than this, so the cap changes
/// nothing; on a computer it makes a sheet read as a centred card rather
/// than a panel spanning the whole window (issue #224).
const double kSheetMaxWidth = 560;

/// How Tab behaves at the first and last control of a modal sheet or
/// dialog: it goes round to the other end (issue #643).
///
/// On the web Flutter gives every route
/// [TraversalEdgeBehavior.leaveFlutterView], so Tab past a modal's last
/// control handed the focus to the browser's page, outside the app: no
/// ring anywhere, and Escape, which only the app hears, no longer closed
/// the sheet. A modal keeps the focus inside it until it is closed, as a
/// dialog on a web page does. Pass it as `showDialog`'s
/// `traversalEdgeBehavior`; [showKetoClubSheet] applies it itself.
const TraversalEdgeBehavior kModalTraversalEdgeBehavior =
    TraversalEdgeBehavior.closedLoop;

/// Opens [builder]'s content as a modal bottom sheet capped at
/// [kSheetMaxWidth] wide, so every sheet in the app shares one width.
///
/// The sheet is scroll-controlled, so it may grow to the full height.
/// [showDragHandle] adds Material's drag handle above the content. Tab
/// and Shift+Tab go round the sheet's own controls and never leave it
/// ([kModalTraversalEdgeBehavior]); when the sheet closes, the route
/// below gives the focus back to the control that opened it.
Future<T?> showKetoClubSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: showDragHandle,
    constraints: const BoxConstraints(maxWidth: kSheetMaxWidth),
    builder: (context) => _ModalFocusLoop(child: builder(context)),
  );
}

/// A focus scope whose Tab order goes round at its ends
/// ([kModalTraversalEdgeBehavior]).
///
/// `showModalBottomSheet` takes no traversal edge behaviour of its own,
/// unlike `showDialog`, so the sheet's content gets a scope inside the
/// route's: Tab traversal reads the edge behaviour of the scope nearest
/// the focused control, which is this one.
class _ModalFocusLoop extends StatefulWidget {
  const new({required this.child});

  /// The sheet's content.
  final Widget child;

  @override
  State<_ModalFocusLoop> createState() => _ModalFocusLoopState();
}

class _ModalFocusLoopState extends State<_ModalFocusLoop> {
  final FocusScopeNode _scope = FocusScopeNode(
    debugLabel: 'KetoClub sheet',
    // A FocusScopeNode's own default is kModalTraversalEdgeBehavior's
    // closedLoop; only a route's scope gets the web's leaveFlutterView.
  );

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FocusScope(node: _scope, child: widget.child);
}
