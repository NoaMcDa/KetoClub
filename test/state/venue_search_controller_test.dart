import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/storage/menu_cache.dart';
import 'package:ketoclub/services/storage/settings_store.dart';
import 'package:ketoclub/services/storage/visit_history_store.dart';
import 'package:ketoclub/state/venue_search_controller.dart';
import 'package:ketoclub/utils/venue_route.dart';

import '../fakes/fake_clock.dart';
import '../fakes/fake_menu_repository.dart';
import '../fakes/fake_settings_store.dart';
import '../fakes/fake_visit_history_store.dart';

void main() {
  group('VenueSearchController', () {
    late FakeSettingsStore settings;
    late FakeMenuRepository repository;
    late FakeVisitHistoryStore history;
    late VenueSearchController controller;

    setUp(() {
      settings = FakeSettingsStore();
      repository = FakeMenuRepository();
      history = FakeVisitHistoryStore(FakeClock(DateTime.utc(2026)));
      controller = VenueSearchController(
        settings,
        repository,
        visitHistory: history,
      );
    });

    tearDown(() => controller.dispose());

    group('the website field', () {
      test('setInput with a Wolt url resolves to a wolt VenueRef', () {
        // Arrange
        const url = 'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina';

        // Act
        controller.setInput(url);

        // Assert
        expect(
          controller.resolved,
          const VenueRef(source: MenuSource.wolt, platformId: 'vitrina'),
        );
        expect(controller.isInvalid, isFalse);
      });

      test('setInput with a bare slug resolves to MenuSource.wolt', () {
        // Arrange
        const slug = 'vitrina-lilinblum';

        // Act
        controller.setInput(slug);

        // Assert
        expect(controller.resolved?.source, MenuSource.wolt);
        expect(controller.resolved?.platformId, slug);
      });

      test('setInput with a numeric id resolves to MenuSource.tenbis', () {
        // Arrange
        const id = '123456';

        // Act
        controller.setInput(id);

        // Assert
        expect(controller.resolved?.source, MenuSource.tenbis);
        expect(controller.resolved?.platformId, id);
      });

      test('setInput with nonsense sets isInvalid true', () {
        // Arrange
        // A Wolt page that is not a venue: Wolt keeps priority over the
        // website source (D19), so this is unreadable, not a website.
        const nonsense = 'https://wolt.com/en/discovery';

        // Act
        controller.setInput(nonsense);

        // Assert
        expect(controller.resolved, isNull);
        expect(controller.isInvalid, isTrue);
      });

      test('a plain name is never invalid, English, Hebrew or several '
          'words (issue #481)', () {
        for (final name in const [
          'sushi',
          '\u05D7\u05D5\u05DE\u05D5\u05E1',
          'Cafe Noir',
        ]) {
          // Act
          controller.setInput(name);

          // Assert
          expect(controller.resolved, isNull, reason: name);
          expect(controller.isInvalid, isFalse, reason: name);
        }
      });

      test('setInput with empty input is neither resolved nor invalid', () {
        // Act
        controller.setInput('');

        // Assert
        expect(controller.resolved, isNull);
        expect(controller.isInvalid, isFalse);
        expect(controller.input, '');
      });

      test('setInput notifies listeners exactly once per call', () {
        // Arrange
        var notifyCount = 0;

        // Act
        controller
          ..addListener(() => notifyCount++)
          ..setInput('vitrina-lilinblum')
          ..setInput('123456')
          ..setInput('');

        // Assert
        expect(notifyCount, 3);
      });

      test('a bare word no longer resolves as a slug, and is no paste '
          '(issue #169)', () {
        // Act
        controller.setInput('vitrina');

        // Assert: a hyphenated shape is required for a Wolt slug, so a
        // word never reads as a link to open.
        expect(controller.isPaste, isFalse);
        expect(controller.resolved, isNull);
        expect(controller.isInvalid, isFalse);
      });

      test('a pasted link or 10bis id is a paste', () {
        for (final pasted in const [
          'https://wolt.com/en/isr/tel-aviv/restaurant/vitrina',
          '123456',
          'https://www.mezcal.co.il',
        ]) {
          // Act
          controller.setInput(pasted);

          // Assert
          expect(controller.isPaste, isTrue, reason: pasted);
          expect(controller.resolved, isNotNull, reason: pasted);
        }
      });

      test('a pasted website resolves, to be opened', () {
        // Act
        controller.setInput('https://www.mezcal.co.il');

        // Assert
        expect(controller.resolved?.source, MenuSource.website);
        expect(controller.isExplicitLink, isTrue);
        expect(controller.isInvalid, isFalse);
      });

      test('clearSearch empties the field and notifies once', () {
        // Arrange
        var notifyCount = 0;

        // Act
        controller
          ..setInput('https://www.mezcal.co.il')
          ..addListener(() => notifyCount++)
          ..clearSearch();

        // Assert
        expect(controller.input, '');
        expect(controller.resolved, isNull);
        expect(notifyCount, 1);
      });

      test('isExplicitLink is true for a link or id, false for a word', () {
        // Act and assert
        controller.setInput('https://wolt.com/en/isr/tel-aviv/restaurant/v');
        expect(controller.isExplicitLink, isTrue);
        controller.setInput('123456');
        expect(controller.isExplicitLink, isTrue);
        controller.setInput('pizza');
        expect(controller.isExplicitLink, isFalse);
        controller.setInput('vitrina-lilinblum');
        expect(controller.isExplicitLink, isFalse);
        controller.setInput('a/b');
        expect(controller.isExplicitLink, isFalse);
        controller.setInput('');
        expect(controller.isExplicitLink, isFalse);
      });
    });

    group('lastVenue (issue #55)', () {
      test('load leaves lastVenue null when nothing has been opened', () async {
        // Act
        await controller.load();

        // Assert
        expect(controller.lastVenue, isNull);
        expect(controller.lastVenueName, isNull);
      });

      test('load exposes AppSettings.lastVenue and its cached name', () async {
        // Arrange
        const ref = VenueRef(source: MenuSource.wolt, platformId: 'vitrina');
        await settings.write(const AppSettings(lastVenue: ref));
        repository.seedCache(
          CachedMenu(
            menu: Menu(
              venueRef: ref,
              venueName: 'Vitrina',
              currency: 'ILS',
              fetchedAt: DateTime.utc(2026),
              categories: const <MenuCategory>[],
            ),
          ),
        );

        // Act
        await controller.load();

        // Assert
        expect(controller.lastVenue, equals(ref));
        expect(controller.lastVenueName, equals('Vitrina'));
      });

      test('load names an unnamed paste by its first dishes, as Recent '
          'does, and passes no name on (issue #609)', () async {
        // Arrange
        const ref = VenueRef(source: MenuSource.scan, platformId: 'feed');
        await settings.write(const AppSettings(lastVenue: ref));
        repository.seedCache(
          CachedMenu(
            menu: Menu(
              venueRef: ref,
              currency: 'ILS',
              fetchedAt: DateTime.utc(2026),
              categories: const <MenuCategory>[
                MenuCategory(
                  id: 'c',
                  name: 'Pasted menu',
                  dishes: [
                    Dish(
                      id: 'a',
                      name: 'סלט יווני',
                      description: '',
                      price: 0,
                      options: [],
                    ),
                    Dish(
                      id: 'b',
                      name: 'חומוס',
                      description: '',
                      price: 0,
                      options: [],
                    ),
                    Dish(
                      id: 'c',
                      name: 'שניצל',
                      description: '',
                      price: 0,
                      options: [],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );

        // Act
        await controller.load();

        // Assert
        expect(controller.lastVenueName, 'סלט יווני, חומוס…');
        expect(controller.lastVenueHint, const VenueOpenHint());
      });

      test('load names a paste by its dishes without their ingredient '
          'lists (issue #624)', () async {
        // Arrange
        const ref = VenueRef(source: MenuSource.scan, platformId: 'f00d');
        await settings.write(const AppSettings(lastVenue: ref));
        repository.seedCache(
          CachedMenu(
            menu: Menu(
              venueRef: ref,
              currency: 'ILS',
              fetchedAt: DateTime.utc(2026),
              categories: const <MenuCategory>[
                MenuCategory(
                  id: 'c',
                  name: 'Pasted menu',
                  dishes: [
                    Dish(
                      id: 'a',
                      name: 'סלט יווני - עגבניות, מלפפון, פטה, זיתים',
                      description: '',
                      price: 0,
                      options: [],
                    ),
                    Dish(
                      id: 'b',
                      name: 'חומוס עם פיתה, טחינה וחמוצים',
                      description: '',
                      price: 0,
                      options: [],
                    ),
                    Dish(
                      id: 'c',
                      name: 'שניצל',
                      description: '',
                      price: 0,
                      options: [],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );

        // Act
        await controller.load();

        // Assert
        expect(controller.lastVenueName, 'סלט יווני, חומוס עם פיתה…');
      });

      test(
        'load leaves a paste no longer saved unnamed (issue #609)',
        () async {
          // Arrange
          const ref = VenueRef(source: MenuSource.scan, platformId: 'gone');
          await settings.write(const AppSettings(lastVenue: ref));

          // Act
          await controller.load();

          // Assert
          expect(controller.lastVenue, ref);
          expect(controller.lastVenueName, isNull);
        },
      );

      test('load falls back to the slug in words when nothing is cached '
          'for it (#695)', () async {
        // Arrange
        const ref = VenueRef(
          source: MenuSource.wolt,
          platformId: 'bon-bon-hertzliya',
        );
        await settings.write(const AppSettings(lastVenue: ref));

        // Act
        await controller.load();

        // Assert
        expect(controller.lastVenueName, equals('Bon Bon Hertzliya'));
        // The fallback is for showing, never for passing on (issue #312).
        expect(controller.lastVenueHint, const VenueOpenHint());
      });

      test('load names the last venue from the visit history before the '
          'cache, with its city (issue #312)', () async {
        // Arrange
        const ref = VenueRef(source: MenuSource.wolt, platformId: 'vitrina');
        await settings.write(const AppSettings(lastVenue: ref));
        repository.seedCache(
          CachedMenu(
            menu: Menu(
              venueRef: ref,
              venueName: 'Cached Name',
              currency: 'ILS',
              fetchedAt: DateTime.utc(2026),
              categories: const <MenuCategory>[],
            ),
          ),
        );
        history.seed(
          VisitEntry(
            ref: ref,
            name: 'Vitrina',
            city: 'Tel Aviv',
            firstOpenedAt: DateTime.utc(2026),
            lastOpenedAt: DateTime.utc(2026),
            openCount: 1,
          ),
        );

        // Act
        await controller.load();

        // Assert
        expect(controller.lastVenueName, 'Vitrina');
        expect(
          controller.lastVenueHint,
          const VenueOpenHint(name: 'Vitrina', city: 'Tel Aviv'),
        );
      });

      test('load falls back to the cached name when the visit history '
          'names none, keeping the history city (issue #312)', () async {
        // Arrange
        const ref = VenueRef(source: MenuSource.wolt, platformId: 'vitrina');
        await settings.write(const AppSettings(lastVenue: ref));
        repository.seedCache(
          CachedMenu(
            menu: Menu(
              venueRef: ref,
              venueName: 'Cached Name',
              currency: 'ILS',
              fetchedAt: DateTime.utc(2026),
              categories: const <MenuCategory>[],
            ),
          ),
        );
        history.seed(
          VisitEntry(
            ref: ref,
            city: 'Haifa',
            firstOpenedAt: DateTime.utc(2026),
            lastOpenedAt: DateTime.utc(2026),
            openCount: 1,
          ),
        );

        // Act
        await controller.load();

        // Assert
        expect(controller.lastVenueName, 'Cached Name');
        expect(
          controller.lastVenueHint,
          const VenueOpenHint(name: 'Cached Name', city: 'Haifa'),
        );
      });

      test('load notifies listeners exactly once', () async {
        // Arrange
        var notifyCount = 0;
        controller.addListener(() => notifyCount++);

        // Act
        await controller.load();

        // Assert
        expect(notifyCount, 1);
      });

      test('load on a return to Explore keeps what was typed (issue '
          '#233)', () async {
        // Arrange: an address typed, as a user leaves the tab with it.
        controller.setInput('https://www.mezcal.co.il');

        // Act: the screen's load on coming back.
        await controller.load();

        // Assert
        expect(controller.input, 'https://www.mezcal.co.il');
        expect(controller.resolved?.source, MenuSource.website);
      });

      test('load reads no saved place: Explore lists nothing (D61)', () async {
        // Arrange
        await settings.write(
          const AppSettings(
            discoveryPlaceId: 'haifa',
            lastVenue: VenueRef(source: MenuSource.wolt, platformId: 'a-b'),
          ),
        );

        // Act
        await controller.load();

        // Assert: the Continue row still names the venue.
        expect(controller.lastVenue?.platformId, 'a-b');
        expect(controller.lastVenueName, 'A B');
        expect(repository.loadCalls, isEmpty);
      });
    });
  });
}
