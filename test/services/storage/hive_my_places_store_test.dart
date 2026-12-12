import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';

import 'my_places_store_contract.dart';

/// The box every store in this file opens; each test has its own Hive
/// home, so reusing the name leaks nothing.
const _boxName = 'my_places';

Future<Box<String>> _openTestBox() => Hive.openBox<String>(_boxName);

void main() {
  const woltRef = VenueRef(source: MenuSource.wolt, platformId: 'x');
  final at = DateTime.utc(2026, 12, 3);

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('hive_my_places_test_');
    Hive.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
  });

  runMyPlacesStoreContract(
    'HiveMyPlacesStore',
    () => HiveMyPlacesStore(openBox: _openTestBox),
  );

  group('HiveMyPlacesStore', () {
    test('does not open the box until it is first used', () async {
      // Arrange
      var opened = 0;
      final store = HiveMyPlacesStore(
        openBox: () {
          opened++;
          return _openTestBox();
        },
      );

      // Assert
      expect(opened, 0);

      // Act
      await store.entries();
      await store.read(woltRef);

      // Assert: opened once, and reused.
      expect(opened, 1);
    });

    test('entries leaves out a corrupt record and keeps the rest', () async {
      // Arrange
      final store = HiveMyPlacesStore(openBox: _openTestBox);
      await store.write(const PlaceMemory(ref: woltRef).withLiked(at));
      final box = await _openTestBox();
      await box.put('wolt/broken', 'not json{');
      await box.put('wolt/list', '[1, 2]');
      await box.put('wolt/no-ref', '{"a": 1}');

      // Act
      final entries = await store.entries();

      // Assert
      expect(entries, hasLength(1));
      expect(entries.single.liked, isTrue);
    });

    test('read of a corrupt record is a miss', () async {
      // Arrange
      final box = await _openTestBox();
      await box.put(woltRef.cacheKey, 'not json{');
      final store = HiveMyPlacesStore(openBox: _openTestBox);

      // Act & Assert
      expect(await store.read(woltRef), isNull);
    });

    test('a long website address is kept under a hashed key', () async {
      // Arrange
      final ref = VenueRef(
        source: MenuSource.website,
        platformId: 'https://example.com/menu?${'q' * 400}',
      );
      final store = HiveMyPlacesStore(openBox: _openTestBox);

      // Act
      await store.write(PlaceMemory(ref: ref).withLiked(at));

      // Assert
      expect((await store.read(ref))!.ref, ref);
      final box = await _openTestBox();
      expect(box.keys.single.toString().length, lessThan(255));
    });

    test('a box that cannot open reads as empty and drops writes', () async {
      // Arrange
      var attempts = 0;
      final store = HiveMyPlacesStore(
        openBox: () {
          attempts++;
          return Future<Box<String>>.error(HiveError('boom'));
        },
      );

      // Act & Assert: nothing throws.
      expect(await store.read(woltRef), isNull);
      expect(await store.entries(), isEmpty);
      await store.write(const PlaceMemory(ref: woltRef).withLiked(at));
      await store.clear();

      // A failed open is tried again on the next call.
      expect(attempts, 4);
    });

    test('an open that throws a plain exception reads as empty', () async {
      // Arrange
      final store = HiveMyPlacesStore(
        openBox: () => Future<Box<String>>.error(Exception('plugin')),
      );

      // Act & Assert
      expect(await store.entries(), isEmpty);
    });

    test('a closed box reads as empty and ignores writes', () async {
      // Arrange
      final box = await _openTestBox();
      final store = HiveMyPlacesStore(openBox: () async => box);
      await store.write(const PlaceMemory(ref: woltRef).withLiked(at));
      await box.close();

      // Act & Assert: nothing throws.
      expect(await store.read(woltRef), isNull);
      expect(await store.entries(), isEmpty);
      await store.write(const PlaceMemory(ref: woltRef).withLiked(at));
      await store.clear();
    });
  });

  group('NoMyPlacesStore', () {
    test('keeps nothing', () async {
      // Arrange
      const store = NoMyPlacesStore();

      // Act
      await store.write(const PlaceMemory(ref: woltRef).withLiked(at));
      await store.clear();

      // Assert
      expect(await store.read(woltRef), isNull);
      expect(await store.entries(), isEmpty);
    });
  });
}
