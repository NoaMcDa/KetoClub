import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/services/platform/clock.dart';
import 'package:ketoclub/utils/text_normaliser.dart';

/// The most menus whose facts the device keeps (D64). A menu of 60 dishes
/// is about 30 KB of JSON, so the box stays around a few megabytes. Past
/// it the oldest are dropped, down to [menuFactsCacheTrimTo].
const int menuFactsCacheMaxEntries = 100;

/// How many menus are left after a trim, so it does not run on every write.
const int menuFactsCacheTrimTo = 90;

/// The facts of menus kept on the device (D64), by the menu's own text:
/// the same dishes are the same facts, wherever the menu came from.
///
/// Holds nothing about the person, their preferences included. Nothing
/// here throws: a broken store reads as empty and writes nothing.
abstract interface class MenuFactsCache {
  /// The facts kept for a menu with [menu]'s dish text, or null.
  Future<MenuFacts?> read(Menu menu);

  /// Keeps [facts] for [menu], replacing any kept for the same text.
  Future<void> write(Menu menu, MenuFacts facts);
}

/// A [MenuFactsCache] in a Hive box of JSON strings, opened on first use
/// (no plugin I/O at construction, `di_test`).
final class HiveMenuFactsCache implements MenuFactsCache {
  /// Creates a cache over the box [openBox] returns.
  new({required this.openBox, required this.clock});

  /// Opens (or creates) the backing box, on first use.
  final Future<Box<String>> Function() openBox;

  /// Tells when facts were kept, for the trim.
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

  static String _keyOf(Menu menu) =>
      TextNormaliser.menuFingerprint(menu).toRadixString(16);

  static Map<String, Object?>? _decode(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      return json is Map<String, Object?> ? json : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<MenuFacts?> read(Menu menu) async {
    final box = await _boxOrNull();
    if (box == null) return null;
    try {
      final facts = _decode(box.get(_keyOf(menu)))?['facts'];
      return facts is Map<String, Object?> ? MenuFacts.tryFrom(facts) : null;
      // A broken box is a miss, never a throw.
      // ignore: avoid_catching_errors
    } on HiveError {
      return null;
    }
  }

  @override
  Future<void> write(Menu menu, MenuFacts facts) async {
    final box = await _boxOrNull();
    if (box == null) return;
    try {
      await box.put(
        _keyOf(menu),
        jsonEncode(<String, Object?>{
          'keptAt': clock.now().toUtc().toIso8601String(),
          'facts': facts.toJson(),
        }),
      );
      if (box.length > menuFactsCacheMaxEntries) await _trim(box);
      // A broken box keeps nothing, never a throw.
      // ignore: avoid_catching_errors
    } on HiveError {
      return;
    }
  }

  /// Drops the menus kept longest ago (unreadable ones first).
  Future<void> _trim(Box<String> box) async {
    String keptAt(Object? key) {
      final value = _decode(box.get(key))?['keptAt'];
      return value is String ? value : '';
    }

    final oldest = <({Object? key, String keptAt})>[
      for (final key in box.keys) (key: key, keptAt: keptAt(key)),
    ]..sort((a, b) => a.keptAt.compareTo(b.keptAt));
    await box.deleteAll(
      oldest
          .take(oldest.length - menuFactsCacheTrimTo)
          .map((entry) => entry.key),
    );
  }
}
