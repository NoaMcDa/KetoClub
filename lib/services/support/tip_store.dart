/// Support KetoClub's tip jar (issue #676, architecture.md D51): a
/// personal "buy me a coffee" for the owner, in three sizes, that unlocks
/// nothing.
///
/// On iOS and Android a tip is a consumable in-app purchase: Apple rejects
/// an external tip link (App Review guideline 3.1.1) and Google Play exempts
/// only tax-exempt donations. The web build links to the owner's Buy Me a
/// Coffee page instead. [TipChannel] says which a build has.
library;

import 'package:flutter/foundation.dart';
import 'package:ketoclub/services/storage/support_offer_store.dart';

/// The three tip sizes the Support page offers (owner's decision,
/// 2026-12-13): ₪5, ₪10 and ₪20.
///
/// Each is one consumable product in App Store Connect and Google Play
/// Console, under [productId] (`docs/TIPS_SETUP.md`). This enum is the one
/// place those ids are written.
enum TipSize {
  /// ₪5.
  small('ketoclub.tip.small', 5),

  /// ₪10.
  medium('ketoclub.tip.medium', 10),

  /// ₪20.
  large('ketoclub.tip.large', 20);

  new(this.productId, this.shekels);

  /// The consumable product's id in both stores.
  final String productId;

  /// The amount the owner chose for this size, in whole shekels: what the
  /// Support page shows until the store answers with its own price.
  final int shekels;

  /// The size sold as [productId], or null when no size is.
  static TipSize? forProduct(String productId) {
    for (final size in values) {
      if (size.productId == productId) return size;
    }
    return null;
  }

  /// Every product id, for one store query.
  static Set<String> get productIds => {
    for (final size in values) size.productId,
  };
}

/// What the store can sell now: whether it answered at all, and the price
/// it shows for each tip it knows, already formatted in the store's own
/// currency and locale.
@immutable
final class TipCatalogue {
  /// Creates a catalogue.
  const new({required this.available, this.prices = const {}});

  /// The catalogue of a store that cannot be reached: nothing to price.
  static const TipCatalogue unavailable = TipCatalogue(available: false);

  /// Whether the store answered.
  final bool available;

  /// The store's own price for each tip it knows; a size it does not know
  /// is absent.
  final Map<TipSize, String> prices;

  /// The store's price for [size], or null when it gave none.
  String? priceOf(TipSize size) => prices[size];
}

/// How one tip ended. Sealed: the Support page says something different for
/// each, and a new outcome is a compile error there until it does.
@immutable
sealed class TipResult {
  const new();
}

/// The store took the tip. Nothing is unlocked by it (D51).
final class TipPurchased extends TipResult {
  /// Creates the result.
  const new();
}

/// The person closed the store's sheet without paying.
final class TipCancelled extends TipResult {
  /// Creates the result.
  const new();
}

/// The store is holding the payment for approval (Ask to Buy, a slow
/// payment method); it may still go through later.
final class TipPending extends TipResult {
  /// Creates the result.
  const new();
}

/// No store can be reached on this device: no store app, no account, or a
/// build with no in-app purchases.
final class TipUnavailable extends TipResult {
  /// Creates the result.
  const new();
}

/// The tip did not go through, for [reason].
final class TipFailed extends TipResult {
  /// Creates the result.
  const new(this.reason);

  /// Why the tip did not go through.
  final TipFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is TipFailed && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'TipFailed($reason)';
}

/// Why a tip did not go through. Every reason has its own copy on the
/// Support page.
enum TipFailureReason {
  /// The store does not sell this tip: the product is not created or not
  /// yet approved (`docs/TIPS_SETUP.md`).
  productMissing,

  /// The store would not start the purchase.
  notStarted,

  /// The store reported an error during the purchase.
  storeError,
}

/// The store a phone build sells tips through (D51).
///
/// Interface only: `di.dart` builds the one implementation over
/// `in_app_purchase` (`StoreTipStore`); tests use a fake.
abstract interface class TipStore {
  /// Starts following the store's purchase updates, so a tip an earlier
  /// session left unfinished is finished when the store hands it back.
  /// Does nothing after the first call. Never throws.
  void listen();

  /// The prices the store shows for each tip. Never throws: a store that
  /// cannot be reached answers [TipCatalogue.unavailable].
  Future<TipCatalogue> load();

  /// Buys one tip of [size] and answers how it ended. Never throws.
  Future<TipResult> tip(TipSize size);
}

/// How a build takes a tip (D51). Sealed: a phone sells it in its store,
/// the web build links out.
@immutable
sealed class TipChannel {
  const new();
}

/// Tips are consumable in-app purchases, sold by [store] (iOS, Android).
final class StoreTipChannel extends TipChannel {
  /// Creates the channel.
  const new(this.store);

  /// The store that sells the tips.
  final TipStore store;
}

/// Tips are taken on the owner's own page at [page], opened outside the
/// app (the web build's Buy Me a Coffee page).
final class TipPageChannel extends TipChannel {
  /// Creates the channel.
  const new(this.page);

  /// The owner's tip page.
  final Uri page;
}

/// Everything the Support page and its one-time offer need (D51): how a
/// tip is taken, and whether the offer has been made on this device.
///
/// `AppDependencies.tipJar` is null in a build that takes no tips at all
/// (the web build until the owner's page address is set, or a desktop
/// build): the Settings row and the offer card are then not shown.
@immutable
final class TipJar {
  /// Creates the tip jar.
  const new({required this.channel, required this.offers});

  /// How this build takes a tip.
  final TipChannel channel;

  /// Whether the one-time offer has been made.
  final SupportOfferStore offers;
}
