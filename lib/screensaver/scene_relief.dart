import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

/// What lies near and what lies far in a still, and where its light is, at the
/// points of a net laid over it.
///
/// Guessed from the picture alone: what is in focus is near, and so is the
/// ground at the bottom; sky, walls and blurred backgrounds are far. It is only
/// used for a few pixels of movement, for which a good guess will do.
class SceneRelief {
  SceneRelief._(this.near, this.light, this.turn, this.focus, this.tone);

  /// Nothing known: the picture moves as one piece.
  SceneRelief.flat()
    : near = Float32List(points),
      light = Float32List(points)..fillRange(0, points, 0.5),
      turn = Float32List(points)..fillRange(0, points, 0.5),
      focus = const Offset(0.5, 0.45),
      tone = const Color(0xFFFFFFFF);

  /// Cells of the net.
  static const across = 48;
  static const down = 27;
  static const points = (across + 1) * (down + 1);

  /// The size at which the picture is read.
  static const readWidth = 192;
  static const readHeight = 108;

  /// From about -0.5, far, to 0.5, near, row by row. Zero along the rim, which
  /// therefore stays where the picture as a whole goes.
  final Float32List near;

  /// How bright it is there, from 0 to 1.
  final Float32List light;

  /// The same, measured by this picture alone: from 0 for its darkest places to
  /// 1 for its brightest, 0.5 being the middle. So that a dark picture becomes
  /// another one as evenly as a bright one.
  final Float32List turn;

  /// Where whatever the picture is about stands, from 0 to 1 both ways.
  final Offset focus;

  /// The colour of its light.
  final Color tone;

  /// Reads [picture] once more, small. Never throws.
  static Future<SceneRelief> of(ImageProvider picture) async {
    final source = picture is ResizeImage ? picture.imageProvider : picture;
    final small = ResizeImage(source, width: readWidth, height: readHeight);
    final image = await firstFrameOf(small);
    if (image == null) return SceneRelief.flat();
    try {
      final pixels = await image.toByteData();
      if (pixels == null || image.width != readWidth || image.height != readHeight) return SceneRelief.flat();
      return SceneRelief.fromPixels(pixels.buffer.asUint8List());
    } catch (_) {
      return SceneRelief.flat();
    } finally {
      image.dispose();
    }
  }

  /// From [readWidth] by [readHeight] pixels of red, green, blue and alpha.
  factory SceneRelief.fromPixels(Uint8List pixels) {
    const width = readWidth, height = readHeight, count = width * height;
    final grey = Float32List(count);
    var red = 0.0, green = 0.0, blue = 0.0;
    for (var i = 0; i < count; i++) {
      final r = pixels[i * 4] / 255, g = pixels[i * 4 + 1] / 255, b = pixels[i * 4 + 2] / 255;
      final light = 0.3 * r + 0.59 * g + 0.11 * b;
      grey[i] = light;
      // Bright places say more about the light than dark ones.
      red += r * light;
      green += g * light;
      blue += b * light;
    }

    // How much there is to see around each point.
    final soft = _blurred(grey, 1, 1);
    var detail = Float32List(count);
    for (var i = 0; i < count; i++) {
      detail[i] = (grey[i] - soft[i]).abs();
    }
    detail = _blurred(detail, 4, 2);
    for (var i = 0; i < count; i++) {
      detail[i] = math.sqrt(detail[i]);
    }
    final ranked = Float32List.fromList(detail)..sort();
    final least = ranked[count ~/ 10];
    final most = ranked[count * 19 ~/ 20];

    var near = Float32List(count);
    for (var y = 0, i = 0; y < height; y++) {
      final ground = math.pow(((y / (height - 1) - 0.25) / 0.75).clamp(0.0, 1.0), 1.5).toDouble();
      for (var x = 0; x < width; x++, i++) {
        final aside = (x / (width - 1) - 0.5) / 0.28;
        final sharp = ((detail[i] - least) / (most - least + 1e-3)).clamp(0.0, 1.0);
        near[i] = 0.55 * sharp + 0.30 * ground + 0.25 * sharp * math.exp(-aside * aside);
      }
    }
    near = _blurred(near, 5, 3);
    final lights = _blurred(grey, 3, 2);

    var lowest = double.infinity, highest = 0.0, total = 0.0;
    for (final value in near) {
      lowest = math.min(lowest, value);
      highest = math.max(highest, value);
      total += value;
    }
    final range = highest - lowest;
    final mean = total / count;

    // Where most of what is near lies, the bottom of the picture aside.
    var weight = 1e-6, sumX = 0.5e-6, sumY = 0.45e-6;
    for (var y = 0, i = 0; y < height; y++) {
      for (var x = 0; x < width; x++, i++) {
        final share = math.pow((near[i] - lowest) / (range + 1e-3), 3) * (1 - 0.7 * y / height);
        weight += share;
        sumX += share * x / (width - 1);
        sumY += share * y / (height - 1);
      }
    }

    final net = Float32List(points);
    final shine = Float32List(points);
    for (var row = 0, i = 0; row <= down; row++) {
      final y = row * (height - 1) / down;
      for (var column = 0; column <= across; column++, i++) {
        final x = column * (width - 1) / across;
        // Calms down towards the rim.
        final inside = math.min(
          math.min(column, across - column) / (across * 0.12),
          math.min(row, down - row) / (down * 0.12),
        );
        net[i] = range < 0.02
            ? 0
            : ((_at(near, x, y) - mean) / range).clamp(-0.6, 0.6) * Curves.easeInOut.transform(inside.clamp(0.0, 1.0));
        shine[i] = _at(lights, x, y).clamp(0.0, 1.0);
      }
    }
    final usual = shine.reduce((a, b) => a + b) / points;
    final spread = math.sqrt(shine.fold(0.0, (sum, light) => sum + (light - usual) * (light - usual)) / points);
    final turn = Float32List(points);
    for (var i = 0; i < points; i++) {
      turn[i] = (0.5 + (shine[i] - usual) / (4 * math.max(spread, 0.06))).clamp(0.0, 1.0);
    }

    final strongest = math.max(1e-6, math.max(red, math.max(green, blue)));
    return SceneRelief._(
      net,
      shine,
      turn,
      Offset((sumX / weight).clamp(0.2, 0.8), (sumY / weight).clamp(0.25, 0.65)),
      Color.from(alpha: 1, red: red / strongest, green: green / strongest, blue: blue / strongest),
    );
  }

  static double _at(Float32List field, double x, double y) {
    final left = x.floor().clamp(0, readWidth - 2), top = y.floor().clamp(0, readHeight - 2);
    final fx = x - left, fy = y - top;
    final i = top * readWidth + left;
    final above = field[i] * (1 - fx) + field[i + 1] * fx;
    final below = field[i + readWidth] * (1 - fx) + field[i + readWidth + 1] * fx;
    return above * (1 - fy) + below * fy;
  }

  /// A box blur of [radius], [times] over, which comes close to a soft one.
  static Float32List _blurred(Float32List field, int radius, int times) {
    var from = Float32List.fromList(field);
    var to = Float32List(field.length);
    void pass(int lines, int length, int toNextLine, int toNext) {
      for (var line = 0; line < lines; line++) {
        final start = line * toNextLine;
        double at(int i) => from[start + i.clamp(0, length - 1) * toNext];
        var sum = 0.0;
        for (var i = -radius; i <= radius; i++) {
          sum += at(i);
        }
        for (var i = 0; i < length; i++) {
          to[start + i * toNext] = sum / (2 * radius + 1);
          sum += at(i + radius + 1) - at(i - radius);
        }
      }
      (from, to) = (to, from);
    }

    for (var time = 0; time < times; time++) {
      pass(readHeight, readWidth, readWidth, 1);
      pass(readWidth, readHeight, 1, readWidth);
    }
    return from;
  }
}

/// The picture of [provider], to be disposed by the caller, or null when it
/// can't be loaded in time. Leaves the cache as it was: these are large, and
/// would push out what the pages need.
Future<ui.Image?> firstFrameOf(ImageProvider provider, {Duration patience = const Duration(seconds: 20)}) async {
  final frame = Completer<ui.Image?>();
  final stream = provider.resolve(ImageConfiguration.empty);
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
  final image = await frame.future.timeout(
    patience,
    onTimeout: () {
      stream.removeListener(listener);
      return null;
    },
  );
  unawaited(provider.evict());
  return image;
}
