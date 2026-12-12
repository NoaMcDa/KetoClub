import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/failures.dart';
import 'package:ketoclub/services/community/menu_store_client.dart';
import 'package:ketoclub/services/place/place_search_service.dart';
import 'package:ketoclub/services/platform/page_picker.dart';
import 'package:ketoclub/services/venue/venue_search_service.dart';
import 'package:ketoclub/state/name_place_controller.dart';
import 'package:ketoclub/widgets/failure_copy.dart';

const _locales = [Locale('en'), Locale('he')];

void main() {
  group('fetchFailureMessage', () {
    for (final locale in _locales) {
      test('returns a non-empty message for every reason in $locale', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act & Assert
        for (final reason in MenuFetchFailureReason.values) {
          final message = fetchFailureMessage(
            reason,
            l10n,
            platform: 'Wolt',
            statusCode: 502,
          );
          expect(
            message,
            isNotEmpty,
            reason: '$reason should have copy in ${locale.languageCode}',
          );
        }
      });

      test('gives every reason its own copy in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final messages = [
          for (final reason in MenuFetchFailureReason.values)
            fetchFailureMessage(
              reason,
              l10n,
              platform: 'Wolt',
              statusCode: 502,
            ),
        ];

        // Assert: collapsing reasons is a bug (architecture.md §10).
        expect(messages.toSet(), hasLength(messages.length));
      });
    }
  });

  group('a server that answered against one that did not (issue #608)', () {
    for (final locale in _locales) {
      test('reads differently, for a menu, a website PDF, an analysis and a '
          'scan, in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act & Assert: the server answered an error, or never answered.
        expect(
          fetchFailureMessage(MenuFetchFailureReason.backendUnavailable, l10n),
          isNot(
            fetchFailureMessage(
              MenuFetchFailureReason.backendUnreachable,
              l10n,
            ),
          ),
        );
        expect(
          fetchFailureMessage(
            MenuFetchFailureReason.websitePdfUnread,
            l10n,
            platform: 'cafe.example',
            pdfFailure: MenuAnalysisFailureReason.unavailable,
          ),
          isNot(
            fetchFailureMessage(
              MenuFetchFailureReason.websitePdfUnread,
              l10n,
              platform: 'cafe.example',
              pdfFailure: MenuAnalysisFailureReason.backendUnreachable,
            ),
          ),
        );
        expect(
          analysisFailureMessage(MenuAnalysisFailureReason.unavailable, l10n),
          isNot(
            analysisFailureMessage(
              MenuAnalysisFailureReason.backendUnreachable,
              l10n,
            ),
          ),
        );
      });
    }

    test('the Hebrew "could not be reached" no longer says "unavailable"', () {
      // Arrange
      final he = lookupAppLocalizations(const Locale('he'));

      // Act
      final unreachable = [
        fetchFailureMessage(MenuFetchFailureReason.backendUnreachable, he),
        he.websitePdfWhyBackendUnreachable,
      ];

      // Assert: "זמין" (available) is the answered case's word only.
      for (final message in unreachable) {
        expect(message, isNot(contains('זמין')));
        expect(message, contains('להתחבר'));
      }
      expect(
        fetchFailureMessage(MenuFetchFailureReason.backendUnavailable, he),
        contains('אינו זמין'),
      );
    });
  });

  group('fetchFailureTitle (issues #606, #623)', () {
    for (final locale in _locales) {
      test('titles every page that could not open a menu, each in its own '
          'words, in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final titles = [
          for (final reason in MenuFetchFailureReason.values)
            fetchFailureTitle(reason, l10n),
        ];

        // Assert: collapsing reasons is a bug (architecture.md §10).
        expect(titles, everyElement(isNotEmpty));
        expect(titles.toSet(), hasLength(titles.length));
      });

      test('keeps every title short enough for a phone app bar in '
          '${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act & Assert: the longest that fits beside the Back arrow at
        // 390px is about 26 characters, and in the app bar's wider Hebrew
        // face about 19.
        final longest = locale.languageCode == 'he' ? 19 : 26;
        for (final reason in MenuFetchFailureReason.values) {
          expect(
            fetchFailureTitle(reason, l10n).length,
            lessThanOrEqualTo(longest),
            reason: '$reason',
          );
        }
      });

      test('a title never repeats its message in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act & Assert
        for (final reason in MenuFetchFailureReason.values) {
          expect(
            fetchFailureTitle(reason, l10n),
            isNot(
              fetchFailureMessage(
                reason,
                l10n,
                platform: 'Wolt',
                statusCode: 502,
              ),
            ),
            reason: '$reason',
          );
        }
      });
    }

    test("a website's 404 has its own words, the host isolated in Hebrew "
        '(issue #637)', () {
      // Arrange
      final en = lookupAppLocalizations(const Locale('en'));
      final he = lookupAppLocalizations(const Locale('he'));
      const reason = MenuFetchFailureReason.websitePageNotFound;
      const host = 'www.iana.org';

      // Act
      final english = fetchFailureMessage(reason, en, platform: host);
      final hebrew = fetchFailureMessage(reason, he, platform: host);

      // Assert
      expect(english, 'Page not found on www.iana.org. Check the address.');
      expect(fetchFailureTitle(reason, en), 'Page not found');
      expect(
        english,
        isNot(
          fetchFailureMessage(
            MenuFetchFailureReason.notFound,
            en,
            platform: host,
          ),
        ),
      );
      expect(hebrew, contains('\u05be\u2066$host\u2069 '));
    });

    test('the pages #606 titled keep their titles', () {
      // Arrange
      final en = lookupAppLocalizations(const Locale('en'));

      // Act & Assert
      expect(
        fetchFailureTitle(MenuFetchFailureReason.blockedByBrowser, en),
        en.fetchFailedBlockedByBrowserTitle,
      );
      expect(
        fetchFailureTitle(MenuFetchFailureReason.scanNotSaved, en),
        en.fetchFailedScanNotSavedTitle,
      );
    });
  });

  group('a site that could not be reached (issue #623)', () {
    for (final locale in _locales) {
      test('is not said to have "not answered": the address may name no '
          'site at all, in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final message = fetchFailureMessage(
          MenuFetchFailureReason.websiteUnreachable,
          l10n,
          platform: 'no-such-site.co.il',
        );

        // Assert
        expect(message, contains('no-such-site.co.il'));
        expect(message, isNot(contains('did not answer')));
        expect(message, isNot(contains('לא ענה')));
      });
    }
  });

  group('in a browser (issue #604)', () {
    for (final locale in _locales) {
      test('the copy names no phone app and keeps the Scan tab and the '
          'website in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);
        final he = locale.languageCode == 'he';

        // Act
        final messages = [
          fetchFailureMessage(
            MenuFetchFailureReason.blockedByBrowser,
            l10n,
            platform: 'Wolt',
          ),
          venueSearchFailureMessage(
            VenueSearchFailureReason.blockedByBrowser,
            l10n,
          ),
        ];

        // Assert: no released phone app to point to.
        for (final message in messages) {
          expect(message, isNot(contains(he ? 'אפליקציה' : 'phone app')));
          expect(message, isNot(contains(he ? 'בטלפון' : 'phone')));
          expect(message, contains(he ? 'בלשונית הסריקה' : 'Scan tab'));
          expect(message, contains(he ? 'האתר של' : 'website'));
        }
      });
    }
  });

  group('a website PDF that could not be read (#284)', () {
    for (final locale in _locales) {
      test('gives every cause its own copy in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final messages = [
          fetchFailureMessage(
            MenuFetchFailureReason.websitePdfUnread,
            l10n,
            platform: 'cafe.example',
          ),
          for (final cause in MenuAnalysisFailureReason.values)
            fetchFailureMessage(
              MenuFetchFailureReason.websitePdfUnread,
              l10n,
              platform: 'cafe.example',
              pdfFailure: cause,
            ),
        ];

        // Assert: every cause, and the unknown one, reads differently, and
        // each still names the site.
        expect(messages.toSet(), hasLength(messages.length));
        for (final message in messages) {
          expect(message, contains('cafe.example'));
        }
      });
    }
  });

  group('pagePickFailureMessage (#284)', () {
    for (final locale in _locales) {
      test('gives every reason its own copy in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final messages = [
          for (final reason in PagePickFailureReason.values)
            pagePickFailureMessage(reason, l10n),
        ];

        // Assert
        expect(messages.every((message) => message.isNotEmpty), isTrue);
        expect(messages.toSet(), hasLength(messages.length));
      });
    }
  });

  group('analysisFailureMessage', () {
    for (final locale in _locales) {
      test('returns a non-empty message for every reason in $locale', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act & Assert
        for (final reason in MenuAnalysisFailureReason.values) {
          final message = analysisFailureMessage(
            reason,
            l10n,
            detail: 'unexpected shape',
          );
          expect(
            message,
            isNotEmpty,
            reason: '$reason should have copy in ${locale.languageCode}',
          );
        }
      });

      test('gives every reason its own copy in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final messages = [
          for (final reason in MenuAnalysisFailureReason.values)
            analysisFailureMessage(reason, l10n, detail: 'unexpected shape'),
        ];

        // Assert: collapsing reasons is a bug (architecture.md §10).
        expect(messages.toSet(), hasLength(messages.length));
      });

      test('says a busy provider is busy, not an unusable answer, in '
          '${locale.languageCode} (issue #485)', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final busy = analysisFailureMessage(
          MenuAnalysisFailureReason.unavailable,
          l10n,
        );

        // Assert
        expect(busy, l10n.analysisUnavailable);
        expect(busy, isNot(l10n.analysisBadResponseNoDetail));
      });
    }

    test('a menu in another language is not called English, and an '
        'English one still is (#632)', () {
      // Arrange
      final en = lookupAppLocalizations(const Locale('en'));
      final he = lookupAppLocalizations(const Locale('he'));
      const other = MenuAnalysisFailureReason.otherLanguage;
      const english = MenuAnalysisFailureReason.unsupportedLanguage;

      // Act + Assert
      expect(analysisFailureMessage(other, en), isNot(contains('English')));
      expect(analysisFailureMessage(other, he), isNot(contains('אנגלית')));
      expect(analysisFailureMessage(english, en), contains('English'));
      expect(analysisFailureMessage(english, he), contains('אנגלית'));
    });
  });

  group('venueSearchFailureMessage (issue #39)', () {
    for (final locale in _locales) {
      test('returns a non-empty message for every reason in $locale', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act & Assert
        for (final reason in VenueSearchFailureReason.values) {
          expect(
            venueSearchFailureMessage(reason, l10n),
            isNotEmpty,
            reason: '$reason should have copy in ${locale.languageCode}',
          );
        }
      });

      test('gives every reason its own copy in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final messages = [
          for (final reason in VenueSearchFailureReason.values)
            venueSearchFailureMessage(reason, l10n),
        ];

        // Assert: collapsing reasons is a bug (architecture.md §10).
        expect(messages.toSet(), hasLength(messages.length));
      });
    }

    test('the English and Hebrew copy differ for every reason', () {
      // Arrange
      final en = lookupAppLocalizations(const Locale('en'));
      final he = lookupAppLocalizations(const Locale('he'));

      // Act & Assert
      for (final reason in VenueSearchFailureReason.values) {
        expect(
          venueSearchFailureMessage(reason, he),
          isNot(equals(venueSearchFailureMessage(reason, en))),
          reason: '$reason is not translated',
        );
      }
    });
  });

  group('placeSearchFailureMessage (issue #449)', () {
    for (final locale in _locales) {
      test('gives every reason its own non-empty copy in '
          '${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final messages = [
          for (final reason in PlaceSearchFailureReason.values)
            placeSearchFailureMessage(reason, l10n),
        ];

        // Assert: collapsing reasons is a bug (architecture.md §10).
        expect(messages, everyElement(isNotEmpty));
        expect(messages.toSet(), hasLength(messages.length));
      });
    }

    test('the English and Hebrew copy differ for every reason', () {
      // Arrange
      final en = lookupAppLocalizations(const Locale('en'));
      final he = lookupAppLocalizations(const Locale('he'));

      // Act & Assert
      for (final reason in PlaceSearchFailureReason.values) {
        expect(
          placeSearchFailureMessage(reason, he),
          isNot(equals(placeSearchFailureMessage(reason, en))),
          reason: '$reason is not translated',
        );
      }
    });
  });

  group('naming the restaurant (issue #651)', () {
    List<PlaceNamingOutcome> outcomes() => [
      const PlaceNamedAndShared(created: true),
      const PlaceNamedAndShared(created: false),
      for (final reason in PlaceKeptReason.values) PlaceNamedOnDevice(reason),
    ];

    for (final locale in _locales) {
      test('gives every search failure its own copy in '
          '${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final messages = [
          for (final reason in PlaceSearchFailureReason.values)
            restaurantSearchFailureMessage(reason, l10n),
        ];

        // Assert
        expect(messages, everyElement(isNotEmpty));
        expect(messages.toSet(), hasLength(messages.length));
      });

      test('does not reuse the street search copy in '
          '${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act & Assert: a restaurant search says what it searched for.
        for (final reason in PlaceSearchFailureReason.values) {
          expect(
            restaurantSearchFailureMessage(reason, l10n),
            isNot(equals(placeSearchFailureMessage(reason, l10n))),
          );
        }
      });

      test('gives every share failure its own copy in '
          '${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final messages = [
          for (final reason in MenuStoreFailureReason.values)
            placeShareFailureMessage(reason, l10n),
        ];

        // Assert
        expect(messages, everyElement(isNotEmpty));
        expect(messages.toSet(), hasLength(messages.length));
      });

      test('gives every outcome its own words, naming the place, in '
          '${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final messages = [
          for (final outcome in outcomes())
            placeNamingMessage(outcome, 'Cafe Noa', l10n),
        ];

        // Assert
        expect(messages, everyElement(contains('Cafe Noa')));
        expect(messages.toSet(), hasLength(messages.length));
      });

      test('says nothing after a failed share in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final message = placeNamingMessage(
          const PlaceShareFailed(MenuStoreFailureReason.timeout),
          'Cafe Noa',
          l10n,
        );

        // Assert: the step shows the failure and stays open.
        expect(message, isNull);
      });
    }

    test('the English and Hebrew copy differ everywhere', () {
      // Arrange
      final en = lookupAppLocalizations(const Locale('en'));
      final he = lookupAppLocalizations(const Locale('he'));

      // Act & Assert
      for (final reason in PlaceSearchFailureReason.values) {
        expect(
          restaurantSearchFailureMessage(reason, he),
          isNot(equals(restaurantSearchFailureMessage(reason, en))),
        );
      }
      for (final reason in MenuStoreFailureReason.values) {
        expect(
          placeShareFailureMessage(reason, he),
          isNot(equals(placeShareFailureMessage(reason, en))),
        );
      }
      for (final outcome in outcomes()) {
        expect(
          placeNamingMessage(outcome, 'X', he),
          isNot(equals(placeNamingMessage(outcome, 'X', en))),
        );
      }
    });
  });

  group('fetch, analysis and venue-search copy together', () {
    for (final locale in _locales) {
      test('never share copy across the three failure enums in $locale', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final fetchMessages = [
          for (final reason in MenuFetchFailureReason.values)
            fetchFailureMessage(
              reason,
              l10n,
              platform: 'Wolt',
              statusCode: 502,
            ),
        ];
        final analysisMessages = [
          for (final reason in MenuAnalysisFailureReason.values)
            analysisFailureMessage(reason, l10n, detail: 'unexpected shape'),
        ];

        final venueSearchMessages = [
          for (final reason in VenueSearchFailureReason.values)
            venueSearchFailureMessage(reason, l10n),
        ];

        final placeSearchMessages = [
          for (final reason in PlaceSearchFailureReason.values)
            placeSearchFailureMessage(reason, l10n),
        ];

        // Assert
        final all = [
          ...fetchMessages,
          ...analysisMessages,
          ...venueSearchMessages,
          ...placeSearchMessages,
        ];
        expect(all.toSet(), hasLength(all.length));
      });
    }
  });

  group('the no-internet copy is exclusive to offline', () {
    for (final locale in _locales) {
      test('fetchFailureMessage: only offline returns the no-internet copy '
          'in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);
        final offlineCopy = fetchFailureMessage(
          MenuFetchFailureReason.offline,
          l10n,
        );

        // Act & Assert
        for (final reason in MenuFetchFailureReason.values) {
          final message = fetchFailureMessage(
            reason,
            l10n,
            platform: 'Wolt',
            statusCode: 502,
          );
          if (reason == MenuFetchFailureReason.offline) {
            expect(message, equals(offlineCopy));
          } else {
            expect(
              message,
              isNot(equals(offlineCopy)),
              reason: '$reason must not share the no-internet copy',
            );
          }
        }
      });

      test('analysisFailureMessage: only offline returns the no-internet '
          'copy in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);
        final offlineCopy = analysisFailureMessage(
          MenuAnalysisFailureReason.offline,
          l10n,
        );

        // Act & Assert
        for (final reason in MenuAnalysisFailureReason.values) {
          final message = analysisFailureMessage(
            reason,
            l10n,
            detail: 'unexpected shape',
          );
          if (reason == MenuAnalysisFailureReason.offline) {
            expect(message, equals(offlineCopy));
          } else {
            expect(
              message,
              isNot(equals(offlineCopy)),
              reason: '$reason must not share the no-internet copy',
            );
          }
        }
      });
    }
  });

  group('analysisFailureMessage without a detail (issue #189)', () {
    for (final locale in _locales) {
      test('badResponse with no detail has no empty parentheses in '
          '${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final absent = analysisFailureMessage(
          MenuAnalysisFailureReason.badResponse,
          l10n,
        );
        final blank = analysisFailureMessage(
          MenuAnalysisFailureReason.badResponse,
          l10n,
          detail: '   ',
        );

        // Assert
        expect(absent, isNotEmpty);
        expect(absent, isNot(contains('()')));
        expect(absent, isNot(contains('( )')));
        expect(blank, equals(absent));
      });

      test('the detail-free copy is still distinct from every other reason '
          'in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final messages = [
          for (final reason in MenuAnalysisFailureReason.values)
            analysisFailureMessage(reason, l10n),
        ];

        // Assert: collapsing reasons is a bug (architecture.md §10).
        expect(messages.toSet(), hasLength(messages.length));
      });

      test('a real detail is still rendered in ${locale.languageCode}', () {
        // Arrange
        final l10n = lookupAppLocalizations(locale);

        // Act
        final message = analysisFailureMessage(
          MenuAnalysisFailureReason.badResponse,
          l10n,
          detail: 'unexpected shape',
        );

        // Assert
        expect(message, contains('(unexpected shape)'));
      });
    }
  });
}
