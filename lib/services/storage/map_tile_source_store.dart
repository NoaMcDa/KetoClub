import 'package:ketoclub/utils/map_tiles.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The last tile source KetoClub's backend named (architecture.md D63),
/// kept on the device so the next launch draws the map from it before the
/// backend has answered, and when it cannot be reached.
abstract interface class MapTileSourceStore {
  /// The kept source, or null: none kept, or one [MapTileSource.fromServer]
  /// no longer accepts.
  Future<MapTileSource?> read();

  /// Keeps [source] in place of any kept one.
  Future<void> write(MapTileSource source);

  /// Forgets the kept source: the backend names none any more.
  Future<void> clear();
}

/// The shared_preferences keys the source is kept under.
const String _templateKey = 'ketoclub_map_tile_url_template';
const String _attributionKey = 'ketoclub_map_tile_attribution';

/// A [MapTileSourceStore] over `shared_preferences`, loaded on first use
/// through [load] (never at construction: `di.dart` performs no plugin
/// I/O). A preferences failure reads as nothing kept and drops writes:
/// the map then uses the backend's answer, or the build's own source.
final class PrefsMapTileSourceStore implements MapTileSourceStore {
  /// A store whose preferences come from [load] on first use.
  new({required this.load});

  /// Loads the backing preferences; invoked at most once.
  final Future<SharedPreferences> Function() load;

  Future<SharedPreferences>? _prefs;

  Future<SharedPreferences> _preferences() => _prefs ??= load();

  @override
  Future<MapTileSource?> read() async {
    try {
      final prefs = await _preferences();
      final template = prefs.getString(_templateKey);
      final attribution = prefs.getString(_attributionKey);
      if (template == null || attribution == null) return null;
      return MapTileSource.fromServer(
        urlTemplate: template,
        attribution: attribution,
      );
    } on Exception {
      return null;
    }
  }

  @override
  Future<void> write(MapTileSource source) async {
    try {
      final prefs = await _preferences();
      await prefs.setString(_templateKey, source.urlTemplate);
      await prefs.setString(_attributionKey, source.attribution);
    } on Exception {
      // Kept only to start faster; a lost write costs one launch drawn
      // from the build's own source until the backend answers.
    }
  }

  @override
  Future<void> clear() async {
    try {
      final prefs = await _preferences();
      await prefs.remove(_templateKey);
      await prefs.remove(_attributionKey);
    } on Exception {
      // As above.
    }
  }
}

/// A [MapTileSourceStore] that keeps nothing and does no I/O: the default
/// in tests.
final class NoMapTileSourceStore implements MapTileSourceStore {
  /// The store that keeps nothing.
  const new();

  @override
  Future<MapTileSource?> read() async => null;

  @override
  Future<void> write(MapTileSource source) async {}

  @override
  Future<void> clear() async {}
}
