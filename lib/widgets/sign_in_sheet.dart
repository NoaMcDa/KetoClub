import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/widgets/account_failure_copy.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/legal_links.dart';
import 'package:provider/provider.dart';

/// The Google button on [SignInSheet].
const Key signInGoogleKey = ValueKey<String>('sign-in-google');

/// The Apple button on [SignInSheet].
const Key signInAppleKey = ValueKey<String>('sign-in-apple');

/// Makes sure someone is signed in before a contribution to the shared
/// map (architecture.md D50; the owner's decision on #649): answers true
/// at once when someone already is, and otherwise opens [SignInSheet] and
/// answers whether the person signed in there.
///
/// The one door every contribution goes through: a tip, a rating or a
/// suggested change calls this first and sends nothing when it answers
/// false. Browsing, scanning and My places never call it. Reads the
/// app-lifetime [AccountController] above [context].
Future<bool> requireAccount(BuildContext context) async {
  final controller = context.read<AccountController>();
  await controller.restore();
  if (controller.isSignedIn) return true;
  if (!context.mounted) return false;
  return await showSignInSheet(context, controller);
}

/// Opens [SignInSheet] over [controller]; whether someone is signed in
/// when it closes.
Future<bool> showSignInSheet(
  BuildContext context,
  AccountController controller,
) async {
  await showKetoClubSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => ChangeNotifierProvider<AccountController>.value(
      value: controller,
      child: const SignInSheet(),
    ),
  );
  return controller.isSignedIn;
}

/// The sign-in sheet (the mockups' "sign in" board): why an account is
/// asked for, what is shown of the person (a nickname or nothing, never
/// their name), and one button per provider this build offers
/// (Google only by default, D70). Closes
/// itself once someone is signed in. A build with no sign-in says so and
/// offers no button.
class SignInSheet extends StatefulWidget {
  /// The sheet, over the [AccountController] above it.
  const new({super.key});

  @override
  State<SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends State<SignInSheet> {
  @override
  void initState() {
    super.initState();
    // A browser opens the provider's window only close to the tap, so the
    // sign-in is made ready as the sheet opens (AuthService.prepare).
    unawaited(context.read<AccountController>().prepareSignIn());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<AccountController>();
    final theme = Theme.of(context);
    final busy = controller.phase == AccountPhase.signingIn;
    final failure = controller.signInFailure;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.accountSignInTitle,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 8),
            Text(l10n.accountSignInBody, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.visibility_off_outlined,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.accountSignInPrivacy,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Read before the person signs in: who keeps the email, the age,
            // and the two texts (architecture.md D102).
            Text(l10n.accountSignInLegal, style: theme.textTheme.bodySmall),
            const LegalLinks(except: contactRoutePath),
            const SizedBox(height: 12),
            if (!controller.isAvailable)
              AppNotice.info(message: l10n.accountUnavailable)
            else if (busy)
              Semantics(
                liveRegion: true,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Text(l10n.accountSigningIn),
                  ],
                ),
              )
            else
              for (final provider in controller.providers) ...[
                _ProviderButton(provider: provider),
                const SizedBox(height: 10),
              ],
            if (failure != null && !busy) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  authFailureCopy(
                    l10n,
                    failure,
                    severalProviders: controller.providers.length > 1,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.accountNotNow),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProviderButton extends StatelessWidget {
  const new({required this.provider});

  final SignInProvider provider;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final controller = context.read<AccountController>();
    Future<void> signIn() async {
      final signedIn = await controller.signIn(provider);
      // Close the sheet, unless it was closed while the window was open.
      if (signedIn && navigator.mounted && (route?.isCurrent ?? false)) {
        navigator.pop();
      }
    }

    return switch (provider) {
      SignInProvider.google => FilledButton.icon(
        key: signInGoogleKey,
        onPressed: () => unawaited(signIn()),
        icon: const Icon(Icons.login),
        label: Text(l10n.accountContinueGoogle),
      ),
      // Apple's own style: the ink of the page as the button's fill.
      SignInProvider.apple => FilledButton.icon(
        key: signInAppleKey,
        style: FilledButton.styleFrom(
          backgroundColor: scheme.onSurface,
          foregroundColor: scheme.surface,
        ),
        onPressed: () => unawaited(signIn()),
        icon: const Icon(Icons.apple),
        label: Text(l10n.accountContinueApple),
      ),
    };
  }
}
