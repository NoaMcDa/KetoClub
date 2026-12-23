import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ketoclub/models/dish_facts.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/menu_facts_failure.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/facts/kept_menu_facts_service.dart';
import 'package:ketoclub/services/facts/menu_facts_service.dart';
import 'package:ketoclub/services/storage/menu_facts_cache.dart';

import '../../fakes/fake_clock.dart';
import '../../fakes/fake_connectivity.dart';
import '../../fakes/fake_menu_facts_service.dart';

Menu _menu(String name, {String id = 'd'}) => Menu(
  venueRef: const VenueRef(source: MenuSource.scan, platformId: 'x'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12, 22),
  categories: <MenuCategory>[
    MenuCategory(
      id: 'c',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: id,
          name: name,
          description: '',
          price: 0,
          options: const <DishOption>[],
        ),
      ],
    ),
  ],
);

MenuFactsFailureReason _reasonOf(MenuFactsResult result) =>
    (result as MenuFactsFailed).reason;

void main() {
  late Directory folder;
  late Box<String> box;
  late FakeClock clock;
  late HiveMenuFactsCache cache;
  late FakeMenuFactsService source;
  late FakeConnectivity connectivity;
  late KeptMenuFactsService service;
  final facts = menuFacts({'d': dishFacts()});

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('menu_facts');
    Hive.init(folder.path);
    box = await Hive.openBox<String>('menu_facts');
    clock = FakeClock(DateTime.utc(2026, 12, 22));
    cache = HiveMenuFactsCache(openBox: () async => box, clock: clock);
    source = FakeMenuFactsService(MenuFactsRead(facts));
    connectivity = FakeConnectivity();
    service = KeptMenuFactsService(source, cache, connectivity);
  });

  test('answers keto exactly when its source does (D82)', () {
    expect(service.answersKeto, isFalse);
    source.answersKeto = true;
    expect(service.answersKeto, isTrue);
  });

  tearDown(() async {
    await Hive.close();
    await folder.delete(recursive: true);
  });

  group('KeptMenuFactsService', () {
    test('asks about a menu once: the second time it is offline, without '
        'consent, and still answered', () async {
      final menu = _menu('סטייק');
      await service.factsOf(menu, consentGiven: true);
      connectivity.online = false;

      final again = await service.factsOf(menu, consentGiven: false);

      expect((again as MenuFactsRead).facts, facts);
      expect(source.calls, hasLength(1));
    });

    test('sends nothing without consent, and names a request that got no '
        'answer offline when the device is', () async {
      expect(
        _reasonOf(await service.factsOf(_menu('סטייק'), consentGiven: false)),
        MenuFactsFailureReason.consentWithheld,
      );
      expect(source.calls, isEmpty);
      for (final reason in [
        MenuFactsFailureReason.backendUnreachable,
        MenuFactsFailureReason.timeout,
      ]) {
        source.result = MenuFactsFailed(reason);
        connectivity.online = true;
        expect(
          _reasonOf(await service.factsOf(_menu('סטייק'), consentGiven: true)),
          reason,
        );
        connectivity.online = false;
        expect(
          _reasonOf(await service.factsOf(_menu('סטייק'), consentGiven: true)),
          MenuFactsFailureReason.offline,
        );
      }
      expect(source.calls, hasLength(4));
    });

    test('a menu in a language nothing reads yet is never sent', () async {
      expect(
        _reasonOf(
          await service.factsOf(_menu('Grilled steak'), consentGiven: true),
        ),
        MenuFactsFailureReason.unsupportedLanguage,
      );
      expect(
        _reasonOf(await service.factsOf(_menu('Борщ'), consentGiven: true)),
        MenuFactsFailureReason.otherLanguage,
      );
      expect(source.calls, isEmpty);
    });

    test('a failure is not kept', () async {
      source.result = const MenuFactsFailed(MenuFactsFailureReason.timeout);
      await service.factsOf(_menu('סטייק'), consentGiven: true);

      expect(box.isEmpty, isTrue);
    });

    test('facts kept for the same words under other dish ids are asked for '
        'again', () async {
      await service.factsOf(_menu('סטייק'), consentGiven: true);
      await service.factsOf(_menu('סטייק', id: 'e'), consentGiven: true);

      expect(source.calls, hasLength(2));
    });
  });

  group('HiveMenuFactsCache', () {
    test('keeps facts by the text of the menu', () async {
      await cache.write(_menu('סטייק'), facts);

      expect(await cache.read(_menu('סטייק')), facts);
      expect(await cache.read(_menu('חומוס')), isNull);
    });

    test('an entry that does not read is a miss', () async {
      await cache.write(_menu('סטייק'), facts);
      final key = box.keys.single;
      for (final raw in ['{', '[]', '{"facts": {"schemaVersion": 2}}']) {
        await box.put(key, raw);
        expect(await cache.read(_menu('סטייק')), isNull, reason: raw);
      }
    });

    test('drops the menus kept longest ago past its limit', () async {
      for (var i = 0; i <= menuFactsCacheMaxEntries; i++) {
        await cache.write(_menu('מנה מספר $i'), facts);
        clock.advance(const Duration(minutes: 1));
      }

      expect(box.length, menuFactsCacheTrimTo);
      expect(await cache.read(_menu('מנה מספר 0')), isNull);
      expect(
        await cache.read(_menu('מנה מספר $menuFactsCacheMaxEntries')),
        isA<MenuFacts>(),
      );
    });

    test('a box that cannot be opened keeps nothing and throws '
        'nothing', () async {
      for (final open in <Future<Box<String>> Function()>[
        () async => throw HiveError('broken'),
        () async => throw Exception('no disk'),
      ]) {
        final broken = HiveMenuFactsCache(openBox: open, clock: clock);
        await broken.write(_menu('סטייק'), facts);
        expect(await broken.read(_menu('סטייק')), isNull);
      }
    });

    test('a closed box keeps nothing and throws nothing', () async {
      await box.close();

      await cache.write(_menu('סטייק'), facts);
      expect(await cache.read(_menu('סטייק')), isNull);
    });
  });
}
