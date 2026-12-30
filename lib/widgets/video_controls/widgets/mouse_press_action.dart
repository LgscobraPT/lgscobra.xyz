import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Runs [onPressed] when the mouse button goes down rather than when it comes
/// back up. A click lasts about a tenth of a second, all of which the viewer
/// would otherwise wait on top of what the player needs.
///
/// [builder] makes the button and gives it the callback for a completed tap,
/// which skips the click that already acted. Fingers and pens keep acting on
/// release, so a swipe that starts on the button does not press it.
class MousePressAction extends StatefulWidget {
  const MousePressAction({super.key, required this.onPressed, required this.builder});

  /// Null while the button can do nothing, like [onPressed] of a button.
  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, VoidCallback? onTap) builder;

  @override
  State<MousePressAction> createState() => _MousePressActionState();
}

class _MousePressActionState extends State<MousePressAction> {
  bool _acted = false;

  void _handlePointerDown(PointerDownEvent event) {
    final onPressed = widget.onPressed;
    _acted = onPressed != null && event.kind == PointerDeviceKind.mouse && event.buttons == kPrimaryMouseButton;
    if (_acted) onPressed!();
  }

  void _handleTap() {
    if (_acted) {
      _acted = false;
      return;
    }
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _handlePointerDown,
    child: widget.builder(context, widget.onPressed == null ? null : _handleTap),
  );
}
