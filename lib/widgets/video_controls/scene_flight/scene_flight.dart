import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Rect;

import 'scene_motion.dart';

enum SceneFlightPhase {
  idle,

  /// Somebody flies.
  flying,

  /// They let go, and the scene in the middle becomes the film.
  landing,

  /// They want back to where they were.
  leaving,
}

/// Flying through the scenes of a film: while somebody drags along the
/// timeline, the whole screen is a strip of scenes, and the one in the middle
/// is where the film goes on once they let go.
///
/// The timeline steers it, and the strip (`SceneStrip`) draws it.
class SceneFlight extends ChangeNotifier {
  /// Shorter than this there is nothing to fly through.
  static const int _fewest = 12;

  /// From one picture to the next, as long as a strip is there to show them.
  Duration? _step;
  SceneFlightPhase _phase = SceneFlightPhase.idle;
  SceneMotion? _motion;
  Duration _from = Duration.zero;
  double _bottom = 0;
  Rect? _origin;

  /// The scene in the middle.
  final ValueNotifier<Duration> scene = ValueNotifier(Duration.zero);

  /// How much the strip stands before the film, 0 to 1. What darkens the film
  /// for the controls on it would darken the strip too.
  final ValueNotifier<double> cover = ValueNotifier(0);

  SceneFlightPhase get phase => _phase;
  bool get isFlying => _phase == SceneFlightPhase.flying;
  SceneMotion? get motion => _motion;

  /// Where the film was before.
  Duration get from => _from;

  /// Where the room for the strip ends: what is below, such as the timeline,
  /// stays as it is. In the window.
  double get bottom => _bottom;

  /// The small picture that the strip comes out of, in the window.
  Rect? get origin => _origin;

  /// Pictures every [step] are there to be flown through, or none are.
  void offer(Duration? step) => _step = step;

  bool mayFly(Duration duration) {
    final step = _step;
    return step != null && step > Duration.zero && duration >= step * _fewest;
  }

  /// Takes off at [target], in a film of [duration] that was at [from]. A hand
  /// can't tell two places closer than [finest] apart.
  void begin({
    required Duration from,
    required Duration target,
    required Duration duration,
    required Duration finest,
    required double bottom,
    Rect? origin,
  }) {
    if (!mayFly(duration)) return;
    _from = from;
    _bottom = bottom;
    _origin = origin;
    _motion = SceneMotion(
      count: (duration.inMilliseconds / _step!.inMilliseconds).ceil(),
      target: placeOf(target),
      finest: _scenes(finest),
    );
    _phase = SceneFlightPhase.flying;
    _tellScene();
    notifyListeners();
  }

  void steer(Duration target, {required Duration finest}) {
    if (!isFlying) return;
    _motion!.aim(placeOf(target), finest: _scenes(finest));
    _tellScene();
  }

  /// Time goes by: [seconds] since the last call.
  void advance(double seconds) {
    if (!isFlying) return;
    _motion!.advance(seconds);
    _tellScene();
  }

  /// Goes down on the scene in the middle and says when in the film it is.
  Duration land() {
    assert(isFlying);
    _motion!.land();
    _phase = SceneFlightPhase.landing;
    notifyListeners();
    return scene.value;
  }

  /// Calls it off.
  void leave() {
    if (!isFlying && _phase != SceneFlightPhase.landing) return;
    _phase = SceneFlightPhase.leaving;
    notifyListeners();
  }

  /// The strip is gone.
  void end() {
    if (_phase == SceneFlightPhase.idle) return;
    _phase = SceneFlightPhase.idle;
    _motion = null;
    notifyListeners();
  }

  double _scenes(Duration time) => time.inMicroseconds / _step!.inMicroseconds;

  /// Where on the strip [time] is.
  double placeOf(Duration time) => _scenes(time) - 0.5;

  /// The server takes each picture in the middle of the time it stands for, so
  /// that is where the film shows the same.
  Duration timeOf(int scene) => _step! * scene + _step! ~/ 2;

  /// Whoever goes back to the first scene wants the film from its beginning.
  void _tellScene() => scene.value = _motion!.scene == 0 ? Duration.zero : timeOf(_motion!.scene);
}
