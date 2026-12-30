import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/film_scenes/scene_look.dart';

import '../../test_helpers/scene_pictures.dart';

void main() {
  const black = (0, 0, 0);
  const white = (255, 255, 255);

  test('tells pictures apart', () {
    final shot = SceneLook.of(shotOf(1));
    final sameShotLater = SceneLook.of(paintedPicture(96, 54, (x, y) => (44 + x * 2, 53, (y * 4) % 256)));
    expect(shot.differenceFrom(SceneLook.of(shotOf(1))), 0);
    expect(shot.differenceFrom(sameShotLater), lessThan(0.02));
    expect(shot.differenceFrom(SceneLook.of(shotOf(3))), greaterThan(0.1));
    expect(
      SceneLook.of(
        paintedPicture(40, 30, (_, _) => black),
      ).differenceFrom(SceneLook.of(paintedPicture(40, 30, (_, _) => white))),
      1,
    );
  });

  test('knows the picture by its patches', () {
    final look = SceneLook.of(paintedPicture(60, 40, (x, y) => x < 30 ? (200, 0, 0) : (0, 0, 100)));
    expect(look.patches.take(3), [200, 0, 0]);
    expect(look.patches.skip((SceneLook.columns - 1) * 3).take(3), [0, 0, 100]);
    expect(SceneLook.fromBytes(look.patches)!.differenceFrom(look), 0);
    expect(SceneLook.fromBytes(look.patches.sublist(1)), isNull);
  });

  group('black edges', () {
    test('of a wide film in a tall picture', () {
      final frame = SceneFrame.of(paintedPicture(160, 90, (x, y) => y < 9 || y >= 81 ? black : (x + 60, 90, 120)))!;
      expect(frame.top, closeTo(0.1, 0.001));
      expect(frame.bottom, closeTo(0.1, 0.001));
      expect(frame.left, 0);
      expect(frame.right, 0);
    });

    test('a logo in a corner does not end them', () {
      final frame = SceneFrame.of(
        paintedPicture(160, 90, (x, y) {
          if (y == 4 && x == 100) return white;
          return x < 16 || y < 9 ? black : (x + 60, 90, 120);
        }),
      )!;
      expect(frame.top, closeTo(0.1, 0.001));
      expect(frame.left, closeTo(0.1, 0.001));
    });

    test('nothing to see is no picture', () {
      expect(SceneFrame.of(paintedPicture(80, 45, (_, _) => black)), isNull);
      expect(SceneFrame.of(paintedPicture(80, 45, (_, _) => white)), isNull);
      expect(SceneFrame.of(paintedPicture(80, 45, (x, y) => y == 20 && x < 20 ? white : (6, 6, 8))), isNull);
      expect(SceneFrame.of(shotOf(1)), isNotNull);
    });

    test('count as far as every picture has them', () {
      const dark = SceneFrame(left: 0.3, top: 0.12, right: 0.2, bottom: 0.13);
      const light = SceneFrame(top: 0.12, bottom: 0.12);
      final common = dark.within(light);
      expect([common.left, common.top, common.right, common.bottom], [0, 0.12, 0, 0.12]);
    });
  });
}
