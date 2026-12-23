import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ketoclub/services/restaurant/map_tile_config_client.dart';
import 'package:ketoclub/services/storage/map_tile_source_store.dart';
import 'package:ketoclub/utils/map_tiles.dart';

/// Where the map's background tiles come from right now (architecture.md
/// D63): the source KetoClub's backend names, switchable without an app
/// update, else the build's own ([builtIn]).
///
/// [load] runs once, the first time the map is drawn: it reads the source
/// the device kept from the last answer, then asks the backend. A served
/// source replaces the shown one and is kept; an answer naming none
/// returns the map to [builtIn] and forgets the kept one; a failed request
/// changes nothing, so the last good source, or [builtIn], stays.
///
/// With [builtIn] null (a build or a test that draws no tiles) it does
/// nothing at all: no read, no request.
final class MapTileSourceController extends ChangeNotifier {
  /// A controller starting at [builtIn], asking [client] and keeping the
  /// answer in [store].
  new({
    required this.builtIn,
    MapTileConfigClient client = const NoMapTileConfigClient(),
    MapTileSourceStore store = const NoMapTileSourceStore(),
  })
    // The fields are private and the parameters are not.
    // ignore: prefer_initializing_formals
    : _client = client,
       // Same reason as above.
       // ignore: prefer_initializing_formals
       _store = store,
       _source = builtIn;

  /// The build's own source, or null for none.
  final MapTileSource? builtIn;

  final MapTileConfigClient _client;
  final MapTileSourceStore _store;

  MapTileSource? _source;
  Future<void>? _loading;
  bool _disposed = false;

  /// The source to draw the map from, or null for no tiles.
  MapTileSource? get source => _source;

  /// Reads the kept source, then the backend's; at most once.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final own = builtIn;
    if (own == null) return;
    final kept = await _store.read();
    if (kept != null) _show(_withAgentOf(kept, own));
    switch (await _client.fetch()) {
      case MapTileConfigServed(:final source):
        _show(_withAgentOf(source, own));
        await _store.write(source);
      case MapTileConfigBuiltIn():
        _show(own);
        await _store.clear();
      case MapTileConfigFailed():
        // The last good source, or the build's own, stays.
        break;
    }
  }

  static MapTileSource _withAgentOf(MapTileSource source, MapTileSource own) =>
      MapTileSource(
        urlTemplate: source.urlTemplate,
        attribution: source.attribution,
        userAgentPackageName: own.userAgentPackageName,
      );

  void _show(MapTileSource next) {
    if (_disposed || next == _source) return;
    _source = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
