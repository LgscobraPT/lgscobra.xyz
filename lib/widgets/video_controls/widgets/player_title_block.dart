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
  });

  final MediaItem metadata;
  final Player player;
  final bool large;
  final bool isLive;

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
          builder: (context, finishTime) => Text(
            toBulletedString([
              ...details,
              if (finishTime != null && !isLive)
                t.videoControls.endsAt(
                  time: formatClockTime(finishTime, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context)),
                ),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.white70, fontSize: large ? 15 : 13, height: 1.3, shadows: shadow),
          ),
        ),
      ],
    );
  }
}
