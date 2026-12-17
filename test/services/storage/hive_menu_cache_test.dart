// The cache entry pinned here byte for byte is written as adjacent string
// literals that concatenate into one compact document; adding whitespace
// between them would change the bytes these tests pin.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';

import 'menu_cache_contract.dart';

/// The Hive box name every cache in this file opens. Each test calls
/// `Hive.init` with its own temporary directory in `setUp`, so reusing
/// one name never leaks state between tests.
const _boxName = 'menu_cache';

/// A minimal [Menu] for [ref], with no categories.
Menu _menuFor(VenueRef ref, {DateTime? fetchedAt}) => Menu(
  venueRef: ref,
  currency: 'ILS',
  fetchedAt: fetchedAt ?? DateTime.utc(2026),
  categories: const <MenuCategory>[],
);

/// The Hive box name pins are kept in.
const _pinBoxName = 'menu_cache_pins';

/// Opens (or reuses) the shared test box.
Future<Box<String>> _openTestBox() => Hive.openBox<String>(_boxName);

/// A fresh [HiveMenuCache] over the shared test box.
HiveMenuCache _buildCache() => HiveMenuCache(
  openBox: _openTestBox,
  openPinBox: () => Hive.openBox<String>(_pinBoxName),
);

void main() {
  const woltRef = VenueRef(source: MenuSource.wolt, platformId: 'x');
  const tenbisRef = VenueRef(source: MenuSource.tenbis, platformId: 'x');

  late Directory tempDir;

  setUp(() {
    // Arrange: a real, isolated Hive home per test so no state leaks
    // between tests and no plugin binding is required.
    tempDir = Directory.systemTemp.createTempSync('hive_menu_cache_test_');
    Hive.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
  });

  runMenuCacheContract('HiveMenuCache', _buildCache);

  group('HiveMenuCache', () {
    test(
      'write then read round-trips an entry with a RulesEngine analysis',
      () async {
        // Arrange
        final cache = _buildCache();
        final entry = CachedMenu(
          menu: _menuFor(woltRef),
          analysis: MenuAnalysed(
            dishes: const <AnalysedDish>[],
            unclassified: const <String>['Mystery dish'],
            engine: const RulesEngine(
              reason: MenuAnalysisFailureReason.offline,
            ),
            analysedAt: DateTime.utc(2026, 1, 1, 12),
          ),
        );

        // Act
        await cache.write(entry);
        final result = await cache.read(woltRef);

        // Assert
        expect(result, equals(entry));
      },
    );

    test('an entry string written before the Keton fields reads back equal '
        '(issue #514)', () async {
      // Arrange: the exact string a cache wrote before ModelEngine and the
      // five optional dish fields existed.
      const before =
          '{"menu":{"venueRef":{"source":"wolt","platformId":"x"},'
          '"currency":"ILS","fetchedAt":"2026-01-01T00:00:00.000Z",'
          '"categories":[],"venueName":null},'
          '"analysis":{"kind":"analysed","dishes":[{"dishId":"d1",'
          '"name":"Steak","verdict":"modifiable","why":"Fries side",'
          '"modification":"Swap the fries for salad",'
          '"hiddenCarbs":[{"source":"marinade",'
          '"certainty":"suspected","waiterQuestion":"Any sugar?"}]}],'
          '"unclassified":[],"engine":{"kind":"rules","reason":"offline"},'
          '"analysedAt":"2026-01-01T12:00:00.000Z","options":null,'
          '"schemaVersion":1}}';
      final box = await _openTestBox();
      await box.put(woltRef.cacheKey, before);
      final cache = _buildCache();

      // Act
      final result = await cache.read(woltRef);

      // Assert
      expect(
        result,
        equals(
          CachedMenu(
            menu: _menuFor(woltRef),
            analysis: MenuAnalysed(
              dishes: const <AnalysedDish>[
                AnalysedDish(
                  dishId: 'd1',
                  name: 'Steak',
                  verdict: DishVerdict.modifiable,
                  why: 'Fries side',
                  modification: 'Swap the fries for salad',
                  hiddenCarbs: <HiddenCarb>[
                    HiddenCarb(
                      source: 'marinade',
                      certainty: HiddenCarbCertainty.suspected,
                      waiterQuestion: 'Any sugar?',
                    ),
                  ],
                ),
              ],
              unclassified: const <String>[],
              engine: const RulesEngine(
                reason: MenuAnalysisFailureReason.offline,
              ),
              analysedAt: DateTime.utc(2026, 1, 1, 12),
              schemaVersion: 1,
            ),
          ),
        ),
      );
      expect(jsonEncode(result!.toJson()), equals(before));
    });

    test('an entry a language model analysed before D32 reads as its menu '
        'with no analysis, so the menu is analysed again', () async {
      // Arrange: the exact string a cache wrote for such an entry, net-carb
      // estimate included.
      const before =
          '{"menu":{"venueRef":{"source":"wolt","platformId":"x"},'
          '"currency":"ILS","fetchedAt":"2026-01-01T00:00:00.000Z",'
          '"categories":[],"venueName":null},'
          '"analysis":{"kind":"analysed","dishes":[{"dishId":"d1",'
          '"name":"Steak","verdict":"modifiable","why":"Fries side",'
          '"modification":"Swap the fries for salad",'
          '"netCarbsEstimate":4.0,"hiddenCarbs":[]}],'
          '"unclassified":[],"engine":{"kind":"llm","model":"m"},'
          '"analysedAt":"2026-01-01T12:00:00.000Z","options":null,'
          '"schemaVersion":1}}';
      final box = await _openTestBox();
      await box.put(woltRef.cacheKey, before);
      final cache = _buildCache();

      // Act
      final result = await cache.read(woltRef);

      // Assert: the menu is kept; the analysis is stale.
      expect(result, equals(CachedMenu(menu: _menuFor(woltRef))));
    });

    test('an entry stamped ModelEngine round-trips (issue #514)', () async {
      // Arrange
      final cache = _buildCache();
      final entry = CachedMenu(
        menu: _menuFor(woltRef),
        analysis: MenuAnalysed(
          dishes: const <AnalysedDish>[
            AnalysedDish(
              dishId: 'd1',
              name: 'Salmon',
              verdict: DishVerdict.modifiable,
              why: 'Rice side',
              modification: 'Swap the rice for salad',
              ruleCode: 'carb_side',
              facts: <String>['fish', 'rice'],
              flags: <String>['side_swap'],
              confidence: 0.87,
              unsure: true,
            ),
          ],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'keton', version: '0.4'),
          analysedAt: DateTime.utc(2026, 1, 1, 12),
          schemaVersion: 1,
        ),
      );

      // Act
      await cache.write(entry);
      final result = await cache.read(woltRef);

      // Assert
      expect(result, equals(entry));
    });

    test('write drops an entry JSON cannot carry instead of throwing '
        '(issue #478)', () async {
      // Arrange: a confidence built directly, past the reader's guard.
      final cache = _buildCache();
      final entry = CachedMenu(
        menu: _menuFor(woltRef),
        analysis: MenuAnalysed(
          dishes: const <AnalysedDish>[
            AnalysedDish(
              dishId: 'd1',
              name: 'Steak',
              verdict: DishVerdict.nonKeto,
              why: 'Breaded',
              confidence: double.infinity,
            ),
          ],
          unclassified: const <String>[],
          engine: const ModelEngine(model: 'test/model', version: '0.4'),
          analysedAt: DateTime.utc(2026),
        ),
      );

      // Act, Assert
      await expectLater(cache.write(entry), completes);
      expect(await cache.read(woltRef), isNull);
    });

    test('read on a corrupt entry returns a miss', () async {
      // Arrange
      final box = await _openTestBox();
      await box.put(woltRef.cacheKey, 'not valid json{');
      final cache = _buildCache();

      // Act
      final result = await cache.read(woltRef);

      // Assert
      expect(result, isNull);
    });

    test('read on a JSON entry shaped wrong returns a miss', () async {
      // Arrange
      final box = await _openTestBox();
      await box.put(woltRef.cacheKey, '"just a string, not a map"');
      final cache = _buildCache();

      // Act
      final result = await cache.read(woltRef);

      // Assert
      expect(result, isNull);
    });

    test('read returns null when opening the box throws', () async {
      // Arrange
      final cache = HiveMenuCache(
        openBox: () => Future<Box<String>>.error(HiveError('boom')),
      );

      // Act
      final result = await cache.read(woltRef);

      // Assert
      expect(result, isNull);
    });

    test('write does nothing when opening the box throws', () async {
      // Arrange
      final cache = HiveMenuCache(
        openBox: () => Future<Box<String>>.error(HiveError('boom')),
      );

      // Act & Assert
      await expectLater(
        cache.write(CachedMenu(menu: _menuFor(woltRef))),
        completes,
      );
    });

    test('clear does nothing when opening the box throws', () async {
      // Arrange
      final cache = HiveMenuCache(
        openBox: () => Future<Box<String>>.error(HiveError('boom')),
      );

      // Act & Assert
      await expectLater(cache.clear(), completes);
    });

    test('read, write and clear degrade once the box is closed underneath '
        'them', () async {
      // Arrange
      final closedBox = await _openTestBox();
      await closedBox.close();
      final cache = HiveMenuCache(openBox: () async => closedBox);

      // Act
      final readResult = await cache.read(woltRef);

      // Assert
      expect(readResult, isNull);
      await expectLater(
        cache.write(CachedMenu(menu: _menuFor(woltRef))),
        completes,
      );
      await expectLater(cache.clear(), completes);
    });

    test('size returns 0 when opening the box throws', () async {
      // Arrange
      final cache = HiveMenuCache(
        openBox: () => Future<Box<String>>.error(HiveError('boom')),
      );

      // Act
      final result = await cache.size();

      // Assert
      expect(result, equals(0));
    });

    test('size returns 0 once the box is closed underneath it', () async {
      // Arrange
      final closedBox = await _openTestBox();
      await closedBox.close();
      final cache = HiveMenuCache(openBox: () async => closedBox);

      // Act & Assert
      await expectLater(cache.size(), completion(equals(0)));
    });

    test('opens the box once across several operations', () async {
      // Arrange
      var openCount = 0;
      final cache = HiveMenuCache(
        openBox: () {
          openCount++;
          return _openTestBox();
        },
      );

      // Act
      await cache.read(woltRef);
      await cache.write(CachedMenu(menu: _menuFor(woltRef)));
      await cache.read(woltRef);
      await cache.write(CachedMenu(menu: _menuFor(tenbisRef)));
      await cache.clear();
      await cache.read(tenbisRef);

      // Assert
      expect(openCount, equals(1));
    });

    test("two caches over the same box see each other's writes", () async {
      // Arrange
      final writer = _buildCache();
      final reader = _buildCache();
      final entry = CachedMenu(menu: _menuFor(woltRef));

      // Act
      await writer.write(entry);
      final result = await reader.read(woltRef);

      // Assert
      expect(result, equals(entry));
    });

    test('count returns 0 when opening the box throws', () async {
      // Arrange
      final cache = HiveMenuCache(
        openBox: () => Future<Box<String>>.error(HiveError('boom')),
      );

      // Act
      final result = await cache.count();

      // Assert
      expect(result, equals(0));
    });

    test('count returns 0 once the box is closed underneath it', () async {
      // Arrange
      final closedBox = await _openTestBox();
      await closedBox.close();
      final cache = HiveMenuCache(openBox: () async => closedBox);

      // Act & Assert
      await expectLater(cache.count(), completion(equals(0)));
    });

    test('entries returns an empty list when opening the box throws', () async {
      // Arrange
      final cache = HiveMenuCache(
        openBox: () => Future<Box<String>>.error(HiveError('boom')),
      );

      // Act
      final result = await cache.entries();

      // Assert
      expect(result, isEmpty);
    });

    test('entries returns an empty list once the box is closed underneath '
        'it', () async {
      // Arrange
      final closedBox = await _openTestBox();
      await closedBox.close();
      final cache = HiveMenuCache(openBox: () async => closedBox);

      // Act & Assert
      await expectLater(cache.entries(), completion(isEmpty));
    });

    test('entries skips a corrupt value rather than failing the whole '
        'list', () async {
      // Arrange
      final box = await _openTestBox();
      await box.put(tenbisRef.cacheKey, 'not valid json{');
      final cache = _buildCache();
      final goodEntry = CachedMenu(menu: _menuFor(woltRef));
      await cache.write(goodEntry);

      // Act
      final result = await cache.entries();

      // Assert
      expect(result, hasLength(1));
      expect(result.single.ref, equals(woltRef));
    });

    test('entries skips a JSON value shaped wrong rather than failing the '
        'whole list', () async {
      // Arrange
      final box = await _openTestBox();
      await box.put(tenbisRef.cacheKey, '"just a string, not a map"');
      final cache = _buildCache();
      final goodEntry = CachedMenu(menu: _menuFor(woltRef));
      await cache.write(goodEntry);

      // Act
      final result = await cache.entries();

      // Assert
      expect(result, hasLength(1));
      expect(result.single.ref, equals(woltRef));
    });

    test('entries leave a notice line out of dishCount (issue #460)', () async {
      // Arrange
      final cache = _buildCache();
      await cache.write(
        CachedMenu(
          menu: Menu(
            venueRef: woltRef,
            currency: 'ILS',
            fetchedAt: DateTime.utc(2026),
            categories: const <MenuCategory>[
              MenuCategory(
                id: 'n',
                name: 'Dear customers',
                dishes: <Dish>[
                  Dish(
                    id: 'note',
                    name: 'Allergen information',
                    description: '',
                    price: 0,
                    options: <DishOption>[],
                  ),
                ],
              ),
              MenuCategory(
                id: 'mains',
                name: 'Mains',
                dishes: <Dish>[
                  Dish(
                    id: 'steak',
                    name: 'Steak',
                    description: '',
                    price: 80,
                    options: <DishOption>[],
                  ),
                ],
              ),
            ],
          ),
        ),
      );

      // Act
      final entry = (await cache.entries()).single;

      // Assert
      expect(entry.dishCount, 1);
    });

    test('entries count food only: a drink is listed in dishCount but never '
        'in the score (D21)', () async {
      // Arrange: a steak (green) and a cola (green) under a drinks heading.
      final cache = _buildCache();
      await cache.write(
        CachedMenu(
          menu: Menu(
            venueRef: woltRef,
            currency: 'ILS',
            fetchedAt: DateTime.utc(2026),
            categories: const <MenuCategory>[
              MenuCategory(
                id: 'mains',
                name: 'Mains',
                dishes: <Dish>[
                  Dish(
                    id: 'steak',
                    name: 'Steak',
                    description: '',
                    price: 80,
                    options: <DishOption>[],
                  ),
                  Dish(
                    id: 'pasta',
                    name: 'Pasta',
                    description: '',
                    price: 60,
                    options: <DishOption>[],
                  ),
                ],
              ),
              MenuCategory(
                id: 'drinks',
                name: 'Drinks',
                dishes: <Dish>[
                  Dish(
                    id: 'cola',
                    name: 'Diet Coke',
                    description: '',
                    price: 12,
                    options: <DishOption>[],
                  ),
                ],
              ),
            ],
          ),
          analysis: MenuAnalysed(
            dishes: const <AnalysedDish>[
              AnalysedDish(
                dishId: 'steak',
                name: 'Steak',
                verdict: DishVerdict.orderAsIs,
                why: 'No starch.',
              ),
              AnalysedDish(
                dishId: 'pasta',
                name: 'Pasta',
                verdict: DishVerdict.nonKeto,
                why: 'Pasta.',
              ),
              AnalysedDish(
                dishId: 'cola',
                name: 'Diet Coke',
                verdict: DishVerdict.orderAsIs,
                why: 'Zero sugar.',
              ),
            ],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'm', version: '0.4'),
            analysedAt: DateTime.utc(2026),
          ),
        ),
      );

      // Act
      final entry = (await cache.entries()).single;

      // Assert: 1 green of 2 food dishes, not 2 of 3.
      expect(entry.dishCount, 3);
      expect(entry.greenCount, 1);
      expect(entry.yellowCount, 0);
      expect(entry.score, 5.0);
    });

    test(
      'entries carry the score and verdict counts of the analysis',
      () async {
        // Arrange
        final cache = _buildCache();
        await cache.write(
          CachedMenu(
            menu: _menuFor(woltRef),
            analysis: MenuAnalysed(
              dishes: const <AnalysedDish>[
                AnalysedDish(
                  dishId: 'a',
                  name: 'A',
                  verdict: DishVerdict.orderAsIs,
                  why: 'No starch.',
                ),
                AnalysedDish(
                  dishId: 'b',
                  name: 'B',
                  verdict: DishVerdict.modifiable,
                  why: 'Has a side.',
                  modification: 'Swap the side.',
                ),
                AnalysedDish(
                  dishId: 'c',
                  name: 'C',
                  verdict: DishVerdict.nonKeto,
                  why: 'Pasta.',
                ),
              ],
              unclassified: const <String>[],
              engine: const ModelEngine(model: 'm', version: '0.4'),
              analysedAt: DateTime.utc(2026),
            ),
          ),
        );
        await cache.write(CachedMenu(menu: _menuFor(tenbisRef)));

        // Act
        final result = {for (final e in await cache.entries()) e.ref: e};

        // Assert
        final analysed = result[woltRef]!;
        expect(analysed.score, 5.0);
        expect(analysed.greenCount, 1);
        expect(analysed.yellowCount, 1);
        final plain = result[tenbisRef]!;
        expect(plain.score, isNull);
        expect(plain.greenCount, 0);
        expect(plain.yellowCount, 0);
      },
    );

    test('an analysis that placed no dish has no score or counts', () async {
      // Arrange
      final cache = _buildCache();
      await cache.write(
        CachedMenu(
          menu: _menuFor(woltRef),
          analysis: MenuAnalysed(
            dishes: const <AnalysedDish>[],
            unclassified: const <String>[],
            engine: const ModelEngine(model: 'm', version: '0.4'),
            analysedAt: DateTime.utc(2026),
          ),
        ),
      );

      // Act
      final entry = (await cache.entries()).single;

      // Assert
      expect(entry.analysed, isTrue);
      expect(entry.score, isNull);
      expect(entry.greenCount, 0);
    });

    test('remove does nothing when opening the box throws', () async {
      // Arrange
      final cache = HiveMenuCache(
        openBox: () => Future<Box<String>>.error(HiveError('boom')),
      );

      // Act & Assert
      await expectLater(cache.remove(woltRef), completes);
    });

    test('remove degrades once the box is closed underneath it', () async {
      // Arrange
      final closedBox = await _openTestBox();
      await closedBox.close();
      final cache = HiveMenuCache(openBox: () async => closedBox);

      // Act & Assert
      await expectLater(cache.remove(woltRef), completes);
    });

    test('pin lives in its own box, leaving the entry box untouched', () async {
      final cache = _buildCache();
      await cache.write(CachedMenu(menu: _menuFor(woltRef)));
      final before = (await _openTestBox()).get(woltRef.cacheKey);

      await cache.pin(woltRef);

      expect((await _openTestBox()).get(woltRef.cacheKey), before);
      expect((await _openTestBox()).length, 1);
      expect((await Hive.openBox<String>(_pinBoxName)).keys, [
        woltRef.cacheKey,
      ]);
    });

    test('a pin is read back by a fresh cache over the same boxes', () async {
      await _buildCache().write(CachedMenu(menu: _menuFor(woltRef)));
      await _buildCache().pin(woltRef);

      expect(await _buildCache().isPinned(woltRef), isTrue);
    });

    test('pins are held in memory when no pin box is given', () async {
      final cache = HiveMenuCache(openBox: _openTestBox);
      await cache.write(CachedMenu(menu: _menuFor(woltRef)));

      await cache.pin(woltRef);
      expect(await cache.isPinned(woltRef), isTrue);
      await cache.clear();

      expect(await cache.isPinned(woltRef), isFalse);
    });

    test('a pin box that fails to open reads as nothing pinned', () async {
      final cache = HiveMenuCache(
        openBox: _openTestBox,
        openPinBox: () => Future<Box<String>>.error(HiveError('boom')),
      );
      await cache.write(CachedMenu(menu: _menuFor(woltRef)));

      await cache.pin(woltRef);

      expect(await cache.isPinned(woltRef), isFalse);
      expect(await cache.entries(), hasLength(1));
      await expectLater(cache.clear(), completes);
    });

    test('pin on a box that never opens is a no-op', () async {
      final cache = HiveMenuCache(
        openBox: () => Future<Box<String>>.error(HiveError('boom')),
        openPinBox: () => Hive.openBox<String>(_pinBoxName),
      );

      await cache.pin(woltRef);

      expect(await cache.isPinned(woltRef), isFalse);
    });
  });
}
