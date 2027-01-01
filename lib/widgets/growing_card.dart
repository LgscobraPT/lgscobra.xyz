import 'package:flutter/material.dart';

import '../focus/card_focus_scope.dart';
import '../focus/focusable_wrapper.dart';
import '../focus/input_mode_tracker.dart';
import '../theme/mono_tokens.dart';
import 'app_icon.dart';

/// A card while it grows: from the round button it belongs to, to its full
/// size.
class GrowingCardShape extends CustomClipper<RRect> {
  const GrowingCardShape({
    required this.growth,
    required this.anchor,
    required this.radius,
    this.measuredFromBottom = false,
  }) : super(reclip: growth);

  final Animation<double> growth;

  /// The button, seen from the top left corner of the card.
  final Rect anchor;
  final double radius;

  /// Whether [anchor] is seen from the bottom left corner instead, for a card
  /// that stands on its button and may change height.
  final bool measuredFromBottom;

  @override
  RRect getClip(Size size) {
    final from = measuredFromBottom ? anchor.translate(0, size.height) : anchor;
    return RRect.lerp(
      RRect.fromRectAndRadius(from, Radius.circular(from.height / 2)),
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      growth.value,
    )!;
  }

  @override
  bool shouldReclip(GrowingCardShape old) =>
      old.anchor != anchor ||
      old.growth != growth ||
      old.radius != radius ||
      old.measuredFromBottom != measuredFromBottom;
}

/// Paints [shape]: its body and shadow with a [fill], its edge with a [rim].
class GrowingCardPainter extends CustomPainter {
  GrowingCardPainter(this.shape, {this.fill, this.rim}) : super(repaint: shape.growth);

  final GrowingCardShape shape;
  final Color? fill;
  final Color? rim;

  @override
  void paint(Canvas canvas, Size size) {
    final body = shape.getClip(size);
    if (fill case final fill?) {
      canvas
        ..drawRRect(
          body.shift(const Offset(0, 14)),
          Paint()
            ..color = Colors.black.withValues(alpha: 0.5 * shape.growth.value)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
        )
        ..drawRRect(body, Paint()..color = fill);
    }
    if (rim case final rim?) {
      canvas.drawRRect(
        body.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = rim,
      );
    }
  }

  @override
  bool shouldRepaint(GrowingCardPainter old) =>
      old.shape.anchor != shape.anchor || old.shape.growth != shape.growth || old.fill != fill || old.rim != rim;
}

/// A surface that brightens under the mouse and shows the keyboard's focus.
class CardPressable extends StatefulWidget {
  const CardPressable({
    super.key,
    required this.label,
    required this.onTap,
    required this.radius,
    required this.builder,
    this.value,
    this.checked,
    this.onHold,
    this.onLit,
    this.autofocus = false,
    this.focusNode,
  });

  final String label;

  /// Read aloud after [label].
  final String? value;

  /// Read aloud as on or off, for what can be switched.
  final bool? checked;

  /// Null while there is nothing to do.
  final VoidCallback? onTap;

  /// A long press, or the other mouse button.
  final VoidCallback? onHold;

  /// Told when it is pointed at, by mouse or keyboard, and when no more.
  final ValueChanged<bool>? onLit;
  final double radius;
  final Widget Function(BuildContext context, bool lit) builder;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  State<CardPressable> createState() => _CardPressableState();
}

class _CardPressableState extends State<CardPressable> {
  bool _hovered = false;
  bool _focused = false;
  bool _wasLit = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final lit = enabled && (_hovered || (_focused && InputModeTracker.isKeyboardMode(context)));
    if (lit != _wasLit) {
      _wasLit = lit;
      if (widget.onLit case final onLit?) WidgetsBinding.instance.addPostFrameCallback((_) => onLit(lit));
    }
    return FocusableWrapper(
      autofocus: widget.autofocus,
      focusNode: widget.focusNode,
      canRequestFocus: enabled,
      disableScale: true,
      delegateFocusBorder: true,
      descendantsAreFocusable: false,
      semanticLabel: widget.label,
      semanticValue: widget.value,
      checked: widget.checked,
      onSelect: widget.onTap,
      enableLongPress: widget.onHold != null,
      onLongPress: widget.onHold,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPress: widget.onHold,
          onSecondaryTap: widget.onHold,
          child: CardFocusBorder(borderRadius: widget.radius, child: widget.builder(context, lit)),
        ),
      ),
    );
  }
}

/// An icon that turns a little when pointed at, or grows where a turn would
/// not show.
class LivelyIcon extends StatelessWidget {
  const LivelyIcon(
    this.icon, {
    super.key,
    required this.lit,
    required this.turn,
    required this.size,
    required this.color,
  });

  final IconData icon;
  final bool lit;

  /// In full turns.
  final double turn;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final duration = tokens(context).expressive;
    return AnimatedRotation(
      turns: lit ? turn : 0,
      duration: duration,
      curve: Curves.easeOutBack,
      child: AnimatedScale(
        scale: lit && turn == 0 ? 1.16 : 1,
        duration: duration,
        curve: Curves.easeOutBack,
        child: AppIcon(icon, size: size, color: color),
      ),
    );
  }
}
