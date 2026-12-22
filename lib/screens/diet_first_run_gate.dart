import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/screens/diet_preferences_screen.dart';
import 'package:ketoclub/state/diet_preferences_controller.dart';
import 'package:ketoclub/widgets/route_title.dart';
import 'package:provider/provider.dart';

/// Asks a fresh install for its dietary preferences before the map (D64).
///
/// Wraps the page the app starts on: an empty page while the stores are
/// read (a frame or two), then the picker on a fresh install, then
/// [child]; any other install goes straight to [child]. The picker stands
/// in the map's own route rather than over it, so the map neither loads
/// behind it nor is reached by Back without an answer.
class DietFirstRunGate extends StatefulWidget {
  /// Creates the gate in front of [child].
  const new({required this.child, super.key});

  /// The page the app starts on: the map.
  final Widget child;

  @override
  State<DietFirstRunGate> createState() => _DietFirstRunGateState();
}

/// Where the gate stands.
enum _Stage { reading, asking, open }

class _DietFirstRunGateState extends State<DietFirstRunGate> {
  _Stage _stage = _Stage.reading;

  @override
  void initState() {
    super.initState();
    // After the first frame, so building the page starts no plugin I/O.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_read()));
  }

  Future<void> _read() async {
    if (!mounted) return;
    final ask = await context
        .read<DietPreferencesController>()
        .needsFirstChoice();
    if (mounted) setState(() => _stage = ask ? _Stage.asking : _Stage.open);
  }

  @override
  Widget build(BuildContext context) => switch (_stage) {
    _Stage.reading => const Scaffold(),
    _Stage.asking => RouteTitle(
      page: AppLocalizations.of(context)!.dietPreferencesTitle,
      child: DietPreferencesScreen(
        onFirstChoiceMade: () => setState(() => _stage = _Stage.open),
      ),
    ),
    _Stage.open => widget.child,
  };
}
