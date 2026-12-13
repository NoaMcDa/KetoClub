import 'package:flutter/foundation.dart';
import 'package:ketoclub/services/platform/external_link_opener.dart';
import 'package:ketoclub/services/support/tip_store.dart';

/// The Support KetoClub page's state (issue #676, architecture.md D51): the
/// store's prices, the tip being bought and how the last one ended.
///
/// A tip that goes through, or a visit to the owner's tip page, marks the
/// one-time offer made ([TipJar.offers]), so the card that offers it after
/// a dish worked never appears to someone who has already tipped. A tip
/// unlocks nothing: nothing here changes what the app can do.
///
/// Never throws: the store and the link opener promise not to.
final class SupportController extends ChangeNotifier {
  /// Creates a controller over [_jar], opening the web build's tip page
  /// with [_linkOpener].
  new(this._jar, this._linkOpener);

  final TipJar _jar;
  final ExternalLinkOpener _linkOpener;

  TipCatalogue _catalogue = TipCatalogue.unavailable;
  TipSize? _buying;
  TipResult? _outcome;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Notifies listeners unless this controller is disposed: a purchase
  /// that ends after the page closed reaches no one.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  /// How this build takes a tip.
  TipChannel get channel => _jar.channel;

  /// The tip being bought, or null when none is.
  TipSize? get buying => _buying;

  /// How the last tip ended, or null before any.
  TipResult? get outcome => _outcome;

  /// Whether a tip has gone through on this page: it shows its thanks.
  bool get thanked => _outcome is TipPurchased;

  /// The store's own price for [size], or null until the store gives one;
  /// the page then shows the owner's amount in shekels.
  String? storePrice(TipSize size) => _catalogue.priceOf(size);

  /// Asks the store for its prices, on a build that sells tips in one.
  Future<void> load() async {
    final channel = _jar.channel;
    if (channel is! StoreTipChannel) return;
    _catalogue = await channel.store.load();
    notifyListeners();
  }

  /// Buys one tip of [size]. Does nothing while another is being bought,
  /// or on a build with no store.
  Future<void> tip(TipSize size) async {
    final channel = _jar.channel;
    if (channel is! StoreTipChannel || _buying != null) return;
    _buying = size;
    _outcome = null;
    notifyListeners();
    final result = await channel.store.tip(size);
    if (result is TipPurchased) await _jar.offers.markOffered();
    _buying = null;
    _outcome = result;
    notifyListeners();
  }

  /// Opens the owner's tip page outside the app, on a build that takes
  /// tips there, and answers whether it opened.
  Future<bool> openTipPage() async {
    final channel = _jar.channel;
    if (channel is! TipPageChannel) return false;
    // Whether they tip there is never known here; they have seen the offer.
    await _jar.offers.markOffered();
    return await _linkOpener.open(channel.page);
  }
}
