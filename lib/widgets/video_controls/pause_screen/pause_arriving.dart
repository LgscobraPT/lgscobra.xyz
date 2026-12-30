import 'package:flutter/widgets.dart';

/// At once under way, and slow to settle.
const Curve pauseArrivalCurve = Cubic(0.14, 0.76, 0.18, 1);

/// Something of the pause screen that comes in a little after the one before
/// it.
class PauseArriving extends StatefulWidget {
  const PauseArriving({
    super.key,
    required this.arrival,
    required this.builder,
    this.from = 0,
    this.length = 0.75,
    this.child,
  });

  final Animation<double> arrival;

  /// When it starts, and how long it takes, in shares of [arrival].
  final double from;
  final double length;
  final Widget Function(BuildContext context, double progress, Widget? child) builder;
  final Widget? child;

  @override
  State<PauseArriving> createState() => _PauseArrivingState();
}

class _PauseArrivingState extends State<PauseArriving> {
  late CurvedAnimation _own = _curve();

  CurvedAnimation _curve() {
    final from = widget.from.clamp(0.0, 0.7);
    return CurvedAnimation(
      parent: widget.arrival,
      curve: Interval(from, (from + widget.length).clamp(0.0, 1.0), curve: pauseArrivalCurve),
      reverseCurve: Curves.easeInQuad,
    );
  }

  @override
  void didUpdateWidget(PauseArriving oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.arrival == widget.arrival && oldWidget.from == widget.from && oldWidget.length == widget.length) {
      return;
    }
    _own.dispose();
    _own = _curve();
  }

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _own,
    builder: (context, child) => widget.builder(context, _own.value, child),
    child: widget.child,
  );
}

/// Fades in and comes up or in from the side.
class PauseRising extends StatelessWidget {
  const PauseRising({
    super.key,
    required this.arrival,
    required this.child,
    this.from = 0,
    this.offset = const Offset(0, 10),
  });

  final Animation<double> arrival;
  final double from;
  final Offset offset;
  final Widget child;

  @override
  Widget build(BuildContext context) => PauseArriving(
    arrival: arrival,
    from: from,
    builder: (context, progress, child) => Opacity(
      opacity: progress,
      child: Transform.translate(offset: offset * (1 - progress), child: child),
    ),
    child: child,
  );
}

/// How long the pause screen takes to be gone, and what that looks like: it
/// lets go of the film in one movement, everything at the same time.
///
/// [stay] runs from 1 to 0.
class PauseLeaving extends StatelessWidget {
  const PauseLeaving({super.key, required this.stay, required this.child, this.towards = Offset.zero});

  final Animation<double> stay;

  /// Where it goes while it fades: out of the picture's way.
  final Offset towards;
  final Widget child;

  static final Animatable<double> _opacity = CurveTween(curve: const Interval(0.3, 1));

  /// How much of the pause screen is left at [stay].
  static double left(double stay) => 1 - Curves.easeOutCubic.transform(1 - stay);

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: stay.drive(_opacity),
    child: AnimatedBuilder(
      animation: stay,
      builder: (context, child) => Transform.translate(offset: towards * (1 - left(stay.value)), child: child),
      child: child,
    ),
  );
}
