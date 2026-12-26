import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/content_width.dart';
import 'package:ketoclub/widgets/keto_loader.dart';
import 'package:ketoclub/widgets/sign_in_sheet.dart';
import 'package:ketoclub/widgets/suggestion_copy.dart';
import 'package:provider/provider.dart';

/// The route path of [MySuggestionsScreen] (issue #662).
const String mySuggestionsRoutePath = '/my-suggestions';

/// The signed-in person's own suggestions and where each stands (issue
/// #662): waiting for review, approved, not accepted or removed. Read once
/// when the page opens, again on Retry. With nobody signed in it asks for
/// nothing and offers to sign in, and a build with no sign-in says so.
///
/// Reads the app-lifetime [AccountController] above it.
class MySuggestionsScreen extends StatefulWidget {
  /// The page reading through [client].
  const new({required this.client, super.key});

  /// Reads the person's suggestions.
  final SuggestionClient client;

  @override
  State<MySuggestionsScreen> createState() => _MySuggestionsScreenState();
}

class _MySuggestionsScreenState extends State<MySuggestionsScreen> {
  List<MySuggestion>? _suggestions;
  SuggestionFailureReason? _failure;

  @override
  void initState() {
    super.initState();
    // After the frame: restoring the account may notify at once, and
    // nothing may be marked for a rebuild while the tree is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    setState(() {
      _suggestions = null;
      _failure = null;
    });
    final account = context.read<AccountController>();
    // A session kept from an earlier launch, as when the page is opened by
    // its address.
    await account.restore();
    final result = !widget.client.isConfigured
        ? const SuggestionFailed<List<MySuggestion>>(
            SuggestionFailureReason.notConfigured,
          )
        : !account.isAvailable
        ? const SuggestionFailed<List<MySuggestion>>(
            SuggestionFailureReason.signInUnavailable,
          )
        : !account.isSignedIn
        ? const SuggestionFailed<List<MySuggestion>>(
            SuggestionFailureReason.signedOut,
          )
        : await widget.client.mine();
    if (!mounted) return;
    setState(() {
      switch (result) {
        case SuggestionDone(:final value):
          _suggestions = value;
        case SuggestionFailed(:final reason):
          _failure = reason;
      }
    });
  }

  Future<void> _signIn() async {
    if (await requireAccount(context) && mounted) await _load();
  }

  /// What can help after [failure]: signing in, nothing in a build that has
  /// no server or no sign-in, else asking again.
  List<AppNoticeAction> _actions(
    AppLocalizations l10n,
    SuggestionFailureReason failure,
  ) => switch (failure) {
    SuggestionFailureReason.notConfigured ||
    SuggestionFailureReason.signInUnavailable => const <AppNoticeAction>[],
    SuggestionFailureReason.signedOut => [
      AppNoticeAction(label: l10n.accountSignInRow, onPressed: _signIn),
    ],
    SuggestionFailureReason.backendUnreachable ||
    SuggestionFailureReason.timeout ||
    SuggestionFailureReason.rateLimited ||
    SuggestionFailureReason.notFound ||
    SuggestionFailureReason.rejected ||
    SuggestionFailureReason.appNotVerified ||
    SuggestionFailureReason.badResponse => [
      AppNoticeAction(label: l10n.actionRetry, onPressed: _load),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final failure = _failure;
    final suggestions = _suggestions;
    return Scaffold(
      appBar: ContentAppBar(
        appBar: AppBar(title: Text(l10n.mySuggestionsTitle)),
      ),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (failure != null)
              AppNotice.info(
                icon: failure == SuggestionFailureReason.signedOut
                    ? Icons.person_outline
                    : Icons.cloud_off_outlined,
                message: mySuggestionsFailureCopy(l10n, failure),
                actions: _actions(l10n, failure),
              )
            else if (suggestions == null)
              KetoLoaderStrip(status: l10n.mySuggestionsTitle, talk: false)
            else if (suggestions.isEmpty)
              AppNotice.info(
                icon: Icons.edit_note,
                message: l10n.mySuggestionsEmpty,
              )
            else
              for (final suggestion in suggestions)
                _SuggestionTile(suggestion: suggestion),
          ],
        ),
      ),
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  const new({required this.suggestion});

  final MySuggestion suggestion;

  /// What the suggestion says, in one line.
  String _summary() {
    final s = suggestion;
    return switch (s.kind) {
      SuggestionKind.waiterLine => [
        s.text('dish_name'),
        s.text('text'),
      ].nonNulls.join(': '),
      SuggestionKind.outdatedMenu => s.text('note') ?? '',
      SuggestionKind.placeCorrection || SuggestionKind.newRestaurant => [
        s.text('name'),
        s.text('address'),
        s.text('city'),
      ].nonNulls.join(', '),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final summary = _summary();
    final sent = DateFormat.yMMMd(l10n.localeName)
        .format(suggestion.createdAt.toLocal());
    return Card(
      key: ValueKey<String>('my-suggestion-${suggestion.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    suggestionKindLabel(l10n, suggestion.kind),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                const SizedBox(width: 8),
                Chip(
                  label: Text(suggestionStatusLabel(l10n, suggestion.status)),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            if (summary.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(summary, style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: 4),
            Text(
              l10n.mySuggestionSent(sent),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
