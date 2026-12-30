import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/painting.dart' show MemoryImage;
import 'package:plezy/mpv/player/player_picture.dart';
import 'package:plezy/services/film_scenes/film_scene.dart';
import 'package:plezy/services/film_scenes/scene_look.dart';

/// A picture of [width] by [height] whose pixels are [paint]ed one by one.
PlayerPicture paintedPicture(int width, int height, (int, int, int) Function(int x, int y) paint) {
  final rgba = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final (red, green, blue) = paint(x, y);
      rgba.setAll((y * width + x) * 4, [red, green, blue, 255]);
    }
  }
  return PlayerPicture(width: width, height: height, rgba: rgba);
}

/// One shot of a film: bright on one side, with [tint] telling it from others.
PlayerPicture shotOf(int tint) => paintedPicture(96, 54, (x, y) => (40 + x * 2, (tint * 53) % 256, (y * 4) % 256));

/// A single pixel.
final Uint8List tinyPng = base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// A kept scene at [seconds]. Scenes of the same [tint] look alike.
FilmScene sceneAt(num seconds, {int? tint}) => FilmScene(
  time: Duration(milliseconds: (seconds * 1000).round()),
  picture: MemoryImage(tinyPng),
  aspect: 16 / 9,
  look: SceneLook(
    Uint8List.fromList(List.filled(SceneLook.columns * SceneLook.rows * 3, ((tint ?? seconds.round()) * 97) % 256)),
  ),
);
