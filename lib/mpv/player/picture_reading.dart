import 'dart:typed_data';

import 'player_base.dart';

/// The colours of the picture on screen, row by row: red, green and blue of
/// each field. [aspect] is the shape of the picture they are from.
typedef PictureColors = ({Uint8List rgb, double aspect});

/// Players whose picture can be looked at from outside. Android only: there
/// the film has a surface of its own that the app must not draw into, so what
/// is lit by it is painted by the app, from what this reads.
mixin PictureReading on PlayerBase {
  /// Null where there is no picture to read, a protected one for instance.
  /// [aspect] is the picture's shape as the player reports it.
  Future<PictureColors?> readPicture({required double aspect, required int columns, required int rows}) async {
    final read = await invoke<Map<Object?, Object?>>('readPicture', {
      'aspect': aspect,
      'columns': columns,
      'rows': rows,
    });
    return switch (read) {
      {'rgb': final Uint8List rgb, 'aspect': final double shape} when rgb.length == columns * rows * 3 => (
        rgb: rgb,
        aspect: shape,
      ),
      _ => null,
    };
  }
}
