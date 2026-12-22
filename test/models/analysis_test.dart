// The wire JSON pinned here byte for byte is written as adjacent string
// literals that concatenate into one compact document; adding whitespace
// between them would change the bytes these tests pin.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';

void main() {
  group('DishVerdict', () {
    test('tryParse returns the verdict whose name matches the wire value', () {
      // Arrange
      const wire = 'modifiable';

      // Act
      final result = DishVerdict.tryParse(wire);

      // Assert
      expect(result, equals(DishVerdict.modifiable));
    });

    test('tryParse returns null for an unknown string', () {
      // Arrange
      const wire = 'unsure';

      // Act
      final result = DishVerdict.tryParse(wire);

      // Assert
      expect(result, isNull);
    });
  });

  group('MenuFilter', () {
    test('tryParse returns the filter whose name matches the wire value', () {
      // Arrange
      const wire = 'greenAndYellow';

      // Act
      final result = MenuFilter.tryParse(wire);

      // Assert
      expect(result, equals(MenuFilter.greenAndYellow));
    });

    test('tryParse returns null for an unknown string', () {
      // Arrange: not one of MenuFilter.values' names.
      const wire = 'purple';

      // Act
      final result = MenuFilter.tryParse(wire);

      // Assert
      expect(result, isNull);
    });

    test('tryParse returns yellowOnly and redOnly — added by issue #29 for '
        "the menu screen's per-verdict counter tiles, additively so an "
        'already-persisted greenAndYellow or all keeps decoding unchanged', () {
      // Act & Assert
      expect(MenuFilter.tryParse('yellowOnly'), MenuFilter.yellowOnly);
      expect(MenuFilter.tryParse('redOnly'), MenuFilter.redOnly);
    });
  });

  group('AnalysedDish', () {
    const modifiableJson = <String, Object?>{
      'dishId': 'd1',
      'name': 'Steak',
      'verdict': 'modifiable',
      'why': 'Comes with fries',
      'modification': 'Ask for a green salad instead of fries',
    };
    const orderAsIsJson = <String, Object?>{
      'dishId': 'd2',
      'name': 'Grilled chicken',
      'verdict': 'orderAsIs',
      'why': 'Plain protein',
      'modification': null,
    };

    test('tryFrom ignores a netCarbsEstimate an older build wrote, and the '
        'dish writes back without it', () {
      for (final figure in <Object?>[8.0, null, 'eight', double.infinity]) {
        // Arrange
        final json = <String, Object?>{
          ...modifiableJson,
          'netCarbsEstimate': figure,
        };

        // Act
        final result = AnalysedDish.tryFrom(json);

        // Assert: the dish is kept and the key is gone.
        expect(result, equals(AnalysedDish.tryFrom(modifiableJson)));
        expect(result!.toJson(), isNot(contains('netCarbsEstimate')));
      }
    });

    test('tryFrom returns an AnalysedDish for a modifiable verdict', () {
      // Arrange & Act
      final result = AnalysedDish.tryFrom(modifiableJson);

      // Assert
      expect(result?.verdict, equals(DishVerdict.modifiable));
      expect(
        result?.modification,
        equals('Ask for a green salad instead of fries'),
      );
    });

    test(
      'tryFrom(x.toJson()) round-trips a modifiable dish to an equal value',
      () {
        // Arrange
        const dish = AnalysedDish(
          dishId: 'd1',
          name: 'Steak',
          verdict: DishVerdict.modifiable,
          why: 'Comes with fries',
          modification: 'Swap fries for salad',
        );

        // Act
        final result = AnalysedDish.tryFrom(dish.toJson());

        // Assert
        expect(result, equals(dish));
      },
    );

    test(
      'tryFrom(x.toJson()) round-trips an orderAsIs dish to an equal value',
      () {
        // Arrange
        const dish = AnalysedDish(
          dishId: 'd2',
          name: 'Grilled chicken',
          verdict: DishVerdict.orderAsIs,
          why: 'Plain protein',
        );

        // Act
        final result = AnalysedDish.tryFrom(dish.toJson());

        // Assert
        expect(result, equals(dish));
      },
    );

    test('tryFrom returns null when dishId is empty', () {
      // Arrange
      final json = <String, Object?>{...orderAsIsJson, 'dishId': ''};

      // Act
      final result = AnalysedDish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when name is missing', () {
      // Arrange
      final json = <String, Object?>{...orderAsIsJson}..remove('name');

      // Act
      final result = AnalysedDish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when verdict is unparseable', () {
      // Arrange
      final json = <String, Object?>{...orderAsIsJson, 'verdict': 'unsure'};

      // Act
      final result = AnalysedDish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when why is empty', () {
      // Arrange
      final json = <String, Object?>{...orderAsIsJson, 'why': ''};

      // Act
      final result = AnalysedDish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when modifiable has no modification', () {
      // Arrange
      final json = <String, Object?>{...modifiableJson, 'modification': null};

      // Act
      final result = AnalysedDish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when modifiable has an empty modification', () {
      // Arrange
      final json = <String, Object?>{...modifiableJson, 'modification': ''};

      // Act
      final result = AnalysedDish.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test(
      'tryFrom returns null when a non-modifiable dish has a modification',
      () {
        // Arrange
        final json = <String, Object?>{
          ...orderAsIsJson,
          'modification': 'Swap something',
        };

        // Act
        final result = AnalysedDish.tryFrom(json);

        // Assert
        expect(result, isNull);
      },
    );

    test('== returns true for dishes with equal fields', () {
      // Arrange
      final a = AnalysedDish.tryFrom(orderAsIsJson);
      final b = AnalysedDish.tryFrom(orderAsIsJson);

      // Act & Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('== returns false for dishes differing in verdict', () {
      // Arrange
      final a = AnalysedDish.tryFrom(orderAsIsJson);
      final b = AnalysedDish.tryFrom(modifiableJson);

      // Act & Assert
      expect(a, isNot(equals(b)));
    });
  });

  group('DishRow', () {
    const dish = Dish(
      id: 'd1',
      name: 'Steak',
      description: '',
      price: 10,
      options: [],
    );
    const analysis = AnalysedDish(
      dishId: 'd1',
      name: 'Steak',
      verdict: DishVerdict.orderAsIs,
      why: 'Plain protein',
    );

    test('== returns true for rows with equal fields', () {
      // Arrange: built at run time, so == is exercised rather than const
      // canonicalisation.
      final categories = <String>['Mains', 'Mains'];
      final a = DishRow(
        dish: dish,
        category: categories[0],
        analysis: analysis,
      );
      final b = DishRow(
        dish: dish,
        category: categories[1],
        analysis: analysis,
      );

      // Act & Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('== returns false for rows differing in category', () {
      // Arrange
      const a = DishRow(dish: dish, category: 'Mains', analysis: analysis);
      const b = DishRow(dish: dish, category: 'Starters', analysis: analysis);

      // Act & Assert
      expect(a, isNot(equals(b)));
    });
  });

  group('RulesEngine', () {
    test('== returns true for engines with the same reason', () {
      // Arrange: built at run time, so == is exercised rather than const
      // canonicalisation.
      final reasons = <MenuAnalysisFailureReason>[
        MenuAnalysisFailureReason.offline,
        MenuAnalysisFailureReason.offline,
      ];
      final a = RulesEngine(reason: reasons[0]);
      final b = RulesEngine(reason: reasons[1]);

      // Act & Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('toJson writes the rules discriminator', () {
      // Arrange
      const engine = RulesEngine(reason: MenuAnalysisFailureReason.timeout);

      // Act
      final result = engine.toJson();

      // Assert
      expect(result, equals({'kind': 'rules', 'reason': 'timeout'}));
    });
  });

  group('MenuAnalysed', () {
    const dishJson = <String, Object?>{
      'dishId': 'd1',
      'name': 'Steak',
      'verdict': 'orderAsIs',
      'why': 'Plain protein',
      'modification': null,
    };
    const ketonEngineJson = <String, Object?>{
      'kind': 'model',
      'model': 'keton',
      'version': '0.4',
    };
    const rulesEngineJson = <String, Object?>{
      'kind': 'rules',
      'reason': 'offline',
    };
    const validJson = <String, Object?>{
      'dishes': [dishJson],
      'unclassified': ['Mystery bowl'],
      'engine': ketonEngineJson,
      'analysedAt': '2024-01-01T00:00:00.000Z',
    };

    test(
      'tryFrom returns a MenuAnalysed for a valid map with a Keton engine',
      () {
        // Arrange & Act
        final result = MenuAnalysed.tryFrom(validJson);

        // Assert
        expect(result?.dishes, hasLength(1));
        expect(result?.unclassified, equals(['Mystery bowl']));
        expect(
          result?.engine,
          equals(const ModelEngine(model: 'keton', version: '0.4')),
        );
      },
    );

    test(
      'tryFrom returns a MenuAnalysed for a valid map with a rules engine',
      () {
        // Arrange
        final json = <String, Object?>{...validJson, 'engine': rulesEngineJson};

        // Act
        final result = MenuAnalysed.tryFrom(json);

        // Assert
        expect(
          result?.engine,
          equals(const RulesEngine(reason: MenuAnalysisFailureReason.offline)),
        );
      },
    );

    for (final retired in ['apiKeyMissing', 'apiKeyRejected']) {
      test('tryFrom returns null for the retired reason $retired: an entry '
          'cached with it is stale and analysed again', () {
        // Arrange
        final json = <String, Object?>{
          ...validJson,
          'engine': <String, Object?>{'kind': 'rules', 'reason': retired},
        };

        // Act
        final result = MenuAnalysed.tryFrom(json);

        // Assert
        expect(result, isNull);
      });
    }

    test('tryFrom returns null for an analysis stamped by a language model '
        'before D32: it is stale and analysed again', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'engine': <String, Object?>{'kind': 'llm', 'model': 'any'},
      };

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom still returns null for a reason it never knew', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'engine': <String, Object?>{'kind': 'rules', 'reason': 'sunspots'},
      };

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom(x.toJson()) round-trips to an equal MenuAnalysed', () {
      // Arrange
      final analysed = MenuAnalysed.tryFrom(validJson)!;

      // Act
      final result = MenuAnalysed.tryFrom(analysed.toJson());

      // Assert
      expect(result, equals(analysed));
    });

    test('tryFrom(x.toJson()) round-trips a result with a rules engine', () {
      // Arrange
      final analysed = MenuAnalysed.tryFrom(<String, Object?>{
        ...validJson,
        'engine': rulesEngineJson,
      })!;

      // Act
      final result = MenuAnalysed.tryFrom(analysed.toJson());

      // Assert
      expect(result, equals(analysed));
    });

    test('tryFrom returns null when dishes is not a List', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'dishes': 'none'};

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when a dish is malformed', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'dishes': <Object?>[
          <String, Object?>{...dishJson, 'why': ''},
        ],
      };

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when unclassified contains a non-String', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'unclassified': <Object?>[1],
      };

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when engine is not a Map', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'engine': 'model'};

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when engine has an unknown kind', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'engine': <String, Object?>{'kind': 'guess'},
      };

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when a rules engine reason is unknown', () {
      // Arrange
      final json = <String, Object?>{
        ...validJson,
        'engine': <String, Object?>{'kind': 'rules', 'reason': 'mystery'},
      };

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom returns null when analysedAt is unparseable', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'analysedAt': 'never'};

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result, isNull);
    });

    test('tryFrom accepts empty dishes when unclassified is not empty', () {
      // Arrange
      final json = <String, Object?>{...validJson, 'dishes': <Object?>[]};

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result?.dishes, isEmpty);
      expect(result?.unclassified, isNotEmpty);
    });

    test('copyWithEngine replaces only the engine', () {
      // Arrange
      final analysed = MenuAnalysed.tryFrom(validJson)!;
      const newEngine = RulesEngine(
        reason: MenuAnalysisFailureReason.rateLimited,
      );

      // Act
      final result = analysed.copyWithEngine(newEngine);

      // Assert
      expect(result.engine, equals(newEngine));
      expect(result.dishes, equals(analysed.dishes));
      expect(result.unclassified, equals(analysed.unclassified));
      expect(result.analysedAt, equals(analysed.analysedAt));
    });

    test('== returns true for results with equal fields', () {
      // Arrange
      final a = MenuAnalysed.tryFrom(validJson);
      final b = MenuAnalysed.tryFrom(validJson);

      // Act & Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('== returns false for results differing in engine', () {
      // Arrange
      final a = MenuAnalysed.tryFrom(validJson);
      final b = MenuAnalysed.tryFrom(<String, Object?>{
        ...validJson,
        'engine': rulesEngineJson,
      });

      // Act & Assert
      expect(a, isNot(equals(b)));
    });

    group('options (issue #57)', () {
      const optionsJson = <String, Object?>{
        'netCarbLimitGrams': 9,
        'dietaryConstraints': ['dairy-free'],
      };
      const snapshot = AnalysisOptionsSnapshot(
        netCarbLimitGrams: 9,
        dietaryConstraints: ['dairy-free'],
      );

      test('tryFrom reads a recorded options snapshot', () {
        // Arrange
        final json = <String, Object?>{...validJson, 'options': optionsJson};

        // Act
        final result = MenuAnalysed.tryFrom(json);

        // Assert
        expect(result?.options, equals(snapshot));
      });

      test('tryFrom reads a result cached before issue #57, with no '
          'options key, as null options rather than rejecting it', () {
        // Act
        final result = MenuAnalysed.tryFrom(validJson);

        // Assert
        expect(result, isNotNull);
        expect(result!.options, isNull);
      });

      test('tryFrom reads an explicit null options as null', () {
        // Arrange
        final json = <String, Object?>{...validJson, 'options': null};

        // Act
        final result = MenuAnalysed.tryFrom(json);

        // Assert
        expect(result, isNotNull);
        expect(result!.options, isNull);
      });

      test('tryFrom returns null when options is not a map', () {
        // Arrange
        final json = <String, Object?>{...validJson, 'options': 'six'};

        // Act & Assert
        expect(MenuAnalysed.tryFrom(json), isNull);
      });

      test('tryFrom returns null when options is a malformed map', () {
        // Arrange
        final json = <String, Object?>{
          ...validJson,
          'options': <String, Object?>{'netCarbLimitGrams': 'six'},
        };

        // Act & Assert
        expect(MenuAnalysed.tryFrom(json), isNull);
      });

      test('tryFrom(x.toJson()) round-trips a result with options', () {
        // Arrange
        final analysed = MenuAnalysed.tryFrom({
          ...validJson,
          'options': optionsJson,
        })!;

        // Act
        final result = MenuAnalysed.tryFrom(analysed.toJson());

        // Assert
        expect(result, equals(analysed));
        expect(result!.options, equals(snapshot));
      });

      test('copyWithEngine keeps the options', () {
        // Arrange
        final analysed = MenuAnalysed.tryFrom({
          ...validJson,
          'options': optionsJson,
        })!;

        // Act
        final result = analysed.copyWithEngine(
          const RulesEngine(reason: MenuAnalysisFailureReason.offline),
        );

        // Assert
        expect(result.options, equals(snapshot));
      });

      test('== returns false for results differing only in options', () {
        // Arrange
        final a = MenuAnalysed.tryFrom(validJson)!;
        final b = MenuAnalysed.tryFrom({...validJson, 'options': optionsJson})!;

        // Act & Assert
        expect(a, isNot(equals(b)));
      });
    });
  });

  group('AnalysisOptionsSnapshot', () {
    test('defaults to no dietary constraints', () {
      // Arrange
      const snapshot = AnalysisOptionsSnapshot(netCarbLimitGrams: 6);

      // Assert
      expect(snapshot.dietaryConstraints, isEmpty);
    });

    test('tryFrom(x.toJson()) round-trips a snapshot', () {
      // Arrange
      const snapshot = AnalysisOptionsSnapshot(
        netCarbLimitGrams: 12,
        dietaryConstraints: ['seed-oil free', 'carnivore'],
      );

      // Act
      final result = AnalysisOptionsSnapshot.tryFrom(snapshot.toJson());

      // Assert
      expect(result, equals(snapshot));
    });

    test('tryFrom reads a missing dietaryConstraints as none', () {
      // Act
      final result = AnalysisOptionsSnapshot.tryFrom(<String, Object?>{
        'netCarbLimitGrams': 6,
      });

      // Assert
      expect(
        result,
        equals(const AnalysisOptionsSnapshot(netCarbLimitGrams: 6)),
      );
    });

    test('tryFrom returns null when netCarbLimitGrams is missing', () {
      // Act & Assert
      expect(AnalysisOptionsSnapshot.tryFrom(<String, Object?>{}), isNull);
    });

    test('tryFrom returns null when netCarbLimitGrams is not an int', () {
      // Act & Assert
      expect(
        AnalysisOptionsSnapshot.tryFrom(<String, Object?>{
          'netCarbLimitGrams': 6.5,
        }),
        isNull,
      );
    });

    test('tryFrom returns null when dietaryConstraints is not a list', () {
      // Act & Assert
      expect(
        AnalysisOptionsSnapshot.tryFrom(<String, Object?>{
          'netCarbLimitGrams': 6,
          'dietaryConstraints': 'dairy-free',
        }),
        isNull,
      );
    });

    test('tryFrom returns null when a dietary constraint is not a '
        'string', () {
      // Act & Assert
      expect(
        AnalysisOptionsSnapshot.tryFrom(<String, Object?>{
          'netCarbLimitGrams': 6,
          'dietaryConstraints': <Object?>['dairy-free', 3],
        }),
        isNull,
      );
    });

    test('== compares the limit and the constraints element-wise', () {
      // Arrange
      const a = AnalysisOptionsSnapshot(
        netCarbLimitGrams: 6,
        dietaryConstraints: ['dairy-free'],
      );
      const b = AnalysisOptionsSnapshot(
        netCarbLimitGrams: 6,
        dietaryConstraints: ['dairy-free'],
      );
      const differentLimit = AnalysisOptionsSnapshot(
        netCarbLimitGrams: 7,
        dietaryConstraints: ['dairy-free'],
      );
      const differentLength = AnalysisOptionsSnapshot(
        netCarbLimitGrams: 6,
        dietaryConstraints: ['dairy-free', 'carnivore'],
      );
      const differentConstraint = AnalysisOptionsSnapshot(
        netCarbLimitGrams: 6,
        dietaryConstraints: ['carnivore'],
      );

      // Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(differentLimit)));
      expect(a, isNot(equals(differentLength)));
      expect(a, isNot(equals(differentConstraint)));
    });
  });

  group('MenuAnalysisFailed', () {
    test('toJson writes the reason and detail', () {
      // Arrange
      const failure = MenuAnalysisFailed(
        reason: MenuAnalysisFailureReason.badResponse,
        detail: 'HTTP 500',
      );

      // Act
      final result = failure.toJson();

      // Assert
      expect(result, equals({'reason': 'badResponse', 'detail': 'HTTP 500'}));
    });

    test('== returns true for failures with equal fields', () {
      // Arrange: built at run time, so == is exercised rather than const
      // canonicalisation.
      final reasons = <MenuAnalysisFailureReason>[
        MenuAnalysisFailureReason.backendUnreachable,
        MenuAnalysisFailureReason.backendUnreachable,
      ];
      final a = MenuAnalysisFailed(reason: reasons[0]);
      final b = MenuAnalysisFailed(reason: reasons[1]);

      // Act & Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('== returns false for failures differing in detail', () {
      // Arrange
      const a = MenuAnalysisFailed(
        reason: MenuAnalysisFailureReason.badResponse,
        detail: 'HTTP 500',
      );
      const b = MenuAnalysisFailed(
        reason: MenuAnalysisFailureReason.badResponse,
        detail: 'HTTP 502',
      );

      // Act & Assert
      expect(a, isNot(equals(b)));
    });
  });

  group('MenuAnalysis (sealed)', () {
    test('a switch over MenuAnalysis needs no fallback branch', () {
      // Arrange
      const MenuAnalysis analysis = MenuAnalysisFailed(
        reason: MenuAnalysisFailureReason.offline,
      );

      // Act
      //
      // Exhaustive: MenuAnalysis is sealed over exactly MenuAnalysed and
      // MenuAnalysisFailed, so the analyzer proves this switch covers every
      // case at compile time. Deleting either case below, or adding a new
      // MenuAnalysis subclass without a case for it, fails the build with
      // "non_exhaustive_switch_statement" rather than failing at runtime.
      final kind = switch (analysis) {
        MenuAnalysed() => 'analysed',
        MenuAnalysisFailed() => 'failed',
      };

      // Assert
      expect(kind, equals('failed'));
    });
  });

  group('AnalysisEngine (sealed)', () {
    test('a switch over AnalysisEngine needs no fallback branch', () {
      // Arrange
      const AnalysisEngine engine = ModelEngine(model: 'keton', version: '0.4');

      // Act
      //
      // Exhaustive: AnalysisEngine is sealed over exactly RulesEngine,
      // ModelEngine and FactsEngine, so the analyzer proves this switch
      // covers every case at compile time; a missing case fails the build,
      // not a test run.
      final kind = switch (engine) {
        RulesEngine() => 'rules',
        ModelEngine() => 'model',
        FactsEngine() => 'facts',
      };

      // Assert
      expect(kind, equals('model'));
    });
  });

  // ---------------------------------------------------------------------------
  // HiddenCarb (issue #213)
  // ---------------------------------------------------------------------------

  group('HiddenCarbCertainty', () {
    test('tryParse returns suspected for the wire value "suspected"', () {
      expect(
        HiddenCarbCertainty.tryParse('suspected'),
        equals(HiddenCarbCertainty.suspected),
      );
    });

    test('tryParse returns likely for the wire value "likely"', () {
      expect(
        HiddenCarbCertainty.tryParse('likely'),
        equals(HiddenCarbCertainty.likely),
      );
    });

    test('tryParse returns null for an unknown string', () {
      expect(HiddenCarbCertainty.tryParse('unknown'), isNull);
    });
  });

  group('HiddenCarb', () {
    const validJson = <String, Object?>{
      'source': 'house dressing',
      'certainty': 'suspected',
      'waiterQuestion': 'Is the dressing sugar-free?',
    };

    test('tryFrom returns a HiddenCarb for a valid map', () {
      // Act
      final result = HiddenCarb.tryFrom(validJson);

      // Assert
      expect(result, isNotNull);
      expect(result!.source, equals('house dressing'));
      expect(result.certainty, equals(HiddenCarbCertainty.suspected));
      expect(result.waiterQuestion, equals('Is the dressing sugar-free?'));
    });

    test('tryFrom(x.toJson()) round-trips to an equal HiddenCarb', () {
      // Arrange
      const flag = HiddenCarb(
        source: 'teriyaki glaze',
        certainty: HiddenCarbCertainty.likely,
        waiterQuestion: 'Is the glaze without honey?',
      );

      // Act
      final result = HiddenCarb.tryFrom(flag.toJson());

      // Assert
      expect(result, equals(flag));
    });

    test('tryFrom returns null when source is blank', () {
      final json = <String, Object?>{...validJson, 'source': '  '};
      expect(HiddenCarb.tryFrom(json), isNull);
    });

    test('tryFrom returns null when certainty is unknown', () {
      final json = <String, Object?>{...validJson, 'certainty': 'maybe'};
      expect(HiddenCarb.tryFrom(json), isNull);
    });

    test('tryFrom returns null when waiterQuestion is blank', () {
      final json = <String, Object?>{...validJson, 'waiterQuestion': ''};
      expect(HiddenCarb.tryFrom(json), isNull);
    });

    test('tryFrom returns null when source is missing', () {
      final json = <String, Object?>{...validJson}..remove('source');
      expect(HiddenCarb.tryFrom(json), isNull);
    });

    test('== and hashCode compare all three fields', () {
      const a = HiddenCarb(
        source: 'house dressing',
        certainty: HiddenCarbCertainty.suspected,
        waiterQuestion: 'Is the dressing sugar-free?',
      );
      const b = HiddenCarb(
        source: 'house dressing',
        certainty: HiddenCarbCertainty.suspected,
        waiterQuestion: 'Is the dressing sugar-free?',
      );
      const c = HiddenCarb(
        source: 'teriyaki glaze',
        certainty: HiddenCarbCertainty.likely,
        waiterQuestion: 'Glaze without honey?',
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  group('AnalysedDish with hiddenCarbs (issue #213)', () {
    const dishWithFlagJson = <String, Object?>{
      'dishId': 'd10',
      'name': 'Grilled salmon',
      'verdict': 'modifiable',
      'why': 'House glaze',
      'modification': 'Ask for the glaze on the side',
      'hiddenCarbs': [
        <String, Object?>{
          'source': 'house glaze',
          'certainty': 'likely',
          'waiterQuestion': 'Is the glaze without sugar?',
        },
      ],
    };

    test('tryFrom reads hiddenCarbs when present', () {
      // Act
      final result = AnalysedDish.tryFrom(dishWithFlagJson);

      // Assert
      expect(result?.hiddenCarbs, hasLength(1));
      expect(result?.hiddenCarbs.first.source, equals('house glaze'));
    });

    test('tryFrom reads absent hiddenCarbs as empty list', () {
      // Arrange — no hiddenCarbs key (pre-issue-#213 cache entry)
      const json = <String, Object?>{
        'dishId': 'd2',
        'name': 'Grilled chicken',
        'verdict': 'orderAsIs',
        'why': 'Plain protein',
        'modification': null,
      };

      // Act
      final result = AnalysedDish.tryFrom(json);

      // Assert
      expect(result, isNotNull);
      expect(result!.hiddenCarbs, isEmpty);
    });

    test('tryFrom drops a malformed entry in hiddenCarbs silently', () {
      // Arrange — one valid entry and one missing the source
      final json = <String, Object?>{
        ...dishWithFlagJson,
        'hiddenCarbs': <Object?>[
          <String, Object?>{
            'certainty': 'likely',
            'waiterQuestion': 'Sugar-free?',
          },
          <String, Object?>{
            'source': 'house glaze',
            'certainty': 'likely',
            'waiterQuestion': 'Is the glaze without sugar?',
          },
        ],
      };

      // Act
      final result = AnalysedDish.tryFrom(json);

      // Assert — only the valid entry survives
      expect(result, isNotNull);
      expect(result!.hiddenCarbs, hasLength(1));
      expect(result.hiddenCarbs.first.source, equals('house glaze'));
    });

    test('tryFrom(x.toJson()) round-trips a dish with hidden carbs', () {
      // Arrange
      final dish = AnalysedDish.tryFrom(dishWithFlagJson)!;

      // Act
      final result = AnalysedDish.tryFrom(dish.toJson());

      // Assert
      expect(result, equals(dish));
      expect(result!.hiddenCarbs, equals(dish.hiddenCarbs));
    });

    test('== accounts for hiddenCarbs list', () {
      final a = AnalysedDish.tryFrom(dishWithFlagJson)!;
      final b = AnalysedDish.tryFrom(dishWithFlagJson)!;
      const noFlags = AnalysedDish(
        dishId: 'd10',
        name: 'Grilled salmon',
        verdict: DishVerdict.modifiable,
        why: 'House glaze',
        modification: 'Ask for the glaze on the side',
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(noFlags)));
    });
  });

  group('MenuAnalysed schemaVersion (issue #213)', () {
    const ketonEngineJson = <String, Object?>{
      'kind': 'model',
      'model': 'keton',
      'version': '0.4',
    };
    const baseJson = <String, Object?>{
      'dishes': <Object?>[],
      'unclassified': <Object?>[],
      'engine': ketonEngineJson,
      'analysedAt': '2024-01-01T00:00:00.000Z',
    };

    test('tryFrom reads an absent schemaVersion as 0', () {
      // Act
      final result = MenuAnalysed.tryFrom(baseJson);

      // Assert
      expect(result, isNotNull);
      expect(result!.schemaVersion, equals(0));
    });

    test('tryFrom reads an explicit schemaVersion of 1', () {
      // Arrange
      final json = <String, Object?>{...baseJson, 'schemaVersion': 1};

      // Act
      final result = MenuAnalysed.tryFrom(json);

      // Assert
      expect(result?.schemaVersion, equals(1));
    });

    test('toJson always emits schemaVersion', () {
      // Arrange
      final json = <String, Object?>{...baseJson, 'schemaVersion': 1};
      final analysed = MenuAnalysed.tryFrom(json)!;

      // Act
      final serialised = analysed.toJson();

      // Assert
      expect(serialised.containsKey('schemaVersion'), isTrue);
      expect(serialised['schemaVersion'], equals(1));
    });

    test('toJson emits schemaVersion 0 when default', () {
      // Act
      final analysed = MenuAnalysed.tryFrom(baseJson)!;
      final serialised = analysed.toJson();

      // Assert
      expect(serialised.containsKey('schemaVersion'), isTrue);
      expect(serialised['schemaVersion'], equals(0));
    });

    test('tryFrom(x.toJson()) round-trips schemaVersion', () {
      // Arrange
      final json = <String, Object?>{...baseJson, 'schemaVersion': 1};
      final analysed = MenuAnalysed.tryFrom(json)!;

      // Act
      final result = MenuAnalysed.tryFrom(analysed.toJson());

      // Assert
      expect(result?.schemaVersion, equals(1));
    });

    test('== accounts for schemaVersion', () {
      final a = MenuAnalysed.tryFrom(baseJson)!; // schemaVersion = 0
      final b = MenuAnalysed.tryFrom(<String, Object?>{
        ...baseJson,
        'schemaVersion': 1,
      })!;

      expect(a, isNot(equals(b)));
    });
  });

  // ---------------------------------------------------------------------------
  // Keton: the model engine stamp and five optional dish fields (#514)
  // ---------------------------------------------------------------------------

  group('ModelEngine (issue #514)', () {
    const ketonJson = <String, Object?>{
      'kind': 'model',
      'model': 'keton',
      'version': '0.4',
    };
    Map<String, Object?> analysisWith(Map<String, Object?> engine) =>
        <String, Object?>{
          'dishes': <Object?>[],
          'unclassified': <Object?>[],
          'engine': engine,
          'analysedAt': '2024-01-01T00:00:00.000Z',
        };

    test('toJson writes kind, model and version in that order', () {
      // Act
      final json = const ModelEngine(model: 'keton', version: '0.4').toJson();

      // Assert
      expect(json.keys, orderedEquals(['kind', 'model', 'version']));
      expect(json, equals(ketonJson));
    });

    test('an analysis stamped ModelEngine round-trips', () {
      // Arrange
      final analysed = MenuAnalysed.tryFrom(analysisWith(ketonJson))!;

      // Act
      final again = MenuAnalysed.tryFrom(
        jsonDecode(jsonEncode(analysed.toJson())) as Map<String, Object?>,
      );

      // Assert
      expect(
        analysed.engine,
        equals(const ModelEngine(model: 'keton', version: '0.4')),
      );
      expect(again, equals(analysed));
      expect(again!.toJson()['engine'], equals(ketonJson));
    });

    for (final key in ['model', 'version']) {
      test('a missing $key reads the analysis as null', () {
        final engine = Map<String, Object?>.of(ketonJson)..remove(key);
        expect(MenuAnalysed.tryFrom(analysisWith(engine)), isNull);
      });

      test('an empty $key reads the analysis as null', () {
        final engine = <String, Object?>{...ketonJson, key: ''};
        expect(MenuAnalysed.tryFrom(analysisWith(engine)), isNull);
      });

      test('a non-string $key reads the analysis as null', () {
        final engine = <String, Object?>{...ketonJson, key: 4};
        expect(MenuAnalysed.tryFrom(analysisWith(engine)), isNull);
      });
    }

    test('== and hashCode compare model and version', () {
      // Arrange: built at run time, so == is exercised rather than const
      // canonicalisation.
      final parts = <String>['keton', '0.4', '0.5'];
      final a = ModelEngine(model: parts[0], version: parts[1]);
      final b = ModelEngine(model: parts[0], version: parts[1]);
      final c = ModelEngine(model: parts[0], version: parts[2]);

      // Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
      expect(
        a,
        isNot(equals(const ModelEngine(model: 'other', version: '0.4'))),
      );
      expect(a.toString(), equals('ModelEngine(keton 0.4)'));
    });

    test('displayName upper-cases the first letter of the model and '
        'nothing else (issue #528)', () {
      // Arrange
      const keton = ModelEngine(model: 'keton', version: '0.4');
      const mixed = ModelEngine(model: 'ketoNet', version: '1');
      const single = ModelEngine(model: 'k', version: '1');

      // Act & Assert
      expect(keton.displayName, equals('Keton'));
      expect(mixed.displayName, equals('KetoNet'));
      expect(single.displayName, equals('K'));
    });
  });

  group('AnalysisEngine predicates (issue #518)', () {
    const rules = RulesEngine(reason: MenuAnalysisFailureReason.offline);
    const keton = ModelEngine(model: 'keton', version: '0.4');

    test('countsAsAnalysis: a Keton result counts, rules not', () {
      expect(rules.countsAsAnalysis, isFalse);
      expect(keton.countsAsAnalysis, isTrue);
    });
  });

  group('AnalysedDish Keton fields (issue #514)', () {
    // The same string is pinned in backend/tests/test_keto_models.py: Dart
    // and Python must write these bytes for this dish.
    const ketonDishWire =
        '{"dishId":"d7","name":"Grilled salmon","verdict":"modifiable",'
        '"why":"Comes with rice","modification":"Swap the rice for salad",'
        '"hiddenCarbs":[],"ruleCode":"carb_side",'
        '"facts":["fish","rice"],"flags":["side_swap"],"confidence":0.87,'
        '"unsure":true}';
    const plainDishWire =
        '{"dishId":"d1","name":"Steak","verdict":"orderAsIs",'
        '"why":"Plain protein","modification":null,"hiddenCarbs":[]}';
    Map<String, Object?> decode(String wire) =>
        jsonDecode(wire) as Map<String, Object?>;

    test('a dish without the five keys writes back byte-identical', () {
      // Act
      final dish = AnalysedDish.tryFrom(decode(plainDishWire))!;

      // Assert
      expect(jsonEncode(dish.toJson()), equals(plainDishWire));
      expect(dish.ruleCode, isNull);
      expect(dish.facts, isNull);
      expect(dish.flags, isNull);
      expect(dish.confidence, isNull);
      expect(dish.unsure, isNull);
    });

    test('a dish with all five round-trips byte for byte', () {
      // Act
      final dish = AnalysedDish.tryFrom(decode(ketonDishWire))!;

      // Assert
      expect(dish.ruleCode, equals('carb_side'));
      expect(dish.facts, equals(['fish', 'rice']));
      expect(dish.flags, equals(['side_swap']));
      expect(dish.confidence, equals(0.87));
      expect(dish.unsure, isTrue);
      expect(jsonEncode(dish.toJson()), equals(ketonDishWire));
    });

    test('a dish built in Dart writes the shared bytes', () {
      // Arrange
      const dish = AnalysedDish(
        dishId: 'd7',
        name: 'Grilled salmon',
        verdict: DishVerdict.modifiable,
        why: 'Comes with rice',
        modification: 'Swap the rice for salad',
        ruleCode: 'carb_side',
        facts: ['fish', 'rice'],
        flags: ['side_swap'],
        confidence: 0.87,
        unsure: true,
      );

      // Act & Assert
      expect(jsonEncode(dish.toJson()), equals(ketonDishWire));
    });

    test('only the keys that are set are written, in the fixed order', () {
      // Arrange
      const dish = AnalysedDish(
        dishId: 'd1',
        name: 'Steak',
        verdict: DishVerdict.orderAsIs,
        why: 'Plain protein',
        flags: <String>[],
        unsure: false,
      );

      // Act
      final keys = dish.toJson().keys.toList();

      // Assert
      expect(keys.sublist(keys.indexOf('hiddenCarbs')), [
        'hiddenCarbs',
        'flags',
        'unsure',
      ]);
    });

    final malformed = <String, Object?>{
      'ruleCode': '',
      'facts': ['fish', 3],
      'flags': 'side_swap',
      'confidence': 1.5,
      'unsure': 'yes',
    };
    for (final entry in malformed.entries) {
      test('a malformed ${entry.key} reads as null and keeps the dish', () {
        // Arrange
        final json = <String, Object?>{
          ...decode(ketonDishWire),
          entry.key: entry.value,
        };

        // Act
        final dish = AnalysedDish.tryFrom(json);

        // Assert
        expect(dish, isNotNull);
        expect(dish!.toJson().containsKey(entry.key), isFalse);
        expect(dish.verdict, equals(DishVerdict.modifiable));
      });
    }

    for (final bad in <Object?>[-0.1, '0.5', double.nan, true]) {
      final label = bad is String ? 'the string "$bad"' : '$bad';
      test('a confidence of $label reads as null', () {
        final json = <String, Object?>{
          ...decode(ketonDishWire),
          'confidence': bad,
        };
        expect(AnalysedDish.tryFrom(json)!.confidence, isNull);
      });
    }

    test('an integer confidence reads as a double', () {
      final json = <String, Object?>{...decode(ketonDishWire), 'confidence': 1};
      expect(AnalysedDish.tryFrom(json)!.confidence, equals(1.0));
    });

    test('== and hashCode include the five fields', () {
      // Arrange
      final a = AnalysedDish.tryFrom(decode(ketonDishWire))!;
      final b = AnalysedDish.tryFrom(decode(ketonDishWire))!;
      final variants = <String, Object?>{
        'ruleCode': 'other',
        'facts': ['fish'],
        'flags': <Object?>[],
        'confidence': 0.5,
        'unsure': false,
      };

      // Assert
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      for (final variant in variants.entries) {
        final other = AnalysedDish.tryFrom(<String, Object?>{
          ...decode(ketonDishWire),
          variant.key: variant.value,
        });
        expect(other, isNot(equals(a)), reason: variant.key);
        final absent = Map<String, Object?>.of(decode(ketonDishWire))
          ..remove(variant.key);
        expect(
          AnalysedDish.tryFrom(absent),
          isNot(equals(a)),
          reason: '${variant.key} absent',
        );
      }
    });
  });

  group('AnalysedDish.whyByLanguage (issue #601)', () {
    // The same string is pinned in backend/tests/test_keto_models.py: the
    // map sits right after `why`, in the order it was written.
    const reasonsDishWire =
        '{"dishId":"d8","name":"פסטה ברוטב","verdict":"nonKeto",'
        '"why":"מבוססת על פסטה","whyByLanguage":{"en":"Based on פסטה",'
        '"he":"מבוססת על פסטה"},"modification":null,"hiddenCarbs":[],'
        '"ruleCode":"R1"}';
    Map<String, Object?> decode(String wire) =>
        jsonDecode(wire) as Map<String, Object?>;
    const reasons = <String, String>{
      'en': 'Based on פסטה',
      'he': 'מבוססת על פסטה',
    };

    test('a dish with its reasons round-trips byte for byte', () {
      // Act
      final dish = AnalysedDish.tryFrom(decode(reasonsDishWire))!;

      // Assert
      expect(dish.whyByLanguage, equals(reasons));
      expect(jsonEncode(dish.toJson()), equals(reasonsDishWire));
    });

    test('a dish built in Dart writes the shared bytes', () {
      // Arrange
      const dish = AnalysedDish(
        dishId: 'd8',
        name: 'פסטה ברוטב',
        verdict: DishVerdict.nonKeto,
        why: 'מבוססת על פסטה',
        whyByLanguage: reasons,
        ruleCode: 'R1',
      );

      // Act & Assert
      expect(jsonEncode(dish.toJson()), equals(reasonsDishWire));
    });

    test('a dish without reasons per language writes no key', () {
      // Arrange
      const dish = AnalysedDish(
        dishId: 'd1',
        name: 'Steak',
        verdict: DishVerdict.orderAsIs,
        why: 'Plain protein',
      );

      // Act & Assert
      expect(dish.toJson().containsKey('whyByLanguage'), isFalse);
      expect(AnalysedDish.tryFrom(dish.toJson())!.whyByLanguage, isNull);
    });

    test('whyIn picks the app language, and falls back to why', () {
      // Arrange
      final dish = AnalysedDish.tryFrom(decode(reasonsDishWire))!;
      final cached = AnalysedDish.tryFrom(
        Map<String, Object?>.of(decode(reasonsDishWire))
          ..remove('whyByLanguage'),
      )!;

      // Act & Assert
      expect(dish.whyIn('en'), equals('Based on פסטה'));
      expect(dish.whyIn('he'), equals('מבוססת על פסטה'));
      expect(dish.whyIn('fr'), equals(dish.why));
      expect(cached.whyIn('en'), equals('מבוססת על פסטה'));
    });

    test('a malformed map reads as null and keeps the dish', () {
      for (final value in <Object?>[
        <String, Object?>{},
        <String, Object?>{'en': ''},
        <String, Object?>{'': 'Based on pasta'},
        <String, Object?>{'en': 3},
        <String, Object?>{'en': null},
        <Object?>['en', 'Based on pasta'],
        'Based on pasta',
        null,
      ]) {
        // Act
        final dish = AnalysedDish.tryFrom(<String, Object?>{
          ...decode(reasonsDishWire),
          'whyByLanguage': value,
        });

        // Assert
        expect(dish, isNotNull, reason: '$value');
        expect(dish!.whyByLanguage, isNull, reason: '$value');
        expect(dish.toJson().containsKey('whyByLanguage'), isFalse);
      }
    });

    test('equality and hashCode include the map, in any key order', () {
      // Arrange
      final a = AnalysedDish.tryFrom(decode(reasonsDishWire))!;
      final reordered = AnalysedDish.tryFrom(<String, Object?>{
        ...decode(reasonsDishWire),
        'whyByLanguage': <String, Object?>{
          'he': 'מבוססת על פסטה',
          'en': 'Based on פסטה',
        },
      })!;
      final other = AnalysedDish.tryFrom(<String, Object?>{
        ...decode(reasonsDishWire),
        'whyByLanguage': <String, Object?>{'en': 'Based on pasta'},
      })!;
      final absent = AnalysedDish.tryFrom(
        Map<String, Object?>.of(decode(reasonsDishWire))
          ..remove('whyByLanguage'),
      )!;

      // Act & Assert
      expect(reordered, equals(a));
      expect(reordered.hashCode, equals(a.hashCode));
      expect(other, isNot(equals(a)));
      expect(absent, isNot(equals(a)));
    });
  });

  group('waiterScriptLines (issue #584)', () {
    test('splits on newlines, trims each line and drops blank ones', () {
      // Act & Assert
      expect(waiterScriptLines('  Without the bread \n\n Swap the side \n'), [
        'Without the bread',
        'Swap the side',
      ]);
      expect(waiterScriptLines('One line'), ['One line']);
      expect(waiterScriptLines(' \n '), isEmpty);
    });
  });

  group('AnalysedDish.hiddenCarbsBeyondScript (issue #584)', () {
    const sugar = HiddenCarb(
      source: 'Sugar, starch or potato',
      certainty: HiddenCarbCertainty.suspected,
      waiterQuestion: 'Ask whether it has sugar, starch or potato',
    );
    const binder = HiddenCarb(
      source: 'Binder in the meat',
      certainty: HiddenCarbCertainty.suspected,
      waiterQuestion: 'Ask whether the meat has breadcrumbs or starch',
    );

    AnalysedDish yellow(String modification, List<HiddenCarb> flags) =>
        AnalysedDish(
          dishId: 'd1',
          name: 'Caesar salad',
          verdict: DishVerdict.modifiable,
          why: 'One detail to check with the kitchen',
          modification: modification,
          hiddenCarbs: flags,
        );

    test('drops a flag whose question is a line of the script, keeps the '
        'rest in order, and leaves hiddenCarbs whole', () {
      // Arrange
      final dish = yellow(
        'Without the bread, on a plate\n ${binder.waiterQuestion} ',
        const [binder, sugar],
      );

      // Act & Assert
      expect(dish.hiddenCarbsBeyondScript, [sugar]);
      expect(dish.hiddenCarbs, [binder, sugar]);
    });

    test("is empty when the script is the only flag's question", () {
      // Arrange
      final dish = yellow(sugar.waiterQuestion, const [sugar]);

      // Act & Assert
      expect(dish.hiddenCarbsBeyondScript, isEmpty);
    });

    test('keeps every flag when the script asks none of them, and when '
        'there is no script', () {
      // Arrange
      final asksNone = yellow(
        'Ask the kitchen whether the dish has hidden carbs',
        const [sugar],
      );
      const noScript = AnalysedDish(
        dishId: 'd2',
        name: 'Steak',
        verdict: DishVerdict.orderAsIs,
        why: 'Keto as served',
        hiddenCarbs: [sugar],
      );

      // Act & Assert
      expect(asksNone.hiddenCarbsBeyondScript, [sugar]);
      expect(noScript.hiddenCarbsBeyondScript, [sugar]);
    });
  });
}
