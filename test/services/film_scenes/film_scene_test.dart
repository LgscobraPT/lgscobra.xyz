import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/film_scenes/film_scene.dart';

import '../../test_helpers/scene_pictures.dart';

void main() {
  List<int> times(Iterable<FilmScene> scenes) => [for (final scene in scenes) scene.time.inSeconds];

  group('the scenes that lead up to a moment', () {
    test('start seconds ago and go back in longer and longer steps', () {
      final kept = [for (var time = 0; time <= 1200; time += 12) sceneAt(time)];
      final scenes = times(scenesLeadingTo(const Duration(seconds: 1200), kept, count: 6));
      expect(scenes, hasLength(6));
      expect(scenes, [...scenes]..sort(), reason: 'oldest first');
      expect(1200 - scenes.last, 12);
      expect(1200 - scenes.first, inInclusiveRange(540, 660));
      final steps = [for (var i = 1; i < 6; i++) scenes[i] - scenes[i - 1]];
      expect(steps, [...steps]..sort((a, b) => b - a));
    });

    test('leave out what is still on screen and what is yet to come', () {
      final kept = [sceneAt(80), sceneAt(93), sceneAt(100), sceneAt(130)];
      expect(times(scenesLeadingTo(const Duration(seconds: 100), kept, count: 6)), [80]);
      expect(scenesLeadingTo(const Duration(seconds: 85), kept, count: 6), isEmpty);
      expect(scenesLeadingTo(const Duration(seconds: 100), kept, count: 0), isEmpty);
    });

    test('are all there are while there are few', () {
      final kept = [sceneAt(10), sceneAt(24), sceneAt(40)];
      expect(times(scenesLeadingTo(const Duration(seconds: 60), kept, count: 3)), [10, 24, 40]);
      expect(scenesLeadingTo(const Duration(seconds: 60), const [], count: 3), isEmpty);
    });

    test('do not repeat a picture where another one is close by', () {
      // Somebody talks: every other picture is of the same face.
      final kept = [for (var i = 0; i < 20; i++) sceneAt(i * 12, tint: i.isEven ? 1 : 100 + i)];
      final scenes = scenesLeadingTo(const Duration(seconds: 240), kept, count: 5);
      final faces = scenes.where((scene) => scene.look.differenceFrom(kept.first.look) == 0);
      expect(faces.length, lessThanOrEqualTo(1));
    });
  });

  group('which scenes to give up', () {
    test('none while there is room', () {
      expect(scenesToDrop(Duration.zero, [sceneAt(1), sceneAt(20)], most: 2), isEmpty);
    });

    test('those far from here first, but never the ends', () {
      final kept = [for (var time = 0; time < 3600; time += 12) sceneAt(time)];
      const here = Duration(seconds: 3590);
      final dropped = scenesToDrop(here, kept, most: 72);
      final left = [...kept]..removeWhere(dropped.contains);
      expect(left, hasLength(72));
      expect(left.first, kept.first);
      expect(left.last, kept.last);
      final lastMinutes = left.where((scene) => scene.time > const Duration(seconds: 3400)).length;
      final firstMinutes = left.where((scene) => scene.time < const Duration(seconds: 200)).length;
      expect(lastMinutes, greaterThan(firstMinutes * 3));
    });
  });
}
