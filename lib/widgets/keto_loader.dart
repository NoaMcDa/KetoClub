import 'dart:async';
import 'dart:math' as math;

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/widgets/comet_landing.dart';

/// How long each line of kitchen talk stays before the next one (#451).
const Duration kitchenTalkPeriod = Duration(milliseconds: 2400);

/// A wait that sits beside content, as one row on a card (#451): a small
/// [CometLanding], the [status] in bold and, when [talk] is on, a line of
/// [KitchenTalk] under it. The menu's fetch and its analysis use it.
///
/// A screen reader hears [status] once, as a live region, and nothing
/// else: the landing and the kitchen talk are decoration.
///
/// A strip that stays where it is once the wait is over (issue #578) is
/// given an [icon], drawn in place of the landing, and says how the wait
/// ended. [reserve] lists the other texts it may say, before or after: its
/// status keeps room for the tallest of them, so changing from one to
/// another never changes the strip's height, and nothing under it moves.
class KetoLoaderStrip extends StatelessWidget {
  /// A strip saying [status].
  const new({
    required this.status,
    this.talk = true,
    this.icon,
    this.reserve = const <String>[],
    super.key,
  });

  /// What is being waited for, in a few words: "Asking the AI…".
  final String status;

  /// Whether a line of kitchen talk runs under [status].
  final bool talk;

  /// Null while waiting: the comet keeps landing. Otherwise the wait is over,
  /// and this icon stands still where the comet was.
  final IconData? icon;

  /// The other texts this strip may show as its [status] (issue #578); the
  /// status keeps room for the tallest of them at the strip's width.
  final List<String> reserve;

  /// The side of the strip's landing.
  static const double landingSize = 44;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icon = this.icon;
    final statusStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w700,
    );
    final statusText = Text(status, style: statusStyle);
    return Semantics(
      container: true,
      liveRegion: true,
      label: status,
      child: ExcludeSemantics(
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                if (icon == null)
                  const CometLanding(size: landingSize)
                else
                  SizedBox.square(
                    dimension: landingSize,
                    child: Icon(
                      icon,
                      size: 28,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (reserve.isEmpty)
                        statusText
                      else
                        _ReservedHeight(
                          texts: <String>[status, ...reserve],
                          style: statusStyle,
                          child: statusText,
                        ),
                      if (talk) ...[
                        const SizedBox(height: 3),
                        const KitchenTalk(),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [child], a status [Text] drawn in [style], given at least the height
/// the tallest of [texts] takes in that style at the width it is offered
/// (issue #578), and centred in it. Measured as [Text] lays itself out:
/// the ambient [DefaultTextStyle], bold text, the text scale, the
/// direction and the locale.
class _ReservedHeight extends StatelessWidget {
  const new({required this.texts, required this.style, required this.child});

  final List<String> texts;
  final TextStyle? style;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final defaults = DefaultTextStyle.of(context);
    var effective = defaults.style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      effective = effective.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final heightBehavior =
        defaults.textHeightBehavior ??
        DefaultTextHeightBehavior.maybeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        var tallest = 0.0;
        for (final text in texts) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: effective),
            textDirection: direction,
            textScaler: scaler,
            locale: locale,
            textHeightBehavior: heightBehavior,
          )..layout(maxWidth: constraints.maxWidth);
          tallest = math.max(tallest, painter.height);
          painter.dispose();
        }
        return ConstrainedBox(
          constraints: BoxConstraints(minHeight: tallest),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: child,
          ),
        );
      },
    );
  }
}

/// A line of kitchen talk under a loader's status (#451): "Checking the
/// sauces…", "Swapping fries for salad…", one after another every
/// [kitchenTalkPeriod], each fading in.
///
/// Decoration: it adds nothing to the semantics tree, so a screen reader
/// is never interrupted by it. With reduced motion it shows the first line
/// and never changes.
class KitchenTalk extends StatefulWidget {
  /// A line of kitchen talk, aligned by [textAlign].
  const new({this.textAlign = TextAlign.start, super.key});

  /// How the line is aligned.
  final TextAlign textAlign;

  /// Every line, in the order shown, in the UI language.
  static List<String> linesOf(AppLocalizations l10n) => [
    l10n.loadingTalkCarbs,
    l10n.loadingTalkSauces,
    l10n.loadingTalkFries,
    l10n.loadingTalkSugar,
    l10n.loadingTalkBun,
  ];

  @override
  State<KitchenTalk> createState() => _KitchenTalkState();
}

class _KitchenTalkState extends State<KitchenTalk> {
  Timer? _timer;
  int _line = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loaderMotionReduced(context)) {
      _timer?.cancel();
      _timer = null;
      _line = 0;
    } else {
      _timer ??= Timer.periodic(
        kitchenTalkPeriod,
        (_) => setState(() => _line++),
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = KitchenTalk.linesOf(AppLocalizations.of(context)!);
    final line = lines[_line % lines.length];
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return ExcludeSemantics(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: Text(
          line,
          key: ValueKey<int>(_line % lines.length),
          textAlign: widget.textAlign,
          style: style,
        ),
      ),
    );
  }
}
