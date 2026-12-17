import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/main.dart' as app;
import 'package:ketoclub/screens/map_screen.dart';

void main() {
  group('main', () {
    testWidgets('launches the app through the composition root', (
      tester,
    ) async {
      // Act: the real entry point, under the test binding.
      app.main();
      await tester.pump();

      // Assert: the first tab is the restaurant map (issue #653).
      expect(find.byType(MapScreen), findsOneWidget);
    });
  });
}
