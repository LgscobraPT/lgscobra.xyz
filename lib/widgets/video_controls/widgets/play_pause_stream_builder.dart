import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../mpv/mpv.dart';

/// Subscribes to [Player.streams.playing] and exposes the current play/pause
/// state to a [builder], or the state a press just [requested] while the
/// player has yet to confirm it.
class PlayPauseStreamBuilder extends StatelessWidget {
  final Player player;
  final ValueListenable<bool?>? requested;
  final Widget Function(BuildContext context, bool isPlaying) builder;

  const PlayPauseStreamBuilder({super.key, required this.player, this.requested, required this.builder});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: player.streams.playing,
      initialData: player.state.playing,
      builder: (context, snapshot) {
        final isPlaying = snapshot.data ?? false;
        final requested = this.requested;
        if (requested == null) return builder(context, isPlaying);
        return ValueListenableBuilder<bool?>(
          valueListenable: requested,
          builder: (context, requested, _) => builder(context, requested ?? isPlaying),
        );
      },
    );
  }
}
