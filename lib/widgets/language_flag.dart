import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The flags that stand for the languages of the app.
enum LanguageFlag { unitedKingdom, portugal }

/// A small flag. It hangs still, and flutters once with every turn of [wind].
///
/// Drawn rather than loaded: the arms of Portugal are reduced to what can be
/// told apart at this size.
class LanguageFlagPainter extends CustomPainter {
  LanguageFlagPainter({required this.flag, required this.wind, required this.lit})
    : super(repaint: Listenable.merge([wind, lit]));

  final LanguageFlag flag;

  /// Runs from 0 to 1 for one flutter. At both ends the flag hangs still.
  final Animation<double> wind;

  /// 1 in full colour, 0 dimmed.
  final Animation<double> lit;

  static const Size size = Size(24, 16);

  static final Map<LanguageFlag, ui.Picture> _pictures = {};

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / LanguageFlagPainter.size.width, size.height / LanguageFlagPainter.size.height);
    final picture = _pictures[flag] ??= _record(flag);
    final blow = math.sin(math.pi * wind.value);
    final dim = 0.52 * (1 - lit.value);
    if (blow < 0.001) {
      canvas.drawPicture(picture);
      if (dim > 0) canvas.drawRRect(_shape, Paint()..color = Colors.black.withValues(alpha: dim));
      return;
    }
    // Cloth from strips: each rides the wave a little later than the one before
    // it, and is lit by how it leans. The pole side hardly moves.
    const strip = 0.75;
    for (var x = 0.0; x < LanguageFlagPainter.size.width; x += strip) {
      final along = x / LanguageFlagPainter.size.width;
      final phase = 2 * math.pi * (along * 1.15 - wind.value * 2);
      final reach = blow * (0.25 + 0.75 * along);
      final lean = -math.cos(phase) * reach;
      canvas
        ..save()
        ..translate(0, math.sin(phase) * 1.7 * reach)
        ..clipRect(Rect.fromLTWH(x, -1, strip, LanguageFlagPainter.size.height + 2), doAntiAlias: false)
        ..drawPicture(picture);
      final shade = dim + (lean < 0 ? -lean * 0.30 * (1 - dim) : 0);
      if (shade > 0) canvas.drawRRect(_shape, Paint()..color = Colors.black.withValues(alpha: shade));
      if (lean > 0) canvas.drawRRect(_shape, Paint()..color = Colors.white.withValues(alpha: lean * 0.22 * (1 - dim)));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(LanguageFlagPainter old) => old.flag != flag || old.wind != wind || old.lit != lit;

  static final RRect _shape = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3));

  static ui.Picture _record(LanguageFlag flag) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..clipRRect(_shape);
    switch (flag) {
      case LanguageFlag.unitedKingdom:
        _unitedKingdom(canvas);
      case LanguageFlag.portugal:
        _portugal(canvas);
    }
    // Keeps a dark flag apart from a dark page.
    canvas.drawRRect(
      _shape.deflate(0.25),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..color = Colors.white.withValues(alpha: 0.22),
    );
    return recorder.endRecording();
  }

  static void _unitedKingdom(Canvas canvas) {
    const blue = Color(0xFF012169);
    const red = Color(0xFFC8102E);
    final w = size.width, h = size.height;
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

  static void _portugal(Canvas canvas) {
    const green = Color(0xFF046A38);
    const red = Color(0xFFDA291C);
    const yellow = Color(0xFFFFE900);
    const blue = Color(0xFF002D72);
    final w = size.width, h = size.height;
    final centre = Offset(w * 0.4, h / 2);
    final radius = h * 0.25;
    canvas
      ..drawPaint(Paint()..color = red)
      ..drawRect(Rect.fromLTWH(0, 0, w * 0.4, h), Paint()..color = green);

    // The armillary sphere: its ring, its equator and a band across.
    final band = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = yellow;
    canvas
      ..drawCircle(centre, radius, band)
      ..drawLine(centre - Offset(radius, 0), centre + Offset(radius, 0), band)
      ..drawLine(
        centre + Offset.fromDirection(-math.pi * 0.8, radius),
        centre + Offset.fromDirection(math.pi * 0.2, radius),
        band..strokeWidth = 0.6,
      );

    Path shield(double width, double height) {
      final box = Rect.fromCenter(center: centre, width: width, height: height);
      return Path()
        ..moveTo(box.left, box.top)
        ..lineTo(box.right, box.top)
        ..lineTo(box.right, box.center.dy + height * 0.06)
        ..arcToPoint(Offset(box.left, box.center.dy + height * 0.06), radius: Radius.circular(width / 2))
        ..close();
    }

    canvas
      ..drawPath(shield(5.6, 6.4), Paint()..color = Colors.white)
      ..drawPath(shield(5.0, 5.8), Paint()..color = red)
      ..drawPath(shield(3.0, 3.7), Paint()..color = Colors.white);
    final dot = Paint()..color = blue;
    for (final at in const [Offset.zero, Offset(0, -1.05), Offset(0, 1.05), Offset(-0.92, 0), Offset(0.92, 0)]) {
      canvas.drawCircle(centre + at, 0.42, dot);
    }
  }
}
