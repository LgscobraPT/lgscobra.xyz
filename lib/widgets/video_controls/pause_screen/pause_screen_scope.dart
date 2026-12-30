import 'package:flutter/widgets.dart';

/// Hands the player's buttons what the pause screen puts among them, so that
/// both share one layout.
class PauseScreenScope extends InheritedWidget {
  const PauseScreenScope({super.key, this.endTimeGone, this.titleRoom, this.time, this.extras, required super.child});

  /// Takes the time it ends from the title, 0 to 1, while the pause screen
  /// shows it. Null while away.
  final Animation<double>? endTimeGone;

  /// How much of its line the title may take. Null while away.
  final double? titleRoom;

  /// The time, for the end of the title's line, with the margin at its side.
  /// Null while away.
  final Widget? time;

  /// For the place above the title. Null while away.
  final Widget? extras;

  static PauseScreenScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PauseScreenScope>();

  @override
  bool updateShouldNotify(PauseScreenScope oldWidget) =>
      endTimeGone != oldWidget.endTimeGone ||
      titleRoom != oldWidget.titleRoom ||
      time != oldWidget.time ||
      extras != oldWidget.extras;
}
