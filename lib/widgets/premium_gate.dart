// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/state/premium_controller.dart';
import 'package:ketoclub/utils/premium_gates.dart';
import 'package:provider/provider.dart';

/// The route path of the KetoClub Premium paywall (issue #664, D53). Only
/// a build that sells Premium has the route; the reason a gate opened it,
/// a [PremiumFeature], travels as the route's arguments.
const String premiumRoutePath = '/premium';

/// Whether the free plan locks an action right now, by [locks] (a
/// [PremiumGates] decision) for the [PremiumController] above [context]:
/// false with no controller (a screen pumped on its own in a test) or in a
/// build that sells nothing. Synchronous, so a caller that is not locked
/// goes ahead in the same frame, exactly as it did before Premium.
bool premiumLocks(
  BuildContext context,
  bool Function(PremiumAccess access) locks,
) {
  final premium = Provider.of<PremiumController?>(context, listen: false);
  return premium != null && premium.sellsPremium && locks(premium.access);
}

/// Answers whether the action behind [feature] may go ahead, opening the
/// paywall first when the free plan locks it (issue #664, D53).
///
/// [locks] is the gate's decision ([PremiumGates]) for the app's current
/// [PremiumAccess]. With no [PremiumController] above [context] (a screen
/// pumped on its own in a test), with nothing sold (every build until the
/// owner turns Premium on) or when [locks] says no, it answers true at
/// once, so the app behaves as it did before Premium. Otherwise it reads
/// the store once for the session, decides again with the fresh answer,
/// and when still locked pushes the paywall: true once Premium is active,
/// false when the person leaves it on the free plan. A gate therefore
/// never fails silently: it either goes ahead or shows why not.
Future<bool> passPremiumGate(
  BuildContext context,
  PremiumFeature feature, {
  required bool Function(PremiumAccess access) locks,
}) async {
  if (!premiumLocks(context, locks)) return true;
  final premium = Provider.of<PremiumController>(context, listen: false);
  await premium.ensureChecked();
  if (!locks(premium.access)) return true;
  if (!context.mounted) return false;
  await Navigator.of(context).pushNamed(premiumRoutePath, arguments: feature);
  return !locks(premium.access);
}

/// A small "Premium" mark beside a control the free plan locks: a lock and
/// the word, read aloud as one label.
class PremiumMark extends StatelessWidget {
  /// Creates the mark, showing [label] (the localized word "Premium").
  const new(this.label, {super.key});

  /// The mark's text.
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
