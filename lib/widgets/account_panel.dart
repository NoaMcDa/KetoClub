import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/state/history_sync_controller.dart';
import 'package:ketoclub/theme/verdict_colors.dart';
import 'package:ketoclub/widgets/account_failure_copy.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/pass_code_sheet.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';
import 'package:provider/provider.dart';

/// The "Sign in" row, shown while nobody is signed in.
const Key accountSignInRowKey = ValueKey<String>('account-sign-in-row');

/// The nickname field of the profile.
const Key accountNicknameFieldKey = ValueKey<String>('account-nickname');

/// The "Stay anonymous" switch of the profile.
const Key accountAnonymousSwitchKey = ValueKey<String>('account-anonymous');

/// The profile's Save button.
const Key accountSaveKey = ValueKey<String>('account-save');

/// The "Sign out" row.
const Key accountSignOutKey = ValueKey<String>('account-sign-out');

/// The "Delete account" row.
const Key accountDeleteKey = ValueKey<String>('account-delete');

/// The delete confirmation dialog's Delete button.
const Key accountDeleteConfirmKey = ValueKey<String>('account-delete-confirm');

/// The contents of Settings' Account group (the mockups' "profile" board;
/// architecture.md D50, issues #658, #663).
///
/// Signed out, one row: "Sign in", which opens [SignInSheet], or a line
/// saying sign-in is not available yet in a build without it. Signed in:
/// how contributions are shown (a nickname, or "Stay anonymous"), Save,
/// Sign out, and Delete account behind a confirmation. Nothing here shows
/// a name, an email or a uid: Komeet never reads them.
///
/// Asks the [AccountController] to restore a remembered session on its
/// first frame; that starts Firebase only on a device that signed in
/// before.
class AccountPanel extends StatefulWidget {
  /// The panel, over the [AccountController] above it.
  const new({super.key});

  @override
  State<AccountPanel> createState() => _AccountPanelState();
}

class _AccountPanelState extends State<AccountPanel> {
  final TextEditingController _nickname = TextEditingController();
  bool _anonymous = true;
  AccountProfile? _shown;
  AccountFailureReason? _saveFailure;
  bool _saved = false;
  AccountFailureReason? _deleteFailure;
  bool _deleted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final account = context.read<AccountController>();
      unawaited(account.restore());
      // Menus opened since the profile was read were counted (D105).
      if (account.profile?.menus != null) unawaited(account.loadProfile());
    });
  }

  @override
  void dispose() {
    _nickname.dispose();
    super.dispose();
  }

  /// Copies a newly read profile into the form, once per profile.
  void _adopt(AccountProfile? profile) {
    if (profile == null || profile == _shown) return;
    _shown = profile;
    _nickname.text = profile.nickname ?? '';
    _anonymous = profile.anonymous;
  }

  Future<void> _save(AccountController controller) async {
    setState(() {
      _saveFailure = null;
      _saved = false;
    });
    final failure = await controller.saveProfile(
      nickname: _nickname.text,
      anonymous: _anonymous,
    );
    if (!mounted) return;
    setState(() {
      _saveFailure = failure;
      _saved = failure == null;
    });
  }

  Future<void> _confirmAndDelete(AccountController controller) async {
    final l10n = AppLocalizations.of(context)!;
    final syncOffered = context.read<HistorySyncController?>() != null;
    final confirmed = await showDialog<bool>(
      context: context,
      traversalEdgeBehavior: kModalTraversalEdgeBehavior,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.accountDeleteConfirmTitle),
        content: Text(
          [
            l10n.accountDeleteConfirmBody,
            if (controller.profile?.menus?.passUntil != null)
              l10n.accountDeletePassLost,
            if (syncOffered) l10n.historySyncAccountDeleteNote,
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.actionCancel),
          ),
          // Destructive: the error colour, never the primary green.
          FilledButton(
            key: accountDeleteConfirmKey,
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.accountDeleteConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleteFailure = null);
    final failure = await controller.deleteAccount();
    if (!mounted) return;
    setState(() {
      _deleteFailure = failure;
      _deleted = failure == null;
      if (_deleted) {
        _shown = null;
        _saved = false;
        _saveFailure = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = context.watch<AccountController>();
    final theme = Theme.of(context);

    switch (controller.phase) {
      case AccountPhase.unknown:
      case AccountPhase.restoring:
        return ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(l10n.accountChecking),
        );
      case AccountPhase.signedOut:
      case AccountPhase.signingIn:
        final available = controller.isAvailable;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              key: accountSignInRowKey,
              leading: const Icon(Icons.person_outline),
              title: Text(l10n.accountSignInRow),
              subtitle: Text(
                !available
                    ? l10n.accountUnavailable
                    : controller.providers.contains(SignInProvider.apple)
                    ? l10n.accountSignInRowSubtitleWithApple
                    : l10n.accountSignInRowSubtitle,
              ),
              trailing: available ? const Icon(Icons.chevron_right) : null,
              enabled: available,
              onTap: available
                  ? () => unawaited(showSignInSheet(context, controller))
                  : null,
            ),
            if (_deleted)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(l10n.accountDeleted),
                ),
              ),
          ],
        );
      case AccountPhase.signedIn:
        _adopt(controller.profile);
    }

    final profile = controller.profile;
    final busy = controller.isBusy;
    final loadFailure = controller.profileFailure;
    final shownAs = profile == null
        ? null
        : (profile.anonymous || profile.nickname == null)
        ? l10n.accountShownAnonymous
        : l10n.accountShownAs(profile.nickname!);
    final red = VerdictColors.of(context).red.ink;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.verified_user_outlined),
          title: Text(shownAs ?? l10n.accountChecking),
        ),
        if (loadFailure != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: AppNotice.info(
              message: accountFailureCopy(l10n, loadFailure),
              actions: [
                AppNoticeAction(
                  label: l10n.actionRetry,
                  onPressed: busy
                      ? null
                      : () => unawaited(controller.loadProfile()),
                ),
              ],
            ),
          ),
        if (profile?.menus case final menus?) MenusLeftTile(menus: menus),
        SwitchListTile(
          key: accountAnonymousSwitchKey,
          title: Text(l10n.accountStayAnonymous),
          subtitle: Text(l10n.accountStayAnonymousSubtitle),
          value: _anonymous,
          onChanged: busy
              ? null
              : (value) => setState(() {
                  _anonymous = value;
                  _saved = false;
                }),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: TextField(
            key: accountNicknameFieldKey,
            controller: _nickname,
            enabled: !busy,
            maxLength: maxNicknameLength,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() => _saved = false),
            decoration: InputDecoration(
              labelText: l10n.accountNicknameLabel,
              helperText: l10n.accountNicknameHelper,
              errorText: _saveFailure == null
                  ? null
                  : accountFailureCopy(l10n, _saveFailure!),
              errorMaxLines: 3,
              helperMaxLines: 2,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 8),
          child: Row(
            children: [
              FilledButton(
                key: accountSaveKey,
                onPressed: busy ? null : () => unawaited(_save(controller)),
                child: Text(l10n.accountSave),
              ),
              const SizedBox(width: 12),
              if (_saved)
                Semantics(liveRegion: true, child: Text(l10n.accountSaved)),
            ],
          ),
        ),
        const Divider(height: 1),
        ListTile(
          key: accountSignOutKey,
          leading: const Icon(Icons.logout),
          title: Text(l10n.accountSignOut),
          enabled: !busy,
          onTap: () => unawaited(controller.signOut()),
        ),
        ListTile(
          key: accountDeleteKey,
          leading: Icon(Icons.delete_outline, color: red),
          title: Text(l10n.accountDelete, style: TextStyle(color: red)),
          enabled: !busy,
          onTap: () => unawaited(_confirmAndDelete(controller)),
        ),
        if (_deleteFailure != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                accountFailureCopy(l10n, _deleteFailure!),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
