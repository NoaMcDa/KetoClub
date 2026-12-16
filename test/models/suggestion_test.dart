import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/models/venue.dart';

Map<String, Object?> _mine([Map<String, Object?> over = const {}]) =>
    <String, Object?>{
      'id': 'c1',
      'kind': 'placeCorrection',
      'status': 'rejected',
      'restaurant': <String, Object?>{
        'source': 'website',
        'platform_id': 'place/osm:node/42',
      },
      'content': <String, Object?>{'name': 'Hamosad Bar', 'city': '  '},
      'created_at': '2026-12-16T09:00:00Z',
      'reviewed_at': '2026-12-17T10:30:00+02:00',
      ...over,
    };

void main() {
  group('SuggestionKind', () {
    test('reads every kind by its wire name, and nothing else', () {
      for (final kind in SuggestionKind.values) {
        expect(SuggestionKind.tryParse(kind.name), kind);
      }
      expect(SuggestionKind.tryParse('restaurantReport'), isNull);
      expect(SuggestionKind.tryParse(null), isNull);
    });
  });

  group('MySuggestion.tryFrom', () {
    test('reads a whole suggestion, times in UTC', () {
      final made = MySuggestion.tryFrom(_mine())!;

      expect(made.id, 'c1');
      expect(made.kind, SuggestionKind.placeCorrection);
      expect(made.status, ContributionStatus.rejected);
      expect(
        made.restaurant,
        const VenueRef(
          source: MenuSource.website,
          platformId: 'place/osm:node/42',
        ),
      );
      expect(made.createdAt, DateTime.utc(2026, 12, 16, 9));
      expect(made.reviewedAt, DateTime.utc(2026, 12, 17, 8, 30));
      expect(made.text('name'), 'Hamosad Bar');
      expect(made.text('city'), isNull, reason: 'blank reads as none');
      expect(made.text('missing'), isNull);
    });

    test('a new restaurant has no restaurant', () {
      final made = MySuggestion.tryFrom(
        _mine(<String, Object?>{'kind': 'newRestaurant', 'restaurant': null}),
      )!;

      expect(made.restaurant, isNull);
      expect(made.reviewedAt, isNotNull);
    });

    test('refuses what is not a suggestion', () {
      for (final broken in <Object?>[
        null,
        'c1',
        _mine(<String, Object?>{'id': ''}),
        _mine(<String, Object?>{'kind': 'restaurantReport'}),
        _mine(<String, Object?>{'status': 'lost'}),
        _mine(<String, Object?>{'content': 'text'}),
        _mine(<String, Object?>{'created_at': 'yesterday'}),
        _mine(<String, Object?>{'reviewed_at': 'later'}),
      ]) {
        expect(MySuggestion.tryFrom(broken), isNull, reason: '$broken');
      }
    });
  });

  group('RestaurantSuggestions.tryFrom', () {
    test('reads the lines, skipping one that does not read, and the flag', () {
      final shown = RestaurantSuggestions.tryFrom(<String, Object?>{
        'waiter_lines': <Object?>[
          <String, Object?>{
            'id': 'c1',
            'dish_id': 'd1',
            'dish_name': 'Entrecote',
            'text': 'Salad instead of fries',
            'author': null,
          },
          <String, Object?>{'id': 'c2', 'dish_id': 'd2'},
        ],
        'outdated': <String, Object?>{
          'count': 1,
          'since': '2026-12-10T08:00:00Z',
        },
      })!;

      expect(shown.waiterLines.single.id, 'c1');
      expect(shown.waiterLines.single.author, isNull);
      expect(shown.outdatedSince, DateTime.utc(2026, 12, 10, 8));
      expect(shown.isEmpty, isFalse);
    });

    test('nothing shown is empty', () {
      final shown = RestaurantSuggestions.tryFrom(<String, Object?>{
        'waiter_lines': <Object?>[],
        'outdated': null,
      })!;

      expect(shown.isEmpty, isTrue);
      expect(RestaurantSuggestions.none.isEmpty, isTrue);
    });

    test('refuses a broken answer', () {
      for (final broken in <Object?>[
        null,
        <String, Object?>{'waiter_lines': 'none'},
        <String, Object?>{'waiter_lines': <Object?>[], 'outdated': 'yes'},
        <String, Object?>{
          'waiter_lines': <Object?>[],
          'outdated': <String, Object?>{'since': 'then'},
        },
      ]) {
        expect(RestaurantSuggestions.tryFrom(broken), isNull);
      }
    });

    test('a line with a non-text author does not read', () {
      expect(
        SuggestedWaiterLine.tryFrom(<String, Object?>{
          'id': 'c1',
          'dish_id': 'd1',
          'dish_name': 'Entrecote',
          'text': 'Salad instead of fries',
          'author': 3,
        }),
        isNull,
      );
    });
  });
}
