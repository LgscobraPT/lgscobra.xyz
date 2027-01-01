import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/night/night_page.dart';
import 'package:plezy/night/night_pictures.dart';
import 'package:plezy/night/night_watch.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/window_frame.dart';

import '../test_helpers/media_items.dart';

/// Three episodes of twelve minutes, somebody last there at 0:40.
Night _night({int titles = 3}) => Night(
  titles: [
    for (var number = 1; number <= titles; number++)
      NightTitle(
        testMediaItem(id: 'e$number', kind: MediaKind.episode, title: 'Chapter $number', parentIndex: 1, index: number),
      ),
  ],
  marks: [
    for (var minute = 0; minute < titles * 12; minute++)
      NightMark(
        title: minute ~/ 12,
        position: Duration(minutes: minute % 12),
        at: DateTime(2027, 1, 1, 0, 40).add(Duration(minutes: minute)),
      ),
  ],
  lastSign: DateTime(2027, 1, 1, 0, 40),
  stoppedAt: DateTime(2027, 1, 1, 0, 40).add(Duration(minutes: titles * 12)),
);

class _Visit {
  _Visit(this.tester);

  final WidgetTester tester;

  /// Something on the page underneath.
  final FocusNode below = FocusNode();
  NightAnswer? answer;
  bool left = false;

  Future<void> open({Night? night, Size size = const Size(1280, 800)}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(below.dispose);
    final shown = night ?? _night();
    await tester.pumpWidget(
      InputModeTracker(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.cobra),
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
          home: Builder(
            builder: (context) => TextButton(
              focusNode: below,
              onPressed: () async {
                answer = await Navigator.of(context).push(
                  NightPage.route(
                    night: shown,
                    pictures: NightPictures(shown, sourceOf: (_) async => null),
                  ),
                );
                left = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> wake() async {
    await tester.tapAt(const Offset(200, 200));
    await tester.pumpAndSettle();
  }

  Future<void> key(LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  bool get isLit => WindowFrame.controlsVisible.value;
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  testWidgets('dark until somebody touches anything, and that only wakes it', (tester) async {
    final visit = _Visit(tester);
    await visit.open();
    expect(find.text('Paused at 01:16'), findsOneWidget);
    expect(visit.isLit, isFalse);
    // Everything else is there already, but not to be seen.
    for (final text in ['Did you fall asleep?', 'S1 E2 · Chapter 2', 'S1 E3', 'Watch from here']) {
      final shades = find.ancestor(of: find.text(text), matching: find.byType(Opacity));
      expect(tester.widgetList<Opacity>(shades).any((shade) => shade.opacity == 0), isTrue, reason: text);
    }
    final strip = find.ancestor(of: find.byKey(const ValueKey('night scenes')), matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(strip.first).opacity, 0);

    // Right where the button is.
    await tester.tapAt(tester.getCenter(find.text('Watch from here')));
    await tester.pumpAndSettle();
    expect(visit.left, isFalse);
    expect(visit.isLit, isTrue);
    expect(find.text('Paused at 01:16'), findsNothing);
    expect(find.text('Did you fall asleep?'), findsOneWidget);
    expect(find.textContaining('You were still here at 00:40'), findsOneWidget);
  });

  testWidgets('a mouse that lies still wakes nobody', (tester) async {
    final visit = _Visit(tester);
    await visit.open();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 300));
    await mouse.moveTo(const Offset(302, 301));
    await tester.pumpAndSettle();
    expect(visit.isLit, isFalse);
    await mouse.moveTo(const Offset(340, 310));
    await tester.pumpAndSettle();
    expect(visit.isLit, isTrue);
    await mouse.removePointer();
  });

  testWidgets('begins at the guess, and goes back to the scene that is chosen', (tester) async {
    final visit = _Visit(tester);
    await visit.open();
    await visit.wake();
    // A quarter of an hour after the last sign.
    expect(find.text('S1 E2 · Chapter 2'), findsOneWidget);
    expect(find.text('3:00 · around 00:55'), findsOneWidget);

    await visit.key(LogicalKeyboardKey.arrowLeft);
    await visit.key(LogicalKeyboardKey.arrowLeft);
    await visit.key(LogicalKeyboardKey.arrowLeft);
    await visit.key(LogicalKeyboardKey.arrowLeft);
    expect(find.text('S1 E1 · Chapter 1'), findsOneWidget);
    await visit.key(LogicalKeyboardKey.enter);
    expect(visit.left, isTrue);
    expect(visit.answer!.mark!.title, 0);
    expect(visit.answer!.mark!.position, const Duration(minutes: 7));
  });

  testWidgets('the key that wakes it is not an answer', (tester) async {
    final visit = _Visit(tester);
    await visit.open();
    await visit.key(LogicalKeyboardKey.enter);
    expect(visit.left, isFalse);
    expect(visit.isLit, isTrue);
    await visit.key(LogicalKeyboardKey.enter);
    expect(visit.left, isTrue);
    expect(visit.answer!.mark, isNotNull);
  });

  testWidgets('back wakes it first, and then leaves without an answer', (tester) async {
    final visit = _Visit(tester);
    await visit.open();
    await visit.key(LogicalKeyboardKey.escape);
    expect(visit.left, isFalse);
    expect(visit.isLit, isTrue);
    await visit.key(LogicalKeyboardKey.escape);
    expect(visit.left, isTrue);
    expect(visit.answer, isNull);
  });

  testWidgets('a system back wakes it first too', (tester) async {
    final visit = _Visit(tester);
    await visit.open();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(visit.left, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(visit.left, isTrue);
  });

  testWidgets('down from the scenes are the buttons', (tester) async {
    final visit = _Visit(tester);
    await visit.open();
    await visit.wake();
    await visit.key(LogicalKeyboardKey.arrowDown);
    await visit.key(LogicalKeyboardKey.arrowRight);
    await visit.key(LogicalKeyboardKey.enter);
    expect(visit.left, isTrue);
    expect(visit.answer, isNotNull);
    expect(visit.answer!.mark, isNull, reason: 'they were awake');
  });

  testWidgets('the keys stay here, whatever reaches for them underneath', (tester) async {
    final visit = _Visit(tester);
    await visit.open();
    visit.below.requestFocus();
    await tester.pumpAndSettle();
    expect(visit.below.hasFocus, isFalse);
    await visit.key(LogicalKeyboardKey.space);
    expect(visit.isLit, isTrue);

    await visit.key(LogicalKeyboardKey.arrowDown);
    visit.below.requestFocus();
    await tester.pumpAndSettle();
    await visit.key(LogicalKeyboardKey.arrowRight);
    await visit.key(LogicalKeyboardKey.enter);
    expect(visit.answer!.mark, isNull, reason: 'it went on from the button it was on');
  });

  testWidgets('a finger pulls the scenes along', (tester) async {
    final visit = _Visit(tester);
    await visit.open(size: const Size(390, 844));
    await visit.wake();
    for (var pull = 0; pull < 4; pull++) {
      await tester.dragFrom(const Offset(100, 400), const Offset(200, 0));
      await tester.pumpAndSettle();
    }
    expect(find.text('S1 E1 · Chapter 1'), findsOneWidget);
    await tester.tap(find.text('I was awake'));
    await tester.pumpAndSettle();
    expect(visit.answer!.mark, isNull);
  });

  testWidgets('a place on the line of the night', (tester) async {
    final visit = _Visit(tester);
    await visit.open();
    await visit.wake();
    await tester.tap(find.text('S1 E3'));
    await tester.pumpAndSettle();
    expect(find.text('S1 E3 · Chapter 3'), findsOneWidget);
  });

  testWidgets('everything fits on any screen', (tester) async {
    for (final size in const [
      Size(2560, 1370),
      Size(1280, 720),
      Size(900, 560),
      Size(360, 640),
      Size(390, 844),
      Size(844, 390),
      Size(640, 340),
      Size(1024, 1366),
    ]) {
      for (final titles in [1, 3]) {
        final visit = _Visit(tester);
        await visit.open(
          night: _night(titles: titles),
          size: size,
        );
        await visit.wake();
        expect(tester.takeException(), isNull, reason: '$size with $titles');
        final screen = Offset.zero & size;
        // The letters of the tests are twice as wide as real ones.
        if (size.shortestSide < 380) continue;
        for (final text in ['Did you fall asleep?', 'Watch from here', 'I was awake']) {
          final place = tester.getRect(find.text(text));
          expect(screen.expandToInclude(place), screen, reason: '$text at $place on $size');
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
  });
}
