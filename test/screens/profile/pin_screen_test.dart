import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/screens/profile/pin_screen.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';

void main() {
  tearDown(() {
    TvDetectionService.debugSetAppleTVOverride(null);
  });

  testWidgets('tapped keys enter the PIN, and the last can be taken back', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(false);
    String? result;
    await _pumpLauncher(tester, onResult: (pin) => result = pin);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Protected Profile'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    for (final key in ['1', '2', '9']) {
      await tester.tap(find.text(key));
      await tester.pump();
    }
    await tester.tap(find.byIcon(Symbols.backspace_rounded));
    await tester.pump();
    for (final key in ['3', '0']) {
      await tester.tap(find.text(key));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(result, '1230');
    expect(find.byType(PinScreen), findsNothing);
  });

  testWidgets('a wrong PIN is turned down on the page, and the next digit starts over', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(false);
    final tried = <String>[];
    String? result;
    await _pumpLauncher(
      tester,
      onResult: (pin) => result = pin,
      verify: (pin) {
        tried.add(pin);
        return pin == '1234';
      },
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await _type(tester, '9999');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(t.profiles.incorrectPinTryAgain), findsOneWidget);
    // Typing on before the shake is over.
    await _type(tester, '1');
    expect(find.text(t.profiles.incorrectPinTryAgain), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await _type(tester, '234');
    await tester.pumpAndSettle();

    expect(tried, ['9999', '1234']);
    expect(result, '1234');
  });

  testWidgets('a new PIN is typed twice, and starts over when they differ', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(false);
    String? result;
    await _pumpLauncher(tester, onResult: (pin) => result = pin, choosing: true);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text(t.profiles.choosePin), findsOneWidget);
    await _type(tester, '1234');
    await tester.pumpAndSettle();
    expect(find.text(t.profiles.repeatPin), findsOneWidget);
    await _type(tester, '1235');
    await tester.pumpAndSettle();
    expect(find.text(t.profiles.pinsDontMatch), findsOneWidget);
    expect(find.text(t.profiles.choosePin), findsOneWidget);

    await _type(tester, '5678');
    await tester.pumpAndSettle();
    await _type(tester, '5678');
    await tester.pumpAndSettle();
    expect(result, '5678');
  });

  testWidgets('forgetting the PIN closes the page only once it is dealt with', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(false);
    var dealtWith = false;
    var completed = false;
    await _pumpLauncher(tester, onResult: (_) => completed = true, onForgot: () async => dealtWith);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(t.profiles.forgotPin));
    await tester.pumpAndSettle();
    expect(find.byType(PinScreen), findsOneWidget);
    dealtWith = true;
    await tester.tap(find.text(t.profiles.forgotPin));
    await tester.pumpAndSettle();
    expect(find.byType(PinScreen), findsNothing);
    expect(completed, isTrue);
  });

  for (final size in const [Size(360, 640), Size(412, 892), Size(740, 360), Size(1280, 720), Size(1002, 600)]) {
    testWidgets('fits ${size.width.round()} x ${size.height.round()} without scrolling', (tester) async {
      TvDetectionService.debugSetAppleTVOverride(false);
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpLauncher(tester, onResult: (_) {}, onForgot: () async => false);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final page = tester.state<ScrollableState>(
        find.descendant(of: find.byType(PinScreen), matching: find.byType(Scrollable)).first,
      );
      expect(page.position.maxScrollExtent, 0);
    });
  }

  testWidgets('a last digit after an outside pop does not pop the route below', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(false);
    final navigatorKey = GlobalKey<NavigatorState>();
    String? pinResult = 'unchanged';
    bool? boolRouteResult;

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        theme: monoTheme(MonoPalette.dark),
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () async {
                  boolRouteResult = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (routeContext) {
                        return Scaffold(
                          body: Column(
                            children: [
                              const Text('External Bool Route'),
                              TextButton(
                                onPressed: () async {
                                  pinResult = await askForPin(routeContext, name: 'Protected Profile');
                                },
                                child: const Text('Open External PIN'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  );
                },
                child: const Text('Open External Bool Route'),
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Open External Bool Route'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open External PIN'));
    await tester.pumpAndSettle();

    await _type(tester, '123');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.digit4);
    navigatorKey.currentState!.pop();
    await tester.pump();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(pinResult, isNull);
    expect(boolRouteResult, isNull);
    expect(find.text('External Bool Route'), findsOneWidget);
    expect(find.byType(PinScreen), findsNothing);
  });

  testWidgets('D-pad keypad enters and submits PIN', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    String? result;

    await _pumpLauncher(tester, onResult: (pin) => result = pin);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('1'), findsOneWidget);
    expect(find.byIcon(Symbols.backspace_rounded), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);

    await _pressDpadKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 1
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight);
    await _pressDpadKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 2
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight);
    await _pressDpadKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 3
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft);
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft);
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown);
    await _pressDpadKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 4
    await tester.pumpAndSettle();

    expect(result, '1234');
    expect(find.byType(PinScreen), findsNothing);
  });

  testWidgets('held D-pad select activates each PIN key once', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    String? result;

    await _pumpLauncher(tester, onResult: (pin) => result = pin);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await _holdDpadSelect(tester); // 1
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight);
    await _pressDpadKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 2
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight);
    await _pressDpadKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 3
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft);
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft);
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown);
    await _pressDpadKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 4
    await tester.pumpAndSettle();

    expect(result, '1234');
    expect(find.byType(PinScreen), findsNothing);
  });

  testWidgets('Android TV keyboard-mapped enter/select activates highlighted PIN key', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    String? result;

    await _pumpLauncher(tester, onResult: (pin) => result = pin);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter); // 1
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight);
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 2
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight);
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter); // 3
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft);
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft);
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown);
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 4
    await tester.pumpAndSettle();

    expect(result, '1234');
    expect(find.byType(PinScreen), findsNothing);
  });

  testWidgets('TV PIN keypad reclaims focus after activation', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    final underlyingFocusNode = FocusNode(debugLabel: 'UnderlyingProfileScreen');
    final leakedKeys = <LogicalKeyboardKey>[];
    String? result;
    addTearDown(underlyingFocusNode.dispose);

    await _pumpLauncher(
      tester,
      onResult: (pin) => result = pin,
      underlyingFocusNode: underlyingFocusNode,
      onUnderlyingKey: (_, event) {
        if (event is KeyDownEvent) leakedKeys.add(event.logicalKey);
        return KeyEventResult.handled;
      },
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter); // 1
    underlyingFocusNode.requestFocus();
    await tester.pump();
    await tester.pump();

    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight);
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 2
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight);
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 3
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft);
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft);
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown);
    await _pressKeyboardMappedKey(tester, LogicalKeyboardKey.select, PhysicalKeyboardKey.select); // 4
    await tester.pumpAndSettle();

    expect(result, '1234');
    expect(leakedKeys, isEmpty);
    expect(find.byType(PinScreen), findsNothing);
  });

  testWidgets('unowned keyboard keys remain available to ancestor handlers', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);

    await _pumpLauncher(tester, onResult: (_) {});
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final result = _dispatchKey(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.f12,
        logicalKey: LogicalKeyboardKey.f12,
        timeStamp: Duration.zero,
      ),
    );

    expect(result, KeyEventResult.ignored);
    expect(find.byType(PinScreen), findsOneWidget);
  });
  testWidgets('non-mobile PIN entry accepts physical keyboard digits', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    String? result;

    await _pumpLauncher(tester, onResult: (pin) => result = pin);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await _pressKey(tester, LogicalKeyboardKey.digit1);
    await _pressKey(tester, LogicalKeyboardKey.digit2);
    await _pressKey(tester, LogicalKeyboardKey.backspace);
    await _pressKey(tester, LogicalKeyboardKey.digit3);
    await _pressKey(tester, LogicalKeyboardKey.digit4);
    await _pressKey(tester, LogicalKeyboardKey.digit5);
    await tester.pumpAndSettle();

    expect(result, '1345');
    expect(find.byType(PinScreen), findsNothing);
  });

  testWidgets('D-pad goes on from the keypad to the forgotten PIN, and back', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    await _pumpLauncher(tester, onResult: (_) {}, onForgot: () async => false);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    for (var i = 0; i < 4; i++) {
      await _pressDpadKey(tester, LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown);
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'PinForgot');
    await _pressDpadKey(tester, LogicalKeyboardKey.arrowUp, PhysicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'PinKeypad');
  });
}

Future<void> _pumpLauncher(
  WidgetTester tester, {
  required ValueChanged<String?> onResult,
  bool Function(String pin)? verify,
  Future<bool> Function()? onForgot,
  bool choosing = false,
  FocusNode? underlyingFocusNode,
  FocusOnKeyEventCallback? onUnderlyingKey,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: monoTheme(MonoPalette.dark),
      home: Builder(
        builder: (context) {
          Widget body = TextButton(
            onPressed: () async {
              onResult(
                choosing
                    ? await choosePin(context, name: 'Protected Profile')
                    : await askForPin(context, name: 'Protected Profile', verify: verify, onForgot: onForgot),
              );
            },
            child: const Text('Open'),
          );
          if (underlyingFocusNode != null) {
            body = Focus(focusNode: underlyingFocusNode, onKeyEvent: onUnderlyingKey, child: body);
          }
          return Scaffold(body: body);
        },
      ),
    ),
  );
}

Future<void> _type(WidgetTester tester, String digits) async {
  for (final digit in digits.split('')) {
    await _pressKey(tester, LogicalKeyboardKey(digit.codeUnitAt(0)));
  }
}

Future<void> _pressKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

Future<void> _holdDpadSelect(WidgetTester tester) async {
  _dispatchKey(
    const KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.select,
      logicalKey: LogicalKeyboardKey.select,
      timeStamp: Duration.zero,
      deviceType: ui.KeyEventDeviceType.directionalPad,
    ),
  );
  _dispatchKey(
    const KeyRepeatEvent(
      physicalKey: PhysicalKeyboardKey.select,
      logicalKey: LogicalKeyboardKey.select,
      timeStamp: Duration(milliseconds: 100),
      deviceType: ui.KeyEventDeviceType.directionalPad,
    ),
  );
  _dispatchKey(
    const KeyUpEvent(
      physicalKey: PhysicalKeyboardKey.select,
      logicalKey: LogicalKeyboardKey.select,
      timeStamp: Duration(milliseconds: 200),
      deviceType: ui.KeyEventDeviceType.directionalPad,
    ),
  );
  await tester.pump();
}

Future<void> _pressDpadKey(WidgetTester tester, LogicalKeyboardKey logicalKey, PhysicalKeyboardKey physicalKey) async {
  _dispatchKey(
    KeyDownEvent(
      physicalKey: physicalKey,
      logicalKey: logicalKey,
      timeStamp: Duration.zero,
      deviceType: ui.KeyEventDeviceType.directionalPad,
    ),
  );
  await tester.pump();
}

Future<void> _pressKeyboardMappedKey(
  WidgetTester tester,
  LogicalKeyboardKey logicalKey,
  PhysicalKeyboardKey physicalKey,
) async {
  _dispatchKey(
    KeyDownEvent(
      physicalKey: physicalKey,
      logicalKey: logicalKey,
      timeStamp: Duration.zero,
      deviceType: ui.KeyEventDeviceType.keyboard,
    ),
  );
  await tester.pump();
}

KeyEventResult _dispatchKey(KeyEvent event) {
  FocusNode? node = FocusManager.instance.primaryFocus;
  while (node != null) {
    final result = node.onKeyEvent?.call(node, event) ?? KeyEventResult.ignored;
    if (result == KeyEventResult.handled) return result;
    node = node.parent;
  }
  return KeyEventResult.ignored;
}
