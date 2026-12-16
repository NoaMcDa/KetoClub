import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/widgets/content_direction.dart';

/// A waiter instruction, rendered as numbered, selectable lines with a
/// button to copy the whole script (architecture.md §6.3, §6.6).
///
/// [script] is `AnalysedDish.modification`, in whichever language the
/// menu is in, never the UI language (architecture.md §12) — this widget
/// renders it verbatim, only reflowed into numbered lines, and adds no
/// translated wording of its own beyond the copy affordance. Copying
/// always puts [script] itself on the clipboard, never the numbering this
/// widget draws around it.
///
/// A clipboard that refuses (a browser without the permission, issue
/// #625) is said in a line under the button, where the tap was, and never
/// thrown: the text stays selectable, so it can still be copied by hand.
class WaiterScriptWidget extends StatefulWidget {
  /// Creates a widget showing [script] as numbered lines, calling
  /// [onCopied] once the text has been copied to the clipboard.
  const new({
    required this.script,
    this.onCopied,
    this.trailingAction,
    this.prominent = false,
    this.copySemanticLabel,
    super.key,
  });

  /// The waiter instruction text, in the menu's language. Never empty.
  final String script;

  /// Called after [script] has been copied to the clipboard; not called
  /// when the clipboard refused it.
  final VoidCallback? onCopied;

  /// An optional extra action drawn beside the Copy button, such as the
  /// dish card's "Full screen" button (issue #239). Null draws Copy alone.
  final Widget? trailingAction;

  /// Whether to draw the lines at the full-screen Waiter Card's size
  /// (`.design/WaiterCard.dc.html`: 21px medium text, a 30px number)
  /// rather than the dish card's inline size (`.design/Main.dc.html`:
  /// 13px text at a 1.55 line height).
  final bool prominent;

  /// What a screen reader says for the Copy button, in place of its
  /// "Copy text", where several scripts share a screen and each button
  /// must say whose script it copies (issue #642): the drinks guide's
  /// rows. Null keeps the button's own text. Once pressed the button says
  /// "Copied" either way.
  final String? copySemanticLabel;

  @override
  State<WaiterScriptWidget> createState() => _WaiterScriptWidgetState();
}

/// How long the Copy button reads "Copied" before it flips back.
const Duration _copiedDuration = Duration(seconds: 2);

/// How long the "could not be copied" line stays under the button (issue
/// #625): a snack bar's four seconds, since it stands in for one.
const Duration _copyFailedDuration = Duration(seconds: 4);

/// How the last tap on Copy ended, while the widget still shows it.
enum _CopyOutcome {
  /// Nothing to show: no tap yet, or its sign has timed out.
  none,

  /// The script is on the clipboard: the button reads "Copied".
  copied,

  /// The clipboard refused: a line under the button says so.
  failed,
}

class _WaiterScriptWidgetState extends State<WaiterScriptWidget> {
  Timer? _resetTimer;
  _CopyOutcome _outcome = _CopyOutcome.none;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  /// Copies the script verbatim to the clipboard, notifies
  /// [WaiterScriptWidget.onCopied], and flips the button to its copied
  /// state for two seconds (issue #246) instead of raising a snack bar,
  /// which would appear under a bottom sheet and be easy to miss.
  ///
  /// A browser may refuse the clipboard (issue #625). The refusal is
  /// caught, never left to surface as an uncaught error, and said in a
  /// line under the button for [_copyFailedDuration], for the same reason
  /// no snack bar is raised; [WaiterScriptWidget.onCopied] is not called.
  Future<void> _copy() async {
    var copied = true;
    try {
      await Clipboard.setData(ClipboardData(text: widget.script));
    } on Exception {
      copied = false;
    }
    if (copied) widget.onCopied?.call();
    if (!mounted) return;
    _resetTimer?.cancel();
    setState(
      () => _outcome = copied ? _CopyOutcome.copied : _CopyOutcome.failed,
    );
    _resetTimer = Timer(copied ? _copiedDuration : _copyFailedDuration, () {
      if (mounted) setState(() => _outcome = _CopyOutcome.none);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final script = widget.script;
    // The script's own lines (waiterScriptLines, the one place a script is
    // split), numbered here.
    final lines = waiterScriptLines(script);
    final copied = _outcome == _CopyOutcome.copied;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One Semantics node for every numbered line, so a screen reader
        // announces the whole script as a single block rather than each
        // ordinal circle and line of text as its own disjoint node
        // (architecture.md §8.3). The label is the script's own lines,
        // in the menu's language, exactly as printed — never translated
        // or re-worded, per this widget's own doc comment. Visual
        // selection (SelectableText) and the copy button below are
        // unaffected: excludeSemantics only replaces what a screen reader
        // announces, not what a sighted user can tap or select.
        Semantics(
          label: lines.join(' '),
          excludeSemantics: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < lines.length; i++)
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    bottom: i == lines.length - 1 ? 0 : 12,
                  ),
                  child: _NumberedLine(
                    number: i + 1,
                    text: lines[i],
                    prominent: widget.prominent,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // A Wrap, so the two buttons stack rather than overflow at a
        // large text scale.
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            ?widget.trailingAction,
            FilledButton.icon(
              onPressed: _copy,
              icon: Icon(copied ? Icons.check : Icons.copy),
              label: Text(
                copied ? l10n.waiterCardCopied : l10n.waiterCardCopyButton,
                semanticsLabel: copied ? null : widget.copySemanticLabel,
              ),
            ),
          ],
        ),
        if (_outcome == _CopyOutcome.failed) ...[
          const SizedBox(height: 8),
          // A live region, so a screen reader hears the refusal without
          // moving to it.
          Semantics(
            container: true,
            liveRegion: true,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 16,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    l10n.waiterCardCopyFailed,
                    key: const ValueKey('waiterScriptCopyFailed'),
                    // The surface's own ink, not the error red: the line
                    // sits on a tinted card as well as a plain one.
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// One numbered instruction: a circled number in the modifiable verdict's
/// amber — the artboards' colour for everything a waiter is asked to
/// change — and the selectable instruction text beside it.
class _NumberedLine extends StatelessWidget {
  const new({
    required this.number,
    required this.text,
    required this.prominent,
  });

  /// The 1-based line number shown in the leading circle.
  final int number;

  /// The instruction text for this line.
  final String text;

  /// See [WaiterScriptWidget.prominent].
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amber = VerdictColors.of(context).forVerdict(DishVerdict.modifiable);
    final diameter = prominent ? 30.0 : 24.0;
    final textStyle = prominent
        ? theme.textTheme.bodyLarge?.copyWith(
            fontSize: 21,
            fontWeight: FontWeight.w500,
            height: 1.38,
          )
        : theme.textTheme.bodyMedium?.copyWith(fontSize: 13, height: 1.55);
    // The script is in the menu's language (architecture.md §12), so the
    // whole numbered line — number first — follows that language's
    // direction, not the UI's.
    return Directionality(
      textDirection: contentDirection(text, Directionality.of(context)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: diameter,
            height: diameter,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: amber.pill,
              shape: BoxShape.circle,
            ),
            child: Text(
              number.toString(),
              style: theme.textTheme.labelLarge?.copyWith(
                fontSize: prominent ? 15 : 12,
                color: amber.on,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          SizedBox(width: prominent ? 14 : 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: prominent ? 0 : 2),
              child: SelectableText(text, style: textStyle),
            ),
          ),
        ],
      ),
    );
  }
}
