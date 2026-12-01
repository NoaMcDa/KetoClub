import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/menu.dart';

void main() {
  group('DishOption', () {
    test('tryFrom returns a DishOption for a valid map', () {
      // Arrange
      final json = <String, Object?>{
        'name': 'Choice of side',
        'values': ['Potato purée', 'Green salad'],
      };

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(
        result,
        equals(
          const DishOption(
            name: 'Choice of side',
            values: ['Potato purée', 'Green salad'],
          ),
        ),
      );
    });

    test('tryFrom(x.toJson()) round-trips to an equal DishOption', () {
      // Arrange
      const option = DishOption(name: 'Choice of side', values: ['A', 'B']);

      // Act
      final result = DishOption.tryFrom(option.toJson());

      // Assert
      expect(result, equals(option));
    });

    test('tryFrom returns null when name is missing', () {
      // Arrange
      final json = <String, Object?>{
        'values': <String>['A'],
      };

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when name is empty', () {
      // Arrange
      final json = <String, Object?>{
        'name': '',
        'values': <String>['A'],
      };

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when name is not a String', () {
      // Arrange
      final json = <String, Object?>{
        'name': 1,
        'values': <String>['A'],
      };

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when values is missing', () {
      // Arrange
      final json = <String, Object?>{'name': 'Side'};

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when values is not a List', () {
      // Arrange
      final json = <String, Object?>{'name': 'Side', 'values': 'A'};

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when a value is not a String', () {
      // Arrange
      final json = <String, Object?>{
        'name': 'Side',
        'values': <Object?>['A', 1],
      };

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('== returns false for options differing in values', () {
      // Arrange
      const a = DishOption(name: 'Side', values: ['A']);
      const b = DishOption(name: 'Side', values: ['B']);

      // Act & Assert
      expect(a, isNot(equals(b)));
    });

    test('== returns true for options with equal fields', () {
      // Arrange: built at run time, so == is exercised rather than const
      // canonicalisation.
      final names = <String>['Side', 'Side'];
      final a = DishOption(name: names[0], values: const ['A', 'B']);
      final b = DishOption(name: names[1], values: const ['A', 'B']);

      // Act & Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });
  });

  group('DishOption required and paid (#516)', () {
    test('round-trips required and paid when both are set', () {
      // Arrange
      const option = DishOption(
        name: 'Side',
        values: ['Fries', 'Salad'],
        required: true,
        paid: [true, false],
      );

      // Act
      final result = DishOption.tryFrom(option.toJson());

      // Assert
      expect(result, equals(option));
      expect(result!.required, isTrue);
      expect(result.paid, equals(<bool>[true, false]));
    });

    test('round-trips both fields as null', () {
      // Arrange
      const option = DishOption(name: 'Side', values: ['Fries']);

      // Act
      final result = DishOption.tryFrom(option.toJson());

      // Assert
      expect(result, equals(option));
      expect(result!.required, isNull);
      expect(result.paid, isNull);
    });

    test('toJson always writes required then paid after values', () {
      // Arrange
      const option = DishOption(name: 'Side', values: ['Fries']);

      // Act
      final json = option.toJson();

      // Assert
      expect(
        json.keys.toList(),
        equals(<String>['name', 'values', 'required', 'paid']),
      );
      expect(json['required'], isNull);
      expect(json['paid'], isNull);
    });

    test('reads an entry written before the fields with both null', () {
      // Arrange: the shape every cached menu had before #516.
      final json = <String, Object?>{
        'name': 'Side',
        'values': <Object?>['Fries', 'Salad'],
      };

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(
        result,
        equals(const DishOption(name: 'Side', values: ['Fries', 'Salad'])),
      );
      expect(result!.required, isNull);
      expect(result.paid, isNull);
    });

    test('reads a Menu cached before the fields', () {
      // Arrange: a whole cached menu whose option has no new keys.
      final json = <String, Object?>{
        'venueRef': <String, Object?>{
          'source': 'wolt',
          'platformId': 'v',
        },
        'currency': 'ILS',
        'fetchedAt': '2026-01-01T00:00:00.000Z',
        'categories': <Object?>[
          <String, Object?>{
            'id': 'c',
            'name': 'Mains',
            'dishes': <Object?>[
              <String, Object?>{
                'id': 'd',
                'name': 'Steak',
                'description': '',
                'price': 90.0,
                'options': <Object?>[
                  <String, Object?>{
                    'name': 'Side',
                    'values': <Object?>['Fries'],
                  },
                ],
              },
            ],
          },
        ],
      };

      // Act
      final menu = Menu.tryFrom(json);

      // Assert
      final option = menu!.categories.single.dishes.single.options.single;
      expect(option.required, isNull);
      expect(option.paid, isNull);
    });

    test('a non-bool required reads as null and keeps the entry', () {
      // Arrange
      final json = <String, Object?>{
        'name': 'Side',
        'values': <Object?>['Fries'],
        'required': 'yes',
        'paid': <Object?>[true],
      };

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(result, isNotNull);
      expect(result!.required, isNull);
      expect(result.paid, equals(<bool>[true]));
    });

    test('a paid list holding a non-bool reads as null', () {
      // Arrange
      final json = <String, Object?>{
        'name': 'Side',
        'values': <Object?>['Fries', 'Salad'],
        'required': false,
        'paid': <Object?>[true, 0],
      };

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(result, isNotNull);
      expect(result!.required, isFalse);
      expect(result.paid, isNull);
    });

    test('a paid value that is not a list reads as null', () {
      // Arrange
      final json = <String, Object?>{
        'name': 'Side',
        'values': <Object?>['Fries'],
        'paid': true,
      };

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(result, isNotNull);
      expect(result!.paid, isNull);
    });

    test('a paid list of the wrong length reads as null', () {
      // Arrange
      final json = <String, Object?>{
        'name': 'Side',
        'values': <Object?>['Fries', 'Salad'],
        'paid': <Object?>[true],
      };

      // Act
      final result = DishOption.tryFrom(json);

      // Assert
      expect(result, isNotNull);
      expect(result!.paid, isNull);
    });

    test('== and hashCode tell required and paid apart', () {
      // Arrange: built at run time, so == is exercised rather than const
      // canonicalisation.
      final flags = <bool>[true, false];
      final base = DishOption(
        name: 'Side',
        values: const ['A', 'B'],
        required: flags[0],
        paid: <bool>[flags[0], flags[1]],
      );
      final same = DishOption(
        name: 'Side',
        values: const ['A', 'B'],
        required: flags[0],
        paid: <bool>[flags[0], flags[1]],
      );
      final otherRequired = DishOption(
        name: 'Side',
        values: const ['A', 'B'],
        required: flags[1],
        paid: <bool>[flags[0], flags[1]],
      );
      final otherPaid = DishOption(
        name: 'Side',
        values: const ['A', 'B'],
        required: flags[0],
        paid: <bool>[flags[1], flags[1]],
      );
      final noPaid = DishOption(
        name: 'Side',
        values: const ['A', 'B'],
        required: flags[0],
      );

      // Act & Assert
      expect(base, equals(same));
      expect(base.hashCode, equals(same.hashCode));
      expect(base, isNot(equals(otherRequired)));
      expect(base, isNot(equals(otherPaid)));
      expect(base, isNot(equals(noPaid)));
      expect(noPaid, isNot(equals(base)));
    });

    test('toString names both fields', () {
      // Arrange
      const option = DishOption(
        name: 'Side',
        values: ['A'],
        required: true,
        paid: [false],
      );

      // Act & Assert
      expect(
        option.toString(),
        equals('DishOption(Side: [A], required: true, paid: [false])'),
      );
    });
  });

  group('Dish', () {
    const validJson = <String, Object?>{
      'id': 'dish_1',
      'name': 'Ribeye',
      'description': '300g',
      'price': 45.5,
      'options': <Object?>[],
    };

    test('tryFrom returns a Dish for a valid map', () {
      // Arrange & Act
      final result = Dish.tryFrom(validJson);

      // Assert
      expect(
        result,
        equals(
          const Dish(
            id: 'dish_1',
            name: 'Ribeye',
            description: '300g',
            price: 45.5,
            options: [],
          ),
        ),
      );
    });

    test('tryFrom(x.toJson()) round-trips to an equal Dish', () {
      // Arrange
      const dish = Dish(
        id: 'dish_1',
        name: 'Ribeye',
        description: '300g',
        price: 45.5,
        options: [
          DishOption(name: 'Side', values: ['A', 'B']),
        ],
      );

      // Act
      final result = Dish.tryFrom(dish.toJson());

      // Assert
      expect(result, equals(dish));
    });

    test('tryFrom defaults description to "" when absent', () {
      // Arrange
      final json = <String, Object?>{
        'id': 'dish_1',
        'name': 'Ribeye',
        'price': 45.5,
        'options': <Object?>[],
      };

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result?.description, equals(''));
    });

    test('tryFrom decodes a map with no imageUrl key to a null imageUrl', () {
      // Arrange: a Hive entry written before imageUrl existed.
      final json = <String, Object?>{...validJson}..remove('imageUrl');

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNotNull);
      expect(result?.imageUrl, isNull);
    });

    test('tryFrom decodes a null imageUrl to null', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'imageUrl': null};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result?.imageUrl, isNull);
    });

    test('tryFrom decodes a non-String imageUrl to null, not a failure', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'imageUrl': 7};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNotNull);
      expect(result?.imageUrl, isNull);
    });

    test('tryFrom decodes an empty imageUrl to null', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'imageUrl': ''};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result?.imageUrl, isNull);
    });

    test('tryFrom reads a present imageUrl', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'imageUrl': 'https://example.invalid/dish.jpg',
      };

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result?.imageUrl, equals('https://example.invalid/dish.jpg'));
    });

    test('tryFrom(x.toJson()) round-trips a dish with an imageUrl', () {
      // Arrange
      const dish = Dish(
        id: 'dish_1',
        name: 'Ribeye',
        description: '300g',
        price: 45.5,
        options: [],
        imageUrl: 'https://example.invalid/dish.jpg',
      );

      // Act
      final result = Dish.tryFrom(dish.toJson());

      // Assert
      expect(result, equals(dish));
    });

    test('== returns false when imageUrl differs', () {
      // Arrange
      const a = Dish(
        id: '1',
        name: 'Steak',
        description: '',
        price: 1,
        options: [],
        imageUrl: 'https://example.invalid/a.jpg',
      );
      const b = Dish(
        id: '1',
        name: 'Steak',
        description: '',
        price: 1,
        options: [],
      );

      // Act & Assert
      expect(a, isNot(equals(b)));
    });

    test('tryFrom decodes a map with no page key to a null page', () {
      // Arrange: a Hive entry written before page existed.
      final json = <String, Object?>{...validJson}..remove('page');

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNotNull);
      expect(result?.page, isNull);
    });

    test('tryFrom decodes a null page to null', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'page': null};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNotNull);
      expect(result?.page, isNull);
    });

    test('tryFrom decodes a non-int page to null, not a failure', () {
      for (final raw in <Object?>['2', 2.5, true]) {
        // Arrange
        final json = <String, Object?>{...validJson, 'page': raw};

        // Act
        final result = Dish.tryFrom(json);

        // Assert
        expect(result, isNotNull, reason: 'page: $raw');
        expect(result?.page, isNull, reason: 'page: $raw');
      }
    });

    test('tryFrom decodes a page below 1 to null, not a failure', () {
      for (final raw in <int>[0, -3]) {
        // Arrange
        final json = <String, Object?>{...validJson, 'page': raw};

        // Act
        final result = Dish.tryFrom(json);

        // Assert
        expect(result, isNotNull, reason: 'page: $raw');
        expect(result?.page, isNull, reason: 'page: $raw');
      }
    });

    test('tryFrom reads a present page', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'page': 3};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result?.page, equals(3));
    });

    test('toJson writes the page', () {
      // Arrange
      const dish = Dish(
        id: 'dish_1',
        name: 'Ribeye',
        description: '',
        price: 0,
        options: [],
        page: 2,
      );

      // Act
      final json = dish.toJson();

      // Assert
      expect(json['page'], equals(2));
    });

    test('tryFrom(x.toJson()) round-trips a dish with a page', () {
      // Arrange
      const dish = Dish(
        id: 'dish_1',
        name: 'Ribeye',
        description: '300g',
        price: 45.5,
        options: [],
        page: 2,
      );

      // Act
      final result = Dish.tryFrom(dish.toJson());

      // Assert
      expect(result, equals(dish));
      expect(result?.page, equals(2));
    });

    test('== returns false when page differs', () {
      // Arrange
      const a = Dish(
        id: '1',
        name: 'Steak',
        description: '',
        price: 1,
        options: [],
        page: 1,
      );
      const b = Dish(
        id: '1',
        name: 'Steak',
        description: '',
        price: 1,
        options: [],
        page: 2,
      );

      // Act & Assert
      expect(a, isNot(equals(b)));
    });

    test('equal dishes with the same page share a hashCode', () {
      // Arrange
      const a = Dish(
        id: '1',
        name: 'Steak',
        description: '',
        price: 1,
        options: [],
        page: 2,
      );
      const b = Dish(
        id: '1',
        name: 'Steak',
        description: '',
        price: 1,
        options: [],
        page: 2,
      );

      // Act & Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('tryFrom returns null when id is empty', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'id': ''};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when name is missing', () {
      // Arrange
      final json = <String, Object?>{...validJson}..remove('name');

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when price is negative', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'price': -1.0};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when price is not a number', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'price': '45.5'};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when description is not a String', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'description': 7};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when options is not a List', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'options': 'none'};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when an option is malformed', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'options': <Object?>[
          <String, Object?>{'name': '', 'values': <String>[]},
        ],
      };

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom accepts an integer price', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'price': 45};

      // Act
      final result = Dish.tryFrom(json);

      // Assert
      expect(result?.price, equals(45.0));
    });

    test('== returns true for dishes with equal fields', () {
      // Arrange: built at run time, so == is exercised rather than const
      // canonicalisation.
      final names = <String>['Steak', 'Steak'];
      final a = Dish(
        id: '1',
        name: names[0],
        description: '',
        price: 1,
        options: const [],
      );
      final b = Dish(
        id: '1',
        name: names[1],
        description: '',
        price: 1,
        options: const [],
      );

      // Act & Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });
  });

  group('MenuCategory', () {
    const dishJson = <String, Object?>{
      'id': 'd1',
      'name': 'Ribeye',
      'description': '',
      'price': 10.0,
      'options': <Object?>[],
    };
    const validJson = <String, Object?>{
      'id': 'cat_1',
      'name': 'Steaks',
      'dishes': [dishJson],
    };

    test('tryFrom returns a MenuCategory for a valid map', () {
      // Arrange & Act
      final result = MenuCategory.tryFrom(validJson);

      // Assert
      expect(result?.id, equals('cat_1'));
      expect(result?.name, equals('Steaks'));
      expect(result?.dishes, hasLength(1));
    });

    test('tryFrom(x.toJson()) round-trips to an equal MenuCategory', () {
      // Arrange
      const category = MenuCategory(
        id: 'cat_1',
        name: 'Steaks',
        dishes: [
          Dish(
            id: 'd1',
            name: 'Ribeye',
            description: '',
            price: 10,
            options: [],
          ),
        ],
      );

      // Act
      final result = MenuCategory.tryFrom(category.toJson());

      // Assert
      expect(result, equals(category));
    });

    test('tryFrom returns null when id is missing', () {
      // Arrange
      final json = <String, Object?>{...validJson}..remove('id');

      // Act
      final result = MenuCategory.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when name is empty', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'name': ''};

      // Act
      final result = MenuCategory.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when dishes is not a List', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'dishes': 'none'};

      // Act
      final result = MenuCategory.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when a dish element is not a Map', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'dishes': <Object?>['not a map'],
      };

      // Act
      final result = MenuCategory.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when a dish is malformed', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'dishes': <Object?>[
          <String, Object?>{...dishJson, 'price': -5},
        ],
      };

      // Act
      final result = MenuCategory.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom accepts an empty dish list', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'dishes': <Object?>[]};

      // Act
      final result = MenuCategory.tryFrom(json);

      // Assert
      expect(result?.dishes, isEmpty);
    });
  });

  group('Menu', () {
    const venueRefJson = <String, Object?>{
      'source': 'wolt',
      'platformId': 'v1',
    };
    const dish1 = <String, Object?>{
      'id': 'd1',
      'name': 'Ribeye',
      'description': '',
      'price': 10.0,
      'options': <Object?>[],
    };
    const dish2 = <String, Object?>{
      'id': 'd2',
      'name': 'Salad',
      'description': '',
      'price': 5.0,
      'options': <Object?>[],
    };
    const category1 = <String, Object?>{
      'id': 'c1',
      'name': 'Mains',
      'dishes': [dish1],
    };
    const category2 = <String, Object?>{
      'id': 'c2',
      'name': 'Starters',
      'dishes': [dish2],
    };
    const validJson = <String, Object?>{
      'venueRef': venueRefJson,
      'currency': 'ILS',
      'fetchedAt': '2024-01-01T00:00:00.000Z',
      'categories': [category1, category2],
    };

    test('tryFrom returns a Menu for a valid map', () {
      // Arrange & Act
      final result = Menu.tryFrom(validJson);

      // Assert
      expect(result?.currency, equals('ILS'));
      expect(result?.categories, hasLength(2));
    });

    test('tryFrom(x.toJson()) round-trips to an equal Menu', () {
      // Arrange
      final menu = Menu.tryFrom(validJson)!;

      // Act
      final result = Menu.tryFrom(menu.toJson());

      // Assert
      expect(result, equals(menu));
    });

    test('tryFrom accepts an empty categories list', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'categories': <Object?>[]};

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result?.categories, isEmpty);
      expect(result?.allDishes, isEmpty);
    });

    test('tryFrom returns null when venueRef is not a Map', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'venueRef': 'nope'};

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when venueRef is malformed', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'venueRef': <String, Object?>{'source': 'doordash', 'platformId': 'x'},
      };

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when currency is empty', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'currency': ''};

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when fetchedAt is missing', () {
      // Arrange
      final json = <String, Object?>{...validJson}..remove('fetchedAt');

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when fetchedAt is unparseable', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'fetchedAt': 'not-a-date'};

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when categories is not a List', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'categories': 'none'};

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when a category is malformed', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'categories': <Object?>[
          <String, Object?>{'id': 'c1', 'name': '', 'dishes': <Object?>[]},
        ],
      };

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom decodes a Menu with venueName == null when the key is '
        'absent, not a failure — the shape of every cache entry written '
        'before venueName existed', () {
      // Arrange: validJson deliberately carries no 'venueName' key.
      expect(validJson.containsKey('venueName'), isFalse);

      // Act
      final result = Menu.tryFrom(validJson);

      // Assert
      expect(result, isNotNull);
      expect(result?.venueName, isNull);
    });

    test('tryFrom reads a present venueName', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'venueName': 'Vitrina Lilinblum',
      };

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result?.venueName, equals('Vitrina Lilinblum'));
    });

    test('tryFrom treats an explicit null venueName the same as absent', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'venueName': null};

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result?.venueName, isNull);
    });

    test('tryFrom returns null when venueName is present but not a String', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'venueName': 42};

      // Act
      final result = Menu.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom(x.toJson()) round-trips a Menu carrying a venueName', () {
      // Arrange
      final menu = Menu.tryFrom(<String, Object?>{
        ...validJson,
        'venueName': 'Vitrina Lilinblum',
      })!;

      // Act
      final result = Menu.tryFrom(menu.toJson());

      // Assert
      expect(result, equals(menu));
      expect(result?.venueName, equals('Vitrina Lilinblum'));
    });

    test('== returns false for menus differing only in venueName', () {
      // Arrange
      final a = Menu.tryFrom(validJson)!;
      final b = Menu.tryFrom(<String, Object?>{
        ...validJson,
        'venueName': 'Named Venue',
      })!;

      // Act & Assert
      expect(a, isNot(equals(b)));
    });

    test('allDishes flattens categories, preserving order', () {
      // Arrange
      final menu = Menu.tryFrom(validJson)!;

      // Act
      final result = menu.allDishes.map((dish) => dish.id).toList();

      // Assert
      expect(result, equals(['d1', 'd2']));
    });

    test('categoryNameOf returns the owning category name', () {
      // Arrange
      final menu = Menu.tryFrom(validJson)!;

      // Act
      final result = menu.categoryNameOf('d2');

      // Assert
      expect(result, equals('Starters'));
    });

    test('categoryNameOf returns null when the dish is not in the menu', () {
      // Arrange
      final menu = Menu.tryFrom(validJson)!;

      // Act
      final result = menu.categoryNameOf('missing');

      // Assert
      expect(result, isNull);
    });

    test('== returns true for menus with equal fields', () {
      // Arrange
      final a = Menu.tryFrom(validJson)!;
      final b = Menu.tryFrom(validJson)!;

      // Act & Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('== returns false for menus differing in categories', () {
      // Arrange
      final a = Menu.tryFrom(validJson)!;
      final b = Menu.tryFrom(<String, Object?>{
        ...validJson,
        'categories': [category1],
      })!;

      // Act & Assert
      expect(a, isNot(equals(b)));
    });
  });
}
