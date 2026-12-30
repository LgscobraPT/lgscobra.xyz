import 'package:flutter/widgets.dart';

/// Hands the player's buttons what the pause screen puts among them, so that
/// both share one layout.
class PauseScreenScope extends InheritedWidget {
  const PauseScreenScope({super.key, this.endTimeGone, this.scenes, this.extras, required super.child});

  /// Takes the time it ends from the title, 0 to 1, while the pause screen
  /// shows it. Null while away.
  final Animation<double>? endTimeGone;

  /// The last scenes, for the room beside the title. Null while away.
  final Widget? scenes;

  /// For the place above the title. Null while away.
  final Widget? extras;

  static PauseScreenScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PauseScreenScope>();

  @override
  bool updateShouldNotify(PauseScreenScope oldWidget) =>
      endTimeGone != oldWidget.endTimeGone || scenes != oldWidget.scenes || extras != oldWidget.extras;
}

/// Whether the timeline shows the time under the mouse. That stands where the
/// words below the scenes are, so they make way for it.
class TimelineTimeShown extends InheritedWidget {
  const TimelineTimeShown({super.key, required this.shown, required super.child});

  final bool shown;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TimelineTimeShown>()?.shown ?? false;

  @override
  bool updateShouldNotify(TimelineTimeShown oldWidget) => shown != oldWidget.shown;
}
