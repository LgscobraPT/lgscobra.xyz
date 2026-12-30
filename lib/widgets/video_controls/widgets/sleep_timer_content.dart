import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../services/sleep_timer_service.dart';
import '../../../utils/formatters.dart';
import '../../../utils/snackbar_helper.dart';
import '../../../widgets/overlay_sheet.dart';
import '../sheets/player_card_parts.dart';

/// The sleep timer on a player card: how long is left while it runs, stopping
/// at the end of the film, or after a number of minutes.
class SleepTimerContent extends StatelessWidget {
  final SleepTimerService sleepTimer;

  const SleepTimerContent({super.key, required this.sleepTimer});

  static const List<int> _minutes = [5, 10, 15, 30, 45, 60, 90, 120];
  static const int _perLine = 4;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: sleepTimer,
      builder: (context, _) {
        final atEnd = sleepTimer.isEndOfVideoMode;
        final taken = sleepTimer.isActive && !atEnd ? sleepTimer.originalDuration?.inMinutes : null;

        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(playerCardPadding, 0, playerCardPadding, playerCardPadding),
          children: [
            PlayerCardGrid(
              children: [
                if (sleepTimer.isActive) PlayerCardWide(child: _buildRunning(context)),
                PlayerCardWide(
                  child: PlayerCardBlock(
                    icon: Symbols.timer_rounded,
                    label: t.videoControls.sleepTimerDurationHeader,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < _minutes.length; i += _perLine)
                          PlayerCardChoice<int>(
                            values: _minutes.sublist(i, i + _perLine),
                            selected: taken,
                            label: _short,
                            meaning: _long,
                            onChanged: (minutes) {
                              sleepTimer.startTimer(Duration(minutes: minutes));
                              _confirm(context, _long(minutes));
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                PlayerCardWide(
                  child: PlayerCardTile(
                    icon: Symbols.hourglass_bottom_rounded,
                    label: t.videoControls.sleepTimerEndOfVideo,
                    on: atEnd,
                    turn: 0.5,
                    onTap: () {
                      if (atEnd) return sleepTimer.cancelTimer();
                      sleepTimer.armEndOfVideo();
                      _confirm(context, t.videoControls.sleepTimerEndOfVideo);
                    },
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildRunning(BuildContext context) {
    final left = sleepTimer.remainingTime;
    return PlayerCardBlock(
      icon: Symbols.bedtime_rounded,
      label: left == null
          ? t.videoControls.playbackWillPauseAtEnd
          : t.videoControls.playbackWillPauseIn(duration: formatDurationWithSeconds(left)),
      child: Row(
        children: [
          PlayerCardLink(
            icon: Symbols.close_rounded,
            label: t.common.cancel,
            onTap: () {
              sleepTimer.cancelTimer();
              OverlaySheetController.of(context).close();
            },
          ),
          // The end of the film can't be put off.
          if (left != null)
            PlayerCardLink(
              icon: Symbols.more_time_rounded,
              label: t.videoControls.addTime(amount: '15', unit: ' min'),
              onTap: () => sleepTimer.extendTimer(const Duration(minutes: 15)),
            ),
        ],
      ),
    );
  }

  void _confirm(BuildContext context, String label) {
    OverlaySheetController.closeAdaptive(context);
    showSuccessSnackBar(context, t.messages.sleepTimerSet(label: label));
  }

  static String _short(int minutes) => formatDurationTextual(minutes * Duration.millisecondsPerMinute);

  static String _long(int minutes) =>
      formatDurationTextual(minutes * Duration.millisecondsPerMinute, abbreviated: false);
}
