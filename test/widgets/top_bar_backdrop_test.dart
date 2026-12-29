import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/top_bar_backdrop.dart';

void main() {
  group('the bar over a page', () {
    Future<ValueNotifier<bool>> pumpBar(WidgetTester tester) async {
      final moved = ValueNotifier(false);
      addTearDown(moved.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: monoTheme(MonoPalette.cobra),
          home: Align(
            alignment: Alignment.topCenter,
            child: TopBarBackdrop(moved: moved, height: 68, start: 12, end: 148, child: const Text('Home')),
          ),
        ),
      );
      return moved;
    }

    final island = find.byType(BackdropFilter);

    testWidgets('has nothing around it while the page is at its top', (tester) async {
      await pumpBar(tester);
      expect(island, findsNothing);
    });

    testWidgets('becomes an island that reaches no edge of the window, and goes away again', (tester) async {
      final moved = await pumpBar(tester);
      moved.value = true;
      await tester.pumpAndSettle();
      expect(tester.getRect(island), const Rect.fromLTRB(12, 8, 800 - 148, 60));
      expect(tester.getSize(find.byType(TopBarBackdrop)).height, 68);

      moved.value = false;
      await tester.pumpAndSettle();
      expect(island, findsNothing);
    });

    testWidgets('leaves the page below it to the mouse', (tester) async {
      var pressed = 0;
      final moved = ValueNotifier(true);
      addTearDown(moved.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: monoTheme(MonoPalette.cobra),
          home: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => pressed++),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: TopBarBackdrop(moved: moved, height: 68, start: 12, end: 148, child: const SizedBox.expand()),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Right below the bar, where the dark still reaches.
      await tester.tapAt(const Offset(400, 80));
      expect(pressed, 1);
    });
  });

  group('whether a page has moved', () {
    late PageMoved moved;
    setUp(() => moved = PageMoved());
    tearDown(() => moved.dispose());

    Future<void> pumpPage(WidgetTester tester, Widget page) => tester.pumpWidget(
      MaterialApp(
        home: NotificationListener<ViewportNotificationMixin>(
          onNotification: moved.follow,
          child: Scaffold(body: page),
        ),
      ),
    );

    Widget list(Key key, {int rows = 60, bool? primary = false}) => ListView.builder(
      key: key,
      primary: primary,
      itemCount: rows,
      itemExtent: 100,
      itemBuilder: (_, index) => Text('$index'),
    );

    testWidgets('follows the page down and back to its top', (tester) async {
      await pumpPage(tester, list(const Key('a')));
      expect(moved.value, isFalse);
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(moved.value, isTrue);
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(moved.value, isFalse);
    });

    testWidgets('ignores a row that scrolls sideways', (tester) async {
      await pumpPage(
        tester,
        ListView.builder(
          scrollDirection: Axis.horizontal,
          itemCount: 60,
          itemExtent: 100,
          itemBuilder: (_, index) => Text('$index'),
        ),
      );
      await tester.drag(find.byType(ListView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(moved.value, isFalse);
    });

    testWidgets('a new page in its place is at its top', (tester) async {
      await pumpPage(tester, list(const Key('a')));
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await pumpPage(tester, list(const Key('b')));
      await tester.pumpAndSettle();
      expect(moved.value, isFalse);
    });

    testWidgets('a list that shrinks to nothing brings it back to its top', (tester) async {
      await pumpPage(tester, list(const Key('a')));
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await pumpPage(tester, list(const Key('a'), rows: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(moved.value, isFalse);
    });

    testWidgets('a heading that floats back in does not count as the top', (tester) async {
      final heading = ScrollController();
      addTearDown(heading.dispose);
      await pumpPage(
        tester,
        NestedScrollView(
          controller: heading,
          floatHeaderSlivers: true,
          headerSliverBuilder: (_, _) => const [SliverAppBar(floating: true, snap: true, title: Text('Films'))],
          body: list(const Key('a'), primary: null),
        ),
      );
      final gesture = await tester.startGesture(const Offset(400, 500));
      await gesture.moveBy(const Offset(0, -450));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 100));
      await tester.pumpAndSettle();
      expect(heading.offset, 0);
      expect(moved.value, isTrue);
      await gesture.up();
    });
  });
}
