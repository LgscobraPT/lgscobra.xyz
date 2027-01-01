import 'dart:math' as math;

/// How the strip of scenes moves under somebody's hand.
///
/// A film has a picture every few seconds, far more than an eye can follow
/// while it flies. So the strip shows every picture only to somebody who takes
/// their time. The faster it goes, the more it leaves out: every second one,
/// every fourth, and so on, always the same ones. Once it slows down it opens
/// up again and shows what lies between.
class SceneMotion {
  SceneMotion({required this.count, required double target, double finest = 1})
    : assert(count > 0),
      _target = target,
      _wasTarget = target,
      _finest = finest {
    _level = _levelFor(finest);
    _zoom = _Spring(_level);
    _place = _Spring(scene);
  }

  /// How many pictures the film has.
  final int count;

  /// What is in the middle of the strip, between two pictures as a rule.
  double get place => _place.at;
  late final _Spring _place;

  /// How much the strip leaves out: 0 shows every picture, 1 every second one,
  /// 2 every fourth. In between, those on their way out are narrow.
  double get zoom => _zoom.at;
  late final _Spring _zoom;

  /// Where [zoom] goes.
  late int _level;

  double _target;
  double _wasTarget;
  double _finest;
  double _rush = 0;
  bool _moved = false;
  bool _landed = false;

  /// How many scenes in a second still can be told apart.
  static const double _bearable = 7;

  /// The strip always has room for about this many steps across the film.
  static const int _leastSteps = 8;

  /// Per second. Higher follows the hand closer, lower runs smoother.
  static const double _pull = 16;

  /// The same for cards that close, and for those that open: the latter are
  /// there to be looked at.
  static const double _closes = 33;
  static const double _opens = 13;

  /// The picture in the middle once the strip has come to rest: the one
  /// closest to the hand among those on show.
  int get scene => sceneAt(_target);

  bool get isStill => !_moved && place == scene && zoom == _level && _rush == 0;

  /// Which of the scenes on show stands for the place [at].
  int sceneAt(double at) {
    final step = 1 << _level;
    final last = (count - 1) ~/ step;
    return (at / step).round().clamp(0, last) * step;
  }

  int _levelFor(double finest) {
    final most = math.max(0, _log2(count / _leastSteps).floor());
    return _log2(math.max(1, finest)).round().clamp(0, most);
  }

  /// The hand is at [target], a place as [place] is one. It can't tell scenes
  /// closer than [finest] apart.
  void aim(double target, {double finest = 1}) {
    if (_landed || (target == _target && finest == _finest)) return;
    _target = target;
    _finest = finest;
    _moved = true;
  }

  /// From now on it only goes to [scene], and shows nothing else on the way.
  void land() {
    _target = _wasTarget = scene.toDouble();
    _rush = 0;
    _landed = true;
  }

  /// Time goes by: [seconds] since the last call.
  void advance(double seconds) {
    if (seconds <= 0) return;
    final rush = (_target - _wasTarget).abs() / seconds;
    _wasTarget = _target;
    _moved = false;
    _rush += (rush - _rush) * (1 - math.exp(-seconds / (rush > _rush ? 0.05 : 0.15)));
    if (rush == 0 && _rush < 0.05) _rush = 0;

    final wanted = math.max(_finest, _rush / _bearable);
    // Not for a little: cards would open and close all the time.
    if (!_landed && (_log2(math.max(1, wanted)) - _level).abs() > 0.6) _level = _levelFor(wanted);
    _zoom.pull(_level, _level > zoom ? _closes : _opens, seconds, rest: 0.004);

    _place.pull(scene, _pull, seconds, rest: 0.002 * (1 << _level));
  }

  /// The pictures on show close to the middle, going outwards from there.
  /// [at] counts in cards from the middle, and [width] is the part of a card
  /// that is open. Stops on each side where [reaches] says so.
  Iterable<({int scene, double at, double width})> cards(bool Function(double at) reaches) sync* {
    final whole = zoom.floor();
    final step = 1 << whole;
    final middle = place / step;
    // Every second one is on its way out, so all of them move closer.
    final apart = math.pow(0.5, zoom - whole).toDouble();
    final last = (count - 1) ~/ step;
    final first = middle.round().clamp(0, last);

    ({int scene, double at, double width}) card(int i) =>
        (scene: i * step, at: (i - middle) * apart, width: i.isOdd ? apart * 2 - 1 : 1);

    yield card(first);
    var left = true, right = true;
    for (var out = 1; left || right; out++) {
      right = right && first + out <= last && reaches((first + out - middle) * apart);
      if (right) yield card(first + out);
      left = left && first - out >= 0 && reaches((first - out - middle) * apart);
      if (left) yield card(first - out);
    }
  }

  static double _log2(num x) => math.log(x) / math.ln2;
}

/// Something that is drawn to a place and never swings past it.
class _Spring {
  _Spring(num at) : at = at.toDouble();

  double at;
  double _speed = 0;

  /// [seconds] of being drawn to [goal] with [strength]. Closer than [rest] it
  /// is there.
  void pull(num goal, double strength, double seconds, {required double rest}) {
    final away = at - goal;
    final push = _speed + strength * away;
    final calm = math.exp(-strength * seconds);
    at = goal + (away + push * seconds) * calm;
    _speed = (_speed - strength * push * seconds) * calm;
    if ((at - goal).abs() < rest && _speed.abs() < rest * 10) {
      at = goal.toDouble();
      _speed = 0;
    }
  }
}
