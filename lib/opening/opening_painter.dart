import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import 'opening_art.dart';
import 'opening_shapes.dart';
import 'opening_timeline.dart';

/// One picture of the opening: a snake of light crosses the dark, climbs into
/// the logo, lightning strikes it, the name is written, and at last the logo
/// grows until one is through it and in the app.
class OpeningPainter extends CustomPainter {
  OpeningPainter({required this.art, required this.time, required this.reveal, required this.shade, this.sparks = true})
    : super(repaint: Listenable.merge([time, reveal, shade]));

  final OpeningArt art;

  /// Seconds since the start.
  final ValueListenable<double> time;

  /// 0 while the logo stands, 1 when it has opened all the way.
  final ValueListenable<double> reveal;

  /// How dark the ground is. Below 1 only while it comes over a page that is
  /// already there.
  final ValueListenable<double> shade;
  final bool sparks;

  /// The launch screen's black, so the first picture does not show a change.
  static const Color ground = Color(0xFF030304);

  static const Color _ice = Color(0xFFDDF6FF);
  static const Color _cyan = Color(0xFF8BE9FF);
  static const Color _blue = Color(0xFF4DB8FF);
  static const Color _deep = Color(0xFF2F6BFF);

  static const int _bodyPoints = 220;

  /// Of the way it goes.
  static const double _bodyLength = 0.56;
  static const int _boltPoints = 25;
  static final LightRibbon _body = LightRibbon(_bodyPoints);
  static final LightRibbon _boltRibbon = LightRibbon(_boltPoints);
  static final List<_Spark> _strikeSparks = _Spark.shower(84, 7);
  static final List<_Spark> _lockSparks = _Spark.shower(30, 23);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = time.value;
    final stage = _Stage(size);
    final open = reveal.value;
    if (open > 0) {
      _paintReveal(canvas, stage, t, open);
      return;
    }
    if (t == 0 && shade.value == 1) _rehearse(canvas, stage);
    canvas.drawRect(Offset.zero & size, Paint()..color = ground.withValues(alpha: shade.value));

    final since = t - OpeningTimeline.strike;
    canvas.save();
    if (since > 0) {
      final knock = math.exp(-since / 0.085);
      final second = t - OpeningTimeline.lock;
      final knock2 = second > 0 ? 0.45 * math.exp(-second / 0.07) : 0.0;
      canvas.translate(
        stage.logoHeight * 0.022 * (knock * math.sin(since * 96) + knock2 * math.sin(second * 110)),
        stage.logoHeight * 0.026 * (knock * math.cos(since * 83) + knock2 * math.cos(second * 97)),
      );
    }
    if (since < 0.05) _paintBeforeStrike(canvas, stage, t);
    if (since > -0.05) _paintLogo(canvas, stage, t);
    if (since > 0 && since < 0.26) _paintLightning(canvas, stage, since);
    if (since > 0 && sparks) {
      _paintSparks(canvas, stage, _strikeSparks, since, stage.toScreen(const Offset(78, 104), t));
      _paintSparks(canvas, stage, _lockSparks, t - OpeningTimeline.lock, stage.toScreen(const Offset(70, 128), t));
    }
    canvas.restore();
    if (since > 0 && since < 0.6) _paintFlash(canvas, stage, t);
    _paintName(canvas, stage, t, 1, 1);
  }

  /// The graphics driver prepares each kind of drawing the first time it is
  /// asked for, which would hold up the strike. So all of it is drawn once
  /// before the clock starts, and covered.
  void _rehearse(Canvas canvas, _Stage stage) {
    const since = 0.02;
    const t = OpeningTimeline.third + 0.2;
    _paintSnake(canvas, stage, 0.9, 1, 0.1);
    _paintLogo(canvas, stage, t);
    _paintLightning(canvas, stage, since);
    if (sparks) _paintSparks(canvas, stage, _strikeSparks, since, stage.middle);
    _paintFlash(canvas, stage, OpeningTimeline.strike + since);
    _paintName(canvas, stage, t, 1, 1);
    _paintReveal(canvas, stage, t, 0.3);
    // In two halves: one rectangle over everything would let the driver leave
    // out what lies below.
    final half = Size(stage.size.width / 2 + 1, stage.size.height);
    final cover = Paint()..color = ground;
    canvas
      ..drawRect(Offset.zero & half, cover)
      ..drawRect(Offset(half.width - 2, 0) & half, cover);
  }

  // Before the strike ------------------------------------------------------

  void _paintBeforeStrike(Canvas canvas, _Stage stage, double t) {
    // Everything holds its breath for a moment before the lightning.
    final breath = 1 - 0.8 * _ramp(t, OpeningTimeline.strike - 0.07, OpeningTimeline.strike - 0.02);
    final travelled = _headAt(t);
    final head = stage.trail(travelled);

    // The logo is there from the start, unlit, as Android's launch screen shows
    // it too (splash_icon.xml). The snake's light passes over it.
    final near = _ramp(travelled, 0.35, 1.0);
    canvas.save();
    stage.applyLogo(canvas, t);
    final dim = 0.055 + 0.085 * math.exp(-t / 0.28);
    final whole = Paint()..color = const Color(0xFF9CC4E8).withValues(alpha: dim * breath);
    _drawLogo(canvas, whole);
    if (near > 0) {
      final light = stage.toLogo(head, t);
      _drawLogo(
        canvas,
        Paint()
          ..shader = ui.Gradient.radial(
            light,
            150,
            [
              _blue.withValues(alpha: 0.42 * near * breath),
              _deep.withValues(alpha: 0.12 * near * breath),
              _deep.withValues(alpha: 0),
            ],
            const [0, 0.42, 1],
          ),
      );
    }
    // Then it climbs up the cobra, piece by piece.
    final cells = art.cobraCells;
    for (var i = 0; i < cells.length; i++) {
      final start = OpeningTimeline.arrival - 0.10 + 0.21 * i / cells.length;
      final lit = _ramp(t, start, start + 0.07);
      if (lit == 0) continue;
      final spark = math.exp(-math.max(t - start - 0.03, 0) / 0.05);
      canvas.drawPath(
        cells[i],
        Paint()..color = Color.lerp(_blue, _ice, 0.25 + 0.75 * spark)!.withValues(alpha: lit * breath * 0.95),
      );
    }
    canvas.restore();

    _paintSnake(canvas, stage, travelled, _ramp(t, 0.0, 0.18) * breath, t);
    if (sparks) _paintShed(canvas, stage, t, breath);
  }

  /// Seen from above and made of light: a rim on both sides, a row of scales
  /// down its back, a head with a tongue. The tail goes exactly where the head
  /// has been.
  void _paintSnake(Canvas canvas, _Stage stage, double travelled, double power, double t) {
    final front = math.min(travelled, 1.0);
    final back = (travelled - _bodyLength).clamp(0.0, 1.0);
    if (front - back < 0.002 || power < 0.01) return;
    final thick = stage.logoHeight * 0.085;
    final spine = <Offset>[];
    final left = <Offset>[];
    final right = <Offset>[];
    final widths = Float64List(_bodyPoints);
    for (var i = 0; i < _bodyPoints; i++) {
      final s = back + (front - back) * i / (_bodyPoints - 1);
      // Measured from the head, so the body keeps its shape while it vanishes.
      final behind = (travelled - s) / _bodyLength;
      widths[i] = thick * math.pow((1 - behind).clamp(0.0, 1.0), 0.55) * (behind < 0.10 ? 0.78 + 2.2 * behind : 1);
      final at = stage.trail(s);
      final along = stage.trail(s + 0.004) - stage.trail(s - 0.004);
      final side = along.distance < 1e-6 ? Offset.zero : Offset(-along.dy, along.dx) / along.distance;
      spine.add(at);
      left.add(at + side * (widths[i] / 2));
      right.add(at - side * (widths[i] / 2));
    }
    double place(int i) => i / (_bodyPoints - 1);
    double fade(int i) => math.pow(place(i), 0.6).toDouble();
    double scale(int i) {
      final s = back + (front - back) * place(i);
      return math.sin(s * math.pi * 74).abs();
    }

    // Its light on the ground. A wide ribbon would fold over in the bends.
    const lights = 40;
    // Close together they would add up to white.
    final apart = ((front - back) * stage.trailLength / lights / (thick * 0.35)).clamp(0.0, 1.0);
    _paintLights(
      canvas,
      [for (var i = 0; i < lights; i++) spine[i * (_bodyPoints - 1) ~/ (lights - 1)]],
      thick * 2.9,
      [
        for (var i = 0; i < lights; i++)
          _deep.withValues(alpha: 0.30 * apart * power * math.pow(i / (lights - 1), 0.8)),
      ],
    );
    _body
      ..draw(canvas, spine, _blue, width: (i) => widths[i] * 1.5, strength: (i) => 0.42 * power * fade(i))
      ..draw(canvas, spine, _cyan, width: (i) => widths[i] * 0.72 * scale(i), strength: (i) => power * fade(i))
      ..draw(canvas, left, _ice, width: (i) => thick * 0.17, strength: (i) => 0.95 * power * fade(i))
      ..draw(canvas, right, _ice, width: (i) => thick * 0.17, strength: (i) => 0.95 * power * fade(i));

    // Its head goes into the cobra first.
    final head = power * (1 - _ramp(travelled, 0.97, 1.03));
    if (head < 0.01) return;
    final at = spine.last;
    final along = stage.trail(front) - stage.trail(front - 0.012);
    _paintLight(canvas, at, thick * 3.4, _blue, 0.42 * head);
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(along.direction)
      ..scale(thick);
    final flick = math.sin(math.pi * ((t * 2.9) % 1) * 2);
    if (flick > 0) {
      canvas.drawPath(
        Path()
          ..moveTo(1.4, 0)
          ..lineTo(1.5 + 0.55 * flick, 0)
          ..relativeQuadraticBezierTo(0.18, 0, 0.32 * flick, 0.19 * flick)
          ..moveTo(1.5 + 0.55 * flick, 0)
          ..relativeQuadraticBezierTo(0.18, 0, 0.32 * flick, -0.19 * flick),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.075
          ..color = _ice.withValues(alpha: head),
      );
    }
    canvas
      ..drawPath(_headShape, Paint()..color = _headFill.withValues(alpha: head))
      ..drawPath(
        _headShape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.10
          ..strokeJoin = StrokeJoin.round
          ..color = _ice.withValues(alpha: head),
      )
      ..drawPath(_eyes, Paint()..color = _ice.withValues(alpha: head))
      ..restore();
  }

  /// Along x, in widths of the body.
  static final Path _headShape = Path()
    ..moveTo(-0.5, 0.36)
    ..cubicTo(-0.25, 0.46, -0.1, 0.70, 0.18, 0.68)
    ..cubicTo(0.55, 0.64, 0.85, 0.36, 1.2, 0.24)
    ..cubicTo(1.38, 0.18, 1.46, 0.10, 1.46, 0)
    ..cubicTo(1.46, -0.10, 1.38, -0.18, 1.2, -0.24)
    ..cubicTo(0.85, -0.36, 0.55, -0.64, 0.18, -0.68)
    ..cubicTo(-0.1, -0.70, -0.25, -0.46, -0.5, -0.36)
    ..close();
  static final Path _eyes = Path()
    ..addPolygon(const [Offset(0.40, 0.46), Offset(0.92, 0.23), Offset(0.62, 0.22)], true)
    ..addPolygon(const [Offset(0.40, -0.46), Offset(0.92, -0.23), Offset(0.62, -0.22)], true);
  static const Color _headFill = Color(0xFF14406B);

  /// How far the head has come: 1 is the foot of the cobra. It goes on beyond,
  /// so the tail comes after it. It pushes itself forward in waves.
  static double _headAt(double t) {
    if (t <= OpeningTimeline.arrival) {
      final u = (t / OpeningTimeline.arrival).clamp(0.0, 1.0);
      return 0.10 + 0.52 * u + 0.38 * math.pow(u, 2.4) + 0.010 * math.sin(u * 2 * math.pi * 3) * (1 - u);
    }
    final v = (t - OpeningTimeline.arrival) / 0.12;
    return 1 + 0.58 * math.pow(v, 1.3);
  }

  /// Small lights that come off the body and fall behind.
  void _paintShed(Canvas canvas, _Stage stage, double t, double power) {
    final points = <Offset>[];
    for (var i = 0; i < 34; i++) {
      final born = 0.10 + 0.86 * i / 34;
      final age = t - born;
      if (age < 0 || age > 0.5) continue;
      final side = math.sin(i * 12.9898) * stage.logoHeight;
      final lift = math.cos(i * 78.233) * stage.logoHeight;
      points.add(stage.trail(math.min(_headAt(born), 1)) + Offset(side * 0.20, lift * 0.16 + 60 * age) * age * 1.6);
    }
    canvas.drawPoints(
      ui.PointMode.points,
      points,
      Paint()
        ..color = _cyan.withValues(alpha: 0.55 * power)
        ..strokeWidth = stage.logoHeight * 0.008
        ..strokeCap = StrokeCap.round
        ..blendMode = BlendMode.plus,
    );
  }

  // The strike -------------------------------------------------------------

  void _paintLogo(Canvas canvas, _Stage stage, double t) {
    final since = t - OpeningTimeline.strike;
    final sinceLock = t - OpeningTimeline.lock;
    final heat = since < 0 ? 1.0 : math.exp(-since / 0.15);
    final heat2 = sinceLock < 0 ? 0.0 : 0.5 * math.exp(-sinceLock / 0.12);
    final hot = math.max(heat, heat2);
    final there = _ramp(since, -0.05, 0.0);

    _paintGlow(canvas, stage, t, there * (0.62 + 1.1 * hot + 0.05 * math.sin(t * 2.1)));

    canvas.save();
    stage.applyLogo(canvas, t);
    // The halves shoot in along the bolt, stop short, and lock on the second knock.
    const axis = Offset(112.7, -191.8);
    final flight = 0.85 * (1 - _ramp(since, -0.05, 0.0));
    final gap = 0.022 * (1 - Curves.easeInCubic.transform(((since - 0.06) / 0.045).clamp(0.0, 1.0)));
    final apart = axis * (flight + gap);
    final fill = Paint()..shader = _logoShader;
    final white = Paint()..color = _ice.withValues(alpha: (hot * 0.95).clamp(0.0, 1.0));
    void half(Path path, Offset offset) {
      canvas
        ..save()
        ..translate(offset.dx, offset.dy)
        ..drawPath(path, fill)
        ..drawPath(path, white)
        ..restore();
    }

    half(art.upperHalf, apart);
    half(art.lowerHalf, -apart);
    half(art.cobra, Offset.zero);

    // Light runs down the bolt with the third note.
    final sheen = (t - OpeningTimeline.third + 0.04) / 0.62;
    if (sheen > 0 && sheen < 1) {
      final at = Curves.easeInOut.transform(sheen);
      final middle = Offset.lerp(const Offset(140, -40), const Offset(0, 250), at)!;
      const reach = Offset(20, -34);
      _drawLogo(
        canvas,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            middle - reach,
            middle + reach,
            [_ice.withValues(alpha: 0), _ice.withValues(alpha: 0.62), _ice.withValues(alpha: 0)],
            const [0, 0.5, 1],
          ),
      );
    }
    canvas.restore();
  }

  static final ui.Shader _logoShader = ui.Gradient.linear(
    const Offset(100, 4),
    const Offset(30, 204),
    [_cyan, _blue, _deep],
    const [0, 0.5, 1],
  );

  void _drawLogo(Canvas canvas, Paint paint) {
    canvas
      ..drawPath(art.upperHalf, paint)
      ..drawPath(art.lowerHalf, paint)
      ..drawPath(art.cobra, paint);
  }

  void _paintGlow(Canvas canvas, _Stage stage, double t, double strength) {
    final glow = art.glow;
    if (glow == null) return;
    canvas.save();
    stage.applyLogo(canvas, t);
    final target = (Offset.zero & OpeningArt.logoSize).inflate(openingGlowMargin);
    final source = Offset.zero & Size(glow.width.toDouble(), glow.height.toDouble());
    for (var left = strength; left > 0.01; left -= 1) {
      canvas.drawImageRect(
        glow,
        source,
        target,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..blendMode = BlendMode.plus
          ..color = Color.fromRGBO(255, 255, 255, math.min(left, 1)),
      );
    }
    canvas.restore();
  }

  void _paintLightning(Canvas canvas, _Stage stage, double since) {
    // It flickers as lightning does: there, gone, there again elsewhere.
    final power = switch (since) {
      < 0.050 => 1.0,
      < 0.068 => 0.12,
      < 0.125 => 0.85,
      < 0.150 => 0.18,
      _ => 0.5 * (1 - (since - 0.15) / 0.11),
    };
    final form = since < 0.06 ? 0 : 1;
    for (final bolt in stage.lightning[form]) {
      final thick = stage.logoHeight * 0.05 * bolt.weight;
      double thin(int i) => 1 - (1 - bolt.end) * i / (_boltPoints - 1);
      _boltRibbon
        ..draw(
          canvas,
          bolt.course,
          _deep,
          width: (i) => thick * 10 * math.sqrt(math.min(i / 5, 1)),
          strength: (i) => 0.40 * power * thin(i),
        )
        ..draw(canvas, bolt.points, _blue, width: (i) => thick * 2.4 * thin(i), strength: (i) => 0.8 * power * thin(i))
        ..draw(canvas, bolt.points, const Color(0xFFFFFFFF), width: (i) => thick * thin(i), strength: (i) => power);
    }
  }

  void _paintFlash(Canvas canvas, _Stage stage, double t) {
    final since = t - OpeningTimeline.strike;
    final sinceLock = t - OpeningTimeline.lock;
    final power = 0.62 * math.exp(-since / 0.055) + (sinceLock > 0 ? 0.20 * math.exp(-sinceLock / 0.09) : 0);
    if (power < 0.01) return;
    canvas.drawRect(
      Offset.zero & stage.size,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          stage.middle,
          stage.size.longestSide * 0.72,
          [_ice.withValues(alpha: power), _blue.withValues(alpha: power * 0.42), _deep.withValues(alpha: power * 0.10)],
          const [0, 0.34, 1],
        ),
    );
  }

  void _paintSparks(Canvas canvas, _Stage stage, List<_Spark> shower, double age, Offset origin) {
    if (age < 0 || age > 1.3) return;
    // Four strengths, each drawn at once.
    final lines = List.generate(4, (_) => <Offset>[]);
    for (final spark in shower) {
      if (age >= spark.life) continue;
      final left = 1 - age / spark.life;
      final level = math.min((left * 4).floor(), 3);
      lines[level]
        ..add(origin + spark.at(math.max(age - 0.024, 0)) * stage.logoHeight)
        ..add(origin + spark.at(age) * stage.logoHeight);
    }
    for (var level = 0; level < 4; level++) {
      if (lines[level].isEmpty) continue;
      canvas.drawPoints(
        ui.PointMode.lines,
        lines[level],
        Paint()
          ..color = Color.lerp(_blue, _ice, level / 3)!.withValues(alpha: (level + 1) / 4)
          ..strokeWidth = stage.logoHeight * (0.003 + 0.0014 * level)
          ..strokeCap = StrokeCap.round
          ..blendMode = BlendMode.plus,
      );
    }
  }

  void _paintLight(Canvas canvas, Offset at, double radius, Color color, double strength) =>
      _paintLights(canvas, [at], radius, [color.withValues(alpha: strength.clamp(0.0, 1.0))]);

  void _paintLights(Canvas canvas, List<Offset> places, double radius, List<Color> colors) {
    final dot = art.dot;
    final scale = radius * 2 / dot.width;
    canvas.drawAtlas(
      dot,
      [
        for (final place in places)
          RSTransform.fromComponents(
            rotation: 0,
            scale: scale,
            anchorX: dot.width / 2,
            anchorY: dot.height / 2,
            translateX: place.dx,
            translateY: place.dy,
          ),
      ],
      List.filled(places.length, Offset.zero & Size(dot.width.toDouble(), dot.height.toDouble())),
      colors,
      BlendMode.modulate,
      null,
      Paint()
        ..blendMode = BlendMode.plus
        ..filterQuality = FilterQuality.low,
    );
  }

  // The name ---------------------------------------------------------------

  void _paintName(Canvas canvas, _Stage stage, double t, double strength, double scale) {
    const start = OpeningTimeline.second - 0.10;
    if (t < start || strength <= 0) return;
    final letters = art.letters;
    final settle = Curves.easeOutQuart.transform(((t - start) / 0.95).clamp(0.0, 1.0));
    final tracking = 70 + 130 * (1 - settle);
    final total = letters.fold(0.0, (sum, letter) => sum + letter.width) + tracking * (letters.length - 1);
    final em = stage.letterSize / 1000;
    final ending = _ramp(t, OpeningTimeline.third - 0.05, OpeningTimeline.third + 0.12);
    final flare = t < OpeningTimeline.third ? 0.0 : math.exp(-(t - OpeningTimeline.third) / 0.22);
    canvas
      ..save()
      ..translate(stage.size.width / 2, stage.baseline)
      ..scale(em * scale)
      ..translate(-total / 2, 0);
    for (var i = 0; i < letters.length; i++) {
      final begin = start + 0.026 * i;
      final up = Curves.easeOutCubic.transform(((t - begin) / 0.40).clamp(0.0, 1.0));
      if (up > 0) {
        final isEnding = i >= letters.length - 4;
        final color = isEnding ? Color.lerp(_blue, _ice, math.max(1 - ending, flare))! : const Color(0xFFF1F6FC);
        canvas
          ..save()
          ..translate(0, 420 * (1 - up))
          ..drawPath(letters[i].path, Paint()..color = color.withValues(alpha: up * up * strength))
          ..restore();
      }
      canvas.translate(letters[i].width + tracking, 0);
    }
    canvas.restore();
  }

  // Into the app -----------------------------------------------------------

  void _paintReveal(Canvas canvas, _Stage stage, double t, double open) {
    final growth = math.pow(open, 1.9).toDouble();
    final from = stage.logoScale(t);
    final middle = Offset(openingWindowMiddle.x, openingWindowMiddle.y);
    final to = 1.06 * stage.size.bottomRight(Offset.zero).distance / 2 / openingWindowMiddle.radius;
    final scale = from * math.pow(to / from, growth);
    // The widest place of the bolt moves to the middle of the screen.
    final centre = Offset.lerp(
      stage.toScreen(middle, t),
      stage.size.center(Offset.zero),
      Curves.easeInOut.transform((open / 0.75).clamp(0.0, 1.0)),
    )!;
    final place = Matrix4.identity()
      ..translateByDouble(centre.dx, centre.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-middle.dx, -middle.dy, 0, 1);
    final window = art.window.transform(place.storage);
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & stage.size).inflate(2))
        ..addPath(window, Offset.zero),
      Paint()..color = ground,
    );

    final solid = 1 - _ramp(open, 0.06, 0.46);
    if (solid > 0) {
      canvas
        ..save()
        ..transform(place.storage);
      // The gaps between the parts stay dark until the whole bolt turns to glass.
      canvas.drawPath(art.window, Paint()..color = ground.withValues(alpha: solid));
      final glow = art.glow;
      if (glow != null) {
        canvas.drawImageRect(
          glow,
          Offset.zero & Size(glow.width.toDouble(), glow.height.toDouble()),
          (Offset.zero & OpeningArt.logoSize).inflate(openingGlowMargin),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..blendMode = BlendMode.plus
            ..color = Color.fromRGBO(255, 255, 255, 0.62 * solid),
        );
      }
      final layer = Paint()..color = Color.fromRGBO(255, 255, 255, solid);
      _drawLogo(canvas, layer..shader = _logoShader);
      canvas.restore();
    }

    // The edge glows while one passes through it.
    final rim = _ramp(open, 0.0, 0.18) * (1 - _ramp(open, 0.72, 1.0));
    if (rim > 0) {
      final unit = stage.logoHeight / 100;
      for (final (width, color, alpha) in [
        (17.0, _deep, 0.07),
        (12.0, _deep, 0.08),
        (8.0, _deep, 0.12),
        (5.0, _blue, 0.13),
        (2.8, _blue, 0.22),
        (0.9, _ice, 0.95),
      ]) {
        canvas.drawPath(
          window,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = width * unit * (1 + 1.6 * open)
            ..blendMode = BlendMode.plus
            ..color = color.withValues(alpha: alpha * rim),
        );
      }
    }
    _paintName(canvas, stage, t, 1 - _ramp(open, 0.0, 0.30), 1 + 1.3 * growth);
  }

  static double _ramp(double x, double from, double to) {
    final u = ((x - from) / (to - from)).clamp(0.0, 1.0);
    return u * u * (3 - 2 * u);
  }

  @override
  bool shouldRepaint(OpeningPainter oldDelegate) => oldDelegate.art != art || oldDelegate.sparks != sparks;

  @override
  bool hitTest(Offset position) => true;
}

/// Where things stand on a screen of a certain size.
class _Stage {
  factory _Stage(Size size) {
    final last = _last;
    if (last != null && last.size == size) return last;
    return _last = _Stage._(size);
  }

  _Stage._(this.size) : logoHeight = math.min(size.height * 0.38, size.width * 0.44).clamp(90.0, 460.0);

  static _Stage? _last;

  final Size size;
  final double logoHeight;

  Offset get middle => size.center(Offset.zero);

  double get letterSize => math.min(logoHeight * 0.205, size.width * 0.088);

  double get baseline => middle.dy + logoHeight * 0.68;

  /// Comes slowly nearer once it has been struck.
  double logoScale(double t) {
    final since = math.max(t - OpeningTimeline.strike, 0);
    final nearer = 0.055 * (1 - math.exp(-since / 1.6));
    return logoHeight / OpeningArt.logoSize.height * (1 + nearer);
  }

  /// In the middle at first, then a little higher to make room for the name.
  Offset _logoMiddle(double t) {
    final up = Curves.easeInOutCubic.transform(((t - OpeningTimeline.second + 0.16) / 0.5).clamp(0.0, 1.0));
    return middle - Offset(0, logoHeight * 0.12 * up);
  }

  void applyLogo(Canvas canvas, double t) {
    final centre = _logoMiddle(t);
    final scale = logoScale(t);
    canvas
      ..translate(centre.dx, centre.dy)
      ..scale(scale)
      ..translate(-OpeningArt.logoSize.width / 2, -OpeningArt.logoSize.height / 2);
  }

  Offset toScreen(Offset inLogo, double t) =>
      _logoMiddle(t) + (inLogo - OpeningArt.logoSize.center(Offset.zero)) * logoScale(t);

  Offset toLogo(Offset onScreen, double t) =>
      (onScreen - _logoMiddle(t)) / logoScale(t) + OpeningArt.logoSize.center(Offset.zero);

  /// The way of the snake, by equal distances: 0 outside the screen, 1 at the
  /// foot of the cobra.
  late final List<Offset> _trail = _layTrail();

  /// How long that way is.
  late final double trailLength = [
    for (var i = 1; i < _trail.length; i++) (_trail[i] - _trail[i - 1]).distance,
  ].fold(0, (sum, part) => sum + part);

  Offset trail(double s) {
    final at = s.clamp(0.0, 1.0) * (_trail.length - 1);
    final i = math.min(at.floor(), _trail.length - 2);
    return Offset.lerp(_trail[i], _trail[i + 1], at - i)!;
  }

  List<Offset> _layTrail() {
    final end = toScreen(OpeningArt.cobraFoot, 0);
    final reach = math.min(size.height * 0.36, size.width * 0.62);
    final start = Offset(-size.width * 0.07, middle.dy + reach);
    final way = end - start;
    final normal = Offset(-way.dy, way.dx) / way.distance;
    final swing = math.min(size.height * 0.13, way.distance * 0.125);
    final turns = size.width > size.height ? 3.25 : 2.25;
    Offset raw(double s) {
      final wave = math.sin(s * turns * 2 * math.pi);
      final narrowing = math.pow(1 - s, 0.75);
      return start + way * s + normal * (swing * wave * narrowing);
    }

    const steps = 600;
    final fine = [for (var i = 0; i <= steps; i++) raw(i / steps)];
    final lengths = Float64List(steps + 1);
    for (var i = 1; i <= steps; i++) {
      lengths[i] = lengths[i - 1] + (fine[i] - fine[i - 1]).distance;
    }
    const points = 220;
    final even = <Offset>[];
    var j = 0;
    for (var i = 0; i <= points; i++) {
      final wanted = lengths.last * i / points;
      while (j < steps - 1 && lengths[j + 1] < wanted) {
        j++;
      }
      final part = lengths[j + 1] - lengths[j];
      even.add(Offset.lerp(fine[j], fine[j + 1], part == 0 ? 0 : (wanted - lengths[j]) / part)!);
    }
    return even;
  }

  /// Two forms of the same lightning, each from the edge of the screen into the
  /// top of the bolt and out of its other end, with side branches.
  late final List<List<_Bolt>> lightning = [_strike(11), _strike(42)];

  List<_Bolt> _strike(int seed) {
    final random = math.Random(seed);
    const t = OpeningTimeline.strike;
    final top = toScreen(OpeningArt.topTip, t);
    final bottom = toScreen(OpeningArt.bottomTip, t);
    final axis = (top - bottom) / (top - bottom).distance;
    final up = top + axis * ((top.dy + 30) / -axis.dy);
    final down = bottom - axis * ((size.height + 30 - bottom.dy) / -axis.dy);
    final bolts = <_Bolt>[];
    void add(Offset from, Offset to, double weight, double end, double rough) {
      final points = _jagged(from, to, rough, random);
      bolts.add(_Bolt(points, weight, end));
      if (weight < 0.9) return;
      for (final (place, turn) in [(0.35, 0.65), (0.62, -0.8)]) {
        final root = points[(place * (OpeningPainter._boltPoints - 1)).round()];
        final way = to - from;
        final angle = turn * (0.75 + random.nextDouble() * 0.5);
        final branch = Offset(
          way.dx * math.cos(angle) - way.dy * math.sin(angle),
          way.dx * math.sin(angle) + way.dy * math.cos(angle),
        );
        bolts.add(_Bolt(_jagged(root, root + branch * (0.35 + 0.3 * random.nextDouble()), rough, random), 0.42, 0.0));
      }
    }

    // Both start at the logo, so the branches point away from it.
    add(top, up, 1, 0.9, 0.17);
    add(bottom, down, 1, 0.8, 0.17);
    return bolts;
  }

  static List<Offset> _jagged(Offset from, Offset to, double rough, math.Random random) {
    var points = [from, to];
    var swing = (to - from).distance * rough;
    final normal = Offset(-(to - from).dy, (to - from).dx) / math.max((to - from).distance, 1);
    while (points.length < OpeningPainter._boltPoints) {
      final finer = <Offset>[points.first];
      for (var i = 1; i < points.length; i++) {
        final middle = (points[i - 1] + points[i]) / 2;
        finer
          ..add(middle + normal * (swing * (random.nextDouble() - 0.5) * 2))
          ..add(points[i]);
      }
      points = finer;
      swing *= 0.55;
    }
    // 2, 3, 5, 9, 17, 33: take as many as the ribbon has, evenly.
    return [
      for (var i = 0; i < OpeningPainter._boltPoints; i++)
        points[(i * (points.length - 1) / (OpeningPainter._boltPoints - 1)).round()],
    ];
  }
}

class _Bolt {
  _Bolt(this.points, this.weight, this.end);

  final List<Offset> points;

  /// The same way without its corners, for the wide light around it.
  late final List<Offset> course = [
    for (var i = 0; i < points.length; i++)
      [for (var j = i - 5; j <= i + 5; j++) points[j.clamp(0, points.length - 1)]].reduce((a, b) => a + b) / 11,
  ];
  final double weight;

  /// How much of it is left at its far end.
  final double end;
}

/// A piece of light that flies off, slows down in the air and falls.
class _Spark {
  const _Spark(this.velocity, this.life);

  final Offset velocity;
  final double life;

  static List<_Spark> shower(int count, int seed) {
    final random = math.Random(seed);
    return [
      for (var i = 0; i < count; i++)
        _Spark(
          Offset.fromDirection(random.nextDouble() * 2 * math.pi, 0.9 + 6.0 * math.pow(random.nextDouble(), 1.7)),
          0.28 + 0.85 * random.nextDouble(),
        ),
    ];
  }

  /// In heights of the logo.
  Offset at(double age) {
    const drag = 3.4;
    return velocity * ((1 - math.exp(-drag * age)) / drag) + Offset(0, 0.55 * age * age);
  }
}
