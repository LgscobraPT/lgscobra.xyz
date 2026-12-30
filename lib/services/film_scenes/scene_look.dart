import 'dart:math' as math;
import 'dart:typed_data';

import '../../mpv/player/player_picture.dart';

/// What a picture looks like from far away: a few patches of colour. Enough to
/// tell two shots of a film apart.
class SceneLook {
  const SceneLook(this.patches);

  /// Null for bytes that are no look.
  static SceneLook? fromBytes(Uint8List bytes) => bytes.length == _length ? SceneLook(bytes) : null;

  factory SceneLook.of(PlayerPicture picture) {
    final sums = List<int>.filled(_length, 0);
    final counts = List<int>.filled(columns * rows, 0);
    final PlayerPicture(:width, :height, :rgba) = picture;
    for (var y = 0; y < height; y += _step) {
      final row = y * rows ~/ height * columns;
      for (var x = 0; x < width; x += _step) {
        final patch = row + x * columns ~/ width;
        final at = (y * width + x) * 4;
        counts[patch]++;
        sums[patch * 3] += rgba[at];
        sums[patch * 3 + 1] += rgba[at + 1];
        sums[patch * 3 + 2] += rgba[at + 2];
      }
    }
    return SceneLook(Uint8List.fromList([for (var i = 0; i < _length; i++) sums[i] ~/ math.max(1, counts[i ~/ 3])]));
  }

  static const int columns = 6;
  static const int rows = 4;
  static const int _length = columns * rows * 3;

  /// Every other pixel says enough.
  static const int _step = 2;

  /// Red, green and blue of each patch, row by row.
  final Uint8List patches;

  /// 0 for the same picture, about 0.04 for the same shot a moment later, 1
  /// for black against white.
  double differenceFrom(SceneLook other) {
    var sum = 0;
    for (var i = 0; i < _length; i++) {
      sum += (patches[i] - other.patches[i]).abs();
    }
    return sum / (_length * 255);
  }
}

/// How much of a picture is in use: the edges of a film are often black.
class SceneFrame {
  const SceneFrame({this.left = 0, this.top = 0, this.right = 0, this.bottom = 0});

  /// The black edges of [picture]. Null for a picture with nothing to see in
  /// it, such as the black between two scenes.
  static SceneFrame? of(PlayerPicture picture) {
    final PlayerPicture(:width, :height) = picture;
    if (_isPlain(picture)) return null;
    bool rowIsBlack(int y) => _isBlack(picture, y * width, 1, width);
    bool columnIsBlack(int x) => _isBlack(picture, x, width, height);
    var (top, bottom, left, right) = (0, 0, 0, 0);
    while (top < height ~/ 3 && rowIsBlack(top)) {
      top++;
    }
    while (bottom < height ~/ 3 && rowIsBlack(height - 1 - bottom)) {
      bottom++;
    }
    while (left < width ~/ 3 && columnIsBlack(left)) {
      left++;
    }
    while (right < width ~/ 3 && columnIsBlack(width - 1 - right)) {
      right++;
    }
    return SceneFrame(left: left / width, top: top / height, right: right / width, bottom: bottom / height);
  }

  static const double _black = 20;

  /// Black edges in shares of the picture (0 to 1).
  final double left;
  final double top;
  final double right;
  final double bottom;

  /// A dark scene has black edges of its own, so an edge counts only as far as
  /// every picture of a film has it.
  SceneFrame within(SceneFrame other) => SceneFrame(
    left: math.min(left, other.left),
    top: math.min(top, other.top),
    right: math.min(right, other.right),
    bottom: math.min(bottom, other.bottom),
  );

  static double _light(PlayerPicture picture, int pixel) {
    final at = pixel * 4;
    return picture.rgba[at] * 0.299 + picture.rgba[at + 1] * 0.587 + picture.rgba[at + 2] * 0.114;
  }

  /// All but a few pixels: a logo or noise lies on some edges.
  static bool _isBlack(PlayerPicture picture, int first, int step, int count) {
    var light = 0;
    for (var i = 0; i < count; i += 2) {
      if (_light(picture, first + i * step) > _black) light++;
    }
    return light * 2 <= count * 0.02;
  }

  static bool _isPlain(PlayerPicture picture) {
    final counts = List<int>.filled(256, 0);
    final pixels = picture.width * picture.height;
    var seen = 0;
    for (var i = 0; i < pixels; i += 5) {
      counts[_light(picture, i).round().clamp(0, 255)]++;
      seen++;
    }
    int level(double share) {
      var sum = 0;
      for (var value = 0; value < 256; value++) {
        sum += counts[value];
        if (sum >= seen * share) return value;
      }
      return 255;
    }

    // Nearly everything as dark as black, or of one brightness.
    return level(0.985) < 26 || level(0.97) - level(0.03) < 10;
  }
}
