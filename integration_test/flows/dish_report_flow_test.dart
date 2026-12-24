// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md §18.4; issue #543):
// report a dish that was marked wrong. A person pastes a menu, taps the flag
// on a dish, says what is in it, and the card shows it was reported. The
// real `BackendReportClient` talks to a scripted backend. The menu was never
// shared, so the report names no restaurant.

import 'dart:convert';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/services/community/report_client.dart';
import 'package:ketoclub/widgets/dish_card.dart';
import 'package:ketoclub/widgets/dish_report_sheet.dart';

import 'flow_support.dart';

final AppLocalizations _en = AppLocalizationsEn();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('user reports a dish that was marked wrong (issue #543)', (
    tester,
  ) async {
    // Setup
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <http.Request>[];
    final fakes = FakeAppDependencies()
      ..reportClient = BackendReportClient(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response('{"received": true}', 202);
        }),
        baseUrl: Uri.parse('http://backend.flow.test'),
      );
    await pumpApp(tester, fakes);

    // Act: paste a menu.
    await tapAndSettle(tester, navDestination(_en.navScan));
    await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
    await enterText(tester, 'סטייק בחמאת עשבים 42\nסלט ירוק עם טונה 38');
    await tapAndSettle(
      tester,
      find.widgetWithText(FilledButton, _en.scanAnalyse),
    );
    expect(find.byType(DishCard), findsNWidgets(2));
    expect(find.byTooltip(_en.dishReportAction), findsNWidgets(2));

    // Act: report the first dish.
    final first = tester.widget<DishCard>(find.byType(DishCard).first).row;
    await tapAndSettle(tester, find.byTooltip(_en.dishReportAction).first);
    await tapAndSettle(tester, find.text(_en.dishReportUnsuitable));
    await tapAndSettle(tester, find.text(_en.dishContentSugar));
    await tester.ensureVisible(find.byKey(dishReportSendKey));
    await tapAndSettle(tester, find.byKey(dishReportSendKey));

    // Assert: one request, with the dish and the choice, and nothing else.
    final request = requests.single;
    expect(request.url.path, '/v1/reports');
    expect(request.headers.containsKey('Authorization'), isFalse);
    expect(jsonDecode(request.body), <String, Object?>{
      'dish': <String, Object?>{
        'name': first.dish.name,
        'description': first.dish.description,
        'category': first.category,
        'shown': first.analysis!.verdict.name,
        'contains': <String>['sugar'],
      },
      'reason': 'unsuitable',
    });
    expect(find.text(_en.reportSent), findsOneWidget);
    expect(find.byTooltip(_en.dishReportDone), findsOneWidget);
    expect(find.byTooltip(_en.dishReportAction), findsOneWidget);
  });
}
