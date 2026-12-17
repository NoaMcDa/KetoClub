import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/services/community/dish_confirmation_client.dart';
import 'package:ketoclub/widgets/dish_confirmation_copy.dart';

void main() {
  group('dish confirmation copy (issue #656)', () {
    for (final l10n in <AppLocalizations>[
      AppLocalizationsEn(),
      AppLocalizationsHe(),
    ]) {
      test('no two answers share a line (${l10n.localeName})', () {
        // Arrange
        final results = <DishConfirmResult>[
          const DishConfirmed(
            counted: true,
            dishDiners: 1,
            restaurantDiners: 1,
          ),
          const DishConfirmed(
            counted: false,
            dishDiners: 1,
            restaurantDiners: 1,
          ),
          for (final reason in DishConfirmationFailureReason.values)
            DishConfirmFailed(reason),
        ];

        // Act
        final lines = {
          for (final result in results) dishConfirmResultCopy(l10n, result),
        };

        // Assert
        expect(lines, hasLength(results.length));
        expect(lines, everyElement(isNotEmpty));
      });
    }

    test('a counted share thanks the diner, a repeat says it counts once', () {
      final l10n = AppLocalizationsEn();
      expect(
        dishConfirmResultCopy(
          l10n,
          const DishConfirmed(
            counted: true,
            dishDiners: 2,
            restaurantDiners: 2,
          ),
        ),
        l10n.dishConfirmCounted,
      );
      expect(
        dishConfirmResultCopy(
          l10n,
          const DishConfirmed(
            counted: false,
            dishDiners: 2,
            restaurantDiners: 2,
          ),
        ),
        l10n.dishConfirmRepeat,
      );
    });
  });
}
