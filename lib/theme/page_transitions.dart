import 'package:flutter/material.dart';

import '../services/device_performance.dart';

/// Pages arrive by rising out of the one below: the new page fades up while
/// it settles from 96%, and the old one leans in and dims behind it.
class RisePageTransitionsBuilder extends PageTransitionsBuilder {
  const RisePageTransitionsBuilder();

  @override
  Duration get transitionDuration => DevicePerformance.reducedDuration(const Duration(milliseconds: 420));

  @override
  Duration get reverseTransitionDuration => DevicePerformance.reducedDuration(const Duration(milliseconds: 280));

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return _Rise(animation: animation, secondaryAnimation: secondaryAnimation, child: child);
  }
}

class _Rise extends StatefulWidget {
  const _Rise({required this.animation, required this.secondaryAnimation, required this.child});

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<_Rise> createState() => _RiseState();
}

class _RiseState extends State<_Rise> {
  late CurvedAnimation _enter;
  late CurvedAnimation _fade;
  late CurvedAnimation _leave;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  void _bind() {
    _enter = CurvedAnimation(
      parent: widget.animation,
      curve: Easing.emphasizedDecelerate,
      reverseCurve: Curves.easeInCubic,
    );
    _fade = CurvedAnimation(
      parent: widget.animation,
      curve: const Interval(0, 0.6, curve: Curves.easeOut),
    );
    _leave = CurvedAnimation(
      parent: widget.secondaryAnimation,
      curve: Easing.emphasizedDecelerate,
      reverseCurve: Curves.easeInCubic,
    );
  }

  void _unbind() {
    _enter.dispose();
    _fade.dispose();
    _leave.dispose();
  }

  @override
  void didUpdateWidget(_Rise oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation || oldWidget.secondaryAnimation != widget.secondaryAnimation) {
      _unbind();
      _bind();
    }
  }

  @override
  void dispose() {
    _unbind();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: AnimatedBuilder(
        animation: Listenable.merge([_enter, _leave]),
        child: widget.child,
        builder: (context, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.translationValues(0, 36 * (1 - _enter.value), 0)
            ..scaleByDouble(
              (0.96 + 0.04 * _enter.value) * (1 + 0.03 * _leave.value),
              (0.96 + 0.04 * _enter.value) * (1 + 0.03 * _leave.value),
              1,
              1,
            ),
          child: child,
        ),
      ),
    );
  }
}

/// Plays a short slide-and-fade on [child] whenever [index] changes, towards
/// the side the new section sits on. [child] is never rebuilt or remounted.
class SectionSwitchTransition extends StatefulWidget {
  const SectionSwitchTransition({super.key, required this.index, required this.child});

  /// Any value whose order matches the navigation order.
  final int index;
  final Widget child;

  @override
  State<SectionSwitchTransition> createState() => _SectionSwitchTransitionState();
}

class _SectionSwitchTransitionState extends State<SectionSwitchTransition> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: DevicePerformance.reducedDuration(const Duration(milliseconds: 380)),
    value: 1,
  );
  late final CurvedAnimation _curve = CurvedAnimation(parent: _controller, curve: Easing.emphasizedDecelerate);
  double _direction = 1;

  @override
  void didUpdateWidget(SectionSwitchTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _direction = widget.index > oldWidget.index ? 1 : -1;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _controller.drive(Tween<double>(begin: 0.0, end: 1).chain(CurveTween(curve: Curves.easeOut))),
      child: AnimatedBuilder(
        animation: _curve,
        child: widget.child,
        builder: (context, child) =>
            Transform.translate(offset: Offset(56 * _direction * (1 - _curve.value), 0), child: child),
      ),
    );
  }
}
