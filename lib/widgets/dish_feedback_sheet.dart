// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/state/place_memory_controller.dart';
import 'package:ketoclub/theme/app_typography.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:provider/provider.dart';

/// The key of the sheet's "It worked" choice.
const Key dishFeedbackWorkedKey = ValueKey<String>('dishFeedbackWorked');

/// The key of the sheet's "It did not" choice.
const Key dishFeedbackDidNotWorkKey = ValueKey<String>('dishFeedbackDidNot');

/// The key of the sheet's "What you said to the waiter" field.
const Key dishFeedbackWaiterFieldKey = ValueKey<String>('dishFeedbackLine');

/// The key of the sheet's note field.
const Key dishFeedbackNoteFieldKey = ValueKey<String>('dishFeedbackNote');

/// The key of the sheet's "Save as my usual order here" switch.
const Key dishFeedbackUsualKey = ValueKey<String>('dishFeedbackUsual');

/// The key of the sheet's "Share with other diners" switch (issue #656).
const Key dishFeedbackShareKey = ValueKey<String>('dishFeedbackShare');

/// "How was the dish?" (issue #655, the `DishFeedback` mockup): after
/// eating, the person says whether a dish worked, what they said to the
/// waiter, a note for themselves, and whether it is their usual order
/// here.
///
/// The answer stays on the device: this sheet only collects it and hands
/// it to [onSave]. With [onShare], a dish that worked can also be shared
/// with other diners as a count (issue #656): the mockup's "Share with
/// other diners" switch, which starts at [initialShare] (on, until the
/// person saves with it off: the owner's decision of 2026-12-16, D54) and
/// whose choice on Save goes to [onShareChoice] to be remembered. Only
/// that it worked is shared; the waiter line and the note never are. The
/// mock-up's "The verdict on this dish is wrong" link is the flag on the dish
/// card instead (#543).
class DishFeedbackSheet extends StatefulWidget {
  /// Creates a sheet for [dishName], seeded with what was said before.
  const new({
    required this.dishName,
    required this.onSave,
    this.initialWorked,
    this.initialWaiterLine,
    this.initialNote,
    this.initialUsual = false,
    this.onClear,
    this.onShare,
    this.initialShare = true,
    this.onShareChoice,
    super.key,
  });

  /// The dish, as printed on the menu.
  final String dishName;

  /// Whether the dish worked, as said before; null when nothing was.
  final bool? initialWorked;

  /// The line said to the waiter before, or the dish's waiter script, to
  /// start from; null for an empty field.
  final String? initialWaiterLine;

  /// The note written before; null for an empty field.
  final String? initialNote;

  /// Whether the dish is the usual order here already.
  final bool initialUsual;

  /// Called with the answer when the person taps Save; the sheet closes.
  final ValueChanged<DishFeedback> onSave;

  /// Called when the person forgets an earlier answer; null hides the
  /// action, as when nothing was said yet. The sheet closes.
  final VoidCallback? onClear;

  /// Called on Save, after [onSave], when the dish worked and the person
  /// turned on "Share with other diners" (issue #656); null hides the
  /// switch, as in a build with no backend or for a menu not on the map.
  final VoidCallback? onShare;

  /// Where the share switch starts (D54); on by default.
  final bool initialShare;

  /// Called on Save with the share switch's position, when the switch is
  /// shown and the dish worked, so the next sheet starts there (D54).
  final ValueChanged<bool>? onShareChoice;

  @override
  State<DishFeedbackSheet> createState() => _DishFeedbackSheetState();
}

class _DishFeedbackSheetState extends State<DishFeedbackSheet> {
  late bool? _worked = widget.initialWorked;
  late bool _usual = widget.initialUsual;
  late bool _share = widget.initialShare;
  late final TextEditingController _line = TextEditingController(
    text: widget.initialWaiterLine ?? '',
  );
  late final TextEditingController _note = TextEditingController(
    text: widget.initialNote ?? '',
  );

  @override
  void dispose() {
    _line.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    final worked = _worked;
    if (worked == null) return;
    widget.onSave((
      worked: worked,
      waiterLine: _line.text.trim(),
      note: _note.text.trim(),
      asUsual: worked && _usual,
    ));
    if (worked && widget.onShare != null) widget.onShareChoice?.call(_share);
    if (worked && _share) widget.onShare?.call();
    Navigator.of(context).pop();
  }

  void _clear() {
    widget.onClear?.call();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final verdicts = VerdictColors.of(context);
    final ambient = Directionality.of(context);
    final worked = _worked;
    final canShare = widget.onShare != null;
    final sharing = canShare && worked == true && _share;
    final synced = context.watch<HistorySyncController?>()?.isOn ?? false;
    // The question reads in the app's own direction, whatever the dish's
    // (#934).
    final title = l10n.myPlacesFeedbackTitle(
      isolateContent(widget.dishName, ambient),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.only(
          start: 20,
          end: 20,
          top: 8,
          bottom: 20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: AppTypography.displayStyle(
                  size: 28,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 6),
            // What leaves the device follows the share switch.
            Text(switch ((sharing: sharing, synced: synced)) {
              (sharing: true, synced: true) =>
                l10n.dishConfirmPrivacySharedSynced,
              (sharing: true, synced: false) => l10n.dishConfirmPrivacyShared,
              (sharing: false, synced: true) =>
                l10n.myPlacesFeedbackPrivacySynced,
              (sharing: false, synced: false) => l10n.myPlacesFeedbackPrivacy,
            }, style: theme.textTheme.bodySmall),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _OutcomeChoice(
                    key: dishFeedbackWorkedKey,
                    label: l10n.myPlacesFeedbackWorked,
                    icon: Icons.check,
                    selected: worked ?? false,
                    tone: verdicts.green,
                    onTap: () => setState(() => _worked = true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _OutcomeChoice(
                    key: dishFeedbackDidNotWorkKey,
                    label: l10n.myPlacesFeedbackDidNotWork,
                    icon: Icons.close,
                    selected: worked == false,
                    tone: verdicts.red,
                    onTap: () => setState(() => _worked = false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              key: dishFeedbackWaiterFieldKey,
              controller: _line,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: l10n.myPlacesFeedbackWaiterLabel,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: dishFeedbackNoteFieldKey,
              controller: _note,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n.myPlacesFeedbackNoteLabel,
                hintText: l10n.myPlacesFeedbackNoteHint,
              ),
            ),
            const SizedBox(height: 6),
            // Only a dish that worked can be the usual order.
            SwitchListTile(
              key: dishFeedbackUsualKey,
              contentPadding: EdgeInsets.zero,
              value: worked == true && _usual,
              onChanged: worked == true
                  ? (value) => setState(() => _usual = value)
                  : null,
              title: Text(l10n.myPlacesFeedbackUsual),
              subtitle: Text(l10n.myPlacesFeedbackUsualHint),
            ),
            // Only a dish that worked is shared, and only when turned on
            // for it here (issue #656).
            if (canShare)
              SwitchListTile(
                key: dishFeedbackShareKey,
                contentPadding: EdgeInsets.zero,
                value: sharing,
                onChanged: worked == true
                    ? (value) => setState(() => _share = value)
                    : null,
                title: Text(l10n.dishConfirmShare),
                subtitle: Text(l10n.dishConfirmShareHint),
              ),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: worked == null ? null : _save,
              child: Text(l10n.myPlacesFeedbackSave),
            ),
            if (widget.onClear != null) ...[
              const SizedBox(height: 4),
              TextButton(
                onPressed: _clear,
                child: Text(l10n.myPlacesFeedbackClear),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One of the sheet's two large choices, "It worked" or "It did not":
/// an icon over a label, drawn in [tone] while [selected].
class _OutcomeChoice extends StatelessWidget {
  const new({
    required this.label,
    required this.icon,
    required this.selected,
    required this.tone,
    required this.onTap,
    super.key,
  });

  /// The choice's words.
  final String label;

  /// The mark above [label].
  final IconData icon;

  /// Whether this is the chosen answer.
  final bool selected;

  /// The verdict colours it takes while [selected].
  final VerdictTone tone;

  /// Chooses this answer.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(16);
    final foreground = selected ? tone.ink : theme.colorScheme.onSurface;
    return ControlSemantics(
      label: label,
      selected: selected,
      onTap: onTap,
      child: FocusRing(
        borderRadius: radius,
        child: Material(
          color: selected ? tone.tint : theme.cardColor,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: selected ? tone.rail : theme.dividerColor,
              width: selected ? 2 : 1,
            ),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 88),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 26, color: foreground),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
