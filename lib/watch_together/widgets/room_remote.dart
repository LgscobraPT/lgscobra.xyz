import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:openwatchparty/openwatchparty.dart' as owp;
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/dialogs.dart';
import '../../utils/formatters.dart';
import '../../widgets/app_icon.dart';
import '../providers/watch_together_provider.dart';

/// Where the room is in its film and, for whoever may control it, the buttons
/// to change that for everyone. Works without a player open here: a phone in
/// the room is a remote for the television.
class RoomRemote extends StatefulWidget {
  const RoomRemote({super.key});

  @override
  State<RoomRemote> createState() => _RoomRemoteState();
}

class _RoomRemoteState extends State<RoomRemote> {
  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  static const _step = Duration(seconds: 10);

  Timer? _ticker;

  /// Where the finger holds the line, until the room follows.
  double? _dragging;

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _tickWhile(bool playing) {
    if (!playing) {
      _ticker?.cancel();
      _ticker = null;
    } else {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    }
  }

  Future<void> _chooseSpeed(WatchTogetherProvider provider) async {
    final rate = await showOptionPickerDialog<double>(
      context,
      title: t.watchTogether.speedForEveryone,
      options: [
        for (final speed in _speeds)
          (
            icon: speed == provider.roomRate ? Symbols.check_rounded : null,
            label: formatPlaybackRate(speed, normalAtOne: true),
            value: speed,
          ),
      ],
    );
    if (rate != null) provider.remoteSetRate(rate);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final media = provider.media;
    final room = provider.room;
    if (media == null || room == null) return const SizedBox.shrink();
    final playing = room.phase == owp.Phase.playing;
    _tickWhile(playing);

    final tk = tokens(context);
    final length = Duration(milliseconds: media.durationMs);
    final position = provider.roomPosition ?? Duration(milliseconds: room.positionMs);
    final shown = _dragging == null ? position : length * _dragging!;
    final done = media.durationMs <= 0 ? 0.0 : (position.inMilliseconds / media.durationMs).clamp(0.0, 1.0);
    final controls = provider.canUseRemote;
    final time = TextStyle(
      fontSize: 13,
      color: tk.text.withValues(alpha: 0.85),
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Widget button(IconData icon, String tooltip, VoidCallback onPressed, {double size = 44}) => FocusableButton(
      useBackgroundFocus: true,
      onPressed: onPressed,
      child: GlassButton(
        size: size,
        round: true,
        tooltip: tooltip,
        onPressed: onPressed,
        child: AppIcon(icon, fill: 1),
      ),
    );
    final paused = room.phase == owp.Phase.paused;
    final stop = provider.isHost
        ? button(Symbols.stop_rounded, t.watchTogether.stopMedia, provider.stopMedia)
        : const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(formatDurationTimestamp(shown), style: time),
            Expanded(
              // The buttons cover this for keys, one step at a time.
              child: ExcludeFocus(
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 4,
                    activeTrackColor: activeBlue,
                    disabledActiveTrackColor: activeBlue,
                    inactiveTrackColor: tk.text.withValues(alpha: 0.24),
                    disabledInactiveTrackColor: tk.text.withValues(alpha: 0.24),
                    thumbColor: Colors.white,
                    disabledThumbColor: Colors.transparent,
                    overlayShape: SliderComponentShape.noOverlay,
                    thumbShape: RoundSliderThumbShape(
                      enabledThumbRadius: 7,
                      disabledThumbRadius: controls ? 7 : 0,
                      elevation: 0,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Slider(
                      value: _dragging ?? done,
                      onChanged: controls ? (value) => setState(() => _dragging = value) : null,
                      onChangeEnd: (value) {
                        provider.remoteSeek(length * value);
                        setState(() => _dragging = null);
                      },
                    ),
                  ),
                ),
              ),
            ),
            Text(formatDurationTimestamp(length), style: time),
          ],
        ),
        if (controls) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FocusableButton(
                    useBackgroundFocus: true,
                    onPressed: () => unawaited(_chooseSpeed(provider)),
                    child: GlassButton(
                      size: 44,
                      round: true,
                      tooltip: t.watchTogether.speedForEveryone,
                      onPressed: () => unawaited(_chooseSpeed(provider)),
                      child: Text(formatPlaybackRate(room.rate), style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ),
              ),
              button(
                Symbols.replay_10_rounded,
                t.videoControls.seekBackwardButton(seconds: _step.inSeconds),
                () => provider.remoteSeek(position - _step),
              ),
              const SizedBox(width: 12),
              button(
                paused ? Symbols.play_arrow_rounded : Symbols.pause_rounded,
                paused ? t.common.play : t.common.pause,
                provider.remoteTogglePlaying,
                size: 58,
              ),
              const SizedBox(width: 12),
              button(
                Symbols.forward_10_rounded,
                t.videoControls.seekForwardButton(seconds: _step.inSeconds),
                () => provider.remoteSeek(position + _step),
              ),
              // As wide as the speed, which keeps the pause in the middle.
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: stop),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
