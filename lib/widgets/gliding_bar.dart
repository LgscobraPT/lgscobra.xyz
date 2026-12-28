import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// A bar that fills from the left as [progress] goes from 0 to 1, without
/// visible steps when that moves every [step].
///
/// Only the bar is painted again as it fills. It rests while nobody can see
/// it: behind another page such as the player, or scrolled out of the window.
class GlidingBar extends StatefulWidget {
  const GlidingBar({super.key, required this.progress, required this.gradient, this.radius = 0, this.from = 0});

  /// How often to move [progress]. A bar as wide as a picture then moves by
  /// about a pixel at a time, for half the work of following the display.
  static const step = Duration(milliseconds: 33);

  final ValueListenable<double> progress;
  final Gradient gradient;
  final double radius;

  /// Filled length at the start.
  final double from;

  @override
  State<GlidingBar> createState() => _GlidingBarState();
}

class _GlidingBarState extends State<GlidingBar> {
  late final ValueNotifier<double> _painted = ValueNotifier(widget.progress.value);
  bool _onTop = true;

  @override
  void initState() {
    super.initState();
    widget.progress.addListener(_follow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onTop = TickerMode.valuesOf(context).enabled;
    if (_onTop) _painted.value = widget.progress.value;
  }

  @override
  void didUpdateWidget(GlidingBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progress == widget.progress) return;
    oldWidget.progress.removeListener(_follow);
    widget.progress.addListener(_follow);
    _painted.value = widget.progress.value;
  }

  void _follow() {
    final value = widget.progress.value;
    // A restart can come in the middle of a layout, where nothing may be
    // measured, and is rare enough to paint always.
    if (value == 0 || (_onTop && _inWindow)) _painted.value = value;
  }

  bool get _inWindow {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return true;
    final top = box.localToGlobal(Offset.zero).dy;
    return top + box.size.height > 0 && top < MediaQuery.sizeOf(context).height;
  }

  @override
  void dispose() {
    widget.progress.removeListener(_follow);
    _painted.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _BarPainter(_painted, gradient: widget.gradient, radius: widget.radius, from: widget.from),
    ),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.progress, {required this.gradient, required this.radius, required this.from})
    : super(repaint: progress);

  final ValueListenable<double> progress;
  final Gradient gradient;
  final double radius;
  final double from;

  @override
  void paint(Canvas canvas, Size size) {
    final filled = Offset.zero & Size(from + (size.width - from) * progress.value.clamp(0.0, 1.0), size.height);
    if (filled.isEmpty) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(filled, Radius.circular(radius)),
      Paint()..shader = gradient.createShader(filled),
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.progress != progress || old.gradient != gradient || old.radius != radius || old.from != from;
}
