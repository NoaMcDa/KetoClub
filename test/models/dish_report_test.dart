import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/analysis.dart';
import 'package:ketoclub/models/dish_report.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/venue.dart';

void main() {
  const dish = Dish(
    id: 'd1',
    name: 'סלט',
    description: 'עם גבינה',
    price: 40,
    options: <DishOption>[],
  );

  test('a row not read, of a menu off the map, names no restaurant', () {
    final report = DishReport.ofRow(
      const DishRow(dish: dish, category: 'סלטים'),
      reason: DishReportReason.misread,
    );

    expect(report.toJson(), <String, Object?>{
      'dish': <String, Object?>{
        'name': 'סלט',
        'description': 'עם גבינה',
        'category': 'סלטים',
        'shown': 'unread',
      },
      'reason': 'misread',
    });
  });

  test('a dish on the map names its menu, its verdict and what it holds', () {
    const report = DishReport(
      name: 'סלט',
      reason: DishReportReason.unsuitable,
      shown: DishVerdict.orderAsIs,
      restaurant: VenueRef(source: MenuSource.scan, platformId: 'place/1'),
      contains: <DishContent>{DishContent.dairy, DishContent.sugar},
    );

    final json = report.toJson()['dish']! as Map<String, Object?>;

    expect(json['shown'], 'orderAsIs');
    expect(json['restaurant'], <String, Object?>{
      'source': 'scan',
      'platform_id': 'place/1',
    });
    expect(json['contains'], <String>['dairy', 'sugar']);
  });

  test('long words are cut to what the backend takes, never in half', () {
    final report = DishReport(
      name: '😀' * 201,
      description: 'א' * 301,
      reason: DishReportReason.other,
    );

    final json = report.toJson()['dish']! as Map<String, Object?>;

    expect(json['name'], '😀' * DishReport.maxNameLength);
    expect(json['description'], 'א' * DishReport.maxTextLength);
  });

  test('only an unsuitable dish says what it holds', () {
    const report = DishReport(
      name: 'a',
      reason: DishReportReason.suitable,
      contains: <DishContent>{DishContent.egg},
    );

    expect(report.toJson()['dish'], isNot(contains('contains')));
  });

  test('equal reports are equal', () {
    DishReport build(Set<DishContent> contains) => DishReport(
      name: 'a',
      reason: DishReportReason.unsuitable,
      contains: contains,
    );

    expect(build(<DishContent>{DishContent.egg}), build({DishContent.egg}));
    expect(
      build(<DishContent>{DishContent.egg}).hashCode,
      build({DishContent.egg}).hashCode,
    );
    expect(build(<DishContent>{DishContent.egg}), isNot(build({})));
  });
}
