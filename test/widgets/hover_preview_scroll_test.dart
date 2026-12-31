import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/theme/aurora.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/hover_preview.dart';

import '../test_helpers/media_items.dart';

void main() {
  late ScrollController page;
  late TestPointer mouse;

  setUp(() => page = ScrollController());
  tearDown(() => page.dispose());

  Finder card() => find.byType(AuroraButton);

  Future<void> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Scaffold(
            body: ListView(
              controller: page,
              children: [
                for (var i = 0; i < 20; i++)
                  Align(
                    child: HoverPreviewRegion(
                      item: testMediaItem(id: 'm$i', title: 'Film $i'),
                      onOpen: () {},
                      child: const SizedBox(width: 200, height: 300),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.addPointer(location: Offset.zero));
    addTearDown(() => tester.sendEventToBinding(mouse.removePointer()));
  }

  Future<void> openCard(WidgetTester tester) async {
    await tester.sendEventToBinding(mouse.hover(const Offset(640, 350)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 330));
    await tester.pump(const Duration(milliseconds: 300));
    expect(card(), findsOneWidget);
  }

  testWidgets('the wheel scrolls the page from the first notch with a card open', (tester) async {
    await pump(tester);
    await openCard(tester);

    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    expect(page.offset, 100);
    // The card is still shrinking away.
    await tester.pump(const Duration(milliseconds: 20));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    expect(page.offset, 200);

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(card(), findsNothing);
  });

  testWidgets('no card opens while posters pass under the mouse, until it moves again', (tester) async {
    await pump(tester);
    await openCard(tester);
    for (var notch = 1; notch <= 4; notch++) {
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(page.offset, 100.0 * notch);
      expect(card(), findsNothing);
    }

    // The hand shakes a little on the wheel.
    await tester.sendEventToBinding(mouse.hover(const Offset(643, 351)));
    await tester.pump(const Duration(seconds: 1));
    expect(card(), findsNothing);

    await tester.sendEventToBinding(mouse.hover(const Offset(655, 360)));
    await tester.pump(const Duration(milliseconds: 330));
    await tester.pump(const Duration(milliseconds: 300));
    expect(card(), findsOneWidget);
  });

  testWidgets('a scroll before the card opens keeps it closed', (tester) async {
    await pump(tester);
    await tester.sendEventToBinding(mouse.hover(const Offset(640, 350)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
    await tester.pump(const Duration(seconds: 1));
    expect(page.offset, 40);
    expect(card(), findsNothing);
  });

  testWidgets('no card opens under a resting mouse while a page changes with what is typed', (tester) async {
    await pump(tester);
    await openCard(tester);
    HoverPreview.waitForMouse();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(card(), findsNothing);

    // Another title comes to lie under the mouse.
    page.jumpTo(600);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(card(), findsNothing);

    await tester.sendEventToBinding(mouse.hover(const Offset(642, 351)));
    await tester.pump(const Duration(seconds: 1));
    expect(card(), findsNothing);
    await tester.sendEventToBinding(mouse.hover(const Offset(655, 360)));
    await tester.pump(const Duration(milliseconds: 330));
    await tester.pump(const Duration(milliseconds: 300));
    expect(card(), findsOneWidget);
  });

  testWidgets('two fingers on a touchpad scroll the page with a card open', (tester) async {
    await pump(tester);
    await openCard(tester);
    final fingers = TestPointer(2, PointerDeviceKind.trackpad);
    await tester.sendEventToBinding(fingers.panZoomStart(const Offset(640, 350)));
    for (var i = 1; i <= 5; i++) {
      await tester.sendEventToBinding(
        fingers.panZoomUpdate(
          const Offset(640, 350),
          pan: Offset(0, -40.0 * i),
          timeStamp: Duration(milliseconds: 16 * i),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(page.offset, greaterThan(100));
    await tester.sendEventToBinding(fingers.panZoomEnd(timeStamp: const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(card(), findsNothing);
  });
}
