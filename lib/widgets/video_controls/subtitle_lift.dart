import 'dart:async';

import '../../mpv/mpv.dart';
import '../../utils/app_logger.dart';

/// Holds subtitles above the player's buttons for as long as those show.
///
/// Players without a movable subtitle line (no `sub-pos`) are left alone.
class SubtitleLift {
  SubtitleLift(this._player);

  final Player _player;
  String? _base;
  double _wanted = 0;
  double _applied = 0;
  bool _busy = false;

  /// Keeps the lowest [share] of the picture's height (0 to 1) free of
  /// subtitles. Zero puts them back where the viewer has them.
  void keepFree(double share) {
    _wanted = share.clamp(0, 0.5);
    if (!_busy) unawaited(_apply());
  }

  Future<void> _apply() async {
    _busy = true;
    try {
      while (_wanted != _applied) {
        final share = _wanted;
        final base = _applied == 0 ? _base = await _player.getProperty('sub-pos') : _base;
        final place = double.tryParse(base ?? '');
        if (place != null) {
          final highest = 100 * (1 - share);
          await _player.setProperty('sub-pos', share == 0 || place <= highest ? base! : highest.toStringAsFixed(1));
        }
        _applied = share;
      }
    } catch (error) {
      appLogger.d('Subtitles stay under the player buttons', error: error);
      _applied = _wanted;
    } finally {
      _busy = false;
    }
  }
}
