import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/device_performance.dart';
import '../utils/platform_detector.dart';
import 'title_look.dart';
import 'title_look_scope.dart';
import 'title_mood.dart';

/// What is in the air of a title page: stars, embers, rain or petals, as its
/// [TitleMood] has it, in the colours of its picture.
///
/// It is there to be felt more than seen, and costs next to nothing: one draw
/// call, 30 times a second, and only while someone can see it. It gives way to
/// a clip, and comes to rest when a page stays open for long.
class TitleAir extends StatefulWidget {
  const TitleAir({
    super.key,
    required this.scope,
    required this.pictureHeight,
    required this.scrollController,
    this.givesWay = false,
  });

  final TitleLookScopeState scope;
  final double pictureHeight;

  /// Takes it out of sight, and then it rests.
  final ScrollController scrollController;

  /// Whether something moves in the picture already.
  final bool givesWay;

  /// Not on TVs, whose chips have enough to do with the page itself.
  static bool isWelcome(BuildContext context) =>
      !PlatformDetector.isTV() && !DevicePerformance.isReduced && !MediaQuery.disableAnimationsOf(context);

  @override
  State<TitleAir> createState() => _TitleAirState();
}

class _TitleAirState extends State<TitleAir> with WidgetsBindingObserver {
  static const _step = Duration(milliseconds: 33);
  static const _fade = Duration(milliseconds: 1400);

  /// How long it goes on while nothing happens on the page.
  static const _patience = Duration(seconds: 90);

  final ValueNotifier<double> _time = ValueNotifier(0);
  final Stopwatch _idle = Stopwatch();
  Timer? _clock;
  bool _isShown = true;
  bool _isAwake = true;
  bool _isOnTop = true;
  bool _isTired = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.scrollController.addListener(_onScroll);
    widget.scope.look.addListener(_settle);
    _settle();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isShown = TickerMode.valuesOf(context).enabled;
    _rouse();
  }

  @override
  void didUpdateWidget(TitleAir oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.givesWay != widget.givesWay) _rouse();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Another window in front of it does not hide it.
    _isAwake = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    _rouse();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.scrollController.removeListener(_onScroll);
    widget.scope.look.removeListener(_settle);
    _clock?.cancel();
    _time.dispose();
    super.dispose();
  }

  void _onScroll() {
    final scroll = widget.scrollController;
    _isOnTop = !scroll.hasClients || scroll.offset < widget.pictureHeight * 0.8;
    _rouse();
  }

  void _rouse() {
    _idle
      ..reset()
      ..start();
    if (_isTired) setState(() => _isTired = false);
    _settle();
  }

  bool get _isWanted => _isShown && _isOnTop && !_isTired && widget.scope.look.value != null;

  /// Starts the clock, or stops it, as things stand.
  void _settle() {
    // While it fades away it still moves.
    final runs = _isWanted && _isAwake && (!widget.givesWay || _idle.elapsed < _fade);
    if (!runs) {
      _clock?.cancel();
      _clock = null;
    } else {
      _clock ??= Timer.periodic(_step, (_) => _onStep());
    }
  }

  void _onStep() {
    _time.value += _step.inMilliseconds / 1000;
    if (widget.givesWay) return _settle();
    if (_idle.elapsed < _patience) return;
    if (!_isTired) setState(() => _isTired = true);
    // Out of sight first.
    if (_idle.elapsed > _patience + _fade) _settle();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TitleLook?>(
    valueListenable: widget.scope.look,
    builder: (context, look, _) => IgnorePointer(
      child: AnimatedOpacity(
        opacity: look == null || widget.givesWay || _isTired ? 0 : 1,
        duration: _fade,
        child: look == null
            ? const SizedBox.expand()
            : RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: AirPainter(
                    mood: look.mood,
                    sparks: look.sparks,
                    time: _time,
                    isDark: Theme.of(context).brightness == Brightness.dark,
                  ),
                ),
              ),
      ),
    ),
  );
}

/// Draws the air of a [mood] as it is at [time], in seconds. Every particle
/// follows from its number and the time alone, so nothing has to be kept.
class AirPainter extends CustomPainter {
  AirPainter({required this.mood, required this.sparks, required this.time, this.isDark = true}) : super(repaint: time);

  final TitleMood mood;

  /// See [TitleLook.sparks].
  final List<Color> sparks;
  final ValueNotifier<double> time;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (mood == TitleMood.night) return _rain(canvas, size);
    final count = _countOf(mood, size);
    final transforms = Float32List(count * 4), rects = Float32List(count * 4);
    final colors = Int32List(count);
    for (var i = 0; i < count; i++) {
      final grain = _grain(i, size);
      final side = _Sprites.side;
      // How large it is, out of a picture with a soft edge.
      final scale = grain.size / (side / 2);
      final cos = math.cos(grain.turn) * scale, sin = math.sin(grain.turn) * scale;
      const half = _Sprites.side / 2;
      transforms[i * 4] = cos;
      transforms[i * 4 + 1] = sin;
      transforms[i * 4 + 2] = grain.x - cos * half + sin * half;
      transforms[i * 4 + 3] = grain.y - sin * half - cos * half;
      final left = grain.sprite.index * side;
      rects[i * 4] = left;
      rects[i * 4 + 1] = 0;
      rects[i * 4 + 2] = left + side;
      rects[i * 4 + 3] = side;
      // Gone before the page with its text begins.
      final low = ((0.88 - grain.y / size.height) / 0.34).clamp(0.0, 1.0);
      colors[i] = grain.color.withValues(alpha: (grain.alpha * low).clamp(0.0, 1.0)).toARGB32();
    }
    canvas.drawRawAtlas(
      _Sprites.image,
      transforms,
      rects,
      colors,
      BlendMode.modulate,
      null,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..blendMode = isDark && _isLight ? BlendMode.plus : BlendMode.srcOver,
    );
  }

  /// Whether it shines itself, rather than being lit.
  bool get _isLight => switch (mood) {
    TitleMood.anime || TitleMood.playful || TitleMood.dread => false,
    _ => true,
  };

  /// Fewer on a phone than on a wall.
  static int _countOf(TitleMood mood, Size size) {
    final room = (size.width / 1400).clamp(0.45, 1.3);
    return (room *
            switch (mood) {
              TitleMood.space => 120,
              TitleMood.fire => 90,
              TitleMood.dread => 9,
              TitleMood.tender => 24,
              TitleMood.playful => 40,
              TitleMood.wonder => 54,
              TitleMood.anime => 34,
              TitleMood.real => 64,
              TitleMood.night => 130,
            })
        .round();
  }

  ({double x, double y, double size, double turn, double alpha, Color color, _Sprite sprite}) _grain(int i, Size size) {
    final a = _chance(i, 1), b = _chance(i, 2), c = _chance(i, 3), d = _chance(i, 4), e = _chance(i, 5);
    final now = time.value;
    final Size(:width, :height) = size;

    /// From 0 to 1 and again, once every so many seconds.
    double life(double seconds) => (now / seconds + e) % 1;
    double wave(double seconds, double offset) => math.sin((now / seconds + offset) * 2 * math.pi);
    final color =
        sparks[c < 0.55
            ? 0
            : c < 0.8
            ? 1
            : 2];
    switch (mood) {
      case TitleMood.space:
        // From a point far ahead, past the eye.
        final p = life(26 + 34 * b);
        final far = p * p;
        final angle = a * 2 * math.pi;
        final reach = math.max(width, height) * 0.85;
        return (
          x: width * 0.58 + math.cos(angle) * (reach * (0.03 + 0.1 * d) + reach * far),
          y: height * 0.34 + math.sin(angle) * (reach * (0.03 + 0.1 * d) + reach * far) * 0.62,
          size: 1.3 + 3.2 * p * (0.5 + d * 0.7),
          turn: 0,
          alpha: math.sin(p * math.pi) * (0.35 + 0.6 * d),
          color: c < 0.7 ? sparks[2] : sparks[0],
          sprite: _Sprite.glow,
        );
      case TitleMood.fire:
        final p = life(6 + 9 * b);
        final flicker = 0.7 + 0.3 * math.sin(now * (7 + 9 * d) + i);
        return (
          x: width * (a * 1.15 - 0.1) + width * 0.12 * p + 26 * wave(3.4 + 3 * d, b),
          y: height * (1.02 - p * (0.6 + 0.6 * d)),
          size: (3.4 + 5.6 * d * d) * (1 - 0.45 * p),
          turn: 0,
          alpha: math.sin(math.min(1, p * 5) * math.pi / 2) * (1 - p) * flicker,
          color: c < 0.8 ? sparks[0] : sparks[2],
          sprite: _Sprite.glow,
        );
      case TitleMood.dread:
        // Banks of fog, and now and then a light somewhere behind them.
        final fails = math.max(0.0, wave(11, 0) * wave(0.83, 0) * wave(1.7, 0.3));
        return (
          x: width * (((a + now / (70 + 60 * b)) % 1.5) - 0.25),
          y: height * (0.42 + 0.5 * b) + 14 * wave(9 + 5 * d, c),
          size: width * (0.16 + 0.16 * d),
          turn: 0,
          alpha: 0.055 + 0.05 * d + (i == 0 ? 0.3 * fails : 0),
          color: i == 0 ? sparks[0] : sparks[2],
          sprite: _Sprite.glow,
        );
      case TitleMood.tender:
        final p = life(22 + 20 * b);
        return (
          x: width * (a * 1.1 - 0.05) + width * 0.05 * p,
          y: height * (0.95 - 0.95 * d) - height * 0.14 * p,
          size: 8 + 46 * b * b,
          turn: 0,
          alpha: math.sin(p * math.pi) * (0.10 + 0.18 * (1 - b)),
          color: color,
          sprite: _Sprite.disc,
        );
      case TitleMood.playful:
        final p = life(13 + 10 * b);
        return (
          x: width * a + 22 * wave(4 + 2 * d, c),
          y: height * (p * 1.1 - 0.06),
          size: 5.5 + 4.5 * d,
          turn: now * (0.5 + d) * (b < 0.5 ? -1 : 1) + a * 6,
          alpha: 0.62 * math.min(1, p * 8),
          color: color,
          sprite: b < 0.7 ? _Sprite.pill : _Sprite.disc,
        );
      case TitleMood.wonder:
        final p = life(5 + 7 * b);
        final twinkle = math.pow(math.sin(p * math.pi), 3).toDouble();
        final isStar = d > 0.45;
        return (
          x: width * a + 10 * wave(7, b),
          y: height * (0.02 + 0.9 * c) - height * 0.05 * p,
          size: isStar ? 5 + 8 * d * twinkle : 2.5 + 3 * b,
          turn: 0,
          alpha: twinkle * (isStar ? 0.95 : 0.7),
          color: a < 0.6 ? sparks[0] : color,
          sprite: isStar ? _Sprite.star : _Sprite.glow,
        );
      case TitleMood.anime:
        final p = life(12 + 9 * b);
        return (
          x: width * (a * 1.3 - 0.3 + 0.34 * p) + 24 * wave(3.6 + 2 * d, c),
          y: height * (p * 1.12 - 0.07),
          size: 6 + 7 * d * d,
          turn: wave(3.1 + 2 * b, d) * 1.1 + a * 6 + now * 0.25,
          alpha: 0.72 * math.min(1, p * 8) * (0.6 + 0.4 * wave(2.2 + b, a).abs()),
          color: c < 0.75 ? sparks[0] : sparks[2],
          sprite: _Sprite.petal,
        );
      case TitleMood.real || TitleMood.night:
        final p = life(14 + 16 * b);
        return (
          x: width * a + 30 * wave(17 + 9 * c, d) + 10 * wave(5, a),
          y: height * (0.95 * d) + 24 * wave(13 + 8 * b, c),
          size: 1.6 + 4.5 * b * b,
          turn: 0,
          alpha: math.sin(p * math.pi) * (0.25 + 0.5 * c),
          color: c < 0.3 ? sparks[0] : sparks[2],
          sprite: _Sprite.glow,
        );
    }
  }

  /// Streaks in three depths: the near ones long, fast and few.
  void _rain(Canvas canvas, Size size) {
    final now = time.value;
    final count = _countOf(mood, size);
    for (var depth = 0; depth < 3; depth++) {
      final near = (depth + 1) / 3;
      final streaks = count * (4 - depth) ~/ 9;
      final points = Float32List(streaks * 4);
      for (var i = 0; i < streaks; i++) {
        final n = depth * 1000 + i;
        final p = (now / (1.5 - 0.75 * near + 0.3 * _chance(n, 1)) + _chance(n, 2)) % 1;
        final length = (16 + 34 * near) * (0.7 + 0.6 * _chance(n, 3));
        const slant = 0.16;
        // Each drop falls somewhere else the next time.
        final turn = (now / (1.5 - 0.75 * near + 0.3 * _chance(n, 1)) + _chance(n, 2)).floor();
        final y = p * (size.height * 0.96 + length) - length;
        final x = _chance(n + turn * 37, 4) * size.width * 1.1 - y * slant;
        points[i * 4] = x;
        points[i * 4 + 1] = y;
        points[i * 4 + 2] = x - length * slant;
        points[i * 4 + 3] = y + length;
      }
      final color = Color.lerp(sparks[2], sparks[1], 0.35)!;
      final alpha = 0.10 + 0.14 * near;
      canvas.drawRawPoints(
        ui.PointMode.lines,
        points,
        Paint()
          ..strokeWidth = 0.7 + 0.7 * near
          ..strokeCap = StrokeCap.round
          // Gone before the page with its text begins.
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, size.height),
            [color.withValues(alpha: alpha * 0.5), color.withValues(alpha: alpha), color.withValues(alpha: 0)],
            const [0, 0.5, 0.86],
          ),
      );
    }
  }

  /// A number from 0 to 1 that is always the same for particle [i].
  static double _chance(int i, int salt) {
    var hash = i * 374761393 + salt * 668265263;
    hash = (hash ^ (hash >> 13)) * 1274126177 & 0x7FFFFFFF;
    return (hash ^ (hash >> 16)) % 10007 / 10006;
  }

  @override
  bool shouldRepaint(AirPainter old) => old.mood != mood || old.sparks != sparks || old.isDark != isDark;
}

enum _Sprite { glow, disc, star, pill, petal }

/// The shapes everything is drawn from, white and side by side.
abstract final class _Sprites {
  static const side = 64.0;

  static final ui.Image image = () {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const half = side / 2;
    for (final sprite in _Sprite.values) {
      canvas.save();
      canvas.translate(sprite.index * side + half, half);
      switch (sprite) {
        case _Sprite.glow:
          canvas.drawCircle(
            Offset.zero,
            half - 1,
            Paint()
              ..shader = ui.Gradient.radial(
                Offset.zero,
                half - 1,
                const [Color(0xFFFFFFFF), Color(0xB0FFFFFF), Color(0x38FFFFFF), Color(0x00FFFFFF)],
                const [0, 0.22, 0.5, 1],
              ),
          );
        case _Sprite.disc:
          // A lamp out of focus is brighter at its rim.
          canvas.drawCircle(
            Offset.zero,
            half - 2,
            Paint()
              ..shader = ui.Gradient.radial(
                Offset.zero,
                half - 2,
                const [Color(0x90FFFFFF), Color(0xA8FFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                const [0, 0.78, 0.9, 1],
              ),
          );
        case _Sprite.star:
          final ray = Path()..moveTo(0, -half + 2);
          for (var turn = 1; turn <= 4; turn++) {
            final angle = -math.pi / 2 + turn * math.pi / 2;
            ray.quadraticBezierTo(0, 0, math.cos(angle) * (half - 2), math.sin(angle) * (half - 2));
          }
          canvas
            ..drawCircle(
              Offset.zero,
              half * 0.5,
              Paint()
                ..shader = ui.Gradient.radial(Offset.zero, half * 0.5, const [Color(0x70FFFFFF), Color(0x00FFFFFF)]),
            )
            ..drawPath(ray, Paint()..color = const Color(0xFFFFFFFF));
        case _Sprite.pill:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: half * 0.62, height: side - 10),
              const Radius.circular(half * 0.31),
            ),
            Paint()..color = const Color(0xFFFFFFFF),
          );
        case _Sprite.petal:
          // Round below, with the notch of a cherry blossom at its tip.
          const tip = half - 4;
          final petal = Path()
            ..moveTo(0, tip)
            ..cubicTo(-half * 0.9, half * 0.35, -half * 0.75, -tip * 0.9, -half * 0.2, -tip)
            ..lineTo(0, -tip * 0.68)
            ..lineTo(half * 0.2, -tip)
            ..cubicTo(half * 0.75, -tip * 0.9, half * 0.9, half * 0.35, 0, tip)
            ..close();
          canvas.drawPath(
            petal,
            Paint()
              ..shader = ui.Gradient.linear(const Offset(0, -tip), const Offset(0, tip), const [
                Color(0xFFFFFFFF),
                Color(0x9CFFFFFF),
              ]),
          );
      }
      canvas.restore();
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(side.toInt() * _Sprite.values.length, side.toInt());
    picture.dispose();
    return image;
  }();
}
