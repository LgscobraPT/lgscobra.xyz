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

  test('on a computer the film stays whole, and everything has one place for every shape of it', () {
    for (final size in windows) {
      final usual = resolve(size)!;
      for (final aspect in [4 / 3, 1.85, 2.39, 9 / 16]) {
        final layout = resolve(size, aspect: aspect)!;
        final reason = '$size $aspect';
        expect(layout.arrangement, PauseArrangement.wide, reason: reason);
        expect(layout.picture, PauseLayout.fit(aspect, Offset.zero & size), reason: reason);
        expect(
          (layout.side, layout.time, layout.cast, layout.cardHeight, layout.top(), layout.titleRoom()),
          (usual.side, usual.time, usual.cast, usual.cardHeight, usual.top(), usual.titleRoom()),
          reason: reason,
        );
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

  test('a long title leaves room for the time and two scenes', () {
    for (final size in windows) {
      final layout = resolve(size)!;
      final free = layout.time.left - PauseLayout.timeGap;
      expect(layout.titleRoom(scenes: false), free, reason: '$size');
      expect(layout.titleRoom(), inInclusiveRange(size.width * 0.36, free), reason: '$size');
      if (size.width < 1100) continue;
      final left = free - layout.titleRoom() - PauseLayout.titleGap;
      for (final aspect in [4 / 3, 16 / 9, 2.39, 2.76]) {
        expect(left, greaterThanOrEqualTo(2 * layout.cardOf(aspect).width + PauseLayout.sceneGap), reason: '$size');
      }
    }
  });

  test('a picture that fills the window is taken as large as the window', () {
    final layout = resolve(const Size(1600, 900), aspect: 2.39, fills: true)!;
    expect(layout.picture, const Rect.fromLTWH(0, 0, 1600, 900));
  });

  test('scenes cover as much whatever the shape of the film', () {
    final layout = resolve(const Size(1920, 1080))!;
    final (wide, tall) = (layout.cardOf(2.39), layout.cardOf(4 / 3));
    expect(wide.width / wide.height, closeTo(2.39, 0.05));
    expect(tall.width / tall.height, closeTo(4 / 3, 0.05));
    expect(wide.width * wide.height, closeTo(tall.width * tall.height, 400));
    expect(layout.cardOf(4).aspectRatio, lessThan(2.7));
  });

  test('a phone on its side keeps its own controls free', () {
    const padding = EdgeInsets.symmetric(horizontal: 40);
    for (final size in const [Size(915, 412), Size(844, 390), Size(667, 375)]) {
      final layout = resolve(size, touch: true, padding: padding)!;
      expect(layout.arrangement, PauseArrangement.across);
      final buttons = Rect.fromCenter(center: (Offset.zero & size).center, width: 340, height: 76);
      expect(layout.scenes.overlaps(buttons), isFalse, reason: '$size');
      expect(layout.time.overlaps(buttons), isFalse, reason: '$size');
      expect(layout.scenes.bottom, lessThanOrEqualTo(size.height - 60));
      expect(layout.time.left, 128, reason: 'where the title begins, next to the way back');
      expect(layout.cardOf(4 / 3).height, lessThanOrEqualTo(layout.scenes.height));
      expect(layout.timeShape, PauseTimeShape.beside, reason: '$size');
    }
  });

  test('a tablet on its side has the scenes and the time in one line above its timeline', () {
    const padding = EdgeInsets.only(top: 24, bottom: 20);
    for (final size in const [Size(1280, 800), Size(1366, 1024), Size(1024, 768)]) {
      final layout = resolve(size, touch: true, padding: padding)!;
      expect(layout.arrangement, PauseArrangement.tablet, reason: '$size');
      expect(layout.timeShape, PauseTimeShape.end);
      expect(layout.scenes.bottom, layout.time.bottom);
      expect(layout.scenes.right, lessThan(layout.time.left));
      expect(layout.time.right, size.width - layout.side);
      expect(layout.time.bottom, size.height - 20 - 62);
      final buttons = Rect.fromCenter(
        center: Offset(size.width / 2, 24 + (size.height - 44) / 2),
        width: 340,
        height: 84,
      );
      expect(layout.top(), greaterThan(buttons.bottom), reason: '$size');
      expect(layout.extras!.dy, inInclusiveRange(24 + 60, buttons.top - 48), reason: 'below the title: $size');
    }
  });

  test('an upright phone has it all below the picture', () {
    final layout = resolve(const Size(412, 915), touch: true)!;
    expect(layout.arrangement, PauseArrangement.below);
    expect(layout.scenes.top, greaterThan(layout.picture.bottom));
    expect(layout.time.top, greaterThan(layout.scenes.bottom));
    expect(layout.time.bottom, lessThan(915 - 80));
    expect(layout.cast.top, greaterThan(layout.picture.bottom));
    expect(layout.timeShape, PauseTimeShape.stacked);
  });

  test('a phone without room for the evening keeps the scenes and the words', () {
    final short = resolve(const Size(412, 732), touch: true)!;
    expect(short.timeShape, PauseTimeShape.words);
    expect(short.time.height, greaterThanOrEqualTo(40));
    expect(short.cardHeight, greaterThanOrEqualTo(52));
    expect(short.scenes.bottom, lessThan(short.time.top));

    final small = resolve(const Size(568, 320), touch: true)!;
    expect(small.timeShape, PauseTimeShape.words);
  });

  test('nothing where there is no room', () {
    expect(resolve(const Size(420, 300)), isNull);
    expect(resolve(const Size(900, 380)), isNull);
    expect(resolve(Size.zero), isNull);
    expect(resolve(const Size(568, 280), touch: true), isNull);
    expect(resolve(const Size(412, 915), touch: true, aspect: 0.5), isNull);
    expect(resolve(const Size(1600, 900), aspect: double.nan), isNull);
  });
}
