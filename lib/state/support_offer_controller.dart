import 'package:flutter/foundation.dart';
import 'package:ketoclub/services/storage/support_offer_store.dart';

/// The one time the app offers Support KetoClub on its own (issue #676,
/// architecture.md D51): a small card on the menu, the first time the
/// person marks a dish "worked for me".
///
/// The offer is recorded as made when the card appears ([dishWorked]), so
/// it is made exactly once on a device: closing the card ([dismiss]),
/// leaving the menu or tipping all leave it made, and the card never comes
/// back. One controller per open menu.
///
/// Never throws: the store promises not to.
final class SupportOfferController extends ChangeNotifier {
  /// Creates a controller over [_offers].
  new(this._offers);

  final SupportOfferStore _offers;

  bool _asked = false;
  bool _showing = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Notifies listeners unless this controller is disposed.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  /// Whether the card is on screen.
  bool get showing => _showing;

  /// Called when the person marks a dish as having worked for them: shows
  /// the card when the offer has never been made on this device, and
  /// records it made.
  Future<void> dishWorked() async {
    if (_asked) return;
    _asked = true;
    if (await _offers.offered()) return;
    await _offers.markOffered();
    _showing = true;
    notifyListeners();
  }

  /// Takes the card away. It does not come back: the offer was recorded
  /// when it appeared.
  void dismiss() {
    if (!_showing) return;
    _showing = false;
    notifyListeners();
  }
}
