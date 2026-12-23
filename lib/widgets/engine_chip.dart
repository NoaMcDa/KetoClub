// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';

/// Which engine produced a menu analysis: KetoClub's own trained
/// classifier, Keton (issue #528), or the rules fallback (architecture.md
/// §6.2, §6.6).
///
/// The Keton variant reads the stamp's name and version ("Keton 0.4",
/// [ModelEngine.displayName] and [ModelEngine.version]), with its own
/// semantic label and no tooltip.
///
/// The rules variant reads just "Rules": the reason Keton did not answer
/// lives beside this chip in the rules-reason banner, so restating it
/// here used to read as the same thing twice on one screen (issue #169).
/// The [Tooltip] still explains that the result was not checked by Keton,
/// and a screen reader hears that as one announcement, so the difference
/// between the two engines is not lost from accessibility either.
///
/// Each label is built from sibling [Text] widgets rather than one
/// interpolated string, so a caller can still find the bare "Rules" or
/// "Keton" text by itself (as the flow tests and `menu_screen.dart` do)
/// while the chip reads as one phrase visually. A [Semantics] wrapper
/// gives a screen reader the full phrase as a single announcement.
///
/// Neither engine is a keto verdict, so this reads its colours from
/// [ColorScheme] rather than `VerdictColors` (architecture.md §6.6): Keton
/// uses the tertiary colour and the rules fallback a neutral outline
/// colour, so the chip stays legible in both themes without its own
/// hard-coded palette.
class EngineChip extends StatelessWidget {
  /// Creates a chip for [engine].
  const new({required this.engine, super.key});

  /// Which engine produced the analysis being shown.
  final AnalysisEngine engine;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    return switch (engine) {
      // Verdicts by the person's preferences (D64): the header's chips say
      // which, and the extractor's id would tell nobody anything.
      FactsEngine() => const SizedBox.shrink(),
      RulesEngine() => Semantics(
        // The semantic label deliberately no longer names the reason
        // (issue #169). The rules banner beside this chip already
        // announces the reason as a full sentence; a screen reader
        // hearing both would hear the same reason twice.
        label: l10n.rulesNotVerifiedHint,
        excludeSemantics: true,
        child: Tooltip(
          message: l10n.rulesNotVerifiedHint,
          child: _chip(
            icon: Icons.rule,
            color: colorScheme.onSurfaceVariant,
            labelParts: [l10n.engineChipRules],
          ),
        ),
      ),
      // KetoClub's own classifier (issue #528): the name and version come
      // from the stamp, never from Dart or ARB, so a new bundle reads
      // right without a release. No tooltip: it is not a fallback, so
      // there is nothing "not checked" to explain.
      // The name and version are one Latin run, "Keton 0.4", read left to
      // right in Hebrew too (issue #582): laid out in the ambient direction,
      // a right-to-left row put the version first ("0.4 Keton").
      final ModelEngine model => Semantics(
        label: l10n.engineChipModelSemanticLabel(
          model.displayName,
          model.version,
        ),
        excludeSemantics: true,
        child: _chip(
          icon: Icons.memory,
          color: colorScheme.tertiary,
          labelParts: [model.displayName, ' ${model.version}'],
          labelDirection: TextDirection.ltr,
        ),
      ),
    };
  }

  /// The chip: [icon] at the start, then [labelParts] side by side, laid
  /// out in [labelDirection] when given and in the ambient direction
  /// otherwise. The icon always keeps the ambient start.
  Widget _chip({
    required IconData icon,
    required Color color,
    required List<String> labelParts,
    TextDirection? labelDirection,
  }) {
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final part in labelParts)
          Text(
            part,
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        // Scales down when a narrow phone or a large text size leaves less
        // room than the label needs, rather than overflowing (#462).
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              if (labelDirection == null)
                label
              else
                Directionality(textDirection: labelDirection, child: label),
            ],
          ),
        ),
      ),
    );
  }
}
