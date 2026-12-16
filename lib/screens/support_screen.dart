import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/services/support/tip_store.dart';
import 'package:ketoclub/state/support_controller.dart';
import 'package:ketoclub/utils/price_format.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/control_semantics.dart';
import 'package:provider/provider.dart';

/// The route path of the Support KetoClub page (issue #676), opened from
/// Settings → About and from the one-time card on a menu.
const String supportRoutePath = '/support';

/// The key of [size]'s tip button, for tests.
Key supportTipKey(TipSize size) => ValueKey<String>('supportTip.${size.name}');

/// The thanks shown once a tip has gone through, for tests.
const Key supportThanksKey = Key('supportThanks');

/// The web build's button to the owner's tip page, for tests.
const Key supportWebButtonKey = Key('supportWebButton');

/// The Support KetoClub page (issue #676, architecture.md D51): the owner's
/// story and the three tip sizes, ₪5, ₪10 and ₪20.
///
/// On a phone each tip is a consumable in-app purchase, priced by the
/// store once it answers and by the owner's own amounts until then; the
/// web build has one button to the owner's Buy Me a Coffee page instead.
/// A tip that goes through replaces the buttons with thanks. A tip unlocks
/// nothing, and the page says so.
///
/// Reads its [SupportController] from `provider` and asks the store for
/// its prices once, after the first frame, as `SettingsScreen` loads.
class SupportScreen extends StatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<SupportController>().load());
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<SupportController>();
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: ContentAppBar(appBar: AppBar(title: Text(l10n.supportTitle))),
      body: ContentWidth(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Heading(l10n.supportStoryHeading),
              Text(
                l10n.supportStory,
                style: textTheme.bodyLarge?.copyWith(height: 1.5),
              ),
              const SizedBox(height: 16),
              Text(
                l10n.supportUnlocksNothing,
                style: textTheme.bodySmall?.copyWith(height: 1.45),
              ),
              const SizedBox(height: 24),
              if (controller.thanked)
                const _Thanks()
              else
                ...switch (controller.channel) {
                  StoreTipChannel() => _storeTips(context, l10n, controller),
                  TipPageChannel() => _tipPage(context, l10n, controller),
                },
            ],
          ),
        ),
      ),
    );
  }

  /// The three tip buttons and what the last tip came to.
  List<Widget> _storeTips(
    BuildContext context,
    AppLocalizations l10n,
    SupportController controller,
  ) {
    final notice = _outcomeNotice(l10n, controller.outcome);
    return [
      _Heading(l10n.supportTipsHeading),
      Row(
        children: [
          for (final size in TipSize.values) ...[
            if (size != TipSize.values.first) const SizedBox(width: 10),
            Expanded(
              child: _TipButton(
                size: size,
                price:
                    controller.storePrice(size) ?? _ownerPrice(context, size),
                busy: controller.buying == size,
                onPressed: controller.buying == null
                    ? () => unawaited(controller.tip(size))
                    : null,
              ),
            ),
          ],
        ],
      ),
      if (notice != null) ...[const SizedBox(height: 16), notice],
    ];
  }

  /// The owner's amount for [size] in shekels, in the UI's own format.
  static String _ownerPrice(BuildContext context, TipSize size) => formatPrice(
    size.shekels.toDouble(),
    localeTag: Localizations.localeOf(context).toLanguageTag(),
  );

  /// What the page says about [outcome], or null when there is nothing to
  /// say: no tip yet, or one the person cancelled themselves.
  static Widget? _outcomeNotice(AppLocalizations l10n, TipResult? outcome) {
    final message = switch (outcome) {
      null || TipCancelled() || TipPurchased() => null,
      TipPending() => l10n.supportPending,
      TipUnavailable() => l10n.supportUnavailable,
      TipFailed(:final reason) => tipFailureCopy(reason, l10n),
    };
    if (message == null) return null;
    return Semantics(
      liveRegion: true,
      child: outcome is TipPending
          ? AppNotice.info(message: message, icon: Icons.hourglass_top)
          : AppNotice.warning(message: message),
    );
  }

  /// The web build's one button, to the owner's tip page.
  List<Widget> _tipPage(
    BuildContext context,
    AppLocalizations l10n,
    SupportController controller,
  ) => [
    FilledButton.icon(
      key: supportWebButtonKey,
      icon: const Icon(Icons.local_cafe_outlined),
      label: Text(l10n.supportWebButton),
      onPressed: () => unawaited(_openTipPage(context, l10n, controller)),
    ),
    const SizedBox(height: 8),
    Text(l10n.supportWebHint, style: Theme.of(context).textTheme.bodySmall),
  ];

  /// Opens the tip page; says so when the platform could not.
  Future<void> _openTipPage(
    BuildContext context,
    AppLocalizations l10n,
    SupportController controller,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final opened = await controller.openTipPage();
    if (opened || !mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.settingsAboutLinkFailed)),
    );
  }
}

/// The page's copy for [reason]: each reason its own (CLAUDE.md, "every
/// failure reason is distinct").
String tipFailureCopy(TipFailureReason reason, AppLocalizations l10n) =>
    switch (reason) {
      TipFailureReason.productMissing => l10n.supportFailedProductMissing,
      TipFailureReason.notStarted => l10n.supportFailedNotStarted,
      TipFailureReason.storeError => l10n.supportFailedStoreError,
    };

/// The name of [size] on its button.
String tipSizeName(TipSize size, AppLocalizations l10n) => switch (size) {
  TipSize.small => l10n.supportTipSmall,
  TipSize.medium => l10n.supportTipMedium,
  TipSize.large => l10n.supportTipLarge,
};

/// One tip button: the size's name over its price, read as one label.
class _TipButton extends StatelessWidget {
  const new({
    required this.size,
    required this.price,
    required this.busy,
    required this.onPressed,
  });

  final TipSize size;
  final String price;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final name = tipSizeName(size, l10n);
    return ControlSemantics(
      enabled: onPressed != null,
      label: busy ? l10n.supportTipBusy : l10n.supportTipLabel(name, price),
      onTap: onPressed,
      child: FilledButton.tonal(
        key: supportTipKey(size),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        ),
        onPressed: onPressed,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.local_cafe_outlined),
            const SizedBox(height: 4),
            Text(name, textAlign: TextAlign.center),
            const SizedBox(height: 2),
            if (busy)
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Text(
                price,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
          ],
        ),
      ),
    );
  }
}

/// The thanks a tip that went through is answered with.
class _Thanks extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      key: supportThanksKey,
      container: true,
      liveRegion: true,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(
                Icons.favorite,
                color: Theme.of(context).colorScheme.primary,
                size: 32,
              ),
              const SizedBox(height: 8),
              Text(l10n.supportThanksTitle, style: textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(l10n.supportThanksBody, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

/// A section heading on the page, announced as one.
class _Heading extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        header: true,
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}
