// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';
import 'package:ketoclub/widgets/focus_ring.dart';

/// Settings' "My preferences" card (D64): the chosen dietary preferences
/// as chips, what they are for, and "Change". The whole card is the one
/// button, as in the mockup; the chips are not controls of their own.
class DietPreferencesCard extends StatelessWidget {
  /// Creates the card naming [profiles].
  const new({required this.profiles, required this.onChange, super.key});

  /// The chosen preferences, in the order they are shown.
  final Set<DietProfile> profiles;

  /// Opens the picker.
  final VoidCallback onChange;

  static final BorderRadius _corners = BorderRadius.circular(15);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // One node: the title, every chip, the note and "Change", in order.
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: FocusRing(
          borderRadius: _corners,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onChange,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.settingsDietTitle,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontSize: 14.5,
                              height: 21 / 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final profile in profiles)
                                _ProfileChip(dietProfileName(l10n, profile)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            l10n.settingsDietNote,
                            style: theme.textTheme.bodySmall?.copyWith(
                              height: 17 / 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      l10n.settingsDietChange,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: colors.onSurfaceVariant,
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

/// One chosen preference: the mockup's dark pill, at least 30px high and
/// taller when large text wraps.
class _ProfileChip extends StatelessWidget {
  const new(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 30),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Text(
        name,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.scaffoldBackgroundColor,
          height: 18 / 12.5,
        ),
      ),
    );
  }
}
