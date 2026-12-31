import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../mpv/mpv.dart';
import '../mpv/player/picture_reading.dart';
import '../swipe/film_light.dart';

/// The light around the film where the app paints it (Android): the black bars
/// take on the colours at the edge of the picture and fade out from there, the
/// way assets/shaders/glow/film_glow.glsl does it on computers.
///
/// The film is on a surface of its own below; this lies over the bars only.
class FilmGlow extends StatelessWidget {
  const FilmGlow({super.key, required this.player, required this.aspect});

  final Player player;

  /// The shape of the picture; null while there is nothing to light.
  final ValueListenable<double?> aspect;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: aspect,
    builder: (context, aspect, _) => switch (player) {
      final PictureReading eyes when aspect != null => IgnorePointer(
        child: _Glow(key: ObjectKey(player), player: player, eyes: eyes, aspect: aspect),
      ),
      _ => const SizedBox.shrink(),
    },
  );
}

class _Glow extends StatefulWidget {
  const _Glow({super.key, required this.player, required this.eyes, required this.aspect});

  final Player player;
  final PictureReading eyes;
  final double aspect;

  @override
  State<_Glow> createState() => _GlowState();
}

class _GlowState extends State<_Glow> {
  static const _columns = 16;
  static const _rows = 9;

  /// The light moves this often, not with the screen: a phone would draw 120
  /// pictures a second for it.
  static const _step = Duration(milliseconds: 40);

  /// Every so many steps it looks at the film again.
  static const _stepsPerLook = 4;

  /// How fast the room follows the picture: this share of the way is left
  /// after a second.
  static const _left = 0.006;

  /// So many looks without a picture and it stops asking, until the next jump
  /// or pause: some films are protected, some devices cannot read their video
  /// surface.
  static const _patience = 12;

  final ValueNotifier<LightField> _shown = ValueNotifier(LightField.dark(columns: _columns, rows: _rows));
  LightField? _aim;
  late double _aspect = widget.aspect;
  Timer? _timer;
  int _steps = 0;
  int _inVain = 0;
  bool _looking = false;
  late final List<StreamSubscription<void>> _news;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    _news = [
      widget.player.streams.playing.listen((_) => _wake()),
      // A jump shows another picture, also while it is paused.
      widget.player.streams.playbackRestart.listen((_) => _wake()),
    ];
    _lifecycle = AppLifecycleListener(onHide: _rest, onShow: _wake);
    _wake();
  }

  @override
  void didUpdateWidget(_Glow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.aspect != widget.aspect) {
      _aspect = widget.aspect;
      _wake();
    }
  }

  @override
  void dispose() {
    for (final news in _news) {
      unawaited(news.cancel());
    }
    _lifecycle?.dispose();
    _timer?.cancel();
    _shown.dispose();
    super.dispose();
  }

  void _wake() {
    _inVain = 0;
    _steps = 0;
    _timer ??= Timer.periodic(_step, (_) => _onStep());
  }

  void _rest() {
    _timer?.cancel();
    _timer = null;
  }

  void _onStep() {
    if (_steps++ % _stepsPerLook == 0) unawaited(_look());
    final aim = _aim;
    if (aim == null) return;
    final shown = _shown.value;
    if (shown.distanceTo(aim) > 0.004) {
      final share = 1 - math.pow(_left, _step.inMicroseconds / Duration.microsecondsPerSecond);
      _shown.value = shown.towards(aim, share.toDouble());
    } else if (!widget.player.state.playing && _steps > _stepsPerLook * 4) {
      // A still picture, and its light has arrived.
      _rest();
    }
  }

  Future<void> _look() async {
    if (_looking) return;
    _looking = true;
    try {
      final colors = await widget.eyes.readPicture(aspect: widget.aspect, columns: _columns, rows: _rows);
      if (!mounted) return;
      if (colors == null) {
        if (++_inVain >= _patience && _aim == null) _rest();
        return;
      }
      _inVain = 0;
      _aim = LightField.fromBytes(colors.rgb, columns: _columns, rows: _rows);
      if ((colors.aspect / _aspect - 1).abs() > 0.004) setState(() => _aspect = colors.aspect);
    } on Exception {
      // The player is on its way out.
      _inVain++;
    } finally {
      _looking = false;
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: FilmGlowPainter(_shown, aspect: _aspect, pixel: 1 / MediaQuery.devicePixelRatioOf(context)),
    ),
  );
}

@visibleForTesting
class FilmGlowPainter extends CustomPainter {
  FilmGlowPainter(this.light, {required this.aspect, required this.pixel}) : super(repaint: light);

  final ValueListenable<LightField> light;
  final double aspect;

  /// The size of a pixel of the screen. The picture ends on one, and the light
  /// starts on the next: a dark or a bright line would stand between the two.
  final double pixel;

  static const _along = 33;
  static const _out = 14;
  static const _strength = 0.95;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final above = size.width / aspect < size.height;
    final (length, whole) = above ? (size.width, size.height) : (size.height, size.width);
    // Rounded the way the players do it.
    final film = ((above ? size.width / aspect : size.height * aspect) / pixel + 0.001).floor() * pixel;
    final start = ((whole - film) / pixel / 2 + 0.001).floor() * pixel;
    final bar = (whole - film) / 2;
    if (bar <= pixel) return;
    final reach = math.min(bar * 1.12, 0.6 * math.min(film, length));
    final field = light.value;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final end in const [false, true]) {
      final positions = Float32List(_along * _out * 2);
      final colors = Int32List(_along * _out);
      for (var row = 0; row < _out; row++) {
        // Closer together at the edge of the picture, where it changes most.
        final out = math.pow(row / (_out - 1), 1.5).toDouble();
        final away = reach * out;
        final across = end ? start + film + away : start - away;
        final inward = 0.02 + 0.22 * out;
        final deep = end ? 1 - inward : inward;
        final wide = _smooth(out / 0.8);
        final fade = math.pow(1 - out, 1.25) * _strength;
        for (var column = 0; column < _along; column++) {
          final x = column / (_along - 1);
          final i = row * _along + column;
          final (left, top) = above ? (length * x, across) : (across, length * x);
          positions[i * 2] = left;
          positions[i * 2 + 1] = top;
          colors[i] = _thrown(field, above, x, deep, wide, fade);
        }
      }
      canvas.drawVertices(
        ui.Vertices.raw(ui.VertexMode.triangles, positions, colors: colors, indices: _triangles),
        BlendMode.dst,
        Paint(),
      );
    }
    canvas.restore();
  }

  static double _smooth(double x) {
    final at = x.clamp(0.0, 1.0);
    return at * at * (3 - 2 * at);
  }

  static int _thrown(LightField field, bool above, double x, double deep, double wide, double fade) {
    (double, double, double) at(double x) {
      final along = x < 0 ? -x : (x > 1 ? 2 - x : x);
      return above ? field.at(along, deep) : field.at(deep, along);
    }

    var (red, green, blue) = at(x);
    if (wide > 0) {
      // Further out the light of one place runs into that of the next.
      var (reds, greens, blues) = (red, green, blue);
      for (final step in const [-0.2, -0.1, 0.1, 0.2]) {
        final (r, g, b) = at(x + step);
        reds += r;
        greens += g;
        blues += b;
      }
      red += (reds / 5 - red) * wide;
      green += (greens / 5 - green) * wide;
      blue += (blues / 5 - blue) * wide;
    }
    // What is bright is held back, or a white wall would fog the room.
    final grey = 0.3 * red + 0.59 * green + 0.11 * blue;
    final strength = fade / (1 + 1.1 * grey);
    double lit(double part) => ((grey + (part - grey) * 1.3) * strength).clamp(0.0, 1.0);
    final (r, g, b) = (lit(red), lit(green), lit(blue));
    // As see-through as its colour allows: light adds to what is below it, and
    // that can be a subtitle.
    final alpha = math.max(r, math.max(g, b));
    if (alpha < 1 / 512) return 0;
    int part(double value) => (255 * value / alpha).round();
    return (255 * alpha).round() << 24 | part(r) << 16 | part(g) << 8 | part(b);
  }

  static final Uint16List _triangles = Uint16List.fromList([
    for (var row = 0; row < _out - 1; row++)
      for (var column = 0; column < _along - 1; column++)
        ...() {
          final i = row * _along + column;
          return [i, i + 1, i + _along, i + 1, i + _along + 1, i + _along];
        }(),
  ]);

  @override
  bool shouldRepaint(FilmGlowPainter old) => old.light != light || old.aspect != aspect || old.pixel != pixel;
}
