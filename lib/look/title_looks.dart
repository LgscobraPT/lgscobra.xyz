import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../swipe/film_light.dart';
import '../utils/app_logger.dart';
import 'picture_tones.dart';

/// What was read out of the pictures of a title.
typedef TitleColours = ({PictureTones tones, LightField? light});

/// What the server calls a title, which its mood comes from.
typedef TitleKind = ({List<String> genres, bool isAnime});

/// Reads the colours of titles, and remembers them while the app runs.
abstract final class TitleLooks {
  static const _most = 300;
  static final LinkedHashMap<String, TitleColours> _known = LinkedHashMap();

  static final LinkedHashMap<String, TitleKind> _kinds = LinkedHashMap();

  /// What is known about [key] already, for a page that has it from its first
  /// frame on.
  static TitleColours? knownOf(String key) {
    final colours = _known.remove(key);
    if (colours != null) _known[key] = colours;
    return colours;
  }

  /// What [key] was called the last time, so that its page has the right
  /// letters before the server answers.
  static TitleKind? kindOf(String key) => _kinds[key];

  static void rememberKind(String key, TitleKind kind) {
    _kinds
      ..remove(key)
      ..[key] = kind;
    if (_kinds.length > _most) _kinds.remove(_kinds.keys.first);
  }

  /// From the big picture of the page and the poster together: a still shows
  /// what a film looks like, a poster what it wants to be remembered by.
  /// Either may be missing. Null where neither loads.
  static Future<TitleColours?> read(String key, {ImageProvider? still, ImageProvider? poster}) async {
    if (knownOf(key) case final known?) return known;
    final (seen, painted) = await (
      _pixelsOf(still, width: _stillWidth, height: _stillHeight),
      _pixelsOf(poster, width: 32, height: 48),
    ).wait;
    final tones = PictureTones.read(Uint8List.fromList([...?seen, ...?painted]));
    if (tones == null) return null;
    final colours = (tones: tones, light: seen == null ? null : lightFrom(seen));
    _known[key] = colours;
    if (_known.length > _most) _known.remove(_known.keys.first);
    return colours;
  }

  /// Only the light of [still], for a page whose picture changes.
  static Future<LightField?> lightOfStill(ImageProvider still) async {
    final seen = await _pixelsOf(still, width: _stillWidth, height: _stillHeight);
    return seen == null ? null : lightFrom(seen);
  }

  static const _stillWidth = 64, _stillHeight = 40;

  /// The 64 by 40 fields of a still as 8 by 5.
  @visibleForTesting
  static LightField lightFrom(Uint8List pixels) {
    const side = 8, columns = _stillWidth ~/ side, rows = _stillHeight ~/ side;
    final sums = List<int>.filled(columns * rows * 3, 0);
    for (var y = 0; y < _stillHeight; y++) {
      for (var x = 0; x < _stillWidth; x++) {
        final from = (y * _stillWidth + x) * 4, to = (y ~/ side * columns + x ~/ side) * 3;
        for (var part = 0; part < 3; part++) {
          sums[to + part] += pixels[from + part];
        }
      }
    }
    return LightField.fromBytes(
      Uint8List.fromList([for (final sum in sums) sum ~/ (side * side)]),
      columns: columns,
      rows: rows,
    );
  }

  static Future<Uint8List?> _pixelsOf(ImageProvider? picture, {required int width, required int height}) async {
    if (picture == null) return null;
    try {
      final read = await pixelsOf(picture, width: width, height: height);
      return read == null || read.width != width || read.height != height ? null : read.pixels;
    } catch (error) {
      appLogger.d('Could not read the colours of a picture', error: error);
      return null;
    }
  }

  @visibleForTesting
  static void forget() {
    _known.clear();
    _kinds.clear();
  }
}
