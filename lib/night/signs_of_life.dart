import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../focus/input_mode_tracker.dart';

/// Tells when somebody touches anything: the mouse, the screen, a keyboard, a
/// gamepad or the phone they use as a remote.
class SignsOfLife {
  SignsOfLife(this._onSign) {
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    HardwareKeyboard.instance.addHandler(_key);
    InputModeTracker.nonPointerInput.addListener(_onSign);
  }

  final VoidCallback _onSign;

  /// A screen that goes dark or a window that changes sends a mouse that lies
  /// still, and a desk that shakes moves it a little.
  static const double _still = 6;

  Offset? _mouse;

  void _pointer(PointerEvent event) {
    switch (event) {
      case PointerDownEvent() || PointerSignalEvent() || PointerPanZoomStartEvent():
        _onSign();
      case PointerHoverEvent():
        final before = _mouse ??= event.position;
        if ((event.position - before).distance < _still) return;
        _mouse = event.position;
        _onSign();
      case _:
        break;
    }
  }

  bool _key(KeyEvent event) {
    _onSign();
    return false;
  }

  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    HardwareKeyboard.instance.removeHandler(_key);
    InputModeTracker.nonPointerInput.removeListener(_onSign);
  }
}
