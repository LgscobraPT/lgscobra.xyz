import 'package:flutter/widgets.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/time_pick.dart';

extension MoodLabel on Mood {
  /// As it stands at the end of "I feel like …".
  String get wish => switch (this) {
    Mood.anything => t.timePick.moods.anything,
    Mood.laugh => t.timePick.moods.laugh,
    Mood.cry => t.timePick.moods.cry,
    Mood.suspense => t.timePick.moods.suspense,
    Mood.action => t.timePick.moods.action,
    Mood.scare => t.timePick.moods.scare,
    Mood.romance => t.timePick.moods.romance,
    Mood.otherWorld => t.timePick.moods.otherWorld,
    Mood.family => t.timePick.moods.family,
    Mood.trueStory => t.timePick.moods.trueStory,
  };

  /// By itself, as on a button.
  String get label {
    final words = wish.characters;
    return words.isEmpty ? wish : words.first.toUpperCase() + words.skip(1).string;
  }

  IconData get icon => switch (this) {
    Mood.anything => Symbols.all_inclusive_rounded,
    Mood.laugh => Symbols.sentiment_very_satisfied_rounded,
    Mood.cry => Symbols.water_drop_rounded,
    Mood.suspense => Symbols.visibility_rounded,
    Mood.action => Symbols.bolt_rounded,
    Mood.scare => Symbols.skull_rounded,
    Mood.romance => Symbols.favorite_rounded,
    Mood.otherWorld => Symbols.rocket_launch_rounded,
    Mood.family => Symbols.family_restroom_rounded,
    Mood.trueStory => Symbols.history_edu_rounded,
  };
}
