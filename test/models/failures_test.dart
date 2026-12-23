import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/models/failures.dart';

void main() {
  group('MenuFetchFailureReason', () {
    test('has exactly the reasons named in architecture.md §10', () {
      // Arrange
      const expectedNames = [
        'offline',
        'notFound',
        'platformChanged',
        'unsupportedSource',
        'backendUnreachable',
        'backendUnavailable',
        'scanNotSaved',
        'menuNotFound',
        'disallowedByRobots',
        'jsOnlyPage',
        'websiteUnreachable',
        'websiteRefused',
        'websiteTooLarge',
        'websiteRateLimited',
        'backendRateLimited',
        'websitePdfUnread',
        'notARestaurant',
        'websitePageNotFound',
        'platformNotRead',
        'placeMenuNotFound',
        'placeMenuNoServer',
        'placeMenuUnreadable',
        'websiteNoServer',
        'websiteNoConsent',
      ];

      // Act
      final names = MenuFetchFailureReason.values.map((r) => r.name).toList();

      // Assert
      expect(names, equals(expectedNames));
    });
  });

  group('MenuAnalysisFailureReason', () {
    test('has exactly the reasons named in architecture.md §10', () {
      // Arrange
      const expectedNames = [
        'notConfigured',
        'offline',
        'timeout',
        'rateLimited',
        'badResponse',
        'noDishesFound',
        'backendUnreachable',
        'consentWithheld',
        'unavailable',
        'tooLarge',
        'unsupportedLanguage',
        'otherLanguage',
      ];

      // Act
      final names = MenuAnalysisFailureReason.values
          .map((r) => r.name)
          .toList();

      // Assert
      expect(names, equals(expectedNames));
    });
  });
}
