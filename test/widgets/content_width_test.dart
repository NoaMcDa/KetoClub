// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ketoclub/widgets/content_width.dart';

/// Marks the child whose laid-out rectangle a test measures.
const Key _childKey = ValueKey('content');

/// Sets the test surface to [width] × [height] logical pixels for the rest
/// of the test.
void _useSurface(WidgetTester tester, double width, {double height = 800}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Pumps [body] as a [Scaffold] body wrapped in [ContentWidth], the shape
/// every screen uses.
Future<void> _pump(WidgetTester tester, Widget body, {double? maxWidth}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: maxWidth == null
            ? ContentWidth(child: body)
            : ContentWidth(maxWidth: maxWidth, child: body),
      ),
    ),
  );
}

void main() {
  group('ContentWidth', () {
    testWidgets('at phone width the child fills the whole width from the '
        'top-left corner, as it would without the wrapper', (tester) async {
      // Arrange
      _useSurface(tester, 390);

      // Act
      await _pump(tester, const SizedBox(key: _childKey, height: 100));

      // Assert
      final rect = tester.getRect(find.byKey(_childKey));
      expect(rect, const Rect.fromLTWH(0, 0, 390, 100));
    });

    testWidgets('a width exactly at the cap is passed through unchanged', (
      tester,
    ) async {
      // Arrange
      _useSurface(tester, contentMaxWidth);

      // Act
      await _pump(tester, const SizedBox(key: _childKey, height: 100));

      // Assert
      final rect = tester.getRect(find.byKey(_childKey));
      expect(rect, const Rect.fromLTWH(0, 0, contentMaxWidth, 100));
    });

    testWidgets('on a wide window the child is capped at contentMaxWidth '
        'and centred horizontally', (tester) async {
      // Arrange
      _useSurface(tester, 1440);

      // Act
      await _pump(tester, const SizedBox(key: _childKey, height: 100));

      // Assert: 1440 − 680 = 760, split evenly either side.
      final rect = tester.getRect(find.byKey(_childKey));
      expect(rect.width, contentMaxWidth);
      expect(rect.left, (1440 - contentMaxWidth) / 2);
      expect(rect.center.dx, 720);
    });

    testWidgets('on a wide window a short child stays at the top rather '
        'than floating to the middle of the screen', (tester) async {
      // Arrange
      _useSurface(tester, 1440);

      // Act
      await _pump(tester, const SizedBox(key: _childKey, height: 100));

      // Assert
      expect(tester.getRect(find.byKey(_childKey)).top, 0);
    });

    testWidgets('a child that sizes to its content still fills the capped '
        'column', (tester) async {
      // Arrange: a Text is only as wide as its words without a tight
      // width.
      _useSurface(tester, 1440);

      // Act
      await _pump(tester, const Text('Menu', key: _childKey));

      // Assert
      expect(tester.getSize(find.byKey(_childKey)).width, contentMaxWidth);
    });

    testWidgets('a scroll view child keeps the full height of the body', (
      tester,
    ) async {
      // Arrange
      _useSurface(tester, 1440, height: 600);

      // Act
      await _pump(
        tester,
        ListView(key: _childKey, children: const [SizedBox(height: 40)]),
      );

      // Assert
      final rect = tester.getRect(find.byKey(_childKey));
      expect(rect.height, 600);
      expect(rect.width, contentMaxWidth);
    });

    testWidgets('a caller-supplied maxWidth replaces the default cap', (
      tester,
    ) async {
      // Arrange
      _useSurface(tester, 1440);

      // Act
      await _pump(
        tester,
        const SizedBox(key: _childKey, height: 100),
        maxWidth: 1000,
      );

      // Assert
      final rect = tester.getRect(find.byKey(_childKey));
      expect(rect.width, 1000);
      expect(rect.left, 220);
    });

    test('the cap is 680 logical pixels (issue #221)', () {
      expect(contentMaxWidth, 680);
      expect(const ContentWidth(child: SizedBox()).maxWidth, contentMaxWidth);
    });
  });

  group('ContentAppBar (issue #593)', () {
    /// Pushes a page over a home page, so the bar has a Back button, with
    /// [bar] above a [ContentWidth] body of [column] logical pixels.
    Future<void> pumpPage(
      WidgetTester tester,
      ContentAppBar bar, {
      double column = contentMaxWidth,
    }) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: bar,
                body: ContentWidth(
                  maxWidth: column,
                  child: const SizedBox(key: _childKey, height: 100),
                ),
              ),
            ),
          );
      await tester.pumpAndSettle();
    }

    ContentAppBar bar() => ContentAppBar(
      appBar: AppBar(
        title: const Text('Title'),
        actions: [
          IconButton(
            key: const ValueKey('action'),
            icon: const Icon(Icons.settings),
            onPressed: () {},
          ),
        ],
      ),
    );

    testWidgets('at 1440 px Back, the title and the action sit over the '
        'column, not at the window edges', (tester) async {
      // Arrange
      _useSurface(tester, 1440);

      // Act
      await pumpPage(tester, bar());

      // Assert
      final column = tester.getRect(find.byKey(_childKey));
      expect(column.left, 380);
      final back = tester.getRect(find.byType(BackButton));
      final title = tester.getRect(find.text('Title'));
      final action = tester.getRect(find.byKey(const ValueKey('action')));
      expect(back.left, greaterThanOrEqualTo(column.left));
      expect(back.left, lessThan(column.left + 16));
      expect(title.left, greaterThan(back.right));
      expect(action.right, lessThanOrEqualTo(column.right));
      expect(action.right, greaterThan(column.right - 16));
    });

    testWidgets('maxWidthFor lines the bar up with a wider column', (
      tester,
    ) async {
      // Arrange
      _useSurface(tester, 1440);

      // Act
      await pumpPage(
        tester,
        ContentAppBar(
          maxWidthFor: (width) => width >= 1080 ? 1200 : contentMaxWidth,
          appBar: AppBar(title: const Text('Title')),
        ),
        column: 1200,
      );

      // Assert
      final column = tester.getRect(find.byKey(_childKey));
      expect(column.left, 120);
      final back = tester.getRect(find.byType(BackButton));
      expect(back.left, greaterThanOrEqualTo(column.left));
      expect(back.left, lessThan(column.left + 16));
    });

    testWidgets('at phone width the bar is the plain AppBar, unchanged', (
      tester,
    ) async {
      // Arrange
      _useSurface(tester, 390);

      // Act
      await pumpPage(tester, bar());

      // Assert
      expect(tester.getRect(find.byType(BackButton)).left, lessThan(16));
      expect(
        tester.getRect(find.byKey(const ValueKey('action'))).right,
        greaterThan(390 - 16),
      );
      expect(
        find.descendant(
          of: find.byType(ContentAppBar),
          matching: find.byType(ColoredBox),
        ),
        findsNothing,
      );
    });

    testWidgets('mirrors in a right-to-left layout: the title sits over '
        "the column's right edge", (tester) async {
      // Arrange
      _useSurface(tester, 1440);

      // Act
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              appBar: ContentAppBar(appBar: AppBar(title: const Text('T'))),
              body: const ContentWidth(child: SizedBox(key: _childKey)),
            ),
          ),
        ),
      );

      // Assert
      final column = tester.getRect(find.byKey(_childKey));
      final title = tester.getRect(find.text('T'));
      expect(title.right, lessThanOrEqualTo(column.right));
      expect(title.right, greaterThan(column.right - 24));
    });

    test('the bar is as tall as the AppBar it wraps', () {
      final appBar = AppBar(title: const Text('Title'));
      expect(ContentAppBar(appBar: appBar).preferredSize, appBar.preferredSize);
    });
  });
}
