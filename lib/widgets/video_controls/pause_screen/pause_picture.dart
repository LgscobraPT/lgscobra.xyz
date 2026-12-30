import 'dart:async';

import '../../../mpv/mpv.dart';
import '../../../utils/app_logger.dart';

/// What the pause screen has to know about the film's picture, and the one
/// thing it changes about it.
class PausePicture {
  PausePicture(this._player);

  static const Map<String, String> _inside = {'sub-use-margins': 'no', 'sub-scale-with-window': 'no'};

  final Player _player;
  final Map<String, String> _before = {};
  bool _wanted = false;
  bool _applied = false;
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

  /// Moves subtitles out of the black below the picture, where an upright
  /// phone has the pause screen.
  void keepSubtitlesInside(bool inside) {
    _wanted = inside;
    if (!_busy) unawaited(_apply());
  }

  Future<void> _apply() async {
    _busy = true;
    try {
      while (_wanted != _applied) {
        final inside = _wanted;
        if (inside) {
          for (final MapEntry(key: name, :value) in _inside.entries) {
            final before = await _player.getProperty(name);
            if (before == null || before == value) continue;
            _before[name] = before;
            await _player.setProperty(name, value);
          }
        } else {
          for (final MapEntry(key: name, :value) in _before.entries) {
            await _player.setProperty(name, value);
          }
          _before.clear();
        }
        _applied = inside;
      }
    } catch (error) {
      appLogger.d('Subtitles stay where they are', error: error);
      _applied = _wanted;
    } finally {
      _busy = false;
    }
  }
}
