import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/app_typography.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/diet_profile_copy.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:provider/provider.dart';

/// The dietary preferences page's route path (D64); it exists only in a
/// build that offers them.
const String dietPreferencesRoutePath = '/preferences';

/// The preferences page's main button: "Show me where to eat" on the first
/// run, "Save" from Settings.
const Key dietPreferencesDoneKey = Key('dietPreferencesDone');

/// The first run's "Skip for now" button.
const Key dietPreferencesSkipKey = Key('dietPreferencesSkip');

/// The safety notice shown for gluten-free and its siblings.
const Key dietSafetyNoticeKey = Key('dietSafetyNotice');

/// The row of [profile] in the picker.
Key dietProfileRowKey(DietProfile profile) =>
    ValueKey<String>('dietProfile-${profile.wire}');

/// "How do you eat?" (D64): one row with a checkbox for every
/// [DietProfile], and one button that saves the choice.
///
/// Any combination is allowed; a dish then has to fit all of them, which
/// the line under the list says. Nothing is saved before the button is
/// pressed, and it is off with nothing picked, since the choice is never
/// empty. Ticking one of [dietSafetyProfiles] shows the fixed safety
/// wording right under that row, scrolled into view; the "not medical
/// advice" line is always there, in the bar with the button, so nobody goes
/// on without either (#934).
class DietPreferencesScreen extends StatefulWidget {
  /// Creates the page. With [onFirstChoiceMade] it is the first-run
  /// question: nothing is ticked, there is no way back, "Skip for now" is
  /// offered, and the callback runs once either answer is saved. Without
  /// it the page shows the current choice and closes once saved.
  const new({this.onFirstChoiceMade, super.key});

  /// Runs once the first-run question is answered or skipped; null when
  /// the page was opened from Settings.
  final VoidCallback? onFirstChoiceMade;

  @override
  State<DietPreferencesScreen> createState() => _DietPreferencesScreenState();
}

class _DietPreferencesScreenState extends State<DietPreferencesScreen> {
  /// What is ticked, or null until the person ticks or clears something:
  /// the page then follows the stored choice, which a deep link may still
  /// be reading.
  Set<DietProfile>? _ticked;

  /// Whether an answer is being saved, so a second tap does nothing.
  bool _saving = false;

  bool get _firstRun => widget.onFirstChoiceMade != null;

  /// The row the safety notice was first shown under.
  DietProfile? _noticeAt;

  /// The notice as laid out, to scroll to.
  final GlobalKey _noticeContext = GlobalKey();

  void _toggle(Set<DietProfile> picked, DietProfile profile) {
    final ticking = !picked.contains(profile);
    final shownAt = _noticeRow(picked);
    final appears =
        shownAt == null && ticking && dietSafetyProfiles.contains(profile);
    setState(() {
      _noticeAt = appears ? profile : shownAt;
      _ticked = <DietProfile>{...picked, profile};
      if (!ticking) _ticked!.remove(profile);
    });
    if (appears) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_showNotice()),
      );
    }
  }

  /// The row the safety notice stands under (#934): the one it appeared
  /// under, for as long as that one is ticked, so another tick moves nothing
  /// on the page; else the first that needs it, and null when none does.
  DietProfile? _noticeRow(Set<DietProfile> picked) {
    final needing = dietSafetyProfiles.where(picked.contains);
    return needing.contains(_noticeAt) ? _noticeAt : needing.firstOrNull;
  }

  /// Scrolls just enough to show the whole notice above the bar, for a row
  /// ticked at the bottom of the screen; its start, where it is taller than
  /// the room there is.
  Future<void> _showNotice() async {
    for (final policy in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      final notice = _noticeContext.currentContext;
      if (notice == null || !notice.mounted) return;
      await Scrollable.ensureVisible(
        notice,
        duration: const Duration(milliseconds: 200),
        alignmentPolicy: policy,
      );
    }
  }

  /// Saves through [save], then leaves the page.
  Future<void> _finish(
    Future<void> Function(DietPreferencesController controller) save,
  ) async {
    if (_saving) return;
    setState(() => _saving = true);
    await save(context.read<DietPreferencesController>());
    if (!mounted) return;
    final answered = widget.onFirstChoiceMade;
    if (answered != null) {
      answered();
    } else {
      await Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final chosen = context.watch<DietPreferencesController>().profiles;
    final picked = _ticked ?? (_firstRun ? const <DietProfile>{} : chosen);
    return Scaffold(
      appBar: _firstRun ? null : ContentAppBar(appBar: AppBar()),
      // The bar, not the body, keeps clear of the bottom safe area.
      body: SafeArea(
        bottom: false,
        child: ContentWidth(
          // Built whole, not lazily, so Tab and a screen reader reach the
          // bar from the last row.
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, _firstRun ? 20 : 4, 20, 24),
            child: _choices(context, picked),
          ),
        ),
      ),
      bottomNavigationBar: _answerBar(context, picked),
    );
  }

  /// The heading, the thirteen rows and what follows from the choice.
  Widget _choices(BuildContext context, Set<DietProfile> picked) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final safety = dietSafetyText(l10n, picked);
    final noticeRow = _noticeRow(picked);
    // The mockup's two heading sizes: the Hebrew face is the larger one.
    final hebrew = Localizations.localeOf(context).languageCode == 'he';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          headingLevel: 1,
          child: Text(
            l10n.dietPreferencesTitle,
            style: AppTypography.displayStyle(
              size: hebrew ? 32 : 36,
              color: theme.colorScheme.onSurface,
            ).copyWith(height: hebrew ? 42 / 32 : 42 / 36),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.dietPreferencesSubtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 13.5,
            height: 20 / 13.5,
          ),
        ),
        const SizedBox(height: 16),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final profile in DietProfile.values) ...[
                if (profile != DietProfile.values.first)
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: NeutralSurfaces.of(context).line2,
                  ),
                _ProfileRow(
                  key: dietProfileRowKey(profile),
                  profile: profile,
                  picked: picked.contains(profile),
                  onToggle: _saving ? null : () => _toggle(picked, profile),
                ),
                if (safety != null && profile == noticeRow)
                  Padding(
                    key: _noticeContext,
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    child: Semantics(
                      key: dietSafetyNoticeKey,
                      container: true,
                      liveRegion: true,
                      child: AppNotice.warning(
                        message: safety,
                        icon: Icons.info_outline,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// The count, the "not medical advice" line and the buttons, held at the
  /// foot of the window over the list (#781): under it, no phone showed a way
  /// on.
  Widget _answerBar(BuildContext context, Set<DietProfile> picked) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: contentMaxWidth - 40),
              child: _answers(context, picked),
            ),
          ),
        ),
      ),
    );
  }

  Widget _answers(BuildContext context, Set<DietProfile> picked) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Read out as it changes: a tick changes it far from the row.
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            l10n.dietPreferencesPicked(picked.length),
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 13,
              height: 19 / 13,
              fontWeight: FontWeight.w700,
              color: VerdictColors.of(context).green.ink,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          l10n.dietPreferencesNotMedical,
          style: theme.textTheme.bodySmall?.copyWith(height: 18 / 12.5),
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: dietPreferencesDoneKey,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            textStyle: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          onPressed: picked.isEmpty || _saving
              ? null
              : () => unawaited(_finish((c) => c.save(picked))),
          child: Text(
            _firstRun ? l10n.dietPreferencesShow : l10n.dietPreferencesSave,
            textAlign: TextAlign.center,
          ),
        ),
        if (_firstRun) ...[
          const SizedBox(height: 4),
          TextButton(
            key: dietPreferencesSkipKey,
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: theme.colorScheme.onSurfaceVariant,
            ),
            onPressed: _saving
                ? null
                : () => unawaited(_finish((c) => c.skipFirstChoice())),
            child: Text(l10n.dietPreferencesSkip, textAlign: TextAlign.center),
          ),
        ],
      ],
    );
  }
}

/// One preference: its name, its line and a 24px checkbox at the end, the
/// whole row one control.
class _ProfileRow extends StatelessWidget {
  const new({
    required this.profile,
    required this.picked,
    required this.onToggle,
    super.key,
  });

  final DietProfile profile;
  final bool picked;

  /// Ticks or clears the row; null while the answer is being saved.
  final VoidCallback? onToggle;

  /// Material's checkbox is 18px in a 40px box; the mockup's is 24px, 14px
  /// from the card's edge.
  static const double _checkboxScale = 24 / Checkbox.width;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final toggle = onToggle;
    // The ring follows the card's own corners on the first and last rows.
    const corner = Radius.circular(15);
    return FocusRing(
      borderRadius: BorderRadius.vertical(
        top: profile == DietProfile.values.first ? corner : Radius.zero,
        bottom: profile == DietProfile.values.last ? corner : Radius.zero,
      ),
      child: CheckboxListTile(
        value: picked,
        onChanged: toggle == null ? null : (_) => toggle(),
        controlAffinity: ListTileControlAffinity.trailing,
        checkboxScaleFactor: _checkboxScale,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        contentPadding: const EdgeInsetsDirectional.only(start: 14, end: 6),
        minTileHeight: 56,
        minVerticalPadding: 8,
        side: BorderSide(color: theme.colorScheme.onSurfaceVariant),
        title: Text(
          dietProfileName(l10n, profile),
          style: theme.textTheme.titleSmall?.copyWith(
            fontSize: 14.5,
            height: 21 / 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          dietProfileHint(l10n, profile),
          style: theme.textTheme.bodySmall?.copyWith(height: 17 / 12.5),
        ),
      ),
    );
  }
}
