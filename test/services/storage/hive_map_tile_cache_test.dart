import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ketoclub/services/storage/map_tile_cache.dart';

import '../../fakes/fake_clock.dart';

/// The box every cache in this file opens; each test has its own Hive
/// home, so reusing the name leaks nothing.
const _boxName = 'map_tiles';

Future<Box<String>> _openTestBox() => Hive.openBox<String>(_boxName);

void main() {
  final start = DateTime.utc(2026, 12, 13, 9);
  late Directory tempDir;
  late FakeClock clock;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('hive_map_tiles_test_');
    Hive.init(tempDir.path);
    clock = FakeClock(start);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
  });

  CachedTile tile(String body, {DateTime? at, String? etag = '"e"'}) =>
      CachedTile(body: body, etag: etag, checkedAt: at ?? start);

  group('HiveMapTileCache (D48)', () {
    test('does not open the box until it is first used', () async {
      // Arrange
      var opened = 0;
      final cache = HiveMapTileCache(
        openBox: () {
          opened++;
          return _openTestBox();
        },
        clock: clock,
      );

      // Assert
      expect(opened, 0);

      // Act
      await cache.read('tiles:sv8wr');
      await cache.write('tiles:sv8wr', tile('{}'));

      // Assert: opened once, and reused.
      expect(opened, 1);
    });

    test('keeps a body with its etag, and a later write replaces it', () async {
      // Arrange
      final cache = HiveMapTileCache(openBox: _openTestBox, clock: clock);

      // Act
      await cache.write('tiles:sv8wr', tile('one'));
      await cache.write('tiles:sv8wr', tile('two', etag: null));

      // Assert
      expect(await cache.read('tiles:sv8wr'), tile('two', etag: null));
      expect(await cache.read('tiles:sv8wx'), isNull);
    });

    test(
      'an entry older than the max age reads as a miss and is removed',
      () async {
        // Arrange
        final cache = HiveMapTileCache(openBox: _openTestBox, clock: clock);
        await cache.write('tiles:sv8wr', tile('old'));

        // Act
        clock.advance(mapTileCacheMaxAge);
        final atLimit = await cache.read('tiles:sv8wr');
        clock.advance(const Duration(seconds: 1));
        final past = await cache.read('tiles:sv8wr');

        // Assert
        expect(atLimit, isNotNull);
        expect(past, isNull);
        expect((await _openTestBox()).containsKey('tiles:sv8wr'), isFalse);
      },
    );

    test('a corrupt entry is a miss', () async {
      // Arrange
      final box = await _openTestBox();
      await box.put('a', 'not json{');
      await box.put('b', '[1]');
      await box.put('c', '{"body": "x"}');
      await box.put('d', '{"body": "x", "checkedAt": "soon"}');
      await box.put('e', '{"body": "x", "etag": 1, "checkedAt": "2026"}');
      final cache = HiveMapTileCache(openBox: _openTestBox, clock: clock);

      // Act and assert
      for (final key in ['a', 'b', 'c', 'd', 'e']) {
        expect(await cache.read(key), isNull, reason: key);
      }
    });

    test('past the bound, drops the entries checked longest ago', () async {
      // Arrange
      final cache = HiveMapTileCache(openBox: _openTestBox, clock: clock);
      final box = await _openTestBox();
      await box.put('broken', 'not json{');
      for (var i = 0; i < mapTileCacheMaxEntries - 1; i++) {
        await cache.write(
          'tiles:$i',
          tile('$i', at: start.add(Duration(seconds: i))),
        );
      }
      expect(box.length, mapTileCacheMaxEntries);

      // Act: one more goes over the bound.
      await cache.write(
        'tiles:newest',
        tile('newest', at: start.add(const Duration(hours: 1))),
      );

      // Assert
      expect(box.length, mapTileCacheTrimTo);
      expect(box.containsKey('broken'), isFalse);
      expect(box.containsKey('tiles:0'), isFalse);
      expect(box.containsKey('tiles:newest'), isTrue);
      expect(box.containsKey('tiles:${mapTileCacheMaxEntries - 2}'), isTrue);
    });

    test('clear forgets every tile', () async {
      // Arrange
      final cache = HiveMapTileCache(openBox: _openTestBox, clock: clock);
      await cache.write('tiles:sv8wr', tile('x'));

      // Act
      await cache.clear();

      // Assert
      expect(await cache.read('tiles:sv8wr'), isNull);
    });

    test('a box that will not open reads as empty and keeps nothing', () async {
      // Arrange
      final cache = HiveMapTileCache(
        openBox: () async => throw HiveError('locked'),
        clock: clock,
      );

      // Act
      await cache.write('tiles:sv8wr', tile('x'));
      await cache.clear();

      // Assert
      expect(await cache.read('tiles:sv8wr'), isNull);
    });

    test('a box that throws an exception reads as empty', () async {
      // Arrange
      final cache = HiveMapTileCache(
        openBox: () async => throw Exception('disk'),
        clock: clock,
      );

      // Act and assert
      expect(await cache.read('tiles:sv8wr'), isNull);
    });

    test('a closed box reads as empty and keeps nothing', () async {
      // Arrange
      final box = await _openTestBox();
      final cache = HiveMapTileCache(openBox: () async => box, clock: clock);
      await cache.write('tiles:sv8wr', tile('x'));
      await box.close();

      // Act
      await cache.write('tiles:sv8wx', tile('y'));
      await cache.clear();

      // Assert
      expect(await cache.read('tiles:sv8wr'), isNull);
    });
  });

  group('CachedTile', () {
    test('round-trips through JSON and compares by its fields', () {
      // Arrange
      final a = tile('x');

      // Act
      final again = CachedTile.tryFrom(a.toJson());

      // Assert
      expect(again, a);
      expect(again.hashCode, a.hashCode);
      expect(
        a.confirmedAt(start.add(const Duration(minutes: 1))).checkedAt,
        start.add(const Duration(minutes: 1)),
      );
    });
  });

  group('NoMapTileCache', () {
    test('keeps nothing', () async {
      // Arrange
      const cache = NoMapTileCache();

      // Act
      await cache.write('k', tile('x'));
      await cache.clear();

      // Assert
      expect(await cache.read('k'), isNull);
    });
  });
}
