import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../utils/media_image_helper.dart';
import 'avatar_cut.dart';

/// Finds what is worth a circle in a wide picture: faces first, then where
/// there is most to see. After the measures of smartcrop.js.
abstract final class SceneCut {
  static const _height = 48;

  /// The cut of the picture at [url], or null when it cannot be loaded.
  static Future<AvatarCut?> of(String url) async {
    // Never asks for more than a glance at the picture.
    final provider = MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: _height * 4, memHeight: _height);
    final ui.Image? image = await _load(provider);
    if (image == null) return null;
    try {
      final pixels = await image.toByteData();
      return pixels == null ? null : find(pixels.buffer.asUint8List(), image.width, image.height);
    } finally {
      image.dispose();
    }
  }

  static Future<ui.Image?> _load(ImageProvider provider) {
    final done = Completer<ui.Image?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void finish(ui.Image? image) {
      stream.removeListener(listener);
      if (done.isCompleted) {
        image?.dispose();
      } else {
        done.complete(image);
      }
    }

    listener = ImageStreamListener((info, _) {
      final image = info.image.clone();
      info.dispose();
      finish(image);
    }, onError: (_, _) => finish(null));
    stream.addListener(listener);
    return done.future;
  }

  /// The best cut of a picture of [width] by [height] in [rgba]. Whoever a
  /// picture is about stands near its middle, head up: between two cuts that
  /// show about as much, that decides.
  static AvatarCut find(Uint8List rgba, int width, int height) {
    final worth = _worthOf(rgba, width, height);
    final average = math.max(1e-6, worth.fold(0.0, (sum, one) => sum + one) / worth.length);
    final aspect = width / height;
    var best = AvatarCut(x: 0.5, y: 0.5, side: math.min(1, aspect), aspect: aspect);
    var bestScore = double.negativeInfinity;
    for (final part in const [1.0, 0.85, 0.7]) {
      final side = math.min(width, height) * part;
      final step = math.max(1.0, height / 24);
      for (var top = 0.0; top <= height - side + 0.01; top += step) {
        for (var left = 0.0; left <= width - side + 0.01; left += step) {
          final score =
              _score(worth, width, height, left, top, side) / average -
              0.32 * ((left + side / 2) / width - 0.5).abs() -
              0.6 * top / height;
          if (score <= bestScore) continue;
          bestScore = score;
          best = AvatarCut(
            x: (left + side / 2) / width,
            y: (top + side / 2) / height,
            side: side / height,
            aspect: aspect,
          );
        }
      }
    }
    return best;
  }

  /// How much there is to see in the circle, against what is left outside.
  static double _score(Float32List worth, int width, int height, double left, double top, double side) {
    final radius = side / 2;
    final centreX = left + radius;
    // A face sits a little above the middle.
    final centreY = top + side * 0.46;
    var sum = 0.0;
    for (var y = 0; y < height; y += 2) {
      final dy = (y - centreY) / radius;
      for (var x = 0; x < width; x += 2) {
        final dx = (x - centreX) / radius;
        final distance = dx * dx + dy * dy;
        sum += worth[y * width + x] * (distance < 1 ? 1 - 0.75 * distance : -0.3);
      }
    }
    return sum / (side * side);
  }

  static Float32List _worthOf(Uint8List rgba, int width, int height) {
    final light = Float32List(width * height);
    for (var i = 0; i < light.length; i++) {
      light[i] = (0.2126 * rgba[i * 4] + 0.7152 * rgba[i * 4 + 1] + 0.0722 * rgba[i * 4 + 2]) / 255;
    }
    final worth = Float32List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = y * width + x;
        final edge = x == 0 || y == 0 || x == width - 1 || y == height - 1
            ? 0.0
            : (4 * light[i] - light[i - 1] - light[i + 1] - light[i - width] - light[i + width]).abs();
        worth[i] =
            0.2 * math.min(1, edge) +
            1.8 * _skin(rgba[i * 4] / 255, rgba[i * 4 + 1] / 255, rgba[i * 4 + 2] / 255, light[i]) +
            0.1 * _colour(rgba[i * 4] / 255, rgba[i * 4 + 1] / 255, rgba[i * 4 + 2] / 255, light[i]);
      }
    }
    return worth;
  }

  static double _skin(double r, double g, double b, double light) {
    final length = math.sqrt(r * r + g * g + b * b);
    if (length == 0 || light < 0.2) return 0;
    final red = r / length - 0.78, green = g / length - 0.57, blue = b / length - 0.44;
    final likeness = 1 - math.sqrt(red * red + green * green + blue * blue);
    return likeness <= 0.8 ? 0 : (likeness - 0.8) / 0.2;
  }

  static double _colour(double r, double g, double b, double light) {
    if (light < 0.05 || light > 0.9) return 0;
    final most = math.max(r, math.max(g, b)), least = math.min(r, math.min(g, b));
    if (most == least) return 0;
    final middle = (most + least) / 2, range = most - least;
    final saturation = middle > 0.5 ? range / (2 - most - least) : range / (most + least);
    return saturation <= 0.4 ? 0 : (saturation - 0.4) / 0.6;
  }
}
