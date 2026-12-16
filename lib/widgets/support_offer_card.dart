// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/widgets/app_notice.dart';

/// The one-time card's key, for tests.
const Key supportOfferCardKey = Key('supportOfferCard');

/// The small card that offers Support KetoClub once, after the first dish
/// that worked (issue #676, architecture.md D51): who makes the app, a
/// button to the Support page and a way to close it for good.
///
/// Only the tip, never Premium: the two never share a prompt (owner's
/// decision, 2026-12-13).
class SupportOfferCard extends StatelessWidget {
  /// Creates the card. [onSupport] opens the Support page; [onDismiss]
  /// closes the card.
  const new({required this.onSupport, required this.onDismiss, super.key});

  /// Opens the Support page.
  final VoidCallback onSupport;

  /// Closes the card.
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      key: supportOfferCardKey,
      container: true,
      liveRegion: true,
      child: AppNotice.decision(
        icon: Icons.local_cafe_outlined,
        title: l10n.supportOfferTitle,
        message: l10n.supportOfferBody,
        primary: AppNoticeAction(
          label: l10n.supportTitle,
          onPressed: onSupport,
        ),
        secondary: AppNoticeAction(
          label: l10n.supportOfferDismiss,
          onPressed: onDismiss,
        ),
      ),
    );
  }
}
