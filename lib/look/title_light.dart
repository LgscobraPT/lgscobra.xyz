import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/device_performance.dart';
import '../swipe/film_light.dart';
import 'title_look_scope.dart';

/// The picture of a title page shining on the page below it.
///
/// Painted over the lower part of the picture and on past its end, so that the
/// place where the one turns into the other is the brightest of all and nobody
/// sees an edge. It is added to what is there and never darkens it. It moves with
/// the picture, and is as high as the picture and what it lights below.
class TitleLight extends StatefulWidget {
  const TitleLight({super.key, required this.scope, required this.pictureHeight});

  final TitleLookScopeState scope;

  /// How far down the page the picture goes.
  final double pictureHeight;

  /// How far below the picture its light goes on a page of [height].
  static double reachOn(double height) => math.max(height * 0.8, 380);

  @override
  State<TitleLight> createState() => _TitleLightState();
}

class _TitleLightState extends State<TitleLight> with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  LightField? _from, _to;

  @override
  void initState() {
    super.initState();
    widget.scope.light.addListener(_onLight);
    widget.scope.look.addListener(_onLight);
    _onLight();
  }

  @override
  void didUpdateWidget(TitleLight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scope == widget.scope) return;
    oldWidget.scope.light.removeListener(_onLight);
    oldWidget.scope.look.removeListener(_onLight);
    widget.scope.light.addListener(_onLight);
    widget.scope.look.addListener(_onLight);
    _onLight();
  }

  @override
  void dispose() {
    widget.scope.light.removeListener(_onLight);
    widget.scope.look.removeListener(_onLight);
    _turn.dispose();
    super.dispose();
  }

  void _onLight() {
    final light = widget.scope.look.value == null ? null : widget.scope.light.value;
    if (identical(light, _to)) return;
    final here = _shown;
    _from = here;
    _to = light;
    _turn.duration = DevicePerformance.reducedDuration(const Duration(milliseconds: 1600));
    _turn.forward(from: 0);
    if (mounted) setState(() {});
  }

  /// The light on its way from the last picture to this one.
  LightField? get _shown {
    final to = _to, from = _from;
    final example = to ?? from;
    if (example == null) return null;
    final dark = LightField.dark(columns: example.columns, rows: example.rows);
    final share = Curves.easeInOut.transform(_turn.value);
    return share == 1 && to != null ? to : (from ?? dark).towards(to ?? dark, share);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_to == null && _from == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _SpillPainter(turn: _turn, light: () => _shown, pictureHeight: widget.pictureHeight, isDark: isDark),
        ),
      ),
    );
  }
}

class _SpillPainter extends CustomPainter {
  _SpillPainter({required this.turn, required this.light, required this.pictureHeight, required this.isDark})
    : super(repaint: turn);

  final Animation<double> turn;
  final LightField? Function() light;
  final double pictureHeight;
  final bool isDark;

  static const _across = 21, _down = 22;

  /// The share of the rows that lie on the picture.
  static const _onPicture = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final light = this.light();
    if (light == null || size.isEmpty) return;
    final top = pictureHeight * 0.42;
    final reach = math.max(0.0, size.height - pictureHeight);
    final positions = Float32List(_across * _down * 2);
    final colors = Int32List(_across * _down);
    for (var row = 0; row < _down; row++) {
      final double y, from, strength;
      if (row <= _onPicture) {
        final share = row / _onPicture;
        y = top + (pictureHeight - top) * share;
        from = y / pictureHeight;
        // Slow at both ends: neither where it begins nor where the picture
        // ends is there anything to see.
        strength = share * share * (3 - 2 * share);
      } else {
        final share = (row - _onPicture) / (_down - 1 - _onPicture);
        y = pictureHeight + reach * share;
        // As from a mirror, the further down the higher up in the picture.
        from = 1 - 0.75 * share;
        strength = math.pow(math.cos(share * math.pi / 2), 2.6).toDouble();
      }
      for (var column = 0; column < _across; column++) {
        final x = column / (_across - 1);
        final i = row * _across + column;
        positions[i * 2] = size.width * x;
        positions[i * 2 + 1] = y;
        colors[i] = _colour(light.at(x, from), strength);
      }
    }
    canvas.drawVertices(
      ui.Vertices.raw(
        ui.VertexMode.triangles,
        positions,
        colors: colors,
        textureCoordinates: positions,
        indices: _triangles,
      ),
      BlendMode.modulate,
      Paint()
        ..blendMode = isDark ? BlendMode.plus : BlendMode.srcOver
        ..shader = _grain,
    );
  }

  int _colour((double, double, double) seen, double strength) {
    final (red, green, blue) = seen;
    final grey = 0.3 * red + 0.59 * green + 0.11 * blue;
    // Its colour counts for more than its brightness: snow must not fog the
    // page, and a red sky in the dark may still show.
    double part(double value) => math.max(0, (grey + (value - grey) * 1.7) / (0.35 + grey));
    final (r, g, b) = (part(red), part(green), part(blue));
    final most = math.max(r, math.max(g, b));
    if (most <= 0) return 0;
    final amount = math.min(1.0, most) * strength * (isDark ? 0.125 : 0.16) * math.min(1, 0.25 + grey * 2.4);
    int byte(double value) => (value / most * 255).round().clamp(0, 255);
    return (amount * 255).round().clamp(0, 255) << 24 | byte(r) << 16 | byte(g) << 8 | byte(b);
  }

  /// So faint a light has a handful of steps from bright to dark, and each one
  /// would show as a line across the page. A little grain hides them, as it does
  /// on film.
  static final ui.Shader _grain = () {
    const side = 128;
    final chance = math.Random(7);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(const Color(0xFFF2F2F2), BlendMode.src);
    for (final shade in List.generate(12, (i) => 255 - i * 3)) {
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList([
          for (var i = 0; i < side * side ~/ 6; i++) ...[chance.nextInt(side) + 0.5, chance.nextInt(side) + 0.5],
        ]),
        Paint()
          ..strokeWidth = 1
          ..isAntiAlias = false
          ..color = Color.fromARGB(255, shade, shade, shade),
      );
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(side, side);
    picture.dispose();
    return ui.ImageShader(image, TileMode.repeated, TileMode.repeated, Matrix4.identity().storage);
  }();

  static final Uint16List _triangles = Uint16List.fromList([
    for (var row = 0; row < _down - 1; row++)
      for (var column = 0; column < _across - 1; column++)
        ...() {
          final i = row * _across + column;
          return [i, i + 1, i + _across, i + 1, i + _across + 1, i + _across];
        }(),
  ]);

  @override
  bool shouldRepaint(_SpillPainter old) => old.pictureHeight != pictureHeight || old.isDark != isDark;
}
