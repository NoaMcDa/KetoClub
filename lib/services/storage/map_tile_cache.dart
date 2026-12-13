import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:ketoclub/services/platform/clock.dart';

/// The most map tiles the device keeps (architecture.md D48): 400 cells,
/// tiles and cluster tiles together. A 5-character cell is about 5 km
/// across, so 400 hold a city and its surroundings many times over; a
/// tile of 50 pins is about 7 KB of JSON, so the box stays around a few
/// megabytes even in a dense city. Past it the cells checked longest ago
/// are dropped first, down to [mapTileCacheTrimTo].
const int mapTileCacheMaxEntries = 400;

/// How many tiles are left after the cache is trimmed: nine tenths of
/// [mapTileCacheMaxEntries], so a trim does not run on every later write.
const int mapTileCacheTrimTo = 360;

/// How long a tile the server has not confirmed is kept (D48): seven days.
/// Within it, a cell whose request fails (offline, a timeout, the server
/// busy) still shows its last pins; past it the entry reads as a miss and
/// is removed, so a restaurant that left the map does not linger.
const Duration mapTileCacheMaxAge = Duration(days: 7);

/// One cell's body as the server last sent it (D48), with its `ETag` and
/// when the server last answered for it: a 200 that sent it, or a 304
/// that confirmed it unchanged.
@immutable
final class CachedTile {
  /// Creates the entry.
  const new({required this.body, required this.checkedAt, this.etag});

  /// Reads an entry written by [toJson], or null for any other shape.
  /// Never throws.
  static CachedTile? tryFrom(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final body = json['body'];
    final etag = json['etag'];
    final checked = json['checkedAt'];
    if (body is! String || checked is! String) return null;
    if (etag != null && etag is! String) return null;
    final checkedAt = DateTime.tryParse(checked);
    if (checkedAt == null) return null;
    return CachedTile(body: body, etag: etag as String?, checkedAt: checkedAt);
  }

  /// The response body, as UTF-8 text.
  final String body;

  /// The response's `ETag`, sent back as `If-None-Match`, or null when it
  /// carried none.
  final String? etag;

  /// When the server last answered for this body.
  final DateTime checkedAt;

  /// This entry as JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'body': body,
    'etag': ?etag,
    'checkedAt': checkedAt.toUtc().toIso8601String(),
  };

  /// A copy confirmed at [at]: what a 304 makes of it.
  CachedTile confirmedAt(DateTime at) =>
      CachedTile(body: body, etag: etag, checkedAt: at);

  @override
  bool operator ==(Object other) =>
      other is CachedTile &&
      other.body == body &&
      other.etag == etag &&
      other.checkedAt == checkedAt;

  @override
  int get hashCode => Object.hash(body, etag, checkedAt);
}

/// The map tiles kept on the device (D48): each cell's last body and
/// `ETag`, so a 304 reuses its pins and a failed request can show them.
///
/// Holds only what the backend answers every caller alike: restaurant
/// pins and counts, never anything about the person. Nothing here throws:
/// a broken store reads as empty and writes nothing.
abstract interface class MapTileCache {
  /// The entry under [key], or null when there is none, it does not read,
  /// or it is older than [mapTileCacheMaxAge].
  Future<CachedTile?> read(String key);

  /// Keeps [tile] under [key], replacing any entry there.
  Future<void> write(String key, CachedTile tile);

  /// Forgets every tile.
  Future<void> clear();
}

/// A [MapTileCache] that keeps nothing: every read misses.
final class NoMapTileCache implements MapTileCache {
  /// Creates the cache.
  const new();

  @override
  Future<CachedTile?> read(String key) async => null;

  @override
  Future<void> write(String key, CachedTile tile) async {}

  @override
  Future<void> clear() async {}
}

/// A [MapTileCache] in a Hive box of JSON strings, opened on first use
/// (no plugin I/O at construction, `di_test`), bounded by
/// [mapTileCacheMaxEntries] and [mapTileCacheMaxAge].
final class HiveMapTileCache implements MapTileCache {
  /// Creates a cache over the box [openBox] returns, aging entries by
  /// [clock].
  new({required this.openBox, required this.clock});

  /// Opens (or creates) the backing box, on first use.
  final Future<Box<String>> Function() openBox;

  /// Tells the time entries are aged by.
  final Clock clock;

  Future<Box<String>>? _box;

  Future<Box<String>?> _boxOrNull() async {
    final pending = _box ??= openBox();
    try {
      return await pending;
      // A broken box is a miss, never a throw.
      // ignore: avoid_catching_errors
    } on HiveError {
      _box = null;
      return null;
    } on Exception {
      _box = null;
      return null;
    }
  }

  static CachedTile? _decode(String? raw) {
    if (raw == null) return null;
    try {
      return CachedTile.tryFrom(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  bool _expired(CachedTile tile) =>
      clock.now().difference(tile.checkedAt) > mapTileCacheMaxAge;

  @override
  Future<CachedTile?> read(String key) async {
    final box = await _boxOrNull();
    if (box == null) return null;
    try {
      final tile = _decode(box.get(key));
      if (tile == null || !_expired(tile)) return tile;
      await box.delete(key);
      return null;
      // A broken box is a miss, never a throw.
      // ignore: avoid_catching_errors
    } on HiveError {
      return null;
    }
  }

  @override
  Future<void> write(String key, CachedTile tile) async {
    final box = await _boxOrNull();
    if (box == null) return;
    try {
      await box.put(key, jsonEncode(tile.toJson()));
      if (box.length > mapTileCacheMaxEntries) await _trim(box);
      // A broken box keeps nothing, never a throw.
      // ignore: avoid_catching_errors
    } on HiveError {
      return;
    }
  }

  /// Drops the entries checked longest ago (unreadable ones first) until
  /// [mapTileCacheTrimTo] are left.
  Future<void> _trim(Box<String> box) async {
    final ages = <({Object? key, DateTime checkedAt})>[
      for (final key in box.keys)
        (
          key: key,
          checkedAt:
              _decode(box.get(key))?.checkedAt ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        ),
    ]..sort((a, b) => a.checkedAt.compareTo(b.checkedAt));
    final excess = ages.length - mapTileCacheTrimTo;
    if (excess <= 0) return;
    await box.deleteAll(ages.take(excess).map((entry) => entry.key));
  }

  @override
  Future<void> clear() async {
    final box = await _boxOrNull();
    if (box == null) return;
    try {
      await box.clear();
      // A broken box has nothing to clear.
      // ignore: avoid_catching_errors
    } on HiveError {
      return;
    }
  }
}
