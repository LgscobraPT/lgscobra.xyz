import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/gliding_bar.dart';
import 'package:plezy/widgets/home_stage.dart';

const _blue = LinearGradient(colors: [Color(0xFF0000FF), Color(0xFF0000FF)]);

void main() {
  late ValueNotifier<double> progress;

  setUp(() => progress = ValueNotifier(0));
  tearDown(() => progress.dispose());

  Widget bar({double from = 0}) => SizedBox(
    width: 150,
    height: 3,
    child: GlidingBar(progress: progress, gradient: _blue, from: from),
  );

  final painted = find.descendant(of: find.byType(GlidingBar), matching: find.byType(CustomPaint));

  PaintPattern fills(double width) => paints..rrect(rrect: RRect.fromLTRBR(0, 0, width, 3, Radius.zero));

  testWidgets('it fills as far as the progress says, from its least length on', (tester) async {
    await tester.pumpWidget(Center(child: bar(from: 30)));
    expect(tester.renderObject(painted), fills(30));
    progress.value = 0.5;
    await tester.pump();
    expect(tester.renderObject(painted), fills(90));
    progress.value = 1;
    await tester.pump();
    expect(tester.renderObject(painted), fills(150));
  });

  testWidgets('it asks for no frame behind another page or outside the window, and catches up', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Widget page({required bool onTop}) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery.fromView(
        view: tester.view,
        child: TickerMode(
          enabled: onTop,
          child: SingleChildScrollView(
            controller: scroll,
            child: Column(children: [bar(), const SizedBox(height: 3000)]),
          ),
        ),
      ),
    );

    await tester.pumpWidget(page(onTop: true));
    progress.value = 0.1;
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();

    await tester.pumpWidget(page(onTop: false));
    progress.value = 0.2;
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(page(onTop: true));
    expect(tester.renderObject(painted), fills(30));

    scroll.jumpTo(400);
    await tester.pump();
    progress.value = 0.4;
    expect(tester.binding.hasScheduledFrame, isFalse);

    scroll.jumpTo(0);
    await tester.pump();
    progress.value = 0.5;
    await tester.pump();
    expect(tester.renderObject(painted), fills(75));
  });

  testWidgets('a mini image fills by less than a pixel at a time', (tester) async {
    final stage = StageRotation()..update(count: 3, running: true);
    final steps = <double>[];
    var last = 0.0;
    stage.progress.addListener(() {
      steps.add((stage.progress.value - last) * 152);
      last = stage.progress.value;
    });
    await tester.pump(const Duration(seconds: 8));
    expect(steps.length, greaterThan(200));
    expect(steps, everyElement(inExclusiveRange(0, 1)));
    expect(stage.progress.value, closeTo(8 / 9, 0.01));
    stage.dispose();
  });
}
