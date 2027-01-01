import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import 'scene_reel.dart';
import 'scene_relief.dart';

/// Draws the scenes of a [SceneReel]: each on a net that moves what is near
/// more than what is far, so that a still looks like a place.
///
/// One scene becomes the next the way two films on one reel do, by light: the
/// bright parts of the new one come through first, and those of the old one
/// stay longest.
class ScenePainter extends CustomPainter {
  ScenePainter({required this.reel, required this.brightness, this.dust, this.still = false}) : super(repaint: reel);

  final SceneReel reel;

  /// Of the pictures, from 0 to 1.
  final double brightness;
  final SceneDust? dust;

  /// For who has animations turned off: pictures only follow each other.
  final bool still;

  /// How far what is near moves against what is far, as a share of the screen.
  static const _depth = 0.017;

  /// How much more what is near grows than what is far.
  static const _pull = 0.032;

  static final Uint16List _corners = () {
    const across = SceneRelief.across, down = SceneRelief.down;
    final corners = Uint16List(across * down * 6);
    var i = 0;
    for (var row = 0; row < down; row++) {
      for (var column = 0; column < across; column++) {
        final a = row * (across + 1) + column, b = a + across + 1;
        corners
          ..[i++] = a
          ..[i++] = a + 1
          ..[i++] = b
          ..[i++] = a + 1
          ..[i++] = b + 1
          ..[i++] = b;
      }
    }
    return corners;
  }();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    final scenes = reel.scenes;
    for (final entry in scenes) {
      _paintScene(canvas, size, entry.scene, appeared: entry.appeared, left: entry.left, way: still ? 0.5 : entry.way);
    }
    if (scenes.lastOrNull case final latest? when dust != null) {
      dust!.paint(
        canvas,
        size,
        now: reel.now,
        light: latest.scene.relief,
        before: scenes.length > 1 ? scenes.first.scene.relief : null,
        share: latest.appeared,
        strength: brightness,
      );
    }
  }

  void _paintScene(
    Canvas canvas,
    Size size,
    Scene scene, {
    required double appeared,
    required double left,
    required double way,
  }) {
    final image = scene.image;
    final relief = scene.relief;
    final positions = netFor(size, Size(image.width.toDouble(), image.height.toDouble()), relief, scene.path.at(way));
    final looks = Float32List(SceneRelief.points * 2);
    final shades = Int32List(SceneRelief.points);
    for (var row = 0, i = 0; row <= SceneRelief.down; row++) {
      final y = image.height * row / SceneRelief.down;
      for (var column = 0; column <= SceneRelief.across; column++, i++) {
        looks[i * 2] = image.width * column / SceneRelief.across;
        looks[i * 2 + 1] = y;
        final light = relief.light[i];
        // What is bright goes ahead when it comes and stays behind when it goes.
        final shown = _eased(appeared * 1.7 - 0.7 * (1 - light)) * (1 - _eased(left * 1.7 - 0.7 * light));
        final grey = (shown * brightness * 255).round();
        shades[i] = 0xFF000000 | grey << 16 | grey << 8 | grey;
      }
    }

    final paint = Paint()
      // Light on light, also where the two meet.
      ..blendMode = BlendMode.plus
      ..shader = ui.ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.identity().storage,
        filterQuality: FilterQuality.low,
      );
    final net = ui.Vertices.raw(
      VertexMode.triangles,
      positions,
      textureCoordinates: looks,
      colors: shades,
      indices: _corners,
    );
    canvas.drawVertices(net, BlendMode.modulate, paint);
    net.dispose();
    paint.shader?.dispose();
  }

  static double _eased(double value) {
    final x = value.clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  /// Where the points of the net lie on a screen of [size]. The picture always
  /// fills it.
  @visibleForTesting
  static Float32List netFor(Size size, Size picture, SceneRelief relief, SceneView view) {
    final scale = math.max(size.width / picture.width, size.height / picture.height) * view.zoom;
    final width = picture.width * scale, height = picture.height * scale;
    // The part of the picture that fits the screen stays inside it.
    final halfX = size.width / width / 2, halfY = size.height / height / 2;
    final centreX = view.centre.dx.clamp(halfX, math.max(halfX, 1 - halfX));
    final centreY = view.centre.dy.clamp(halfY, math.max(halfY, 1 - halfY));
    final depth = _depth * math.sqrt(size.width * size.height);

    final positions = Float32List(SceneRelief.points * 2);
    for (var row = 0, i = 0; row <= SceneRelief.down; row++) {
      final v = row / SceneRelief.down;
      for (var column = 0; column <= SceneRelief.across; column++, i++) {
        final u = column / SceneRelief.across;
        final near = relief.near[i];
        final grown = near * view.push * _pull;
        positions[i * 2] =
            size.width / 2 +
            (u - centreX) * width +
            (u - relief.focus.dx) * width * grown +
            near * view.side.dx * depth;
        positions[i * 2 + 1] =
            size.height / 2 +
            (v - centreY) * height +
            (v - relief.focus.dy) * height * grown +
            near * view.side.dy * depth;
      }
    }
    return positions;
  }

  @override
  bool shouldRepaint(ScenePainter old) =>
      old.reel != reel || old.brightness != brightness || old.dust != dust || old.still != still;
}

/// Dust in the beam of a projector: a few specks between the one who watches
/// and the picture, lit by it, some of them out of focus.
class SceneDust {
  SceneDust({this.count = 42, int seed = 7}) {
    final chance = math.Random(seed);
    _specks = [
      for (var i = 0; i < count; i++)
        (
          x: chance.nextDouble(),
          y: chance.nextDouble(),
          // Nearer ones are larger, softer and faster.
          near: math.pow(chance.nextDouble(), 2.2).toDouble(),
          drift: (chance.nextDouble() - 0.35) * 0.011,
          rise: -(0.003 + chance.nextDouble() * 0.007),
          phase: chance.nextDouble() * 2 * math.pi,
        ),
    ];
  }

  final int count;
  late final List<({double x, double y, double near, double drift, double rise, double phase})> _specks;

  static const _sides = 12;

  void paint(
    Canvas canvas,
    Size size, {
    required double now,
    required SceneRelief light,
    required SceneRelief? before,
    required double share,
    required double strength,
  }) {
    const corners = _sides + 1;
    final points = Float32List(count * corners * 2);
    final colours = Int32List(count * corners);
    final triangles = Uint16List(count * _sides * 3);
    final unit = size.shortestSide / 1000;
    for (final (i, speck) in _specks.indexed) {
      final pace = 1 + speck.near * 2.5;
      final x = _wrapped(speck.x + speck.drift * pace * now + 0.008 * math.sin(now * 0.21 + speck.phase));
      final y = _wrapped(speck.y + speck.rise * pace * now + 0.006 * math.cos(now * 0.17 + speck.phase));
      final radius = (1.5 + speck.near * 13) * unit + 0.6;
      final here = _lightAt(light, x, y) * share + (before == null ? 0 : _lightAt(before, x, y) * (1 - share));
      // It turns, and catches the light now and then.
      final glint = 0.55 + 0.45 * math.sin(now * (0.5 + 0.4 * speck.phase / math.pi) + speck.phase * 3);
      // Comes and goes at the edges, where it starts over.
      final inside = math.min(1.0, math.min(math.min(x, 1 - x), math.min(y, 1 - y)) / 0.06);
      final alpha = (0.05 + 0.5 * here) * glint * inside * (0.62 - 0.44 * speck.near) * strength;
      final tone = before == null ? light.tone : Color.lerp(before.tone, light.tone, share)!;
      final colour = Color.lerp(tone, const Color(0xFFFFFFFF), 0.55)!.withValues(alpha: alpha.clamp(0.0, 1.0));

      final first = i * corners;
      final centre = Offset((x * 1.1 - 0.05) * size.width, (y * 1.1 - 0.05) * size.height);
      points[first * 2] = centre.dx;
      points[first * 2 + 1] = centre.dy;
      colours[first] = colour.toARGB32();
      for (var side = 0; side < _sides; side++) {
        final angle = side * 2 * math.pi / _sides;
        final at = first + 1 + side;
        points[at * 2] = centre.dx + math.cos(angle) * radius;
        points[at * 2 + 1] = centre.dy + math.sin(angle) * radius;
        colours[at] = colour.withValues(alpha: 0).toARGB32();
        final triangle = (i * _sides + side) * 3;
        triangles[triangle] = first;
        triangles[triangle + 1] = at;
        triangles[triangle + 2] = first + 1 + (side + 1) % _sides;
      }
    }
    final net = ui.Vertices.raw(VertexMode.triangles, points, colors: colours, indices: triangles);
    canvas.drawVertices(net, BlendMode.dst, Paint()..blendMode = BlendMode.plus);
    net.dispose();
  }

  static double _wrapped(double value) => value - value.floorToDouble();

  static double _lightAt(SceneRelief relief, double x, double y) {
    final column = (x * SceneRelief.across).round(), row = (y * SceneRelief.down).round();
    return relief.light[row * (SceneRelief.across + 1) + column];
  }
}
