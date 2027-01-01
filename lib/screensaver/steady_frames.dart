import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';

/// Frames for a slow movement that goes on for hours: in step with the screen,
/// but on a fast one only as many as the eye needs. A screen of 360 Hz gets
/// every sixth picture, for a sixth of the work.
class SteadyFrames {
  SteadyFrames(this.onFrame, {this.perSecond = 60});

  /// Told how many seconds went by since the frame before.
  final void Function(double seconds) onFrame;
  final int perSecond;

  /// After a hitch the movement goes on from where it was.
  static const _longest = 0.1;

  int? _asked;
  Timer? _gap;
  Duration? _last;

  bool get isRunning => _asked != null || _gap != null;

  void start() {
    if (!isRunning) _ask();
  }

  void stop() {
    _gap?.cancel();
    _gap = null;
    if (_asked case final asked?) SchedulerBinding.instance.cancelFrameCallbackWithId(asked);
    _asked = null;
    _last = null;
  }

  void _ask() {
    _gap = null;
    _asked = SchedulerBinding.instance.scheduleFrameCallback(_onFrame);
  }

  void _onFrame(Duration at) {
    _asked = null;
    final last = _last;
    _last = at;
    // Before the callback, which may stop it.
    final spare = 1 / perSecond - 1.25 / _refreshRate;
    if (spare > 0.002) {
      _gap = Timer(Duration(microseconds: (spare * Duration.microsecondsPerSecond).round()), _ask);
    } else {
      _ask();
    }
    final passed = last == null ? 0.0 : (at - last).inMicroseconds / Duration.microsecondsPerSecond;
    onFrame(passed.clamp(0.0, _longest));
  }

  static double get _refreshRate {
    final display = SchedulerBinding.instance.platformDispatcher.views.firstOrNull?.display;
    final rate = display?.refreshRate ?? 60;
    return math.max(rate, 24);
  }
}
