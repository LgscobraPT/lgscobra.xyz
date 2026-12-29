import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/theme/aurora.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/hover_preview.dart';

import '../test_helpers/media_items.dart';

const _width = 200.0;
const _height = 330.0;

void main() {
  late TestPointer mouse;
  late List<int> tapped;
  late ValueNotifier<bool> ticking;

  /// Twelve titles, in one scrolling row or in lines of six.
  Future<void> pump(WidgetTester tester, {required bool grid}) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tapped = [];
    ticking = ValueNotifier(true);
    addTearDown(ticking.dispose);
    Widget title(BuildContext _, int i) => HoverPreviewRegion(
      // The third one has nothing to play, but makes room like the others.
      item: i == 2 ? null : testMediaItem(id: 'm$i', title: 'Film $i'),
      onOpen: () {},
      child: GestureDetector(
        key: ValueKey(i),
        onTap: () => tapped.add(i),
        child: const ColoredBox(
          color: Colors.blue,
          child: SizedBox(width: _width, height: _height),
        ),
      ),
    );
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.only(top: 100),
              child: SizedBox(
                height: grid ? null : _height,
                child: ValueListenableBuilder(
                  valueListenable: ticking,
                  builder: (_, enabled, child) => TickerMode(enabled: enabled, child: child!),
                  child: CustomScrollView(
                    scrollDirection: grid ? Axis.vertical : Axis.horizontal,
                    slivers: [
                      SliverHoverPreviewRow(
                        sliver: grid
                            ? SliverGrid.builder(
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 6,
                                  mainAxisExtent: _height,
                                ),
                                itemCount: 12,
                                itemBuilder: title,
                              )
                            : SliverList.builder(itemCount: 12, itemBuilder: title),
                      ),
                      const SliverToBoxAdapter(child: SizedBox.square(dimension: 60)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.addPointer(location: Offset.zero));
    addTearDown(() => tester.sendEventToBinding(mouse.removePointer()));
  }

  /// Where title [i] is painted, pushed or not.
  double seenLeft(WidgetTester tester, int i) {
    final box = tester.renderObject<RenderBox>(find.byKey(ValueKey(i)));
    final layer = box.debugLayer ?? _layerAbove(box);
    var left = 0.0;
    for (Layer? at = layer; at != null; at = at.parent) {
      if (at is OffsetLayer) left += at.offset.dx;
    }
    return left;
  }

  Future<void> hover(WidgetTester tester, Offset at) async {
    await tester.sendEventToBinding(mouse.hover(at));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 330));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Finder open(String title) => find.ancestor(of: find.text(title), matching: find.byType(Overlay));

  for (final grid in [false, true]) {
    final where = grid ? 'grid' : 'row';

    testWidgets('a title in a $where widens in place and its neighbours stand aside', (tester) async {
      await pump(tester, grid: grid);
      final pitch = grid ? 1280 / 6 : _width;
      final before = [for (var i = 0; i < 6; i++) seenLeft(tester, i)];
      await hover(tester, Offset(pitch * 3.5, 250));

      expect(open('Film 3'), findsOneWidget);
      final left = before[3] - seenLeft(tester, 2) - pitch;
      final right = seenLeft(tester, 4) - before[3] - pitch;
      expect(left, greaterThan(50));
      expect(right, greaterThan(50));
      // All of a side moves as one.
      expect(before[0] - seenLeft(tester, 0), closeTo(left, 0.01));
      expect(seenLeft(tester, 5) - before[5], closeTo(right, 0.01));
      // The open title fills exactly the room it was given, at its old height.
      final card = tester.getRect(find.ancestor(of: find.byType(AuroraButton), matching: find.byType(ClipRRect)).first);
      expect(card.left, closeTo(before[3] - left + 3, 0.5));
      expect(card.right, closeTo(before[3] + pitch + right - 3, 0.5));
      expect(card.height, closeTo(_height - 6, 0.5));

      await hover(tester, const Offset(640, 20));
      expect(find.byType(AuroraButton), findsNothing);
      expect([for (var i = 0; i < 6; i++) seenLeft(tester, i)], before);
    });

    testWidgets('a neighbour in a $where is found where it now stands', (tester) async {
      await pump(tester, grid: grid);
      final pitch = grid ? 1280 / 6 : _width;
      await hover(tester, Offset(pitch * 3.5, 250));
      final next = Offset(seenLeft(tester, 4) + 15, 250);

      await tester.sendEventToBinding(mouse.hover(next));
      await tester.pump();
      await tester.sendEventToBinding(mouse.down(next));
      await tester.sendEventToBinding(mouse.up());
      await tester.pump(const Duration(milliseconds: 500));
      expect(tapped, [4]);
    });

    testWidgets('the mouse moves on to the next title in a $where without a break', (tester) async {
      await pump(tester, grid: grid);
      final pitch = grid ? 1280 / 6 : _width;
      await hover(tester, Offset(pitch * 3.5, 250));
      final next = Offset(seenLeft(tester, 4) + 15, 250);
      await tester.sendEventToBinding(mouse.hover(next));
      await tester.pump(const Duration(milliseconds: 100));
      expect(open('Film 3'), findsOneWidget);
      await hover(tester, next);

      expect(open('Film 3'), findsNothing);
      expect(open('Film 4'), findsOneWidget);
      final card = tester.getRect(find.ancestor(of: find.byType(AuroraButton), matching: find.byType(ClipRRect)).first);
      expect(card.contains(next), isTrue);
    });
  }

  testWidgets('the first title widens to the right only as far as the window needs', (tester) async {
    await pump(tester, grid: false);
    await hover(tester, const Offset(40, 250));
    final card = tester.getRect(find.ancestor(of: find.byType(AuroraButton), matching: find.byType(ClipRRect)).first);
    expect(card.left, closeTo(3, 0.5));
    expect(card.contains(const Offset(40, 250)), isTrue);
    expect(seenLeft(tester, 1), closeTo(card.right + 3, 0.5));
  });

  testWidgets('a title cut off by the window is brought into sight in its own line', (tester) async {
    await pump(tester, grid: true);
    tester.view.physicalSize = const Size(1280, 600);
    await tester.pump();
    await hover(tester, const Offset(700, 560));
    final card = tester.getRect(find.ancestor(of: find.byType(AuroraButton), matching: find.byType(ClipRRect)).first);
    final poster = tester.getRect(find.byKey(const ValueKey(9)));
    expect(card.bottom, lessThanOrEqualTo(600));
    expect(card.top, closeTo(poster.top + 3, 0.5));
    expect(card.contains(const Offset(700, 560)), isTrue);
  });

  testWidgets('a page that goes out of sight takes its open title along', (tester) async {
    await pump(tester, grid: false);
    await hover(tester, const Offset(700, 250));
    expect(find.byType(AuroraButton), findsOneWidget);
    ticking.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(AuroraButton), findsNothing);
  });

  testWidgets('leaving while it opens brings everything back', (tester) async {
    await pump(tester, grid: false);
    await tester.sendEventToBinding(mouse.hover(const Offset(700, 250)));
    await tester.pump(const Duration(milliseconds: 330));
    await tester.pump(const Duration(milliseconds: 100));
    await hover(tester, const Offset(640, 20));
    expect(find.byType(AuroraButton), findsNothing);
    expect([for (var i = 0; i < 6; i++) seenLeft(tester, i)], [for (var i = 0; i < 6; i++) i * _width]);
  });
}

ContainerLayer? _layerAbove(RenderObject object) {
  for (RenderObject? at = object; at != null; at = at.parent) {
    if (at.isRepaintBoundary) return at.debugLayer;
  }
  return null;
}
