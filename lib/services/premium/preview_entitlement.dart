import 'dart:async';

import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/services/premium/entitlement.dart';

/// A stand-in store for previewing KetoClub Premium before any store
/// product exists (issue #664, D53): what a build asking for the preview
/// gets (`entitlementFor` in `di.dart`, the one place the flag is read).
///
/// It sells Premium, so the gates and the paywall show exactly as they
/// will, but nothing is ever charged: [purchase] turns Premium on in
/// memory, at once, and a restart forgets it. No store, no plugin and no
/// network is touched. The paywall says it is a preview ([isPreview]).
///
/// A store build must never ship with it: it gives Premium away. The owner
/// uses it to try the gates and the paywall's copy; tests use it as the
/// app's own fake.
final class PreviewEntitlement implements Entitlement {
  /// Creates the entitlement, without Premium. `clock` dates the
  /// subscription a purchase starts, so the reminders before a charge can
  /// be previewed too.
  new({this._clock = const SystemClock()});

  final Clock _clock;
  final StreamController<bool> _changes = StreamController<bool>.broadcast();
  bool _premium = false;
  PremiumSubscription? _subscription;

  @override
  bool get sellsPremium => true;

  @override
  bool get isPreview => true;

  @override
  bool get isPremium => _premium;

  /// The subscription this session's purchase started: the plan's free
  /// trial when it has one, else its first period (365 or 30 days).
  @override
  PremiumSubscription? get subscription => _subscription;

  @override
  Stream<bool> get changes => _changes.stream;

  @override
  Future<EntitlementResult> refresh() async => _current();

  /// Null: there is no store to price a plan, so the paywall shows the
  /// owner's planned price ([PremiumPlan.plannedAgorot]).
  @override
  Future<String?> storePrice(PremiumPlan plan) async => null;

  @override
  Future<EntitlementResult> purchase(PremiumPlan plan) async {
    if (!_premium) {
      final trial = plan.trialDays > 0;
      final period = trial
          ? Duration(days: plan.trialDays)
          : Duration(days: plan == PremiumPlan.yearly ? 365 : 30);
      _subscription = PremiumSubscription(
        plan: plan,
        renewsAt: _clock.now().add(period),
        inTrial: trial,
      );
      _premium = true;
      _changes.add(true);
    }
    return const PremiumActive();
  }

  /// Answers what this session bought: there is no other device and no
  /// earlier install to restore from.
  @override
  Future<EntitlementResult> restore() async => _current();

  EntitlementResult _current() =>
      _premium ? const PremiumActive() : const PremiumInactive();
}
