import 'package:flutter/material.dart';

import 'scene_flight.dart';

/// Fades [child] out while somebody flies through the scenes of the film: then
/// there is only the strip, and the timeline that steers it.
class MakesWayForFlight extends StatelessWidget {
  const MakesWayForFlight({super.key, required this.flight, required this.child});

  final SceneFlight? flight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final flight = this.flight;
    if (flight == null) return child;
    return ListenableBuilder(
      listenable: flight,
      builder: (context, child) =>
          AnimatedOpacity(opacity: flight.isFlying ? 0 : 1, duration: const Duration(milliseconds: 160), child: child),
      child: child,
    );
  }
}
