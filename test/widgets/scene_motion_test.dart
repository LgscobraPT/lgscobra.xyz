import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/video_controls/scene_flight/scene_motion.dart';

/// A film of two hours with a picture every ten seconds.
const _count = 720;

void _run(SceneMotion motion, double seconds, {double Function(double time)? hand, double fps = 60}) {
  for (var time = 0.0; time < seconds; time += 1 / fps) {
    if (hand != null) motion.aim(hand(time));
    motion.advance(1 / fps);
  }
}

List<int> _shown(SceneMotion motion, [double reach = 3]) => [
  for (final card in motion.cards((at) => at.abs() <= reach))
    if (card.width > 0.5) card.scene,
]..sort();

void main() {
  test('at rest it shows every picture, with the one under the hand in the middle', () {
    final motion = SceneMotion(count: _count, target: 300.4);
    _run(motion, 1);
    expect(motion.isStill, isTrue);
    expect(motion.scene, 300);
    expect(motion.place, 300);
    expect(_shown(motion), [297, 298, 299, 300, 301, 302, 303]);
  });

  test('the faster it goes the more it leaves out, and it opens up again after', () {
    final motion = SceneMotion(count: _count, target: 100);
    // Ten minutes of film a second.
    _run(motion, 1.5, hand: (time) => 100 + time * 60);
    final flying = _shown(motion);
    final step = flying[1] - flying[0];
    expect(step, greaterThanOrEqualTo(8));
    expect(flying, everyElement(predicate<int>((scene) => scene % step == 0)));
    _run(motion, 2);
    expect(motion.isStill, isTrue);
    expect(motion.scene, closeTo(190, 1));
    final after = _shown(motion);
    expect(after[1] - after[0], 1);
  });

  test('a hand that cannot tell two pictures apart is not offered them', () {
    final motion = SceneMotion(count: _count, target: 300, finest: 4);
    _run(motion, 1);
    expect(_shown(motion, 1), [296, 300, 304]);
    motion.aim(301, finest: 1);
    _run(motion, 1);
    expect(_shown(motion, 1), [300, 301, 302]);
  });

  test('closing and opening cards never make the others jump', () {
    final motion = SceneMotion(count: _count, target: 320);
    Map<int, double> places() => {
      for (final card in motion.cards((at) => at.abs() <= 4))
        if (card.width > 0) card.scene: card.at,
    };
    var before = places();
    var moved = <int, double>{};
    for (var i = 0; i < 240; i++) {
      // Speeds up, and stops halfway.
      if (i < 120) motion.aim(320 + i * i / 60);
      motion.advance(1 / 240);
      final now = places();
      final moves = {
        for (final MapEntry(key: scene, value: at) in now.entries)
          if (before[scene] case final was? when at.abs() < 2) scene: at - was,
      };
      for (final MapEntry(key: scene, value: move) in moves.entries) {
        final last = moved[scene];
        if (last != null) expect(move, closeTo(last, 0.04), reason: 'scene $scene, step $i');
      }
      before = now;
      moved = moves;
    }
  });

  test('moves the same at any speed of the screen', () {
    SceneMotion fly(double fps) {
      final motion = SceneMotion(count: _count, target: 100);
      _run(motion, 0.5, hand: (time) => 100 + time * 20, fps: fps);
      return motion;
    }

    expect(fly(60).place, closeTo(fly(360).place, 1));
  });

  test('never goes past the scene it goes to', () {
    final motion = SceneMotion(count: _count, target: 100)..aim(104);
    for (var i = 0; i < 400; i++) {
      motion.advance(1 / 240);
      expect(motion.place, lessThanOrEqualTo(104));
    }
    expect(motion.place, 104);
  });

  test('stays inside the film', () {
    for (final (at, scene) in [(-3.0, 0), (0.0, 0), (725.0, 719)]) {
      final motion = SceneMotion(count: _count, target: at);
      _run(motion, 0.5);
      expect(motion.scene, scene);
      expect(_shown(motion), everyElement(inInclusiveRange(0, 719)));
    }
    final coarse = SceneMotion(count: _count, target: 719, finest: 16);
    expect(coarse.scene, 704);
  });

  test('once landed it stays with the scene it landed on', () {
    final motion = SceneMotion(count: _count, target: 100);
    _run(motion, 1, hand: (time) => 100 + time * 60);
    final scene = motion.scene;
    motion
      ..land()
      ..aim(500);
    _run(motion, 2);
    expect(motion.scene, scene);
    expect(motion.place, scene);
  });
}
