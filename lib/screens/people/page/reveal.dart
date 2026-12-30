import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../services/device_performance.dart';

/// Whether things may move here at all.
bool canMove(BuildContext context) => !MediaQuery.disableAnimationsOf(context) && !DevicePerformance.isReduced;

/// Whether [context]'s box shows in the page that scrolls around it, by at
/// least [margin] of its upper part.
bool isInView(BuildContext context, {double margin = 0}) {
  final box = context.findRenderObject();
  final position = Scrollable.maybeOf(context)?.position;
  if (box is! RenderBox || !box.hasSize || !box.attached) return false;
  if (position == null || !position.hasPixels || !position.hasViewportDimension) return true;
  final viewport = RenderAbstractViewport.maybeOf(box);
  if (viewport == null) return true;
  final top = viewport.getOffsetToReveal(box, 0).offset;
  return top + margin < position.pixels + position.viewportDimension && top + box.size.height > position.pixels;
}

/// Runs its animation once, when it has scrolled into view: what a page tells
/// is told when someone looks.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.builder, this.duration = const Duration(milliseconds: 1200)});

  final Duration duration;
  final Widget Function(BuildContext context, Animation<double> shown) builder;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _shown = AnimationController(vsync: this, duration: widget.duration);
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_look);
      _position = position?..addListener(_look);
    }
    if (!canMove(context)) {
      _shown.value = 1;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _look());
    }
  }

  void _look() {
    if (!mounted || _shown.isAnimating || _shown.isCompleted) return;
    final height = (context.findRenderObject() as RenderBox?)?.size.height ?? 0;
    if (isInView(context, margin: (height * 0.35).clamp(0, 140))) _shown.forward();
  }

  @override
  void dispose() {
    _position?.removeListener(_look);
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _shown);
}

/// The part of an animation from [from] to [to], with [curve].
double part(double value, double from, double to, [Curve curve = Curves.easeOutCubic]) =>
    curve.transform(((value - from) / (to - from)).clamp(0.0, 1.0));

/// Rises into its place as [shown] goes from [from] on.
class Rise extends StatelessWidget {
  const Rise({super.key, required this.shown, required this.child, this.from = 0, this.by = 22});

  final Animation<double> shown;
  final double from;
  final double by;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: shown,
    builder: (context, child) {
      final value = part(shown.value, from, (from + 0.5).clamp(0, 1));
      return Opacity(
        opacity: value,
        child: Transform.translate(offset: Offset(0, by * (1 - value)), child: child),
      );
    },
    child: child,
  );
}
