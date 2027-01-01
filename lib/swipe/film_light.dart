import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/mono_tokens.dart';

/// The colours of a picture, a few fields across and down.
@immutable
class LightField {
  LightField._(this.columns, this.rows, this._rgb);

  /// From [bytes] of red, green and blue, or with alpha after them ([step] 4).
  factory LightField.fromBytes(Uint8List bytes, {required int columns, required int rows, int step = 3}) =>
      LightField._(columns, rows, [
        for (var i = 0; i < columns * rows; i++)
          for (var part = 0; part < 3; part++) bytes[i * step + part] / 255,
      ]);

  /// All of it dark.
  LightField.dark({required this.columns, required this.rows}) : _rgb = List.filled(columns * rows * 3, 0);

  final int columns;
  final int rows;
  final List<double> _rgb;

  /// This light on its way to another one of the same size, [share] of the way.
  LightField towards(LightField other, double share) =>
      LightField._(columns, rows, [for (var i = 0; i < _rgb.length; i++) _rgb[i] + (other._rgb[i] - _rgb[i]) * share]);

  /// How far it is from [other], where they differ most.
  double distanceTo(LightField other) {
    var furthest = 0.0;
    for (var i = 0; i < _rgb.length; i++) {
      furthest = math.max(furthest, (other._rgb[i] - _rgb[i]).abs());
    }
    return furthest;
  }

  /// The colour at [x] across and [y] down the picture, both from 0 to 1.
  (double, double, double) at(double x, double y) => (_at(x, y, 0), _at(x, y, 1), _at(x, y, 2));

  /// What it throws on each point of the [_Mesh], worked out once.
  late final Float32List _thrown = () {
    final thrown = Float32List(_Mesh.across * _Mesh.down * 3);
    for (var row = 0, i = 0; row < _Mesh.down; row++) {
      final y = _Mesh.mirrored(row);
      for (var column = 0; column < _Mesh.across; column++, i += 3) {
        final (red, green, blue) = at(column / (_Mesh.across - 1), y);
        final grey = 0.3 * red + 0.59 * green + 0.11 * blue;
        // A white wall would fog the whole page, so what is bright is held
        // back; what has colour may show it.
        final strength = 0.66 / (1 + 1.1 * grey);
        for (final (part, value) in [red, green, blue].indexed) {
          thrown[i + part] = math.max(0, (grey + (value - grey) * 1.3) * strength);
        }
      }
    }
    return thrown;
  }();

  /// The [part] of the colour at [x] and [y]. Blended without corners, which
  /// would show as stripes.
  double _at(double x, double y, int part) {
    final across = _blend(x, columns);
    final down = _blend(y, rows);
    var sum = 0.0;
    for (final (row, share) in down) {
      for (final (column, width) in across) {
        sum += _rgb[(row * columns + column) * 3 + part] * share * width;
      }
    }
    return sum;
  }

  /// The fields around [where], from 0 to 1 across [count] of them, and the
  /// share of each (a cubic B-spline).
  static List<(int, double)> _blend(double where, int count) {
    final at = where * (count - 1);
    final first = at.floor();
    final f = at - first;
    final shares = [
      (1 - f) * (1 - f) * (1 - f) / 6,
      (3 * f * f * f - 6 * f * f + 4) / 6,
      (-3 * f * f * f + 3 * f * f + 3 * f + 1) / 6,
      f * f * f / 6,
    ];
    return [for (final (i, share) in shares.indexed) ((first - 1 + i).clamp(0, count - 1), share)];
  }
}

/// The points of light on the page.
abstract final class _Mesh {
  static const across = 25;
  static const down = 25;

  /// The share of the points above the picture, and of those above its end.
  static const top = 10 / 24;
  static const bottom = 14 / 24;

  /// Which height of the picture shines on a [row]. Outside the picture its
  /// light comes back as from a mirror.
  static double mirrored(int row) {
    final v = row / (down - 1);
    return switch (v) {
      < top => (1 - v / top) / 2,
      > bottom => 1 - (v - bottom) / (1 - bottom) / 2,
      _ => (v - top) / (bottom - top),
    };
  }
}

/// Reads the colours of a still, for pages that show no film.
Future<LightField?> lightOf(ImageProvider still) async {
  final read = await pixelsOf(still, width: 8, height: 5);
  return read == null ? null : LightField.fromBytes(read.pixels, columns: read.width, rows: read.height, step: 4);
}

/// The colours of a still, made small: red, green, blue and alpha of each
/// field, row by row. Null for a picture that does not load.
Future<({Uint8List pixels, int width, int height})?> pixelsOf(
  ImageProvider still, {
  required int width,
  required int height,
}) async {
  // One size after another is not possible.
  final source = still is ResizeImage ? still.imageProvider : still;
  final stream = ResizeImage(source, width: width, height: height).resolve(ImageConfiguration.empty);
  final image = await _firstFrameOf(stream);
  if (image == null) return null;
  try {
    final bytes = await image.toByteData();
    if (bytes == null || bytes.lengthInBytes < image.width * image.height * 4) return null;
    return (pixels: bytes.buffer.asUint8List(), width: image.width, height: image.height);
  } finally {
    image.dispose();
  }
}

Future<ui.Image?> _firstFrameOf(ImageStream stream) {
  final frame = Completer<ui.Image?>();
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!frame.isCompleted) frame.complete(info.image.clone());
      info.dispose();
      stream.removeListener(listener);
    },
    onError: (_, _) {
      if (!frame.isCompleted) frame.complete(null);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return frame.future;
}

/// The light a film throws into a dark room: around [picture] in its colours,
/// gone a hand's width away from it.
///
/// [lights] is what each page shines with and [page] how far one has swiped,
/// so that one film's light turns into the next one's under the finger.
class FilmLight extends StatefulWidget {
  const FilmLight({super.key, required this.picture, required this.page, required this.lightAt, required this.changes});

  final Rect picture;
  final ValueNotifier<double> page;
  final LightField? Function(int page) lightAt;

  /// Tells when what [lightAt] answers has changed.
  final Listenable changes;

  @override
  State<FilmLight> createState() => _FilmLightState();
}

class _FilmLightState extends State<FilmLight> with SingleTickerProviderStateMixin {
  /// How fast the room follows the picture: this share of the way is left
  /// after a second.
  static const _left = 0.02;

  final Float32List _shown = Float32List(_Mesh.across * _Mesh.down * 3);
  final ValueNotifier<int> _frame = ValueNotifier(0);
  late final Ticker _ticker = createTicker(_tick);
  late Listenable _news = Listenable.merge([widget.page, widget.changes]);
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _news.addListener(_wake);
    _wake();
  }

  @override
  void didUpdateWidget(FilmLight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page || oldWidget.changes != widget.changes) {
      _news.removeListener(_wake);
      _news = Listenable.merge([widget.page, widget.changes])..addListener(_wake);
    }
    _wake();
  }

  @override
  void dispose() {
    _news.removeListener(_wake);
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _wake() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final passed = (elapsed - _last).inMicroseconds / Duration.microsecondsPerSecond;
    _last = elapsed;
    final share = 1 - math.pow(_left, passed);
    final page = math.max(0.0, widget.page.value);
    final (here, next) = (widget.lightAt(page.floor()), widget.lightAt(page.ceil()));
    final turned = page - page.floor();
    var furthest = 0.0;
    for (var i = 0; i < _shown.length; i++) {
      final aim = ui.lerpDouble(here?._thrown[i] ?? 0, next?._thrown[i] ?? 0, turned)!;
      final way = aim - _shown[i];
      furthest = math.max(furthest, way.abs());
      _shown[i] += way * share;
    }
    _frame.value++;
    // Rests until the picture changes again.
    if (furthest < 0.003) _ticker.stop();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _LightPainter(_shown, _frame, picture: widget.picture, dark: tokens(context).bg),
    ),
  );
}

class _LightPainter extends CustomPainter {
  _LightPainter(this.shown, Listenable frame, {required this.picture, required this.dark}) : super(repaint: frame);

  final Float32List shown;
  final Rect picture;
  final Color dark;

  @override
  void paint(Canvas canvas, Size size) {
    const across = _Mesh.across;
    const down = _Mesh.down;
    const top = _Mesh.top;
    const bottom = _Mesh.bottom;
    canvas.drawColor(dark, BlendMode.src);
    // Rows are close together at the edges of the picture, where the light
    // falls off fastest, and end where it has gone.
    final reach = math.max(picture.height, 160) * 1.15;
    final positions = Float32List(across * down * 2);
    final colors = Int32List(across * down);
    final base = [dark.r, dark.g, dark.b];
    for (var row = 0; row < down; row++) {
      final v = row / (down - 1);
      // How far out it is, as a share of the reach.
      final away = math.max(0, math.max(1 - v / top, (v - bottom) / (1 - bottom)));
      final out = (away * away).toDouble();
      final y = v < top
          ? picture.top - reach * out
          : v > bottom
          ? picture.bottom + reach * out
          : picture.top + picture.height * (v - top) / (bottom - top);
      final falloff = math.pow(1 - out, 2.2);
      for (var column = 0; column < across; column++) {
        final i = row * across + column;
        positions[i * 2] = size.width * column / (across - 1);
        positions[i * 2 + 1] = y;
        int part(int which) => (255 * (base[which] + (shown[i * 3 + which] - base[which]).clamp(0.0, 1.0) * falloff))
            .round()
            .clamp(0, 255);
        colors[i] = 0xFF000000 | part(0) << 16 | part(1) << 8 | part(2);
      }
    }
    canvas.drawVertices(
      ui.Vertices.raw(ui.VertexMode.triangles, positions, colors: colors, indices: _triangles),
      BlendMode.dst,
      Paint(),
    );
  }

  static final Uint16List _triangles = () {
    const across = _Mesh.across;
    const down = _Mesh.down;
    return Uint16List.fromList([
      for (var row = 0; row < down - 1; row++)
        for (var column = 0; column < across - 1; column++)
          ...() {
            final i = row * across + column;
            return [i, i + 1, i + across, i + 1, i + across + 1, i + across];
          }(),
    ]);
  }();

  @override
  bool shouldRepaint(_LightPainter old) => old.shown != shown || old.picture != picture || old.dark != dark;
}
