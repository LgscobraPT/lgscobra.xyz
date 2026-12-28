import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A tilted wall of drifting, drawn film posters for the sign-in page, where
/// no library artwork exists yet. Columns move in alternate directions.
class PosterWall extends StatefulWidget {
  const PosterWall({super.key});

  @override
  State<PosterWall> createState() => _PosterWallState();
}

class _PosterWallState extends State<PosterWall> with SingleTickerProviderStateMixin {
  static const _gap = 18.0;
  static const _rows = 5;

  late final AnimationController _drift = AnimationController(vsync: this, duration: const Duration(seconds: 70));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _drift.stop();
    } else if (!_drift.isAnimating) {
      _drift.repeat();
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: IgnorePointer(
        child: ClipRect(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              final tileWidth = (size.shortestSide * 0.27).clamp(110.0, 230.0);
              final tileHeight = tileWidth * 1.5;
              final columns = (size.width * 1.25 / (tileWidth + _gap)).ceil() + 1;
              final loop = _rows * (tileHeight + _gap);
              return OverflowBox(
                maxWidth: double.infinity,
                maxHeight: double.infinity,
                child: Transform.rotate(
                  angle: -0.16,
                  child: SizedBox(
                    width: columns * (tileWidth + _gap),
                    height: loop,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var column = 0; column < columns; column++)
                          Positioned(
                            left: column * (tileWidth + _gap),
                            top: 0,
                            child: AnimatedBuilder(
                              animation: _drift,
                              // Painted once, then only moved.
                              child: RepaintBoundary(
                                child: Column(
                                  children: [
                                    for (var row = 0; row < _rows * 2; row++)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: _gap),
                                        child: CustomPaint(
                                          size: Size(tileWidth, tileHeight),
                                          painter: _PosterPainter((column * 5 + row % _rows) % _PosterPainter.count),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              builder: (context, child) {
                                final shift = _drift.value * loop;
                                return Transform.translate(
                                  offset: Offset(0, column.isEven ? -shift : shift - loop),
                                  child: child,
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PosterPainter extends CustomPainter {
  const _PosterPainter(this.index);

  final int index;

  static const count = 12;

  static const List<(Color, Color, Color)> _palettes = [
    (Color(0xFF16245F), Color(0xFF5BC0FF), Color(0xFFEAF6FF)),
    (Color(0xFF2A0F4D), Color(0xFFB45CFF), Color(0xFFFFD6F3)),
    (Color(0xFF3B0D2B), Color(0xFFFF5A7A), Color(0xFFFFE3C2)),
    (Color(0xFF062F3A), Color(0xFF2ED3C6), Color(0xFFE7FFF8)),
    (Color(0xFF3A1A08), Color(0xFFFF9A3D), Color(0xFFFFF0CF)),
    (Color(0xFF0B1030), Color(0xFF6A6CFF), Color(0xFFDDE2FF)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final (deep, glow, light) = _palettes[index % _palettes.length];
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(size.width * 0.08)));
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [deep, Color.lerp(deep, glow, 0.75)!, glow],
          stops: const [0, 0.62, 1],
        ).createShader(rect),
    );
    final w = size.width;
    final h = size.height;
    final ink = Paint()..color = deep.withValues(alpha: 0.92);
    final lit = Paint()..color = light.withValues(alpha: 0.9);
    switch (index % count) {
      case 0 || 6: // Moon over ridges.
        canvas.drawCircle(Offset(w * 0.66, h * 0.3), w * 0.17, lit);
        _ridge(canvas, size, 0.62, 0.12, Paint()..color = Color.lerp(deep, glow, 0.45)!);
        _ridge(canvas, size, 0.76, 0.1, ink);
      case 1 || 7: // Lone tower and beam.
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.5, h * 0.33)
            ..lineTo(w * 1.1, h * 0.1)
            ..lineTo(w * 1.1, h * 0.42)
            ..close(),
          Paint()..color = light.withValues(alpha: 0.35),
        );
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.43, h * 0.36)
            ..lineTo(w * 0.57, h * 0.36)
            ..lineTo(w * 0.63, h)
            ..lineTo(w * 0.37, h)
            ..close(),
          ink,
        );
        canvas.drawCircle(Offset(w * 0.5, h * 0.33), w * 0.07, lit);
      case 2 || 8: // Road to a low sun.
        canvas.drawCircle(Offset(w * 0.5, h * 0.52), w * 0.3, lit);
        canvas.drawRect(Rect.fromLTRB(0, h * 0.56, w, h), ink);
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.49, h * 0.56)
            ..lineTo(w * 0.51, h * 0.56)
            ..lineTo(w * 0.78, h)
            ..lineTo(w * 0.22, h)
            ..close(),
          Paint()..color = glow.withValues(alpha: 0.7),
        );
      case 3 || 9: // Waves.
        for (var i = 0; i < 5; i++) {
          _wave(canvas, size, 0.46 + i * 0.11, i * 1.3, Paint()..color = Color.lerp(glow, deep, 0.25 + i * 0.17)!);
        }
        canvas.drawCircle(Offset(w * 0.3, h * 0.24), w * 0.11, lit);
      case 4 || 10: // City blocks.
        for (var i = 0; i < 6; i++) {
          final height = h * (0.22 + 0.34 * ((i * 37 + index * 13) % 10) / 10);
          canvas.drawRect(Rect.fromLTWH(w * i / 6, h - height, w / 6 + 1, height), ink);
          for (var y = h - height + w * 0.05; y < h - w * 0.06; y += w * 0.1) {
            if ((i + y.round()) % 3 == 0) continue;
            canvas.drawRect(Rect.fromLTWH(w * i / 6 + w * 0.05, y, w * 0.035, w * 0.035), lit);
          }
        }
      default: // Orbits.
        final center = Offset(w * 0.5, h * 0.44);
        canvas.drawCircle(center, w * 0.16, lit);
        for (var i = 1; i <= 3; i++) {
          canvas.drawOval(
            Rect.fromCenter(center: center, width: w * (0.42 + i * 0.22), height: w * (0.14 + i * 0.11)),
            Paint()
              ..color = light.withValues(alpha: 0.6 - i * 0.12)
              ..style = PaintingStyle.stroke
              ..strokeWidth = w * 0.012,
          );
        }
    }
    canvas.restore();
  }

  void _ridge(Canvas canvas, Size size, double base, double swing, Paint paint) {
    final path = Path()..moveTo(0, size.height);
    for (var i = 0; i <= 6; i++) {
      final lift = i.isEven ? swing : -swing * (0.4 + (i * index % 3) * 0.3);
      path.lineTo(size.width * i / 6, size.height * (base + lift));
    }
    canvas.drawPath(
      path
        ..lineTo(size.width, size.height)
        ..close(),
      paint,
    );
  }

  void _wave(Canvas canvas, Size size, double base, double phase, Paint paint) {
    final path = Path()..moveTo(0, size.height);
    for (var i = 0; i <= 24; i++) {
      final x = i / 24;
      path.lineTo(size.width * x, size.height * (base + 0.025 * math.sin(x * math.pi * 3 + phase)));
    }
    canvas.drawPath(
      path
        ..lineTo(size.width, size.height)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_PosterPainter oldDelegate) => oldDelegate.index != index;
}
