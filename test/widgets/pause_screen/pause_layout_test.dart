import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_layout.dart';

void main() {
  PauseLayout? resolve(
    Size size, {
    double aspect = 16 / 9,
    bool fills = false,
    bool movesPicture = true,
    bool touch = false,
    EdgeInsets padding = EdgeInsets.zero,
  }) => PauseLayout.resolve(
    size: size,
    padding: padding,
    aspect: aspect,
    fills: fills,
    movesPicture: movesPicture,
    touch: touch,
  );

  test('on a computer the picture stands beside the cast, whole and in its own shape', () {
    for (final size in const [Size(1920, 1080), Size(1600, 900), Size(1280, 720), Size(800, 600), Size(3440, 1440)]) {
      for (final aspect in [4 / 3, 16 / 9, 2.39, 9 / 16]) {
        final layout = resolve(size, aspect: aspect)!;
        expect(layout.arrangement, PauseArrangement.aside);
        expect(layout.to.width / layout.to.height, closeTo(aspect, 0.001), reason: '$size $aspect');
        expect(layout.from.width / layout.from.height, closeTo(aspect, 0.001), reason: '$size $aspect');
        expect(layout.to.overlaps(layout.panel), isFalse, reason: '$size $aspect');
        expect(layout.to.width, lessThan(layout.from.width));
        final window = Offset.zero & size;
        expect(window.expandToInclude(layout.to).expandToInclude(layout.panel), window);
      }
    }
  });

  test('a picture that fills the window keeps the shape of the window', () {
    final layout = resolve(const Size(1600, 900), aspect: 2.39, fills: true)!;
    expect(layout.from, const Rect.fromLTWH(0, 0, 1600, 900));
    expect(layout.to.width / layout.to.height, closeTo(1600 / 900, 0.001));
  });

  test('without margins the cast stands over the picture', () {
    final layout = resolve(const Size(1920, 1080), movesPicture: false)!;
    expect(layout.arrangement, PauseArrangement.over);
    expect(layout.to, layout.from);
  });

  test('a phone on its side keeps the buttons in the middle free', () {
    final layout = resolve(const Size(915, 412), touch: true, padding: const EdgeInsets.symmetric(horizontal: 40))!;
    expect(layout.arrangement, PauseArrangement.over);
    expect(layout.panel.left, greaterThanOrEqualTo(915 / 2 + 170));
    expect(layout.panel.right, 915 - 40);
  });

  test('an upright phone has the cast below the picture', () {
    final layout = resolve(const Size(412, 915), touch: true)!;
    expect(layout.arrangement, PauseArrangement.below);
    expect(layout.panel.top, greaterThan(layout.from.bottom));
    expect(layout.panel.bottom, lessThan(915 - 80));
  });

  test('nothing where there is no room', () {
    expect(resolve(const Size(420, 300)), isNull);
    expect(resolve(const Size(900, 380)), isNull);
    expect(resolve(Size.zero), isNull);
    expect(resolve(const Size(568, 320), touch: true), isNull);
    expect(resolve(const Size(412, 915), touch: true, aspect: 0.5), isNull);
    expect(resolve(const Size(1600, 900), aspect: double.nan), isNull);
  });
}
