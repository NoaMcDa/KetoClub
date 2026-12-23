// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/theme/app_typography.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/diet_menu_copy.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';

/// The [DietFitBadge]'s colours for [percent]: the map pin's own pairs,
/// each tone's `on` on its `rail`. Not its `pill`, which for red is a tint
/// that `on` cannot be read on (#778).
({Color background, Color foreground}) dietFitBadgeColors(
  int percent,
  VerdictColors verdicts,
) {
  final tone = switch (percent) {
    >= dietFitGreenFloor => verdicts.green,
    >= dietFitAmberFloor => verdicts.amber,
    _ => verdicts.red,
  };
  return (background: tone.rail, foreground: tone.on);
}

/// "60% FIT YOU", beside a menu's name: how many of its judged dishes suit
/// the chosen preferences as they are (D64). It takes the keto score's
/// place, since that score is about keto alone.
class DietFitBadge extends StatelessWidget {
  /// Creates the badge; a null [percent] draws nothing.
  const new({required this.percent, super.key});

  /// `MenuController.fitPercent`.
  final int? percent;

  @override
  Widget build(BuildContext context) {
    final percent = this.percent;
    if (percent == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final (:background, :foreground) = dietFitBadgeColors(
      percent,
      VerdictColors.of(context),
    );
    return Semantics(
      container: true,
      label: l10n.dietFitSemanticLabel(percent),
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(
          minWidth: 56,
          minHeight: 56,
          maxWidth: 110,
          maxHeight: 84,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
        ),
        // Bounded and scaled down, as the keto score is: a large text size
        // shrinks the pair rather than overflowing the header.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.dietFitPercent(percent),
                style: TextStyle(
                  color: foreground,
                  fontSize: 19,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                l10n.dietFitLabel.toUpperCase(),
                style: TextStyle(
                  color: foreground,
                  fontSize: 9.5,
                  letterSpacing: 0.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "60% FIT YOU" on one line, for a row of the Recent tab: the
/// [DietFitBadge] where the keto score's inline badge stands.
class DietFitInline extends StatelessWidget {
  /// Creates the line for [percent].
  const new({required this.percent, super.key});

  /// The share of the menu's dishes that suit the chosen preferences.
  final int percent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final verdicts = VerdictColors.of(context);
    final tone = switch (percent) {
      >= dietFitGreenFloor => verdicts.green,
      >= dietFitAmberFloor => verdicts.amber,
      _ => verdicts.red,
    };
    return Text.rich(
      TextSpan(
        text: l10n.dietFitPercent(percent),
        style: AppTypography.displayStyle(size: 17, color: tone.ink),
        children: [
          TextSpan(
            text: ' ${l10n.dietFitLabel.toUpperCase()}',
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(fontSize: 11, letterSpacing: 0.6),
          ),
        ],
      ),
      semanticsLabel: l10n.dietFitSemanticLabel(percent),
    );
  }
}

/// The preferences a menu is judged by, under its name, with the way to
/// change them (D64).
class DietChosenRow extends StatelessWidget {
  /// Creates the row for [profiles]; [onEdit] opens the preferences.
  const new({required this.profiles, required this.onEdit, super.key});

  /// The chosen preferences.
  final Set<DietProfile> profiles;

  /// Called by "Edit".
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final names = <String>[
      for (final profile in profiles) dietProfileName(l10n, profile),
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          container: true,
          label: l10n.dietChosenSemanticLabel(names.join(', ')),
          excludeSemantics: true,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final name in names) _ChosenChip(name)],
          ),
        ),
        TextButton.icon(
          onPressed: onEdit,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          icon: const Icon(Icons.edit_outlined, size: 16),
          label: Text(
            l10n.dietEditAction,
            semanticsLabel: l10n.dietEditSemanticLabel,
          ),
        ),
      ],
    );
  }
}

class _ChosenChip extends StatelessWidget {
  const new(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.onSurface,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text(
          name,
          style: TextStyle(
            color: colors.surface,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Why a dish has the verdict it has, in chips ("Dairy: parmesan"), and any
/// remark that goes with it (D64). Draws nothing when there is neither.
class DietReasons extends StatelessWidget {
  /// Creates the reasons of [report], in the colours of [tone].
  const new({required this.report, required this.tone, super.key});

  /// The dish's report.
  final DietDishReport report;

  /// The tone of the dish's verdict.
  final VerdictTone tone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (report.reasons.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final reason in report.reasons)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: tone.tint,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      dietReasonText(l10n, reason),
                      style: TextStyle(
                        color: tone.ink,
                        fontSize: 12,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (report.breadIsTheDish) ...[
          const SizedBox(height: 6),
          Text(
            l10n.dietBreadIsTheDish,
            style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          ),
        ],
        for (final note in report.notes) ...[
          const SizedBox(height: 6),
          Text(
            dietNoteText(l10n, note, dairy: report.dairyWords),
            style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          ),
        ],
      ],
    );
  }
}

/// The lines for the waiter on a dish that needs a change or a question
/// (D64), open on the card, with the way to the full-screen card.
class DietWaiterBox extends StatelessWidget {
  /// Creates the box of [script]; [askFirst] says that it only asks.
  const new({
    required this.dishName,
    required this.script,
    required this.askFirst,
    required this.onShowCard,
    super.key,
  });

  /// Names the action for a screen reader.
  final String dishName;

  /// `AnalysedDish.modification`, in the menu's language.
  final String script;

  /// Whether every line is a question.
  final bool askFirst;

  /// Opens the full-screen waiter card.
  final VoidCallback onShowCard;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tone = VerdictColors.of(context).forVerdict(DishVerdict.modifiable);
    final ambient = Directionality.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tone.tint,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: tone.rail),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (askFirst ? l10n.dietAskWaiter : l10n.dietSayToWaiter)
                  .toUpperCase(),
              style: TextStyle(
                color: tone.ink,
                fontSize: 10.5,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w800,
              ),
            ),
            for (final line in waiterScriptLines(script)) ...[
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: Text(
                  line,
                  textDirection: contentDirection(line, ambient),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: onShowCard,
              style: TextButton.styleFrom(
                foregroundColor: tone.ink,
                padding: EdgeInsets.zero,
              ),
              icon: const Icon(Icons.smartphone, size: 16),
              label: Text(
                l10n.dietShowWaiterCard,
                semanticsLabel: l10n.dishCardFullScreenSemanticLabel(dishName),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
