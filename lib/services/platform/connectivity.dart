/// Whether the device currently appears to have a network route, asked by
/// the offline banner, and by a service whose request got no answer
/// (architecture.md §14 D10, as replaced by issue #845).
library;

import 'package:connectivity_plus/connectivity_plus.dart' as plus;

/// Reports whether the device currently appears to have a route to the
/// network (architecture.md §14 D10).
///
/// **A hint, never a verdict.** [isOnline] answering `true` does not
/// guarantee the next network call will succeed: a captive portal, a Wi-Fi
/// network with no upstream route, and a merely-unreachable host all read as
/// "online" here.
///
/// **Never asked before a request (issue #845).** The request itself is the
/// probe. Only when it got no answer at all does a service ask, to tell a
/// device that is offline from a server that is down: the two failures look
/// the same to `package:http`, and the user is told which it was.
/// "Don't know" (a broken plugin, an unsupported platform) reads as `true`:
/// the failure then keeps the name the request gave it.
abstract interface class Connectivity {
  /// Whether the device currently appears to have a route to the network.
  ///
  /// Never throws.
  Future<bool> isOnline();
}

/// A [Connectivity] backed by `connectivity_plus`.
///
/// The plugin handle passed to the constructor is already built, not yet
/// touched: `connectivity_plus`'s `Connectivity()` constructor only
/// assembles a singleton wrapper and never opens a platform channel, so
/// `di.dart` may construct it directly while assembling the dependency
/// graph.
/// Every channel call happens inside [isOnline], never from this
/// constructor.
final class DeviceConnectivity implements Connectivity {
  /// Creates a connectivity check over the given `connectivity_plus` handle.
  ///
  /// Positional and private: Dart cannot express a private named
  /// initializing formal, so the choice was positional or a suppressed lint
  /// — see `RoutingMenuClassifier` for the same call.
  const new(this._probe);

  final plus.Connectivity _probe;

  @override
  Future<bool> isOnline() async {
    try {
      final results = await _probe.checkConnectivity();
      return results.any((result) => result != plus.ConnectivityResult.none);
      // A broken channel or an unsupported platform reads as "online" (see
      // the interface's doc comment): "don't know" is never "offline".
    } on Exception {
      return true;
    }
  }
}
