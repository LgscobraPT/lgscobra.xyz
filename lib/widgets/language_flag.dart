import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../utils/app_logger.dart';

/// The flags that stand for the languages of the app.
enum LanguageFlag {
  unitedKingdom,
  portugal;

  static final Map<LanguageFlag, ui.Image> _cloths = {};
  static Future<void>? _weaving;

  /// The flag as a picture, null until [weave] has made it.
  ui.Image? get cloth => _cloths[this];

  /// Draws the flags once, for as long as the app is open.
  static Future<void> weave() => _weaving ??= _weave();

  static Future<void> _weave() async {
    try {
      for (final flag in values) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..scale(_clothWidth / _measure.width);
        switch (flag) {
          case unitedKingdom:
            _drawUnitedKingdom(canvas);
          case portugal:
            _drawPortugal(canvas);
        }
        final picture = recorder.endRecording();
        _cloths[flag] = await picture.toImage(_clothWidth, _clothWidth * _measure.height ~/ _measure.width);
        picture.dispose();
      }
    } catch (error, stackTrace) {
      // The names of the languages stand by themselves.
      appLogger.w('No flags for the language choice', error: error, stackTrace: stackTrace);
      _weaving = null;
    }
  }

  static const int _clothWidth = 480;
}

/// What the flags are measured in below.
const Size _measure = Size(600, 400);

void _drawUnitedKingdom(Canvas canvas) {
  const blue = Color(0xFF012169);
  const red = Color(0xFFC8102E);
  final w = _measure.width, h = _measure.height;
  // The flag's own measure: 30 parts high.
  final part = h / 30;
  Paint line(Color color, double parts) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = parts * part
    ..color = color;
  void saltire(Paint paint) => canvas
    ..drawLine(Offset.zero, Offset(w, h), paint)
    ..drawLine(Offset(w, 0), Offset(0, h), paint);
  void cross(Paint paint) => canvas
    ..drawLine(Offset(w / 2, 0), Offset(w / 2, h), paint)
    ..drawLine(Offset(0, h / 2), Offset(w, h / 2), paint);

  canvas.drawPaint(Paint()..color = blue);
  saltire(line(Colors.white, 6));
  // The red arms lie to one side of the white ones, turning with the flag.
  final centre = Offset(w / 2, h / 2);
  final sides = Path()
    ..addPolygon([centre, Offset(w, h / 2), Offset(w, h)], true)
    ..addPolygon([centre, Offset(w / 2, h), Offset(0, h)], true)
    ..addPolygon([centre, Offset(0, h / 2), Offset.zero], true)
    ..addPolygon([centre, Offset(w / 2, 0), Offset(w, 0)], true);
  canvas
    ..save()
    ..clipPath(sides);
  saltire(line(red, 4));
  canvas.restore();
  cross(line(Colors.white, 10));
  cross(line(red, 6));
}

void _drawPortugal(Canvas canvas) {
  const green = Color(0xFF046A38);
  const red = Color(0xFFDA291C);
  const yellow = Color(0xFFFFE900);
  const edge = Color(0xFF2B2600);
  const blue = Color(0xFF002D72);
  const centre = Offset(240, 200);
  const radius = 95.0;
  canvas
    ..drawPaint(Paint()..color = red)
    ..drawRect(Rect.fromLTWH(0, 0, centre.dx, _measure.height), Paint()..color = green)
    ..translate(centre.dx, centre.dy);

  // The armillary sphere: a ring of bands around the shield.
  final bands = Path()
    ..addOval(Rect.fromCircle(center: Offset.zero, radius: radius))
    ..addOval(Rect.fromCenter(center: Offset.zero, width: 2 * radius, height: 36))
    ..addOval(Rect.fromCenter(center: Offset.zero, width: 104, height: 2 * radius));
  for (final level in const [-56.0, 56.0]) {
    final reach = math.sqrt(radius * radius - level * level);
    bands
      ..moveTo(-reach, level)
      ..quadraticBezierTo(0, level + 16, reach, level);
  }
  bands.addPath(
    Path()..addOval(Rect.fromCenter(center: Offset.zero, width: 2 * radius, height: 44)),
    Offset.zero,
    matrix4: Matrix4.rotationZ(0.62).storage,
  );
  final band = Paint()..style = PaintingStyle.stroke;
  canvas
    ..drawPath(
      bands,
      band
        ..strokeWidth = 11
        ..color = edge,
    )
    ..drawPath(
      bands,
      band
        ..strokeWidth = 8
        ..color = yellow,
    );

  Path shield(Offset at, double width, double height) {
    final box = Rect.fromCenter(center: at, width: width, height: height);
    final shoulder = box.bottom - width / 2;
    return Path()
      ..moveTo(box.left, box.top)
      ..lineTo(box.right, box.top)
      ..lineTo(box.right, shoulder)
      ..arcToPoint(Offset(box.left, shoulder), radius: Radius.circular(width / 2))
      ..close();
  }

  canvas
    ..drawPath(shield(const Offset(0, 1), 116, 138), Paint()..color = edge)
    ..drawPath(shield(const Offset(0, 1), 112, 134), Paint()..color = Colors.white)
    ..drawPath(shield(const Offset(0, 1), 107, 129), Paint()..color = red)
    ..drawPath(shield(const Offset(0, 0), 70, 94), Paint()..color = Colors.white);
  final castle = Paint()..color = yellow;
  for (final at in const [
    Offset(-43, -52),
    Offset(0, -55),
    Offset(43, -52),
    Offset(-44, -6),
    Offset(44, -6),
    Offset(-32, 38),
    Offset(32, 38),
  ]) {
    canvas.drawRect(Rect.fromCenter(center: at + const Offset(0, 3), width: 13, height: 8), castle);
    for (final tower in const [-5.0, 0.0, 5.0]) {
      canvas.drawRect(Rect.fromCenter(center: at + Offset(tower, -2), width: 3.4, height: 8), castle);
    }
  }
  for (final at in const [Offset(0, -2), Offset(0, -29), Offset(0, 25), Offset(-22, -2), Offset(22, -2)]) {
    canvas.drawPath(shield(at, 16, 20), Paint()..color = blue);
    for (final dot in const [Offset.zero, Offset(-4, -5), Offset(4, -5), Offset(-4, 5), Offset(4, 5)]) {
      canvas.drawCircle(at + dot, 1.9, Paint()..color = Colors.white);
    }
  }
}

/// A flag held at the left edge, which fades into the surface at its other end.
/// It hangs in soft folds, and flutters once with every turn of [wind].
///
/// It fills the height it is given and reaches a little past it, for the waves:
/// clip what is around it.
class LanguageFlagPainter extends CustomPainter {
  LanguageFlagPainter({required this.flag, required this.wind, required this.lit})
    : _cloth = flag.cloth,
      super(repaint: Listenable.merge([wind, lit]));

  final LanguageFlag flag;

  /// Runs from 0 to 1 for one flutter. At both ends the flag hangs still.
  final Animation<double> wind;

  /// 1 in full colour, 0 dimmed.
  final Animation<double> lit;

  final ui.Image? _cloth;

  /// How wide a flag is where this is [height].
  static double widthFor(double height) => height * _overscan * _measure.width / _measure.height;

  /// What the waves need above and below.
  static const double _overscan = 1.16;

  @override
  void paint(Canvas canvas, Size size) {
    final cloth = _cloth;
    if (cloth == null) return;
    final height = size.height * _overscan;
    final width = widthFor(size.height);
    final top = (size.height - height) / 2;
    final sway = size.height * (_overscan - 1) / 2;
    final blow = math.sin(math.pi * wind.value);
    final strength = ui.lerpDouble(0.30, 1, lit.value)!;

    // Cloth from strips: each rides the wave a little later than the one before
    // it, and is lit by how it leans. The pole side hardly moves.
    const strip = 1.0;
    final paint = Paint()
      ..isAntiAlias = false
      ..filterQuality = FilterQuality.medium;
    for (var x = 0.0; x < width; x += strip) {
      final along = x / width;
      final phase = 2 * math.pi * (along * 1.3 - wind.value * 2) + 0.6;
      final reach = 0.3 + 0.7 * along;
      final lean = -math.cos(phase) * reach * (0.45 + 0.55 * blow);
      final shade = lean < 0
          ? Colors.black.withValues(alpha: -lean * 0.5)
          : Colors.white.withValues(alpha: lean * 0.24);
      final end = ((along - 0.5) / 0.46).clamp(0.0, 1.0);
      paint
        ..color = Colors.white.withValues(alpha: strength * (1 - Curves.easeInOut.transform(end)))
        ..colorFilter = ColorFilter.mode(shade, BlendMode.srcATop);
      canvas.drawImageRect(
        cloth,
        Rect.fromLTWH(along * cloth.width, 0, strip / width * cloth.width, cloth.height.toDouble()),
        Rect.fromLTWH(x, top + math.sin(phase) * sway * reach * blow, strip, height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(LanguageFlagPainter old) =>
      old._cloth != _cloth || old.flag != flag || old.wind != wind || old.lit != lit;
}
