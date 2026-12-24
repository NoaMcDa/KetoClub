import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/account.dart';
import 'package:ketoclub/state/account_controller.dart';
import 'package:ketoclub/widgets/account_failure_copy.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:provider/provider.dart';

/// The code field of [PassCodeSheet].
const Key passCodeFieldKey = ValueKey<String>('pass-code');

/// The button of [PassCodeSheet] that sends the code.
const Key passCodeOpenKey = ValueKey<String>('pass-code-open');

/// The row of [MenusLeftTile] that opens [PassCodeSheet].
const Key passCodeRowKey = ValueKey<String>('pass-code-row');

/// What the signed-in account may still open (architecture.md D105), and the
/// way to enter a code. Shown only while the backend counts new menus. It
/// says nothing about paying: nothing in the app opens a payment page.
class MenusLeftTile extends StatelessWidget {
  /// The rows for [menus].
  const new({required this.menus, super.key});

  /// What the backend counted.
  final MenusLeft menus;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final day = DateFormat.yMMMd(l10n.localeName);
    final until = menus.passUntil;
    final again = menus.againOn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.menu_book_outlined),
          title: Text(
            until == null
                ? l10n.menusLeftFree(menus.left)
                : l10n.menusLeftPass(menus.left),
          ),
          subtitle: Text(
            until == null
                ? l10n.menusLeftFreeNote
                : again == null
                ? l10n.menusLeftPassUntil(day.format(until))
                : l10n.menusLeftPassAgain(day.format(until), day.format(again)),
          ),
        ),
        ListTile(
          key: passCodeRowKey,
          leading: const Icon(Icons.vpn_key_outlined),
          title: Text(l10n.passCodeAction),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(showPassCodeSheet(context)),
        ),
      ],
    );
  }
}

/// Opens [PassCodeSheet]; whether a pass was opened with it.
Future<bool> showPassCodeSheet(BuildContext context) async {
  final controller = context.read<AccountController>();
  final opened = await showKetoClubSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (_) => ChangeNotifierProvider<AccountController>.value(
      value: controller,
      child: const PassCodeSheet(),
    ),
  );
  return opened ?? false;
}

/// Takes the code that opens a pass, and says why when it opens none.
class PassCodeSheet extends StatefulWidget {
  /// The sheet, over the [AccountController] above it.
  const new({super.key});

  @override
  State<PassCodeSheet> createState() => _PassCodeSheetState();
}

class _PassCodeSheetState extends State<PassCodeSheet> {
  final TextEditingController _code = TextEditingController();
  AccountFailureReason? _failure;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// The field stays open while the code is on its way, so that a wrong code
  /// can be corrected without tapping it again.
  Future<void> _open() async {
    if (context.read<AccountController>().isBusy) return;
    setState(() => _failure = null);
    final failure = await context.read<AccountController>().openPass(
      _code.text,
    );
    if (!mounted) return;
    if (failure == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _failure = failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final busy = context.watch<AccountController>().isBusy;
    final failure = _failure;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.passCodeTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: passCodeFieldKey,
              controller: _code,
              autofocus: true,
              autocorrect: false,
              maxLength: 40,
              textDirection: TextDirection.ltr,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => unawaited(_open()),
              decoration: InputDecoration(
                counterText: '',
                labelText: l10n.passCodeLabel,
                helperText: l10n.passCodeHelper,
                helperMaxLines: 2,
                errorText: failure == null
                    ? null
                    : accountFailureCopy(l10n, failure),
                errorMaxLines: 3,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: passCodeOpenKey,
              onPressed: busy ? null : () => unawaited(_open()),
              child: Text(l10n.passCodeOpen),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.actionCancel),
            ),
          ],
        ),
      ),
    );
  }
}
