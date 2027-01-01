import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screensaver/idle_watch.dart';
import 'package:plezy/utils/key_event_simulator.dart';

void main() {
  const minute = Duration(minutes: 1);

  /// [body] is told how often it was called so far.
  Future<void> watching(
    WidgetTester tester,
    Duration? Function() after,
    Future<void> Function(int Function() calls) body,
  ) async {
    var calls = 0;
    final watch = IdleWatch(after: after, onIdle: () => calls++)..start();
    await tester.pumpWidget(const MaterialApp(home: SizedBox.expand()));
    try {
      await body(() => calls);
    } finally {
      watch.dispose();
    }
    final before = calls;
    await tester.pump(minute * 5);
    expect(calls, before, reason: 'disposed');
  }

  testWidgets('tells when the time is up, and keeps telling', (tester) async {
    await watching(tester, () => minute, (calls) async {
      await tester.pump(const Duration(seconds: 55));
      expect(calls(), 0);
      await tester.pump(const Duration(seconds: 5));
      expect(calls(), 1);
      await tester.pump(IdleWatch.step);
      expect(calls(), 2);
    });
  });

  testWidgets('a finger, a key and a remote all count as somebody', (tester) async {
    await watching(tester, () => minute, (calls) async {
      final remote = KeyEventSimulatorController();
      addTearDown(remote.dispose);
      for (final touch in <Future<void> Function()>[
        () => tester.tapAt(const Offset(10, 10)),
        () => tester.sendKeyEvent(LogicalKeyboardKey.keyA),
        () async => remote.simulateKeyPress(LogicalKeyboardKey.arrowDown),
      ]) {
        await tester.pump(const Duration(seconds: 50));
        await touch();
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 50));
      expect(calls(), 0);
    });
  });

  testWidgets('a mouse that stands still is nobody', (tester) async {
    await watching(tester, () => minute, (calls) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(40, 40));
      await mouse.moveTo(const Offset(50, 50));
      await tester.pump(const Duration(seconds: 50));
      // Told again where it is, as Windows does.
      await mouse.moveTo(const Offset(50, 50));
      await tester.pump(const Duration(seconds: 15));
      expect(calls(), greaterThan(0));
      final before = calls();

      await mouse.moveTo(const Offset(51, 50));
      await tester.pump(const Duration(seconds: 50));
      expect(calls(), before);
      await mouse.removePointer();
    });
  });

  testWidgets('the time during which nobody wants to know does not count', (tester) async {
    Duration? after;
    await watching(tester, () => after, (calls) async {
      await tester.pump(minute * 90);
      after = minute;
      await tester.pump(const Duration(seconds: 50));
      expect(calls(), 0);
      await tester.pump(const Duration(seconds: 15));
      expect(calls(), greaterThan(0));
    });
  });
}
