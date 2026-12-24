import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/diet_profile.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/classifier/classifier_router.dart';
import 'package:ketoclub/services/classifier/menu_classifier.dart';
import 'package:ketoclub/utils/diet_menu.dart';
import 'package:ketoclub/utils/unsure_dishes.dart';

import '../fakes/fake_connectivity.dart';
import '../fakes/fake_menu_classifier.dart';
import '../fakes/fake_menu_facts_service.dart';

const RulesEngine _engine = RulesEngine(
  reason: MenuAnalysisFailureReason.notConfigured,
);

/// A menu of one dish, which may be misread when [unsure] (D107).
Menu _menu({bool unsure = true}) => Menu(
  venueRef: const VenueRef(source: MenuSource.scan, platformId: 'v1'),
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026),
  categories: <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'עיקריות',
      dishes: <Dish>[
        Dish(
          id: 'd',
          name: 'סלט עוף',
          description: '',
          price: 0,
          options: const <DishOption>[],
          unsure: unsure,
        ),
      ],
    ),
  ],
);

/// That dish judged [verdict].
MenuAnalysed _judged(DishVerdict verdict) => MenuAnalysed(
  dishes: <AnalysedDish>[
    AnalysedDish(
      dishId: 'd',
      name: 'סלט עוף',
      verdict: verdict,
      why: 'why',
      modification: verdict == DishVerdict.modifiable ? 'בלי רוטב' : null,
    ),
  ],
  unclassified: const <String>['אחרת'],
  engine: _engine,
  analysedAt: DateTime.utc(2026),
);

void main() {
  test('a dish that may be misread is never order as it is', () {
    final result = withoutUnsureGreens(_menu(), _judged(DishVerdict.orderAsIs));
    expect(result.dishes, isEmpty);
    expect(result.unclassified, ['אחרת', 'סלט עוף']);
    expect(result.engine, _engine);
  });

  test('any other verdict stays, and so does a dish read surely', () {
    for (final verdict in [DishVerdict.modifiable, DishVerdict.nonKeto]) {
      final judged = _judged(verdict);
      expect(withoutUnsureGreens(_menu(), judged), same(judged));
    }
    final green = _judged(DishVerdict.orderAsIs);
    expect(withoutUnsureGreens(_menu(unsure: false), green), same(green));
  });

  for (final online in [true, false]) {
    test('whoever judges: ${online ? 'the server' : 'the device'}', () async {
      final green = FakeMenuClassifier()
        ..respondWith(_judged(DishVerdict.orderAsIs));
      final result =
          await RoutingMenuClassifier(
            green,
            green,
            FakeConnectivity(online: online),
          ).classify(
            _menu(),
            options: const ClassificationOptions(estimationConsentGiven: true),
          );
      expect((result as MenuAnalysed).dishes, isEmpty);
      expect(result.unclassified, contains('סלט עוף'));
    });
  }

  test('nor suitable for any other preference, nor counted in the fit', () {
    final facts = menuFacts({'d': dishFacts()});
    final report = judgeByPreferences(_menu(), facts, {DietProfile.dairyFree});
    expect(report.analysis.dishes, isEmpty);
    expect(report.analysis.unclassified, ['סלט עוף']);
    expect(menuFitOf(_menu(), facts), isNull);
    expect(menuFitOf(_menu(unsure: false), facts), isNotNull);
  });
}
