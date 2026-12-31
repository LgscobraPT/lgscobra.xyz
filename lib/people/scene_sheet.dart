import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'scenes.dart';

/// Pictures out of a title in one: all along it, or from one minute of it.
class SceneSheet {
  SceneSheet(this.image, {this.start = Duration.zero, required this.span});

  final ui.Image image;
  final Duration start;
  final Duration span;

  static Future<SceneSheet> read(Uint8List bytes, {Duration start = Duration.zero, required Duration span}) async {
    final codec = await ui.instantiateImageCodecFromBuffer(await ui.ImmutableBuffer.fromUint8List(bytes));
    try {
      return SceneSheet((await codec.getNextFrame()).image, start: start, span: span);
    } finally {
      codec.dispose();
    }
  }

  bool holds(Duration at) => at >= start && at < start + span;

  /// The picture nearest to [at].
  int cellAt(Duration at) =>
      ((at - start).inMilliseconds * ScenePiece.count / span.inMilliseconds).floor().clamp(0, ScenePiece.count - 1);

  /// When the picture in [cell] is from: the server takes them from the middle
  /// of each part.
  Duration timeOf(int cell) => start + span * ((cell + 0.5) / ScenePiece.count);

  ui.Rect sourceOf(int cell) {
    final (width, height) = (image.width / ScenePiece.columns, image.height / ScenePiece.rows);
    return ui.Rect.fromLTWH(cell % ScenePiece.columns * width, cell ~/ ScenePiece.columns * height, width, height);
  }

  /// How much each picture has to show, from 0 to 1.
  Future<List<double>> worth() async {
    const across = 16, down = 9;
    const width = across * ScenePiece.columns, height = down * ScenePiece.rows;
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final small = await picture.toImage(width, height);
    picture.dispose();
    try {
      final bytes = await small.toByteData();
      if (bytes == null) return List.filled(ScenePiece.count, 0);
      final rgba = bytes.buffer.asUint8List();
      return [
        for (var cell = 0; cell < ScenePiece.count; cell++)
          worthOf([
            for (var y = 0; y < down; y++)
              for (var x = 0; x < across; x++)
                ...() {
                  final i =
                      ((cell ~/ ScenePiece.columns * down + y) * width + cell % ScenePiece.columns * across + x) * 4;
                  return [rgba[i] / 255, rgba[i + 1] / 255, rgba[i + 2] / 255];
                }(),
          ]),
      ];
    } finally {
      small.dispose();
    }
  }

  /// Of a picture as red, green and blue one after another. Colour and
  /// contrast make a scene; what is nearly black or white, such as credits, is
  /// none.
  static double worthOf(List<double> rgb) {
    final points = rgb.length ~/ 3;
    var light = 0.0, squares = 0.0, colour = 0.0;
    for (var i = 0; i < rgb.length; i += 3) {
      final (r, g, b) = (rgb[i], rgb[i + 1], rgb[i + 2]);
      final grey = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      light += grey;
      squares += grey * grey;
      colour += math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
    }
    light /= points;
    colour /= points;
    final contrast = math.sqrt(math.max(0, squares / points - light * light));
    final seen = (light / 0.16).clamp(0.0, 1.0) * ((0.92 - light) / 0.2).clamp(0.0, 1.0);
    return (seen * (0.55 * (colour / 0.35).clamp(0.0, 1.0) + 0.45 * (contrast / 0.22).clamp(0.0, 1.0))).clamp(0.0, 1.0);
  }

  void dispose() => image.dispose();
}
