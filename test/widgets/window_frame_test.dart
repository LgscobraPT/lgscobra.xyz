import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/fullscreen_state_manager.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:plezy/widgets/window_frame.dart';

import '../test_helpers/theme.dart';

/// The window's own buttons float over the page. Over a playing video they come
/// and go with the player's controls, which used to take the mouse resting on a
/// button for a mouse that had left the window: they hid, the button let go of
/// the mouse, the player saw it again and showed them, many times a second.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const windowChannel = MethodChannel('window_manager');
  final windowCalls = <String>[];

  setUp(() {
    windowCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(windowChannel, (
      call,
    ) async {
      windowCalls.add(call.method);
      return call.method.startsWith('is') ? false : null;
    });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(windowChannel, null);
    WindowFrame.controlsVisible.value = true;
  });

  late PlayerChromeController chrome;
  late List<bool> changes;

  /// A playing video that fills the window, wired to the bar as the player is.
  Future<void> pumpPlayer(WidgetTester tester) async {
    chrome = PlayerChromeController();
    changes = [];
    chrome.addListener(() {
      if (changes.lastOrNull != chrome.controlsVisible) changes.add(chrome.controlsVisible);
      WindowFrame.controlsVisible.value = chrome.controlsVisible;
    });
    addTearDown(chrome.dispose);
    chrome.setPlaying(true);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [testMonoTokens]),
        builder: (context, child) => WindowFrame(child: child!),
        home: PlayerChromeInteractionRegion(
          controller: chrome,
          hideOnExit: true,
          child: GestureDetector(
            onTap: () {},
            child: const ColoredBox(color: Colors.black, child: SizedBox.expand()),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Offset button(WidgetTester tester, int index) => Offset(
    tester.getSize(find.byType(WindowFrame)).width - WindowFrame.buttonWidth * (2.5 - index),
    WindowFrame.barHeight / 2,
  );

  Future<TestGesture> mouseAt(WidgetTester tester, Offset position) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: position);
    addTearDown(mouse.removePointer);
    await tester.pump();
    return mouse;
  }

  testWidgets('the controls stay still while the mouse is on a window button', (tester) async {
    await pumpPlayer(tester);
    final mouse = await mouseAt(tester, const Offset(300, 300));
    await mouse.moveTo(const Offset(310, 300));
    await tester.pump();
    changes.clear();

    for (var index = 0; index < 3; index++) {
      for (var step = 0; step < 6; step++) {
        await mouse.moveTo(button(tester, index) + Offset(step.toDouble(), 0));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }
    expect(changes, everyElement(isTrue), reason: 'nothing hides and shows again under the mouse');

    // Resting there does not take the button away either.
    await tester.pump(const Duration(seconds: 10));
    expect(chrome.controlsVisible, isTrue);

    await mouse.moveTo(const Offset(300, 300));
    await tester.pump();
    expect(chrome.controlsVisible, isTrue);
    await tester.pump(const Duration(seconds: 4));
    expect(chrome.controlsVisible, isFalse, reason: 'back on the picture they hide by themselves again');
  });

  testWidgets('the first click on minimize minimizes, also when the mouse slips', (tester) async {
    await pumpPlayer(tester);
    final mouse = await mouseAt(tester, const Offset(300, 300));
    await tester.pump(const Duration(seconds: 4));
    expect(chrome.controlsVisible, isFalse, reason: 'the film plays without controls');

    await mouse.moveTo(button(tester, 0) - const Offset(4, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await mouse.moveTo(button(tester, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await mouse.down(button(tester, 0));
    await tester.pump(const Duration(milliseconds: 40));
    await mouse.moveBy(const Offset(4, 3));
    await tester.pump(const Duration(milliseconds: 40));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 300));

    expect(windowCalls.where((call) => call == 'minimize'), hasLength(1));
    expect(windowCalls, isNot(contains('startDragging')));
  });

  testWidgets('the controls hide when the mouse leaves the window, from the picture or from a button', (tester) async {
    await pumpPlayer(tester);
    var mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 300));
    await tester.pump();
    await mouse.removePointer();
    await tester.pump();
    expect(chrome.controlsVisible, isFalse);

    mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 300));
    await mouse.moveTo(const Offset(310, 300));
    await tester.pump();
    await mouse.moveTo(button(tester, 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(chrome.controlsVisible, isTrue);
    await mouse.removePointer();
    await tester.pump();
    expect(chrome.controlsVisible, isFalse);
  });

  testWidgets('going fullscreen from under the mouse lets the controls hide again', (tester) async {
    await pumpPlayer(tester);
    final mouse = await mouseAt(tester, const Offset(300, 300));
    await mouse.moveTo(button(tester, 1));
    await tester.pump(const Duration(milliseconds: 300));
    addTearDown(() => FullscreenStateManager().setFullscreen(false));
    FullscreenStateManager().setFullscreen(true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(chrome.controlsVisible, isFalse);
  });
}
