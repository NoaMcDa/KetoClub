import 'dart:async';

import 'package:flutter/foundation.dart';
// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';

/// How long after Clear the web build asks for the field's focus again,
/// past the browser moving its own focus away; see `_clear`.
const Duration _webRefocusDelay = Duration(milliseconds: 200);

/// How long the field stays unfocused in that second request: long
/// enough for the browser to let go of the text box first.
const Duration _webRefocusGap = Duration(milliseconds: 50);

/// The search field at the top of the loaded menu (issue #51): narrows
/// `MenuController.visibleRows` by a dish's name and description as the
/// user types, combined with whatever verdict filter is already active.
///
/// The text lives in `MenuController.query`, passed in as [query] (issue
/// #286): the field sits in a lazy list, so scrolling it far out of view,
/// or the window crossing the menu's two-pane width, builds it afresh,
/// and a field that kept the text only in its own state came back empty
/// while the query still filtered the dishes. Its [TextEditingController]
/// starts from [query] and follows it only when [query] changes to
/// something other than what the field already reads — cleared from
/// elsewhere, say — so a rebuild while the user types (every keystroke
/// sets the query, which rebuilds the screen) never resets the text or
/// moves the cursor.
///
/// It is one text field to a screen reader (issue #642), named by
/// `menuSearchSemanticLabel`. The label is laid over the field without
/// calling it a second text field, and the hint is drawn for the eye only:
/// announced as well, the empty field would say "Search dishes" twice.
class MenuSearchField extends StatefulWidget {
  /// Creates a search field showing [query] that reports every change,
  /// including the clear button's tap, through [onChanged].
  const new({
    required this.onChanged,
    this.query = '',
    this.refocusAfterClear,
    super.key,
  });

  /// The search text the field shows: `MenuController.query`.
  final String query;

  /// Called with the field's current text on every change. Called with
  /// `''` when the clear button is tapped, even if the field already read
  /// `''` (idempotent, so a caller need not special-case it).
  final ValueChanged<String> onChanged;

  /// Whether Clear gives the focus up and takes it back once the browser
  /// has moved its own (see `_clear`). Null, as the app passes it, for
  /// the web build while the browser's semantics tree is on, the one
  /// place that needs it; tests pass it outright.
  final bool? refocusAfterClear;

  @override
  State<MenuSearchField> createState() => _MenuSearchFieldState();
}

class _MenuSearchFieldState extends State<MenuSearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.query,
  );

  /// The field's own focus, so the clear button can hand it back.
  final FocusNode _focus = FocusNode(debugLabel: 'MenuSearchField');

  @override
  void didUpdateWidget(MenuSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query == _controller.text) return;
    _controller.value = TextEditingValue(
      text: widget.query,
      selection: TextSelection.collapsed(offset: widget.query.length),
    );
  }

  /// The web's second request for the focus after Clear; see [_clear].
  Timer? _refocus;

  @override
  void dispose() {
    _refocus?.cancel();
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Empties the field and puts the keyboard focus in it (issue #642).
  ///
  /// The clear button leaves the screen with the text it clears. When it
  /// held the focus, as it does once a screen reader or a browser's own
  /// focus has moved to it, the focus fell back to the field by default
  /// and the field looked focused but took no typing. Asking for the
  /// focus outright opens the field for typing again, which is also what
  /// someone who has just emptied a search wants next.
  ///
  /// On the web that is not enough after a mouse press with the browser's
  /// semantics tree on: the app's focus is in the field, but the browser
  /// moves its own focus out of the text box a few milliseconds after
  /// giving it back (seen in Chrome, about 60 ms after the click: the
  /// engine's late blur of the text connection the clear button's focus
  /// closed, which hands the focus to the Flutter view), and
  /// asking again changes nothing while the app thinks the field is
  /// focused. So the field gives the focus up and takes it back once that
  /// has passed ([_webRefocusDelay]). A phone needs none of it: there it
  /// would close and reopen the keyboard.
  ///
  /// That second request throws away whatever is typed while it runs, so
  /// it is made only where it is needed (R5 T10): never without the
  /// semantics tree, where the browser keeps its focus in the text box,
  /// and not once anything typed has landed in the field, which says the
  /// text box has the browser's focus.
  void _clear() {
    _controller.clear();
    widget.onChanged('');
    _focus.requestFocus();
    final refocus =
        widget.refocusAfterClear ??
        (kIsWeb && SemanticsBinding.instance.semanticsEnabled);
    if (!refocus) return;
    _refocus?.cancel();
    _refocus = Timer(_webRefocusDelay, () {
      if (!mounted || !_focus.hasPrimaryFocus) return;
      if (_controller.text.isNotEmpty) return;
      _focus.unfocus();
      _refocus = Timer(_webRefocusGap, () {
        if (mounted) _focus.requestFocus();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    // A label and nothing else: `textField: true` here made this a second
    // text field around the real one.
    return Semantics(
      label: l10n.menuSearchSemanticLabel,
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        onChanged: widget.onChanged,
        decoration: InputDecoration(
          isDense: true,
          // `hint` rather than `hintText`, so it can be kept out of the
          // semantics tree; the style is the one `hintText` would get.
          hint: ExcludeSemantics(
            child: Text(
              l10n.menuSearchHint,
              style: theme.textTheme.bodyLarge?.merge(
                theme.inputDecorationTheme.hintStyle,
              ),
            ),
          ),
          prefixIcon: const Icon(Icons.search),
          // A ValueListenableBuilder over the controller itself — rather
          // than a manual listener plus setState — so the clear button
          // appears and disappears exactly when the field's own text does,
          // with no extra state to keep in sync.
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (_, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    icon: const Icon(Icons.clear),
                    tooltip: l10n.menuSearchClear,
                    onPressed: _clear,
                  ),
          ),
        ),
      ),
    );
  }
}
