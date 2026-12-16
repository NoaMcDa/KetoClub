// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/widgets/content_width.dart';

/// The page an address that is no route of ours opens on (issue #595): a
/// web link that is old, cut short or mistyped, or a `/venue/...` path
/// naming no source KetoClub reads.
///
/// It used to land on Explore with no word of why, as though the link had
/// worked. This says the page does not exist and offers the way home;
/// `app.dart`'s `notFoundRoute` puts it under the tab shell, so every tab
/// is one tap away too.
class NotFoundScreen extends StatelessWidget {
  /// Creates the not-found page.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: ContentAppBar(appBar: AppBar(title: Text(l10n.notFoundTitle))),
      body: ContentWidth(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.link_off, size: 48),
              const SizedBox(height: 16),
              Text(l10n.notFoundBody, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                // Explore alone, as a tab tap would leave it.
                onPressed: () =>
                    Navigator.of(context)
                        .pushNamedAndRemoveUntil('/', (_) => false),
                child: Text(l10n.notFoundAction),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
