import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/widgets/app_notice.dart';

/// The first-launch AI-analysis disclosure banner (D16, issue #167),
/// shown on Explore only while the [SettingsStore]'s
/// [AppSettings.disclosureSeen] is false. Two buttons: "OK"
/// acknowledges without changing consent; "Turn off" also sets consent
/// to false. Either button persists `disclosureSeen: true`, so the
/// banner never appears twice on the same install.
///
/// Drawn as an [AppNotice.decision] (issue #260): the one banner in the
/// app that asks for an answer, so it alone is a surface card with a
/// primary button. It takes the width of its parent, so it slots into
/// Explore's [Column] without extra scaffolding.
///
/// Takes a [SettingsStore] rather than reading a `SettingsController`
/// from `provider`: the Explore route builds no `SettingsController`
/// of its own — that provider lives only under `/settings` — so a
/// controller-based banner would blow up the whole route. Reads the
/// store on init and after every write, so the banner reflects the
/// stored value whether it was written from Settings, from this widget,
/// or on a previous launch.
///
/// [backendConfigured] picks the disclosure text, the same choice the
/// Settings consent section makes (D32): with a backend, dish text goes to
/// KetoClub's server, which analyses it itself; without one nothing leaves
/// the device and the rules run on it.
class ConsentDisclosureBanner extends StatefulWidget {
  /// Creates a banner over [settingsStore].
  const new({
    required this.settingsStore,
    this.backendConfigured = false,
    super.key,
  });

  /// The persistent settings this banner reads and writes.
  final SettingsStore settingsStore;

  /// Whether this build has a KetoClub backend (issue #330, D32).
  final bool backendConfigured;

  @override
  State<ConsentDisclosureBanner> createState() =>
      _ConsentDisclosureBannerState();
}

class _ConsentDisclosureBannerState extends State<ConsentDisclosureBanner> {
  /// The most recently read snapshot. Null until [_load] settles: while
  /// it is null the banner renders nothing, matching a store whose
  /// disclosure was already seen — never a flash of "not yet seen" on
  /// screens that already saw it.
  AppSettings? _settings;

  /// Whether a write is in flight, so both buttons disable until it
  /// settles and one tap can never race another.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final settings = await widget.settingsStore.read();
    if (!mounted) return;
    setState(() => _settings = settings);
  }

  Future<void> _acknowledge() =>
      _persist((current) => current.copyWith(disclosureSeen: true));

  Future<void> _turnOff() => _persist(
    (current) =>
        current.copyWith(estimationConsentGiven: false, disclosureSeen: true),
  );

  /// Applies [mutation] to the **latest stored** settings, never to the
  /// snapshot this banner read on init (issue #287): consent turned off in
  /// Settings, or a venue opened, while the banner sat on Explore must
  /// survive a tap on "OK".
  Future<void> _persist(AppSettings Function(AppSettings) mutation) async {
    if (_settings == null || _busy) return;
    setState(() => _busy = true);
    final next = await widget.settingsStore.update(mutation);
    if (!mounted) return;
    setState(() {
      _settings = next;
      _busy = false;
    });
  }

  String _message(AppLocalizations l10n) => widget.backendConfigured
      ? l10n.consentDisclosureBody
      : l10n.consentDisclosureBodyOnDevice;

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    if (settings == null || settings.disclosureSeen) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppNotice.decision(
        title: l10n.settingsConsentTitle,
        message: _message(l10n),
        primary: AppNoticeAction(
          label: l10n.consentDisclosureOk,
          onPressed: _busy ? null : () => unawaited(_acknowledge()),
        ),
        secondary: AppNoticeAction(
          label: l10n.consentDisclosureTurnOff,
          onPressed: _busy ? null : () => unawaited(_turnOff()),
        ),
      ),
    );
  }
}
