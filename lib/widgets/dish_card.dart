// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/price_format.dart';
import 'package:ketoclub/widgets/content_direction.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:ketoclub/widgets/diet_menu_widgets.dart';
import 'package:ketoclub/widgets/focus_ring.dart';
import 'package:ketoclub/widgets/status_badge.dart';
import 'package:ketoclub/widgets/waiter_script_widget.dart';

/// One menu row: the dish, its price, and its verdict once analysed
/// (architecture.md §6.6), styled per verdict from the artboard's
/// `verdictStyles` table (`.design/Main.dc.html` around line 178) — a
/// coloured left rail and a tinted card.
///
/// A [DishVerdict.modifiable] row shows one tappable amber summary that
/// expands into its waiter script; the button to open the full-screen
/// waiter card lives inside that expanded panel, beside Copy, not as a
/// standing second action (issue #239). A [DishVerdict.nonKeto] row shows
/// neither. A yellow or red row shows its reason line in the app's
/// language, whichever engine judged it ([_reasonOf], issue #618); a row
/// whose [DishRow.analysis] is null shows no verdict claim and no script,
/// because none has been made yet.
class DishCard extends StatefulWidget {
  /// Creates a card for [row], formatting its price for [localeTag] and
  /// calling [onShowScript] with [row] when the user asks to open the
  /// full-screen waiter card.
  const new({
    required this.row,
    required this.localeTag,
    required this.onShowScript,
    this.note,
    this.onEditNote,
    this.showPrice = true,
    this.unclassified = false,
    this.provisional = false,
    this.worked,
    this.isUsual = false,
    this.onFeedback,
    this.onReport,
    this.reported = false,
    this.confirmations = 0,
    this.diet,
    super.key,
  });

  /// What to show beside a verdict by the person's preferences (D64): its
  /// own badge, the reasons in chips and the waiter's lines open. Null for
  /// keto's own verdicts, whose card stays as it was.
  final DietDishReport? diet;

  /// The dish, its category, and its verdict if any.
  final DishRow row;

  /// The locale used to format the dish price.
  final String localeTag;

  /// Called with [row] when the user asks to open the full waiter card
  /// for a [DishVerdict.modifiable] dish.
  final ValueChanged<DishRow> onShowScript;

  /// The user's personal note for this dish (issue #52), or null when
  /// none has been written. Shown for every verdict, not only
  /// [DishVerdict.modifiable] — a note is the user's own annotation, not
  /// part of the classifier's verdict. Local only: see `NotesStore`'s own
  /// doc comment for the privacy boundary it never crosses.
  final String? note;

  /// Called with [row] when the user taps to add or edit [note]. Null
  /// hides the note affordance entirely, so every existing call site that
  /// predates this field renders exactly as it did before.
  final ValueChanged<DishRow>? onEditNote;

  /// Whether the dish's price is drawn. False for a pasted menu, whose
  /// prices were stripped before classification and are not real (issue
  /// #83, architecture.md D18); true everywhere else.
  final bool showPrice;

  /// Whether this is a dish the classifier could not place (issue #244):
  /// a null-analysis row then carries the neutral [UnclassifiedBadge]
  /// instead of no badge at all. False everywhere else, where a null
  /// analysis means the menu has not been analysed yet.
  final bool unclassified;

  /// Whether the verdict is not final yet (issue #578, architecture.md
  /// D38): the dish came after the server's limit, the first answer gave
  /// it the rules' verdict, and Keton is still judging it in the
  /// background. The verdict is shown with a [ProvisionalBadge] beside it
  /// until Keton's replaces it. Ignored while [row] has no verdict.
  final bool provisional;

  /// Whether the dish worked for the person here (issue #655): true,
  /// false, or null when they have not said. Kept on the device only, by
  /// `PlaceMemoryController`.
  final bool? worked;

  /// Whether the dish is the person's usual order here (issue #655).
  final bool isUsual;

  /// Called with [row] to open "How was the dish?" (issue #655). Null
  /// hides the action, as every call site before it did. Offered on a
  /// green or yellow dish, and on any dish the person already marked.
  final ValueChanged<DishRow>? onFeedback;

  /// Called with [row] to report that the dish was marked wrong (issue
  /// #543). Null hides the flag, as in a build with no backend. Offered on
  /// every dish with a verdict, a red one included, and on one that was not
  /// read ([unclassified]); a menu nobody judged has no mark to report.
  final ValueChanged<DishRow>? onReport;

  /// Whether the person already reported the dish from this menu: the flag
  /// is then filled and does nothing.
  final bool reported;

  /// How many diners shared that the dish worked for them (issue #656), as
  /// Komeet's backend counts them. 0, the default, draws nothing, as every
  /// call site before it did.
  final int confirmations;

  @override
  State<DishCard> createState() => _DishCardState();
}

class _DishCardState extends State<DishCard> {
  /// Whether the inline waiter-script disclosure is open.
  ///
  /// Local UI state, not part of [DishRow]: it says nothing about the
  /// dish itself, only about this card, the same way `menu_screen.dart`
  /// keeps its own red-group disclosure outside `MenuController`.
  bool _scriptExpanded = false;

  /// The keyboard focus of the note control, whichever of its two shapes
  /// is on the card (issue #643): the small "add a note" icon while there
  /// is no note, the note's own row once there is one. Saving a first
  /// note swaps one for the other while the note sheet closes, and a
  /// focus that lived in the icon alone went with it, so the next Tab
  /// started again from the top of the page. One node, handed to
  /// whichever is drawn, keeps the focus on "this dish's note".
  final FocusNode _noteFocus = FocusNode(debugLabel: 'DishCard note');

  @override
  void dispose() {
    _noteFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final row = widget.row;
    final dish = row.dish;
    final analysis = row.analysis;
    final diet = analysis == null ? null : widget.diet;
    final verdict = analysis?.verdict;
    final tone = verdict == null
        ? null
        : VerdictColors.of(context).forVerdict(verdict);
    final isModifiable = verdict == DishVerdict.modifiable;
    // AnalysedDish's own doc comment guarantees `modification` is set
    // exactly when `verdict` is modifiable, and `tryFrom` enforces that on
    // every value that came from the cache or the server — but the
    // plain const constructor does not enforce it, so this fallback keeps
    // this card's own promise (a modifiable dish always carries script
    // text) even from a value that reached it some other way.
    final scriptText = isModifiable
        ? (_nonBlank(analysis?.modification) ?? l10n.dishCardScriptFallback)
        : null;
    final neutralSurfaces = NeutralSurfaces.of(context);
    final ambient = Directionality.of(context);

    final cardEdge = _cardEdge(theme, neutralSurfaces, verdict, tone);
    final hasNote =
        widget.onEditNote != null &&
        widget.note != null &&
        widget.note!.isNotEmpty;
    final showAddNote = widget.onEditNote != null && !hasNote;
    final onFeedback = widget.onFeedback;
    final worked = widget.worked;
    // A small action in the header while nothing is said; once it is, the
    // outcome row below replaces it, as the note row replaces its icon.
    final showFeedbackAction =
        onFeedback != null &&
        worked == null &&
        (verdict == DishVerdict.orderAsIs || verdict == DishVerdict.modifiable);
    final onReport = widget.onReport;
    final reportButton = onReport == null
        ? null
        : _ReportButton(
            dishName: dish.name,
            onPressed: widget.reported ? null : () => onReport(row),
          );
    final reason = analysis == null
        ? null
        : _reasonOf(analysis, Localizations.localeOf(context).languageCode);
    // The name/description/reason/price block. Sizes and the 6px rhythm
    // are the artboard's dish row (`.design/Main.dc.html`): a 15px bold
    // name, a 12.5px `--ink2` description at 1.45 line height, and a
    // 13.5px bold price. The name and description are menu content, laid
    // out in the menu's own direction rather than the UI's
    // (contentDirection).
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Text(
            dish.name,
            textDirection: contentDirection(dish.name, ambient),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
        ),
        if (dish.description.isNotEmpty) ...[
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: Text(
              dish.description,
              textDirection: contentDirection(dish.description, ambient),
              style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
            ),
          ),
        ],
        // Copied off a photograph by a model (D107): beside the verdict and
        // on a dish that was not read alike.
        if (dish.unsure || dish.copied) ...[
          const SizedBox(height: 6),
          Row(
            key: const ValueKey('dishCardUnsure'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.help_outline,
                size: 16,
                color: theme.textTheme.bodySmall?.color,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  dish.unsure ? l10n.dishCardUnsure : l10n.dishCardCopied,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                ),
              ),
            ],
          ),
        ],
        // The reason, in the app's language and direction (#601); one
        // cached before #601 is menu content, in the dish's (#548).
        if (reason != null) ...[
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: Text(
              reason.text,
              key: const ValueKey('dishCardReason'),
              textDirection: reason.inAppLanguage
                  ? ambient
                  : contentDirection(reason.text, ambient),
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
        // No price (a pasted or scanned menu, issue #529): no row, and
        // no gap where it would be.
        if (widget.showPrice) ...[
          const SizedBox(height: 7),
          Text(
            formatPrice(dish.price, localeTag: widget.localeTag),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
    // The badge header over [details], full width: the artboard's photo
    // tile is gone, since Komeet shows no platform's photographs
    // (architecture.md D39). The note and script-disclosure rows follow.
    //
    // The "add a note" icon sits at the corner of the header, opposite the
    // badge, only while there is no note (issue #240); once a note exists
    // the full-width note row below replaces it. With no badge (an English
    // menu, D40, or one not analysed yet) there is no header: the icon sits
    // beside the dish instead, so no empty band is left above the name
    // (issue #610).
    final Widget textColumn;
    if (analysis != null) {
      textColumn = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A Wrap, not a Row: at a large text scale the badge and the
          // 36px icon can outgrow one line together.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (widget.provisional)
                  // One child of the outer Wrap, so the note icon stays at
                  // the far end; wraps itself at a large text scale.
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StatusBadge(verdict: analysis.verdict),
                      const ProvisionalBadge(),
                    ],
                  )
                else if (diet != null)
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      StatusBadge.byPreferences(
                        verdict: analysis.verdict,
                        askFirst: diet.askFirst,
                      ),
                      if (diet.highProtein) const HighProteinBadge(),
                    ],
                  )
                else
                  StatusBadge(verdict: analysis.verdict),
                if (showAddNote || showFeedbackAction || reportButton != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showFeedbackAction)
                        _FeedbackButton(
                          dishName: dish.name,
                          onPressed: () => onFeedback(row),
                        ),
                      if (showAddNote)
                        _AddNoteButton(
                          dishName: dish.name,
                          focusNode: _noteFocus,
                          onPressed: () => widget.onEditNote!(row),
                        ),
                      ?reportButton,
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          details,
        ],
      );
    } else if (widget.unclassified) {
      textColumn = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [const UnclassifiedBadge(), ?reportButton],
            ),
          ),
          const SizedBox(height: 6),
          details,
        ],
      );
    } else if (showAddNote) {
      textColumn = Row(
        key: const ValueKey('dishCardUnjudgedRow'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: details),
          const SizedBox(width: 4),
          _AddNoteButton(
            dishName: dish.name,
            focusNode: _noteFocus,
            onPressed: () => widget.onEditNote!(row),
          ),
        ],
      );
    } else {
      textColumn = details;
    }
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          textColumn,
          if (diet != null && tone != null) ...[
            DietReasons(report: diet, tone: tone),
            if (scriptText != null) ...[
              const SizedBox(height: 10),
              DietWaiterBox(
                dishName: dish.name,
                script: scriptText,
                askFirst: diet.askFirst,
                onShowCard: () => widget.onShowScript(row),
              ),
            ],
          ],
          if (widget.confirmations > 0) ...[
            const SizedBox(height: 8),
            _ConfirmationsRow(count: widget.confirmations),
          ],
          if (onFeedback != null && worked != null) ...[
            const SizedBox(height: 8),
            _OutcomeRow(
              dishName: dish.name,
              worked: worked,
              isUsual: widget.isUsual,
              onTap: () => onFeedback(row),
            ),
          ],
          if (hasNote) ...[
            const SizedBox(height: 8),
            _NoteRow(
              dishName: dish.name,
              note: widget.note!,
              focusNode: _noteFocus,
              onTap: () => widget.onEditNote!(row),
            ),
          ],
          if (isModifiable && tone != null && diet == null) ...[
            const SizedBox(height: 8),
            _ScriptDisclosure(
              dishName: dish.name,
              expanded: _scriptExpanded,
              tone: tone,
              onTap: () => setState(() => _scriptExpanded = !_scriptExpanded),
            ),
            if (_scriptExpanded) ...[
              const SizedBox(height: 8),
              WaiterScriptWidget(
                script: scriptText!,
                trailingAction: _FullScreenAction(
                  dishName: dish.name,
                  onPressed: () => widget.onShowScript(row),
                ),
              ),
              // Only the flags the script does not already ask about
              // (issue #584), so no sentence shows twice.
              if (analysis!.hiddenCarbsBeyondScript case final flags
                  when flags.isNotEmpty) ...[
                const SizedBox(height: 8),
                _HiddenCarbsRow(hiddenCarbs: flags, tone: tone),
              ],
            ],
          ],
        ],
      ),
    );

    // A single [BorderDirectional] cannot mix per-side colours with a
    // [BorderRadius] (Flutter asserts a uniform border colour whenever a
    // radius is set), so the coloured rail is painted separately, as a
    // leading strip inside the same rounded clip, rather than as a wider
    // border side. `Row` places that strip on the leading edge under both
    // text directions with no directional API of its own to get wrong;
    // [IntrinsicHeight] gives that `Row` a bounded height to stretch the
    // strip into, since this card sits in a `ListView` whose items
    // otherwise offer only unbounded (infinite) height.
    return ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _cardBackground(theme, neutralSurfaces, verdict, tone),
          border: Border.all(color: cardEdge),
        ),
        child: tone == null
            ? content
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ColoredBox(
                      key: const ValueKey('dishCardRail'),
                      color: tone.rail,
                      child: const SizedBox(width: 5),
                    ),
                    Expanded(child: content),
                  ],
                ),
              ),
      ),
    );
  }
}

/// How many diners shared that the dish worked for them (issue #656): a
/// small people mark and the count, in the app's language.
class _ConfirmationsRow extends StatelessWidget {
  const new({required this.count});

  /// The diners, above 0.
  final int count;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      key: const ValueKey('dishCardConfirmations'),
      children: [
        ExcludeSemantics(
          child: Icon(Icons.groups_outlined, size: 16, color: color),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            l10n.dishConfirmedCount(count),
            style: theme.textTheme.bodySmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// The reason line of [analysis] for an app whose interface is in
/// [languageCode] (issues #548, #600, #601, #618): its trimmed reason in
/// that language ([AnalysedDish.whyIn]) for a yellow or red dish, else
/// null. Drawn under the description for both engines: Keton's names the
/// dish's word ("Comes with mashed potato"), the rule engine's is its
/// template sentence, and both are written in every interface language
/// (D41), so a rules-mode yellow says why it needs a question too (#618).
/// `inAppLanguage` is false only for a reason with no entry for that
/// language (one cached before #601), which is in the dish's language.
///
/// An unsure dish is drawn as a plain yellow (the owner's decision of
/// 2026-12-01), so it reads a plain yellow's reason, Keton's
/// [_plainYellowWhyCode] sentence in the app's language, rather than its
/// `why`, which would mark it unsure: every yellow then says why it needs
/// a question.
({String text, bool inAppLanguage})? _reasonOf(
  AnalysedDish analysis,
  String languageCode,
) {
  if (analysis.verdict == DishVerdict.orderAsIs) return null;
  if (analysis.unsure == true) {
    final plain = reasonsByLanguage(
      en: ketonWhyEn[_plainYellowWhyCode]!,
      he: ketonWhyHe[_plainYellowWhyCode]!,
    )[languageCode];
    return plain == null
        ? (text: ketonWhyEn[_plainYellowWhyCode]!, inAppLanguage: false)
        : (text: plain, inAppLanguage: true);
  }
  final why = analysis.whyIn(languageCode).trim();
  if (why.isEmpty) return null;
  return (
    text: why,
    inAppLanguage: analysis.whyByLanguage?.containsKey(languageCode) ?? false,
  );
}

/// The rule code whose sentence an unsure dish's reason line reads ("One
/// detail to check with the kitchen"): the server's default for a yellow
/// with no code of its own (`DEFAULT_WHY_CODE` in
/// `backend/app/model/compose.py`), which matches an unsure dish's script,
/// the fallback kitchen question.
const String _plainYellowWhyCode = 'Y6';

/// Returns [value] when it is neither null nor empty, else null.
String? _nonBlank(String? value) =>
    (value == null || value.isEmpty) ? null : value;

/// The card background for [verdict], per the artboard's `verdictStyles`
/// table: green uses its own tint, amber the plain surface, red a second,
/// quieter surface. [tone] is required exactly when [verdict] is not null.
///
/// `VerdictTone` has no field for amber's and red's card backgrounds, which
/// are neutral tokens shared by every verdict rather than per-verdict
/// ones — amber's is the theme's own card colour ([ThemeData.cardColor]),
/// already exposed; red's is [NeutralSurfaces.surface2], the artboard's
/// `--surface2`. Neither is a colour literal in this file.
Color _cardBackground(
  ThemeData theme,
  NeutralSurfaces neutralSurfaces,
  DishVerdict? verdict,
  VerdictTone? tone,
) => switch (verdict) {
  null => theme.cardColor,
  DishVerdict.orderAsIs => tone!.tint,
  DishVerdict.modifiable => theme.cardColor,
  DishVerdict.nonKeto => neutralSurfaces.surface2,
};

/// The card edge colour for [verdict], the border-colour counterpart of
/// [_cardBackground] — see its doc comment for where each neutral token
/// comes from. Red's is [NeutralSurfaces.line2], the artboard's `--line2`.
Color _cardEdge(
  ThemeData theme,
  NeutralSurfaces neutralSurfaces,
  DishVerdict? verdict,
  VerdictTone? tone,
) => switch (verdict) {
  null => theme.dividerColor,
  DishVerdict.orderAsIs => tone!.tint,
  DishVerdict.modifiable => theme.dividerColor,
  DishVerdict.nonKeto => neutralSurfaces.line2,
};

/// The tappable amber summary row that expands into the waiter script.
///
/// A [Semantics] wrapper marks it as a button and carries Flutter's own
/// `expanded` flag, so a screen reader announces the disclosure state
/// without a second, hand-written phrase for it. Its label names the dish
/// (issue #625): every yellow card has this row, and "Ask your waiter"
/// forty times over tells a screen reader user nothing about which.
class _ScriptDisclosure extends StatelessWidget {
  const new({
    required this.dishName,
    required this.expanded,
    required this.tone,
    required this.onTap,
  });

  /// The dish's name, spoken as part of the semantic label.
  final String dishName;

  /// Whether the script panel below this row is currently shown.
  final bool expanded;

  /// This dish's verdict tone; always amber, since this row only ever
  /// appears for a [DishVerdict.modifiable] dish.
  final VerdictTone tone;

  /// Called when the row is tapped, to toggle [expanded].
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final label = expanded ? l10n.dishCardHideScript : l10n.dishCardAskWaiter;
    return ControlSemantics(
      // Always a node of its own (R5 T12): in a list, with no note row
      // beside it, it was folded into the card's node, so a screen reader
      // read the whole card as this one button.
      container: true,
      expanded: expanded,
      label: expanded
          ? l10n.dishCardHideScriptSemanticLabel(dishName)
          : l10n.dishCardAskWaiterSemanticLabel(dishName),
      // The InkWell's own tap action is hidden with its semantics, so the
      // action is declared here too; without it a screen reader could
      // focus the row but never activate it.
      onTap: onTap,
      child: FocusRing(
        borderRadius: BorderRadius.circular(11),
        color: tone.rail,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(11),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tone.tint,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: tone.rail),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.restaurant_menu, size: 16, color: tone.ink),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tone.ink,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: Icon(Icons.expand_more, size: 15, color: tone.ink),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The "Full screen" action shown beside Copy inside the expanded waiter
/// script (issue #239): opens the full-screen waiter card for the dish.
///
/// Announced with the dish name, so a screen reader user hears which
/// dish's card it opens rather than a bare "Full screen".
class _FullScreenAction extends StatelessWidget {
  const new({required this.dishName, required this.onPressed});

  /// The dish's name, spoken as part of the semantic label.
  final String dishName;

  /// Called when the action is activated.
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ControlSemantics(
      label: l10n.dishCardFullScreenSemanticLabel(dishName),
      // Its own node: folded into the dish card's, it made the whole card
      // one button and left no "Full screen" to find.
      container: true,
      onTap: onPressed,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.fullscreen),
        label: Text(l10n.dishCardFullScreen),
      ),
    );
  }
}

/// One or more hidden-carb flags shown inside [_ScriptDisclosure] when a
/// dish was demoted to yellow by the parser (issue #213).
///
/// Each flag shows a small warning icon, the [HiddenCarb.source] (the
/// suspected ingredient), and the [HiddenCarb.waiterQuestion] in the
/// menu's own language. The label ("Possible hidden carbs") comes from
/// ARB; the question text is rendered as-is, in the menu's own language
/// per architecture.md §12, with a [Directionality] wrapper.
class _HiddenCarbsRow extends StatelessWidget {
  /// Creates a row for one or more [hiddenCarbs] on a [DishVerdict.modifiable]
  /// dish, styled with [tone].
  const new({required this.hiddenCarbs, required this.tone});

  /// The non-empty list of hidden-carb flags the script does not already
  /// ask about ([AnalysedDish.hiddenCarbsBeyondScript]).
  final List<HiddenCarb> hiddenCarbs;

  /// The amber tone of the enclosing [DishCard].
  final VerdictTone tone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final ambient = Directionality.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            l10n.hiddenCarbsSectionLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: tone.ink,
              letterSpacing: 0.4,
            ),
          ),
        ),
        ...hiddenCarbs.map(
          (flag) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, size: 14, color: tone.ink),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        flag.source,
                        textDirection: contentDirection(flag.source, ambient),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: tone.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        flag.waiterQuestion,
                        textDirection: contentDirection(
                          flag.waiterQuestion,
                          ambient,
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tone.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The "add a note" affordance (issue #240): one small icon button, shown
/// only while a dish has no note, so forty dishes do not each carry a muted
/// text row. Its tooltip is visual and short; its icon carries the
/// semantics label, which names the dish (issue #625) so a screen reader
/// tells one card's button from the next.
class _AddNoteButton extends StatelessWidget {
  const new({
    required this.dishName,
    required this.focusNode,
    required this.onPressed,
  });

  /// The dish's name, spoken as part of the semantic label.
  final String dishName;

  /// The card's focus node for its note control.
  final FocusNode focusNode;

  /// Called when the icon is tapped, to open the note editor.
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // The tooltip is visual only; the icon's own label is the one semantics
    // announcement, so the two never read twice.
    return Tooltip(
      message: l10n.dishCardAddNote,
      excludeFromSemantics: true,
      child: IconButton(
        focusNode: focusNode,
        onPressed: onPressed,
        icon: Icon(
          Icons.note_add_outlined,
          semanticLabel: l10n.dishCardAddNoteSemanticLabel(dishName),
        ),
        iconSize: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      ),
    );
  }
}

/// The personal-note row (issue #52): a small tappable icon-and-text row
/// showing the note itself. Rendered only once a note exists (issue #240);
/// before that, [_AddNoteButton] is the affordance. Neutral for every
/// verdict — a note is the user's own annotation, not a verdict colour — so
/// it reads from the theme's own on-surface-variant colour rather than a
/// [VerdictTone]. Announced with the dish's name and the note (issue #625).
class _NoteRow extends StatelessWidget {
  const new({
    required this.dishName,
    required this.note,
    required this.focusNode,
    required this.onTap,
  });

  /// The dish's name, spoken as part of the semantic label.
  final String dishName;

  /// The (non-empty) note to show.
  final String note;

  /// The card's focus node for its note control.
  final FocusNode focusNode;

  /// Called when the row is tapped, to open the note editor.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return ControlSemantics(
      // A node of its own, as the script disclosure is (R5 T12).
      container: true,
      label: l10n.dishCardEditNoteOfDishSemanticLabel(dishName, note),
      // The InkWell's tap is excluded with its children, so the node
      // carries it (issue #285).
      onTap: onTap,
      child: InkWell(
        focusNode: focusNode,
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(Icons.sticky_note_2_outlined, size: 15, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "How did it go?" action in a dish card's header (issue #655): a
/// small thumbs mark, offered while the person has not said how the dish
/// went. Announced with the dish's name.
class _FeedbackButton extends StatelessWidget {
  const new({required this.dishName, required this.onPressed});

  /// The dish's name, spoken as part of the semantic label.
  final String dishName;

  /// Opens the feedback sheet.
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Tooltip(
      message: l10n.myPlacesFeedbackAction,
      excludeFromSemantics: true,
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(
          Icons.thumbs_up_down_outlined,
          semanticLabel: l10n.myPlacesFeedbackSemanticLabel(dishName),
        ),
        iconSize: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      ),
    );
  }
}

/// The flag that reports a dish marked wrong (issue #543), announced with
/// the dish's name. Filled, and doing nothing, once it was reported.
class _ReportButton extends StatelessWidget {
  const new({required this.dishName, required this.onPressed});

  /// The dish's name, spoken as part of the semantic label.
  final String dishName;

  /// Opens the report sheet; null once the dish was reported.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final reported = onPressed == null;
    return Tooltip(
      message: reported ? l10n.dishReportDone : l10n.dishReportAction,
      excludeFromSemantics: true,
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(
          reported ? Icons.flag : Icons.outlined_flag,
          semanticLabel: reported
              ? l10n.dishReportDoneSemanticLabel(dishName)
              : l10n.dishReportActionSemanticLabel(dishName),
        ),
        iconSize: 18,
        color: scheme.onSurfaceVariant,
        disabledColor: scheme.primary,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      ),
    );
  }
}

/// What the person said about a dish (issue #655): "Worked for you",
/// "Your usual order here" or "Did not work for you", in the verdict
/// colours. Tapping it opens the sheet again to change the answer.
class _OutcomeRow extends StatelessWidget {
  const new({
    required this.dishName,
    required this.worked,
    required this.isUsual,
    required this.onTap,
  });

  /// The dish's name, spoken as part of the semantic label.
  final String dishName;

  /// Whether the dish worked.
  final bool worked;

  /// Whether it is the usual order here.
  final bool isUsual;

  /// Opens the feedback sheet.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final verdicts = VerdictColors.of(context);
    final color = worked ? verdicts.green.ink : verdicts.red.ink;
    final status = !worked
        ? l10n.myPlacesDishDidNotWork
        : isUsual
        ? l10n.myPlacesDishUsual
        : l10n.myPlacesDishWorked;
    return ControlSemantics(
      container: true,
      label: l10n.myPlacesOutcomeSemanticLabel(status, dishName),
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(
                worked ? Icons.check_circle_outline : Icons.cancel_outlined,
                size: 15,
                color: color,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  status,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
