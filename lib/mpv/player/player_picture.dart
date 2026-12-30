import 'dart:typed_data';

/// A small copy of what the film shows, without subtitles: opaque RGBA, row by
/// row.
class PlayerPicture {
  const PlayerPicture({required this.width, required this.height, required this.rgba});

  final int width;
  final int height;
  final Uint8List rgba;

  /// Null for an answer that holds no whole picture.
  static PlayerPicture? fromAnswer(Map<Object?, Object?>? answer) {
    final width = answer?['width'];
    final height = answer?['height'];
    final rgba = answer?['rgba'];
    if (width is! int || height is! int || rgba is! Uint8List) return null;
    if (width <= 0 || height <= 0 || rgba.length != width * height * 4) return null;
    return PlayerPicture(width: width, height: height, rgba: rgba);
  }
}
