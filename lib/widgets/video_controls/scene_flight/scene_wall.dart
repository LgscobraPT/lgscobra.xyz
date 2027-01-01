import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Where the scenes of the strip stand: on the inside of a round wall, with
/// whoever flies in front of its middle. So the one in the middle is seen
/// straight and sharp, and the others grow towards the edges of the screen as
/// they rush by.
class SceneWall {
  /// A wall across a screen of [size] down to [bottom], for pictures of
  /// [aspect] (width / height).
  factory SceneWall({required Size size, required double bottom, required double aspect}) {
    final narrow = size.width < 600;
    final room = math.max(120.0, bottom - labelRoom);
    var width = math.min(size.width * (narrow ? _narrowShare : _share), 560.0);
    width = math.min(width, room * 0.5 * aspect);
    final card = Size(width, width / aspect);

    // At the edge of the screen a scene is this much larger. An upright phone
    // only shows the middle of the wall: round its narrow screen, the scenes
    // next to the middle one would stand behind whoever looks.
    const growth = 1.7;
    final wide = narrow ? size.width * _narrowShare / _share : size.width;
    final eye = wide * 0.74;
    final edge = wide / 2 / growth;
    final depth = eye * (1 - 1 / growth);
    final turn = 2 * math.atan(depth / edge);
    return SceneWall._(
      size: size,
      middle: Offset(size.width / 2, room * 0.54),
      card: card,
      pitch: (width + math.max(10, width * 0.045)) / (edge / math.sin(turn)),
      eye: eye,
      radius: edge / math.sin(turn),
    );
  }

  SceneWall._({
    required this.size,
    required this.middle,
    required this.card,
    required this.pitch,
    required this.eye,
    required this.radius,
  });

  /// What a scene takes of the width of the screen.
  static const double _share = 0.32;
  static const double _narrowShare = 0.64;

  /// What the time of the scene takes below the strip.
  static const double labelRoom = 76;

  /// How much the scene in the middle stands out.
  static const double lift = 1.2;

  final Size size;
  final Offset middle;

  /// A scene that is seen straight.
  final Size card;

  /// From one scene to the next along the wall, as an angle.
  final double pitch;

  /// From the eye to the middle of the wall.
  final double eye;
  final double radius;

  /// How far a place on the wall is from the eye, as a share of the middle.
  double _depth(double angle) => (eye - radius * (1 - math.cos(angle))) / eye;

  /// Where a place on the wall, [at] scenes from the middle, is on the screen,
  /// counted from [middle].
  double across(double at) => radius * math.sin(at * pitch) / _depth(at * pitch);

  /// Whether anything of a scene [at] scenes from the middle is on the screen.
  bool reaches(double at) {
    final inner = at.abs() - 0.5;
    if (inner <= 0) return true;
    return inner * pitch < 1.4 && across(inner) < size.width / 2;
  }

  /// Puts a scene drawn around (0, 0) in its place, [at] scenes from [middle].
  Float64List turn(double at) {
    final angle = at * pitch;
    final sin = math.sin(angle);
    final cos = math.cos(angle);
    return Float64List(16)
      ..[0] = cos
      ..[3] = -sin / eye
      ..[5] = 1
      ..[10] = 1
      ..[12] = radius * sin
      ..[15] = _depth(angle);
  }

  /// The scene in the middle, as it is on the screen.
  Rect get centre => Rect.fromCenter(center: middle, width: card.width * lift, height: card.height * lift);
}
