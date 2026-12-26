// Flow test (FLOW_TEST_CONVENTIONS.md, architecture.md D112; issue #934): the
// server takes a pasted menu and never answers. The device can judge keto
// itself, so it does after the wait for a menu of this size (about 15 seconds
// for one dish) and not after the two minutes a scan is given. The wait is the
// app's own, so this flow really takes that long.

import 'dart:async';

// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/l10n/generated/app_localizations_en.dart';
import 'package:ketoclub/utils/constants.dart';
import 'package:ketoclub/widgets/status_badge.dart';

import 'flow_support.dart';

/// The English strings this test reads expected copy from.
final AppLocalizations _en = AppLocalizationsEn();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a pasted keto menu is judged on the device soon after a server '
      'stays silent (#934)', (tester) async {
    // Setup: a server that takes every request and answers none.
    final asked = <String>[];
    final fakes = FakeAppDependencies();
    wireBackendBuild(
      fakes,
      MockClient((request) {
        asked.add(request.url.path);
        return Completer<http.Response>().future;
      }),
    );
    await pumpApp(tester, fakes);
    await tapAndSettle(tester, navDestination(_en.navScan));
    await tapAndSettle(tester, find.text(_en.scanScreenModePaste));
    await enterText(tester, 'עיקריות:\nסלמון על הגריל 89 ₪');

    // Act: frames for the wait of a one-dish menu, and a little more.
    await tester.tap(find.widgetWithText(FilledButton, _en.scanAnalyse));
    final frames = (ketoAnswerWait(1).inMilliseconds ~/ 500) + 6;
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pumpAndSettle();

    // Assert: one request, the rules' verdict, and why it is theirs.
    expect(asked, <String>['/v1/classify']);
    expect(find.byType(StatusBadge), findsOneWidget);
    expect(find.text(_en.analysisTimeout), findsOneWidget);
  });
}
