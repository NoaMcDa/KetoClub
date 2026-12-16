import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/services/platform/connectivity.dart';
import 'package:ketoclub/widgets/app_notice.dart';

/// A persistent banner shown while the device appears to have no route to
/// the network (issue #68), on the venue search screen and the menu
/// screen alike.
///
/// [Connectivity.isOnline] is a one-shot check, not a stream (its own doc
/// comment) — this widget never subscribes to anything. It asks
/// [connectivity] itself once, when it is first built, and again whenever
/// [recheckToken] differs from what it was on the previous build. A screen
/// with a retry action bumps that token on every retry, so this banner's
/// answer is never staler than the screen's own last attempt, and both
/// screens fold their last failure into it (issue #700), so a fetch or a
/// search that fails after the device went offline mid-session brings the
/// banner up beside its message.
///
/// Drawn as an amber [AppNotice.warning] (issue #260), not a grey info
/// line: being offline changes what the app can do, so it must not look
/// like "cached 2 hours ago".
///
/// [Connectivity] is a hint, never a verdict (its own doc comment): this
/// banner shows or hides itself purely on the last answer it was given,
/// and never claims more than that answer means.
class OfflineBanner extends StatefulWidget {
  /// Creates a banner over [connectivity], re-checked whenever
  /// [recheckToken] changes from its previous value.
  const new({
    required this.connectivity,
    this.recheckToken = 0,
    this.padding = const EdgeInsets.only(bottom: 12),
    super.key,
  });

  /// The connectivity check this banner asks.
  final Connectivity connectivity;

  /// Bump this to any different value to make the banner ask
  /// [connectivity] again — e.g. once per retry action on the screen
  /// above it.
  final Object recheckToken;

  /// The space around the banner while it shows; none while it is hidden.
  /// A screen whose column has no side padding of its own insets it here,
  /// or a phone's screen edges cut off its rounded border (R5 T19).
  final EdgeInsetsGeometry padding;

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
  bool _isOffline = false;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  @override
  void didUpdateWidget(OfflineBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recheckToken != widget.recheckToken) {
      unawaited(_check());
    }
  }

  /// Re-asks [OfflineBanner.connectivity] and updates [_isOffline] with
  /// its answer. Never throws — [Connectivity.isOnline] itself never does
  /// — and does nothing if this widget was disposed while the check was
  /// in flight.
  Future<void> _check() async {
    final online = await widget.connectivity.isOnline();
    if (!mounted) return;
    setState(() => _isOffline = !online);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isOffline) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: widget.padding,
      child: AppNotice.warning(
        message: l10n.offlineBannerMessage,
        icon: Icons.wifi_off,
      ),
    );
  }
}
