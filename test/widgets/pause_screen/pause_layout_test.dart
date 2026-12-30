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

  test('on a computer the picture stays where it is, and the frame closes in on it', () {
    for (final size in const [Size(2529, 1369), Size(1920, 1080), Size(1280, 720), Size(800, 600), Size(3440, 1440)]) {
      for (final aspect in [4 / 3, 16 / 9, 2.39, 9 / 16]) {
        final layout = resolve(size, aspect: aspect)!;
        final reason = '$size $aspect';
        expect(layout.arrangement, PauseArrangement.wide, reason: reason);
        expect(layout.picture.width / layout.picture.height, closeTo(aspect, 0.001), reason: reason);
        expect((layout.picture.center - (Offset.zero & size).center).distance, lessThan(0.001), reason: reason);
        expect(layout.picture.expandToInclude(layout.frame), layout.picture, reason: reason);
        expect(layout.frame.top, greaterThanOrEqualTo(44), reason: 'the way back stands above it: $reason');
        expect(layout.frame.height, greaterThan(layout.picture.height * 0.9), reason: reason);
      }
    }
  });

  test('the time stands on the picture or above it, not across its edge', () {
    for (final size in const [Size(2529, 1369), Size(1600, 900), Size(1100, 1000), Size(900, 1200)]) {
      for (final aspect in [16 / 9, 2.39]) {
        final PauseLayout(:time, :frame, :picture) = resolve(size, aspect: aspect)!;
        final inside = frame.expandToInclude(time) == frame;
        expect(inside || time.bottom <= picture.top, isTrue, reason: '$size $aspect: $time, $frame');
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
      expect(layout.time.left, 56);
      expect(layout.cardOf(4 / 3).height, lessThanOrEqualTo(layout.scenes.height));
      expect(layout.timeShape, PauseTimeShape.beside, reason: '$size');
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
