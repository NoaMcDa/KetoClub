import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/l10n/generated/app_localizations_he.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/theme/app_theme.dart';
import 'package:ketoclub/widgets/suggest_sheet.dart';
import 'package:ketoclub/widgets/suggestion_copy.dart';

typedef _Send = Future<SuggestionResult<MySuggestion>> Function(
  SuggestionKind kind,
  Map<String, Object?> content,
);

final AppLocalizations _en = AppLocalizationsEn();

const VenueRef _ref = VenueRef(source: MenuSource.scan, platformId: 'p1');

Dish _dish(String id, String name) => Dish(
  id: id,
  name: name,
  description: '',
  price: 0,
  options: const <DishOption>[],
);

final Menu _menu = Menu(
  venueRef: _ref,
  currency: 'ILS',
  fetchedAt: DateTime.utc(2026, 12),
  categories: <MenuCategory>[
    MenuCategory(
      id: 'c1',
      name: 'Mains',
      dishes: <Dish>[_dish('d1', 'Entrecote'), _dish('d2', 'Chicken salad')],
    ),
    MenuCategory(
      id: 'c2',
      name: 'Drinks',
      dishes: <Dish>[_dish('d3', 'Coca-Cola')],
    ),
  ],
);

const SuggestionSubject _subject = SuggestionSubject(
  name: 'Hamosad',
  address: 'Herzl 5',
  city: 'Tel Aviv',
);

SuggestionResult<MySuggestion> _done(
  SuggestionKind kind,
  Map<String, Object?> content,
) => SuggestionDone(
  MySuggestion(
    id: 'c1',
    kind: kind,
    status: ContributionStatus.pending,
    content: content,
    createdAt: DateTime.utc(2026, 12, 16),
  ),
);

/// Pumps a button that opens the sheet offering [kinds] and shows what
/// [showSuggestSheet] answered.
Future<void> _pump(
  WidgetTester tester,
  _Send send, {
  List<SuggestionKind> kinds = const <SuggestionKind>[
    SuggestionKind.waiterLine,
    SuggestionKind.outdatedMenu,
    SuggestionKind.placeCorrection,
  ],
  SuggestionSubject subject = _subject,
}) async {
  tester.view.physicalSize = const Size(500, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: _Opener(send: send, kinds: kinds, subject: subject),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

class _Opener extends StatefulWidget {
  const new({required this.send, required this.kinds, required this.subject});

  final _Send send;
  final List<SuggestionKind> kinds;
  final SuggestionSubject subject;

  @override
  State<_Opener> createState() => _OpenerState();
}

class _OpenerState extends State<_Opener> {
  bool? _sent;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextButton(
        onPressed: () async {
          final sent = await showSuggestSheet(
            context,
            kinds: widget.kinds,
            subject: widget.subject,
            send: widget.send,
          );
          setState(() => _sent = sent);
        },
        child: const Text('open'),
      ),
      Text('sent: $_sent'),
    ],
  );
}

void main() {
  testWidgets('a waiter line is for one of the food dishes', (tester) async {
    // Arrange
    final sent = <(SuggestionKind, Map<String, Object?>)>[];
    await _pump(tester, (kind, content) async {
      sent.add((kind, content));
      return _done(kind, content);
    }, subject: SuggestionSubject(menu: _menu));

    // Act
    await tester.tap(find.byKey(suggestDishKey));
    await tester.pumpAndSettle();
    expect(find.text('Coca-Cola'), findsNothing, reason: 'drinks are not');
    await tester.tap(find.text('Entrecote').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(suggestTextKey), ' Salad, no fries ');
    await tester.tap(find.byKey(suggestSendKey));
    await tester.pumpAndSettle();

    // Assert
    expect(sent.single.$1, SuggestionKind.waiterLine);
    expect(sent.single.$2, <String, Object?>{
      'dish_id': 'd1',
      'dish_name': 'Entrecote',
      'text': 'Salad, no fries',
    });
    expect(find.byType(SuggestSheet), findsNothing);
    expect(find.text('sent: true'), findsOneWidget);
  });

  testWidgets('a waiter line needs a dish and five characters, checked '
      'before anything is sent', (tester) async {
    var calls = 0;
    await _pump(tester, (kind, content) async {
      calls++;
      return _done(kind, content);
    }, subject: SuggestionSubject(menu: _menu));

    await tester.tap(find.byKey(suggestSendKey));
    await tester.pumpAndSettle();
    expect(find.text(_en.suggestProblemDishRequired), findsOneWidget);

    await tester.tap(find.byKey(suggestDishKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chicken salad').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(suggestTextKey), 'no');
    await tester.tap(find.byKey(suggestSendKey));
    await tester.pumpAndSettle();

    expect(find.text(_en.suggestProblemTextTooShort), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets('a menu with no food offers no waiter line', (tester) async {
    await _pump(tester, (kind, content) async => _done(kind, content));

    expect(find.text(_en.suggestNoDishes), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(suggestSendKey)).onPressed,
      isNull,
    );
  });

  testWidgets('an out-of-date menu sends its note', (tester) async {
    final sent = <(SuggestionKind, Map<String, Object?>)>[];
    await _pump(tester, (kind, content) async {
      sent.add((kind, content));
      return _done(kind, content);
    });

    await tester.tap(find.byKey(suggestKindKey(SuggestionKind.outdatedMenu)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(suggestTextKey), 'New chef');
    await tester.tap(find.byKey(suggestSendKey));
    await tester.pumpAndSettle();

    expect(sent.single.$1, SuggestionKind.outdatedMenu);
    expect(sent.single.$2, <String, Object?>{'note': 'New chef'});
  });

  testWidgets('a correction starts from the current place and sends only '
      'what changed', (tester) async {
    final sent = <Map<String, Object?>>[];
    await _pump(tester, (kind, content) async {
      sent.add(content);
      return _done(kind, content);
    });
    await tester.tap(
      find.byKey(suggestKindKey(SuggestionKind.placeCorrection)),
    );
    await tester.pumpAndSettle();

    // Unchanged, there is nothing to send.
    expect(find.widgetWithText(TextField, 'Hamosad'), findsOneWidget);
    await tester.tap(find.byKey(suggestSendKey));
    await tester.pumpAndSettle();
    expect(find.text(_en.suggestProblemNothingToChange), findsOneWidget);

    await tester.enterText(find.byKey(suggestCityKey), 'Jaffa');
    await tester.tap(find.byKey(suggestSendKey));
    await tester.pumpAndSettle();

    expect(sent, <Map<String, Object?>>[
      <String, Object?>{'city': 'Jaffa'},
    ]);
  });

  testWidgets('a new restaurant needs a name and an https link', (
    tester,
  ) async {
    final sent = <Map<String, Object?>>[];
    await _pump(
      tester,
      (kind, content) async {
        sent.add(content);
        return _done(kind, content);
      },
      kinds: const <SuggestionKind>[SuggestionKind.newRestaurant],
      subject: const SuggestionSubject(),
    );
    expect(find.text(_en.suggestKindNewRestaurant), findsOneWidget);

    await tester.tap(find.byKey(suggestSendKey));
    await tester.pumpAndSettle();
    expect(find.text(_en.suggestProblemNameRequired), findsOneWidget);

    await tester.enterText(find.byKey(suggestNameKey), 'Cafe Keto');
    await tester.enterText(find.byKey(suggestLinkKey), 'http://cafe.example');
    await tester.tap(find.byKey(suggestSendKey));
    await tester.pumpAndSettle();
    expect(find.text(_en.suggestProblemLinkInvalid), findsOneWidget);

    await tester.enterText(find.byKey(suggestLinkKey), 'https://cafe.example');
    await tester.tap(find.byKey(suggestSendKey));
    await tester.pumpAndSettle();

    expect(sent.single, <String, Object?>{
      'name': 'Cafe Keto',
      'address': '',
      'city': '',
      'link': 'https://cafe.example',
      'note': '',
    });
  });

  testWidgets("a refusal stays on the sheet in the backend's words", (
    tester,
  ) async {
    await _pump(
      tester,
      (_, _) async => const SuggestionFailed(
        SuggestionFailureReason.rejected,
        problem: 'fieldTooLong',
      ),
    );
    await tester.tap(find.byKey(suggestKindKey(SuggestionKind.outdatedMenu)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(suggestSendKey));
    await tester.pumpAndSettle();

    expect(find.byType(SuggestSheet), findsOneWidget);
    expect(find.text(_en.suggestProblemFieldTooLong), findsOneWidget);
  });

  testWidgets('Send is off while the suggestion is on its way', (tester) async {
    final answer = Completer<SuggestionResult<MySuggestion>>();
    await _pump(tester, (_, _) => answer.future);
    await tester.tap(find.byKey(suggestKindKey(SuggestionKind.outdatedMenu)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(suggestSendKey));
    await tester.pump();

    expect(
      tester.widget<FilledButton>(find.byKey(suggestSendKey)).onPressed,
      isNull,
    );
    answer.complete(
      _done(SuggestionKind.outdatedMenu, const <String, Object?>{}),
    );
    await tester.pumpAndSettle();
    expect(find.text('sent: true'), findsOneWidget);
  });

  group('copy', () {
    for (final MapEntry(key: language, value: l10n)
        in <String, AppLocalizations>{
          'en': AppLocalizationsEn(),
          'he': AppLocalizationsHe(),
        }.entries) {
      test('every suggestion failure has its own copy in $language', () {
        final messages = [
          for (final reason in SuggestionFailureReason.values)
            suggestionFailureCopy(l10n, reason),
        ];
        expect(messages, everyElement(isNotEmpty));
        expect(messages.toSet(), hasLength(messages.length));
      });

      test('every kind and status has its own label in $language', () {
        final kinds = {
          for (final kind in SuggestionKind.values)
            suggestionKindLabel(l10n, kind),
        };
        final statuses = {
          for (final status in ContributionStatus.values)
            suggestionStatusLabel(l10n, status),
        };
        expect(kinds, hasLength(SuggestionKind.values.length));
        expect(statuses, hasLength(ContributionStatus.values.length));
      });

      test('every rule the backend names has its own copy in $language', () {
        const problems = <String>[
          'textTooShort',
          'dishRequired',
          'textTooLong',
          'fieldTooLong',
          'nothingToChange',
          'nameRequired',
          'linkInvalid',
          'dishNotFound',
          'somethingNew',
        ];
        final messages = {
          for (final problem in problems) suggestionProblemCopy(l10n, problem),
        };
        expect(messages, hasLength(problems.length));
      });
    }
  });
}
