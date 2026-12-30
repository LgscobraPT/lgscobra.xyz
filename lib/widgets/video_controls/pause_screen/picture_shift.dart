import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show Rect;

import '../../../mpv/mpv.dart';
import '../../../utils/app_logger.dart';

/// Moves the film's own picture inside its window, through mpv's margins, so
/// that it keeps its colours and goes on playing while it moves.
class PictureShift {
  PictureShift(this._player);

  /// Phones and televisions put the picture on a plane of its own that knows
  /// no margins.
  static bool get supported => Platform.isWindows || Platform.isLinux;

  static const Rect whole = Rect.fromLTRB(0, 0, 1, 1);
  static const List<String> _margins = ['left', 'top', 'right', 'bottom'];

  /// Subtitles go along with the picture, at its size.
  static const Map<String, String> _subtitles = {'sub-use-margins': 'no', 'sub-scale-with-window': 'no'};

  final Player _player;
  final Map<String, String> _subtitlesBefore = {};
  Rect _wanted = whole;
  Rect _applied = whole;
  bool _busy = false;

  /// The shape the picture is shown in, or null while there is none.
  Future<double?> aspect() async {
    try {
      final [width, height] = await Future.wait([_player.getProperty('dwidth'), _player.getProperty('dheight')]);
      final (w, h) = (double.tryParse(width ?? ''), double.tryParse(height ?? ''));
      return w == null || h == null || w <= 0 || h <= 0 ? null : w / h;
    } catch (error) {
      appLogger.d('No picture size for the pause screen', error: error);
      return null;
    }
  }

  /// Puts the picture into [place], in shares of the window (0 to 1). [whole]
  /// gives it the window back. Only the latest place counts: a slow computer
  /// skips steps instead of falling behind.
  void moveTo(Rect place) {
    _wanted = place;
    if (!_busy) unawaited(_apply());
  }

  Future<void> _apply() async {
    _busy = true;
    try {
      while (_wanted != _applied) {
        final place = _wanted;
        final leaving = _applied == whole;
        final sides = [place.left, place.top, 1 - place.right, 1 - place.bottom];
        await Future.wait([
          for (final (index, side) in _margins.indexed)
            _player.setProperty('video-margin-ratio-$side', sides[index].clamp(0, 1).toStringAsFixed(5)),
        ]);
        _applied = place;
        if (leaving) await _takeSubtitlesAlong();
        if (place == whole) await _putSubtitlesBack();
      }
    } catch (error) {
      appLogger.d('The picture stays where it is', error: error);
      _applied = _wanted;
    } finally {
      _busy = false;
    }
  }

  Future<void> _takeSubtitlesAlong() async {
    for (final MapEntry(key: name, :value) in _subtitles.entries) {
      final before = await _player.getProperty(name);
      if (before == null || before == value) continue;
      _subtitlesBefore[name] = before;
      await _player.setProperty(name, value);
    }
  }

  Future<void> _putSubtitlesBack() async {
    for (final MapEntry(key: name, :value) in _subtitlesBefore.entries) {
      await _player.setProperty(name, value);
    }
    _subtitlesBefore.clear();
  }
}
