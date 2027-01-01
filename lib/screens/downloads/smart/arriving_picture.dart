import 'package:flutter/material.dart';

import '../../../theme/mono_tokens.dart';

/// A picture that lights up from its start as [share] of it arrives.
class ArrivingPicture extends StatelessWidget {
  const ArrivingPicture({super.key, required this.share, required this.child});

  /// From 0 to 1.
  final double share;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: share),
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : tokens(context).slow,
    curve: Curves.easeOut,
    builder: (context, share, child) => LitPicture(share: share, child: child!),
    child: child,
  );
}

/// [child], of which only the first [share] is lit.
class LitPicture extends StatelessWidget {
  const LitPicture({super.key, required this.share, required this.child});

  final double share;
  final Widget child;

  /// Width of the edge between light and dark.
  static const _edge = 0.16;

  @override
  Widget build(BuildContext context) {
    final dark = tokens(context).bg;
    final edge = share * (1 + _edge);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: share >= 1
          ? const BoxDecoration()
          : BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: [dark.withValues(alpha: 0), dark.withValues(alpha: 0.72)],
                stops: [(edge - _edge).clamp(0, 1), edge.clamp(0, 1)],
              ),
            ),
      child: child,
    );
  }
}
