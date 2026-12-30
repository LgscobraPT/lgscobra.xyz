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
