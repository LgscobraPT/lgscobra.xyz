/// The moments of the opening, in seconds from its start.
///
/// assets/opening/opening.wav is composed on these same moments by
/// scripts/codegen/compose_opening.py: change both together.
abstract final class OpeningTimeline {
  /// The snake of light has reached the logo and begins to vanish into it.
  static const double arrival = 1.02;

  /// Lightning, the hit and the chord.
  static const double strike = 1.20;

  /// The two halves of the bolt lock together: the second, smaller knock.
  static const double lock = strike + 0.105;

  /// Second note: the name is being written.
  static const double second = 1.52;

  /// Third note: the name is complete and its ending lights up.
  static const double third = 1.76;

  /// From here on little moves. What is slow to build is built now, so that
  /// the strike never stutters.
  static const double calm = 1.98;

  /// The logo may open onto the app from here on.
  static const double reveal = 2.70;

  static const double revealLength = 0.82;

  /// How long the finished logo waits for a page before it gives way to the
  /// screen that says what the app is waiting for.
  static const double patience = 1.4;
}
