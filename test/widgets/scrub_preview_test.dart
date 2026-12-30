import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/services/scrub_preview_source.dart';
import 'package:plezy/widgets/video_controls/widgets/scrub_preview.dart';
import 'package:plezy/widgets/video_controls/widgets/timeline_slider.dart';

import '../test_helpers/theme.dart';

/// A picture that is there when the test says so.
class _Picture extends ImageProvider<_Picture> {
  final Completer<ImageInfo> _there = Completer();
  int asked = 0;

  Future<void> arrive() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = Colors.blue);
    _there.complete(ImageInfo(image: recorder.endRecording().toImageSync(32, 18)));
  }

  void fail() => _there.completeError(StateError('offline'));

  @override
  Future<_Picture> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Picture key, ImageDecoderCallback decode) {
    asked++;
    return OneFrameImageStreamCompleter(_there.future);
  }
}

void main() {
  setUpAll(() => LocaleSettings.setLocaleSync(AppLocale.en));

  SheetScrubFrame tile(ImageProvider sheet, int column) => SheetScrubFrame(
    sheet: sheet,
    tileColumn: column,
    tileRow: 0,
    sheetColumns: 10,
    sheetRows: 10,
    sourceTileSize: const Size(320, 180),
  );

  Future<void> show(WidgetTester tester, ScrubFrame? frame) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(width: 320, height: 240, child: ScrubPicture(frame: frame)),
      ),
    ),
  );

  bool visible(WidgetTester tester) {
    final fade = find.byType(AnimatedOpacity);
    return fade.evaluate().isNotEmpty && tester.widget<AnimatedOpacity>(fade).opacity == 1;
  }

  testWidgets('shows nothing before the picture is there', (tester) async {
    final sheet = _Picture();
    await show(tester, tile(sheet, 0));
    expect(visible(tester), isFalse);
    await sheet.arrive();
    await tester.pump();
    await tester.pump();
    expect(visible(tester), isTrue);
    expect(tester.getSize(find.byType(AspectRatio)), const Size(320, 180));
    await show(tester, tile(sheet, 1));
    expect(visible(tester), isTrue);
    expect(sheet.asked, 1);
    await show(tester, null);
    expect(visible(tester), isFalse);
  });

  testWidgets('the last picture stays for a moment only while the next one comes', (tester) async {
    final first = _Picture();
    final second = _Picture();
    await show(tester, tile(first, 0));
    await first.arrive();
    await tester.pump();
    await tester.pump();
    await show(tester, tile(second, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(visible(tester), isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    expect(visible(tester), isFalse, reason: 'it belongs to another place in the film');
    await second.arrive();
    await tester.pump();
    await tester.pump();
    expect(visible(tester), isTrue);
  });

  testWidgets('a picture that could not be had is not asked for with every move', (tester) async {
    final sheet = _Picture();
    await show(tester, tile(sheet, 0));
    sheet.fail();
    await tester.pump();
    for (var column = 1; column < 5; column++) {
      await show(tester, tile(sheet, column));
    }
    expect(visible(tester), isFalse);
    expect(sheet.asked, 1);
  });

  group('above the bar', () {
    late List<Duration> looks;

    Future<TestGesture> hover(WidgetTester tester, {double width = 1000, required double at}) async {
      tester.view.physicalSize = Size(width, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      looks = [];
      final sheet = _Picture();
      await sheet.arrive();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: TimelineSlider(
                position: Duration.zero,
                duration: const Duration(hours: 1),
                chapters: const [],
                chaptersLoaded: true,
                onSeek: (_) {},
                onSeekEnd: (_) {},
                thumbnailDataBuilder: (time) {
                  looks.add(time);
                  return tile(sheet, 0);
                },
              ),
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getRect(find.byType(TimelineSlider)).centerLeft + Offset(at, 0));
      await tester.pumpAndSettle();
      return mouse;
    }

    testWidgets('picture and time follow the mouse without a jump', (tester) async {
      final mouse = await hover(tester, at: 500);
      expect(find.text('30:00'), findsOneWidget);
      expect(looks.last, const Duration(minutes: 30));
      final picture = tester.getRect(find.byType(AspectRatio));
      final bar = tester.getRect(find.byType(TimelineSlider));
      final time = tester.getRect(find.text('30:00'));
      expect(picture.center.dx, 500);
      expect(picture.bottom, lessThan(time.top));
      expect(time.bottom, lessThan(bar.top));
      await mouse.moveBy(const Offset(1, 0));
      await tester.pump();
      expect(tester.getRect(find.byType(AspectRatio)).center.dx, 501);
      await mouse.moveTo(const Offset(500, 10));
      await tester.pumpAndSettle();
      expect(find.byType(ScrubPreview), findsNothing);
    });

    testWidgets('they stay on the bar at both ends', (tester) async {
      final mouse = await hover(tester, at: 0);
      expect(tester.getRect(find.byType(AspectRatio)).left, 0);
      expect(tester.getRect(find.text('0:00')).left, greaterThan(0));
      await mouse.moveBy(const Offset(999, 0));
      await tester.pump();
      expect(tester.getRect(find.byType(AspectRatio)).right, 1000);
      expect(tester.getRect(find.textContaining('59:5')).right, lessThan(1000));
    });

    testWidgets('a large window gets a large picture', (tester) async {
      await hover(tester, width: 2400, at: 1200);
      expect(tester.getSize(find.byType(AspectRatio)).width, 320);
    });
  });
}
