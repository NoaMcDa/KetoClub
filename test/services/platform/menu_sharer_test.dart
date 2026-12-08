import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/services/platform/menu_sharer.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  group('SharePlusMenuSharer.outcomeOf (issue #586)', () {
    test('a completed share and a share whose target the platform cannot '
        'name are both shared; a closed sheet is dismissed', () {
      // Act & Assert: a completed Web Share answers `unavailable`, so it
      // must not read as a failure that copies the text a second time.
      expect(
        SharePlusMenuSharer.outcomeOf(ShareResultStatus.success),
        ShareOutcome.shared,
      );
      expect(
        SharePlusMenuSharer.outcomeOf(ShareResultStatus.unavailable),
        ShareOutcome.shared,
      );
      expect(
        SharePlusMenuSharer.outcomeOf(ShareResultStatus.dismissed),
        ShareOutcome.dismissed,
      );
    });
  });
}
