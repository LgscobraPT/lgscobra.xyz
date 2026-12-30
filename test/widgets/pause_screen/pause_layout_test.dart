import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_layout.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_time.dart';

void main() {
  PauseLayout? resolve(
    Size size, {
    double aspect = 16 / 9,
    bool fills = false,
    bool touch = false,
    EdgeInsets padding = EdgeInsets.zero,
  }) => PauseLayout.resolve(size: size, padding: padding, aspect: aspect, fills: fills, touch: touch);

  const windows = [
    Size(2529, 1369),
    Size(1920, 1080),
    Size(1280, 720),
    Size(800, 600),
    Size(3440, 1440),
    Size(560, 420),
  ];

  test('on a computer everything has one place for every shape of film', () {
    for (final size in windows) {
      final usual = resolve(size)!;
      expect(usual.arrangement, PauseArrangement.wide, reason: '$size');
      expect(usual.timeShape, PauseTimeShape.end, reason: '$size');
      for (final aspect in [4 / 3, 1.85, 2.39, 9 / 16]) {
        for (final fills in [false, true]) {
          expect(
            resolve(size, aspect: aspect, fills: fills),
            usual,
            reason: '$size $aspect $fills',
          );
        }
      }
    }
  });

  test('the time ends with the timeline, and the cast does too', () {
    for (final size in windows) {
      final PauseLayout(:time, :cast, :side) = resolve(size)!;
      expect(time.right, size.width - side, reason: '$size');
      expect(cast.right, size.width - side, reason: '$size');
      expect(cast.bottom, lessThan(size.height - 126), reason: 'the title and the timeline stay free: $size');
    }
  });

  test('a long title has all the room up to the time', () {
    for (final size in windows) {
      final layout = resolve(size)!;
      expect(layout.titleRoom, inExclusiveRange(size.width / 2, layout.time.left), reason: '$size');
    }
  });

  test('a phone on its side keeps its own controls free', () {
    const padding = EdgeInsets.symmetric(horizontal: 40);
    for (final size in const [Size(915, 412), Size(844, 390), Size(667, 375)]) {
      final layout = resolve(size, touch: true, padding: padding)!;
      expect(layout.arrangement, PauseArrangement.across);
      final buttons = Rect.fromCenter(center: (Offset.zero & size).center, width: 340, height: 76);
      expect(layout.time.overlaps(buttons), isFalse, reason: '$size');
      expect(layout.time.left, 128, reason: 'where the title begins, next to the way back');
      expect(layout.timeShape, PauseTimeShape.beside, reason: '$size');
    }
  });

  test('a tablet on its side has the time above its timeline', () {
    const padding = EdgeInsets.only(top: 24, bottom: 20);
    for (final size in const [Size(1280, 800), Size(1366, 1024), Size(1024, 768)]) {
      final layout = resolve(size, touch: true, padding: padding)!;
      expect(layout.arrangement, PauseArrangement.tablet, reason: '$size');
      expect(layout.timeShape, PauseTimeShape.end);
      expect(layout.time.right, size.width - layout.side);
      expect(layout.time.bottom, size.height - 20 - 62);
      final buttons = Rect.fromCenter(
        center: Offset(size.width / 2, 24 + (size.height - 44) / 2),
        width: 340,
        height: 84,
      );
      expect(layout.time.top, greaterThan(buttons.bottom), reason: '$size');
      expect(layout.extras!.dy, inInclusiveRange(24 + 60, buttons.top - 48), reason: 'below the title: $size');
    }
  });

  test('an upright phone has it all below the picture', () {
    for (final aspect in [4 / 3, 16 / 9, 2.39]) {
      final layout = resolve(const Size(412, 915), touch: true, aspect: aspect)!;
      final picture = (915 + 412 / aspect) / 2;
      expect(layout.arrangement, PauseArrangement.below);
      expect(layout.timeShape, PauseTimeShape.stacked);
      expect(layout.time.top, greaterThan(picture));
      expect(layout.time.bottom, 915 - 62 - 24, reason: 'above the timeline, whatever the film');
      expect(layout.cast.top, greaterThan(picture));
    }
  });

  test('a phone without room for the evening keeps the words', () {
    final short = resolve(const Size(412, 620), touch: true, aspect: 4 / 3)!;
    expect(short.arrangement, PauseArrangement.below);
    expect(short.timeShape, PauseTimeShape.words);
    expect(short.time.top, greaterThan((620 + 309) / 2));

    final small = resolve(const Size(568, 320), touch: true)!;
    expect(small.arrangement, PauseArrangement.across);
    expect(small.timeShape, PauseTimeShape.words);
  });

  test('nothing where there is no room', () {
    expect(resolve(const Size(420, 300)), isNull);
    expect(resolve(const Size(900, 380)), isNull);
    expect(resolve(Size.zero), isNull);
    expect(resolve(const Size(568, 280), touch: true), isNull);
    expect(resolve(const Size(412, 915), touch: true, aspect: 0.5), isNull);
    expect(resolve(const Size(412, 915), touch: true, fills: true), isNull, reason: 'nothing is below the picture');
    expect(resolve(const Size(1600, 900), aspect: double.nan), isNull);
  });
}
