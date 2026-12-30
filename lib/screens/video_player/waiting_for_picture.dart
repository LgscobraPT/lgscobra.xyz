import 'dart:async';

import 'package:flutter/foundation.dart';

/// Whether the viewer waits for the film to go on: it ran out of data, or a
/// jump has not arrived yet.
///
/// While a jump waits, mpv keeps the old picture on screen and does not count
/// that as buffering, so without this a slow jump looks like a player that
/// hangs. Most jumps are there at once; only a slow one counts, so that
/// skipping around does not flash.
class WaitingForPicture extends ValueNotifier<bool> {
  WaitingForPicture() : super(false);

  static const Duration slow = Duration(milliseconds: 400);

  Timer? _timer;
  bool _buffering = false;
  bool _seeking = false;
  bool _slowSeek = false;

  void setBuffering(bool buffering) {
    _buffering = buffering;
    _update();
  }

  void setSeeking(bool seeking) {
    if (seeking == _seeking) return;
    _seeking = seeking;
    _slowSeek = false;
    _timer?.cancel();
    _timer = seeking
        ? Timer(slow, () {
            _slowSeek = true;
            _update();
          })
        : null;
    _update();
  }

  void reset() {
    _buffering = false;
    setSeeking(false);
    _update();
  }

  void _update() => value = _buffering || _slowSeek;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
