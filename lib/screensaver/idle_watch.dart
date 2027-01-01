import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../utils/key_event_simulator.dart';

/// Notices that nobody has touched the app for a while: no mouse, finger, key,
/// gamepad or remote.
class IdleWatch {
  IdleWatch({required this.after, required this.onIdle});

  /// How often to look. Coarse, so that the app can sleep in between.
  static const step = Duration(seconds: 5);

  /// How long it takes; null while nobody wants to know. Counts from zero
  /// again after that: a film that ends was watched until then.
  final Duration? Function() after;

  /// Called on every [step] from then on, until someone is back.
  final VoidCallback onIdle;

  Timer? _steps;
  int _quiet = 0;
  Offset? _mouse;

  void start() {
    if (_steps != null) return;
    _steps = Timer.periodic(step, (_) => _look());
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
    KeyEventSimulatorController.interceptors.add(_onKey);
  }

  void dispose() {
    if (_steps == null) return;
    _steps?.cancel();
    _steps = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
    KeyEventSimulatorController.interceptors.remove(_onKey);
  }

  /// Someone is here, or something happened that they may want to look at.
  void touch() => _quiet = 0;

  void _look() {
    final after = this.after();
    if (after == null) return touch();
    _quiet++;
    if (step * _quiet >= after) onIdle();
  }

  void _onPointer(PointerEvent event) {
    // Windows also tells of a mouse that stands still, whenever something moves
    // under it.
    if (event is PointerHoverEvent && event.position == _mouse) return;
    _mouse = event.position;
    touch();
  }

  bool _onKey(KeyEvent event) {
    touch();
    return false;
  }
}
