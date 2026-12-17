// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/utils/text_normaliser.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/focus_ring.dart';

/// The horizontal row of category chips above the dish list (issue #51):
/// one chip per name in `MenuController.visibleCategories`, in menu order.
///
/// Purely a row of buttons — it does not scroll anything itself. Only the
/// screen holds the `GlobalKey`s per category header and the
/// `ScrollController` a jump needs, so a tap is reported outward through
/// [onSelected] and the scrolling is entirely the caller's job.
///
/// Renders nothing for an empty [categories] — no menu loaded yet, or
/// every dish filtered or searched away — so a caller can pass
/// `MenuController.visibleCategories` straight through with no guard of
/// its own.
class CategoryChips extends StatelessWidget {
  /// Creates a chip row for [categories], reporting a tap through
  /// [onSelected].
  const new({
    required this.categories,
    required this.onSelected,
    this.wrap = false,
    super.key,
  });

  /// The categories to show a chip for, in the order they should appear.
  final List<String> categories;

  /// Called with the tapped chip's category name.
  final ValueChanged<String> onSelected;

  /// Whether the chips wrap onto further lines instead of scrolling
  /// sideways: the two-pane menu's side pane (issue #225), where every
  /// chip should be in reach of a mouse, which cannot drag a row.
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final ambient = Directionality.of(context);
    // A scrollable Row rather than a horizontal ListView: a menu has a
    // handful of categories, so building every chip up front costs
    // nothing, and it keeps the loaded menu's one ListView the only one
    // on the screen — a widget test can still find it by type alone.
    final chips = [
      for (final category in categories)
        ControlSemantics(
          label: l10n.categoryChipSemanticLabel(category),
          // The chip's own tap action is hidden with its semantics, so the
          // node carries it (issue #285): otherwise a screen reader
          // announces a button that a double-tap cannot press.
          onTap: () => onSelected(category),
          child: FocusRing(
            borderRadius: BorderRadius.circular(8),
            child: ActionChip(
              label: _label(category, ambient),
              onPressed: () => onSelected(category),
            ),
          ),
        ),
    ];
    if (wrap) return Wrap(spacing: 8, runSpacing: 8, children: chips);
    return SizedBox(
      height: 36,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < chips.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              chips[i],
            ],
          ],
        ),
      ),
    );
  }

  // A chip sizes itself to its label, so the label is stripped of the
  // bidi controls Wolt prefixes (#484) and laid out in its own direction.
  static Widget _label(String category, TextDirection ambient) {
    final text = TextNormaliser.stripBidiControls(category);
    return Text(text, textDirection: contentDirection(text, ambient));
  }
}
