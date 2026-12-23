import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/storage/my_places_store.dart';
import 'package:ketoclub/utils/dish_identity.dart';

void main() {
  group('dishIdentity (issues #655, #656)', () {
    test('folds case, punctuation and Hebrew final letters', () {
      expect(dishIdentity('Grill', 'Entrecote!'), 'grill\nentrecote');
      expect(
        dishIdentity('עיקריות', 'סטייק  פרגית'),
        dishIdentity('עיקריות', 'סטייק פרגית'),
      );
      expect(
        dishIdentity('Grill', 'Entrecote'),
        isNot(dishIdentity('Salads', 'Entrecote')),
      );
    });

    test('joins parts that are already normalised without changing them', () {
      expect(dishIdentityOf('grill', 'entrecote'), 'grill\nentrecote');
    });

    test("is My places' dish key, so a count and a memory meet", () {
      expect(
        dishMemoryKey('Grill', 'Entrecote'),
        dishIdentity('Grill', 'Entrecote'),
      );
    });
  });
}
