// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/verdict_colors.dart';

/// One dish verdict, shown as an icon **and** a colour together
/// (architecture.md §6.6), styled as the artboard's `.pill` — uppercase,
/// letter-spaced, 10px, 800-weight, rounded corners rather than a fully
/// round badge (`.design/Main.dc.html` around line 178, the
/// `verdictStyles` table).
///
/// Colour alone would be unreadable to a colour-blind user, so every
/// verdict pairs a distinct [Icon] with a localised label; neither is
/// ever shown without the other. The pair is wrapped in one [Semantics]
/// node so a screen reader announces a single clean label instead of the
/// icon and text as two disjoint nodes.
class StatusBadge extends StatelessWidget {
  /// Creates a badge for [verdict].
  const new({required this.verdict, super.key})
    : byPreferences = false,
      askFirst = false;

  /// Creates a badge for a [verdict] by the person's preferences (D64),
  /// which says whether the dish suits them; with [askFirst] an amber one
  /// says that only a question stands in the way.
  const new byPreferences({
    required this.verdict,
    this.askFirst = false,
    super.key,
  }) : byPreferences = true;

  /// The verdict this badge represents.
  final DishVerdict verdict;

  /// Whether the verdict is by the person's preferences, not keto's own.
  final bool byPreferences;

  /// Whether the dish only has to be asked about.
  final bool askFirst;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tone = VerdictColors.of(context).forVerdict(verdict);
    final spec = byPreferences
        ? _dietSpecFor(verdict, l10n, askFirst: askFirst)
        : _specFor(verdict, l10n);
    // The artboard's pill foreground is the loud "-on" colour for green and
    // amber, whose pill background is the saturated base colour, but the
    // "-ink" colour for red, whose pill background is itself a tint — see
    // VerdictTone's class doc comment for why the two verdicts differ.
    final foreground = verdict == DishVerdict.nonKeto ? tone.ink : tone.on;
    return Semantics(
      label: l10n.pillSemanticLabel(spec.label),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tone.pill,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(7, 4, 9, 4),
          // Scaled down rather than left to overflow: this pill is meant
          // to read on one line, but at a large text scale the longest
          // label ("Order as-is") can outgrow the narrow width
          // DishCard has left for it once the photo tile and its own
          // padding are accounted for (architecture.md §8.3's large-text
          // pass) — a shrunk pill reads better than a RenderFlex
          // overflow.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(spec.icon, size: 12, color: foreground),
                const SizedBox(width: 5),
                _PillLabel(spec.label, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The icon and label for one [DishVerdict]; colour comes from
/// [VerdictColors], read in [StatusBadge.build] rather than stored here, so
/// this spec never needs its own light/dark values.
class _BadgeSpec {
  const new({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

/// The [_BadgeSpec] for [verdict], with its label read from [l10n].
///
/// An exhaustive switch with no `default`: adding a [DishVerdict] value
/// without updating this function is a compile error (architecture.md §10).
_BadgeSpec _specFor(DishVerdict verdict, AppLocalizations l10n) =>
    switch (verdict) {
      DishVerdict.orderAsIs => _BadgeSpec(
        icon: Icons.check_circle,
        label: l10n.verdictOrderAsIs,
      ),
      DishVerdict.modifiable => _BadgeSpec(
        icon: Icons.edit_note,
        label: l10n.verdictModifiable,
      ),
      DishVerdict.nonKeto => _BadgeSpec(
        icon: Icons.cancel,
        label: l10n.verdictNonKeto,
      ),
    };

/// The [_BadgeSpec] for a verdict by the person's preferences.
_BadgeSpec _dietSpecFor(
  DishVerdict verdict,
  AppLocalizations l10n, {
  required bool askFirst,
}) => switch (verdict) {
  DishVerdict.orderAsIs => _BadgeSpec(
    icon: Icons.check_circle,
    label: l10n.dietVerdictSuitable,
  ),
  DishVerdict.modifiable when askFirst => _BadgeSpec(
    icon: Icons.question_mark,
    label: l10n.dietVerdictAskFirst,
  ),
  DishVerdict.modifiable => _BadgeSpec(
    icon: Icons.swap_horiz,
    label: l10n.dietVerdictWithChange,
  ),
  DishVerdict.nonKeto => _BadgeSpec(
    icon: Icons.cancel,
    label: l10n.dietVerdictNotSuitable,
  ),
};

/// The neutral "High protein" pill beside the verdict of a dish that is,
/// for a person who asked for that among other things (D64).
class HighProteinBadge extends StatelessWidget {
  /// Creates the badge.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final label = AppLocalizations.of(context)!.dietHighProtein;
    return _NeutralPill(
      icon: Icons.fitness_center,
      label: label,
      semanticLabel: label,
    );
  }
}

/// The neutral "Not classified" pill for a dish the classifier saw but
/// could not place (issue #244). Same shape and type as [StatusBadge], but
/// in the neutral surface colours: it makes no verdict claim, and carries
/// a help icon next to its label so it is never colour alone.
class UnclassifiedBadge extends StatelessWidget {
  /// Creates the badge.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return _NeutralPill(
      icon: Icons.help_outline,
      label: l10n.unclassifiedBadge,
      semanticLabel: l10n.pillSemanticLabel(l10n.unclassifiedBadge),
    );
  }
}

/// The neutral "Still checking" pill beside a verdict that is not final
/// yet (issue #578, architecture.md D38): a dish past the server's limit,
/// given the rules' verdict in the first answer while Keton judges it in
/// the background. Same shape as [UnclassifiedBadge], with an hourglass,
/// so it is never colour alone; a screen reader hears that the verdict
/// may still change.
class ProvisionalBadge extends StatelessWidget {
  /// Creates the badge.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return _NeutralPill(
      icon: Icons.hourglass_top,
      label: l10n.provisionalBadge,
      semanticLabel: l10n.provisionalBadgeSemanticLabel,
    );
  }
}

/// A pill in the neutral surface colours: [icon] and the upper-cased
/// [label], read by a screen reader as [semanticLabel] alone.
class _NeutralPill extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.semanticLabel,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: NeutralSurfaces.of(context).surface2,
          border: Border.all(color: NeutralSurfaces.of(context).line2),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(7, 4, 9, 4),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 12, color: foreground),
                const SizedBox(width: 5),
                _PillLabel(label, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A pill's upper-cased [text], always one line.
///
/// Aligned left in both directions: it is as wide as its words, so the
/// alignment is never seen, but a right-to-left "start" has Flutter lay an
/// unbounded text out a second time at exactly that width, and in a browser
/// the rounding then broke "לא מתאים" into two lines (#800).
class _PillLabel extends StatelessWidget {
  const new(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    textAlign: TextAlign.left,
    style: TextStyle(
      color: color,
      fontWeight: FontWeight.w800,
      fontSize: 10,
      letterSpacing: 0.7,
    ),
  );
}
