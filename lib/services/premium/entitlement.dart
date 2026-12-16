/// KetoClub Premium's entitlement (issue #664, architecture.md D53):
/// whether this install holds Premium, and the way to buy or restore it.
///
/// Premium sells convenience, never the analysis: history synced across
/// devices, offline use and advanced filters (owner's decision of
/// 2026-12-13, #649). Scans stay unlimited for everyone, the community
/// stays free, and a tip (D51) is never Premium and never shares a prompt
/// with it.
///
/// No store product exists yet, so this file holds the seam only: the
/// [Entitlement] interface, [NullEntitlement] for a build that sells
/// nothing (every build until the owner turns Premium on), and the plans'
/// product ids. A store-backed entitlement over `in_app_purchase` comes
/// once the products exist; until then no file calls a billing API.
library;

import 'package:flutter/foundation.dart';

/// The two Premium plans (owner's decision, 2026-12-13, #649): about ₪49 a
/// year or ₪9.90 a month.
///
/// Each is one auto-renewing subscription in App Store Connect and Google
/// Play Console, under [productId]; this enum is the one place those ids
/// are written. The ids are a default the owner can change before she
/// creates the products: change them here and in both stores together.
enum PremiumPlan {
  /// About ₪49 a year.
  yearly('ketoclub.premium.yearly', 4900),

  /// About ₪9.90 a month.
  monthly('ketoclub.premium.monthly', 990);

  new(this.productId, this.plannedAgorot);

  /// The subscription's id in both stores.
  final String productId;

  /// The price the owner set for this plan, in agorot: what the paywall
  /// shows until the store answers with its own localized price, which
  /// always wins.
  final int plannedAgorot;

  /// [plannedAgorot] in shekels.
  double get plannedShekels => plannedAgorot / 100;

  /// The plan sold as [productId], or null when no plan is.
  static PremiumPlan? forProduct(String productId) {
    for (final plan in values) {
      if (plan.productId == productId) return plan;
    }
    return null;
  }
}

/// Why the store could not do what was asked. Each reason has its own copy
/// on the paywall; none is shown as another.
enum EntitlementFailureReason {
  /// This build sells nothing ([NullEntitlement]).
  notSold,

  /// Billing is not available on this device, or the store cannot be
  /// reached.
  storeUnavailable,

  /// The store does not know the plan's product id (not set up yet, or
  /// not in this storefront).
  productNotFound,

  /// The store answered with an error.
  storeError,
}

/// What a call to an [Entitlement] came to. Sealed, so every caller
/// handles every case; an [Entitlement] answers one of these and never
/// throws.
@immutable
sealed class EntitlementResult {
  /// Const base constructor for the cases below.
  const new();
}

/// Premium is active: a purchase went through, or the store holds an
/// active subscription for this account.
final class PremiumActive extends EntitlementResult {
  /// Creates the result.
  const new();
}

/// The store holds no active subscription for this account: a restore or
/// a refresh found none, or a subscription lapsed.
final class PremiumInactive extends EntitlementResult {
  /// Creates the result.
  const new();
}

/// The person closed the store's purchase sheet without buying.
final class PurchaseCancelled extends EntitlementResult {
  /// Creates the result.
  const new();
}

/// The purchase is waiting on the store (Ask to Buy, a delayed payment);
/// Premium opens when the store approves it, through
/// [Entitlement.changes].
final class PurchasePending extends EntitlementResult {
  /// Creates the result.
  const new();
}

/// The store could not do what was asked, for [reason].
final class EntitlementFailed extends EntitlementResult {
  /// Creates the result.
  const new(this.reason);

  /// Why.
  final EntitlementFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is EntitlementFailed && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'EntitlementFailed($reason)';
}

/// Whether this install holds KetoClub Premium, and the way to buy or
/// restore it (issue #664, D53).
///
/// The gates read [isPremium] through `PremiumController`, never this
/// interface directly, and only when [sellsPremium] is true: a build that
/// sells nothing gates nothing, which is today's app.
///
/// **Never throws.** Every call answers an [EntitlementResult] (or a null
/// price), whatever the store does.
///
/// **No I/O until first use.** A constructor performs no plugin I/O
/// (`di_test` asserts it for the production graph); a store is first
/// reached by [refresh], [storePrice], [purchase] or [restore].
abstract interface class Entitlement {
  /// Whether this build sells Premium at all. False for [NullEntitlement],
  /// every build until the owner turns Premium on; nothing is gated then.
  bool get sellsPremium;

  /// Whether this entitlement only simulates a store: purchases cost
  /// nothing and are forgotten when the app restarts. The paywall says so.
  bool get isPreview;

  /// Whether Premium is active, as last read. False until a [refresh],
  /// [purchase] or [restore] says otherwise.
  bool get isPremium;

  /// Every change of [isPremium], as the new value. A broadcast stream;
  /// listening to it performs no I/O.
  Stream<bool> get changes;

  /// Reads the store's current record quietly (no sign-in prompt), and
  /// answers [PremiumActive] or [PremiumInactive], or why it could not.
  Future<EntitlementResult> refresh();

  /// The store's own localized price for [plan], such as "₪49.90", or
  /// null when the store cannot say (not reachable, product not set up,
  /// or a build that sells nothing).
  Future<String?> storePrice(PremiumPlan plan);

  /// Opens the store's purchase sheet for [plan].
  Future<EntitlementResult> purchase(PremiumPlan plan);

  /// Restores a purchase made on another device or before a reinstall:
  /// what the paywall's "Restore purchases" button calls.
  Future<EntitlementResult> restore();
}

/// The [Entitlement] of a build that sells nothing: every build until the
/// owner turns Premium on (D53). Never premium, never sells, answers
/// [EntitlementFailureReason.notSold] to a purchase or a restore, and does
/// no I/O at all. With it nothing is gated, so the app is exactly what it
/// was before Premium existed.
final class NullEntitlement implements Entitlement {
  /// Creates the entitlement; it holds no state.
  const new();

  @override
  bool get sellsPremium => false;

  @override
  bool get isPreview => false;

  @override
  bool get isPremium => false;

  @override
  Stream<bool> get changes => const Stream<bool>.empty();

  @override
  Future<EntitlementResult> refresh() async => const PremiumInactive();

  @override
  Future<String?> storePrice(PremiumPlan plan) async => null;

  @override
  Future<EntitlementResult> purchase(PremiumPlan plan) async =>
      const EntitlementFailed(EntitlementFailureReason.notSold);

  @override
  Future<EntitlementResult> restore() async =>
      const EntitlementFailed(EntitlementFailureReason.notSold);
}
