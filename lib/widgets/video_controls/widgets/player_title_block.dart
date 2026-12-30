import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../mpv/mpv.dart';
import '../../../utils/formatters.dart';
import 'finish_time_builder.dart';

/// What is playing, large above the timeline, with the time it ends.
class PlayerTitleBlock extends StatelessWidget {
  const PlayerTitleBlock({
    super.key,
    required this.metadata,
    required this.player,
    this.large = true,
    this.isLive = false,
    this.endTimeGone,
  });

  final MediaItem metadata;
  final Player player;
  final bool large;
  final bool isLive;

  /// Takes the time it ends away, 0 to 1, for something else that shows it.
  final Animation<double>? endTimeGone;

  @override
  Widget build(BuildContext context) {
    final itemTitle = metadata.title ?? t.common.unknown;
    final season = metadata.parentIndex;
    final episode = metadata.index;
    final details = season != null && episode != null
        ? ['S$season', 'E$episode', itemTitle]
        : [if (metadata.year case final year?) '$year'];
    const shadow = [Shadow(color: Color(0x99000000), blurRadius: 12)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          metadata.grandparentTitle ?? itemTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: large ? 30 : 20,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: large ? -0.4 : -0.2,
            shadows: shadow,
          ),
        ),
        const SizedBox(height: 2),
        FinishTimeBuilder(
          player: player,
          builder: (context, finishTime) {
            final end = finishTime == null || isLive
                ? null
                : t.videoControls.endsAt(
                    time: formatClockTime(finishTime, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context)),
                  );
            final style = TextStyle(color: Colors.white70, fontSize: large ? 15 : 13, height: 1.3, shadows: shadow);
            Widget line(double shown) => Text.rich(
              TextSpan(
                text: toBulletedString(details),
                children: [
                  if (end != null)
                    TextSpan(
                      text: toBulletedString([if (details.isNotEmpty) '', end]),
                      style: shown == 1
                          ? null
                          : TextStyle(
                              color: Colors.white.withValues(alpha: 0.7 * shown),
                              shadows: const [],
                            ),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            );
            final gone = endTimeGone;
            if (gone == null || end == null) return line(1);
            return AnimatedBuilder(animation: gone, builder: (_, _) => line(1 - gone.value));
          },
        ),
      ],
    );
  }
}
