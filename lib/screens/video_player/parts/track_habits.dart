part of '../../video_player_screen.dart';

/// The languages a viewer is used to: starting with them, learning them from
/// what is pressed here, and telling when that changes how others start.
extension _VideoPlayerTrackHabits on VideoPlayerScreenState {
  /// The sound and the subtitles are often chosen one after the other, and a
  /// wrong press is soon put right.
  static const Duration _habitSettles = Duration(milliseconds: 1800);

  Future<TrackPlanner?>? _trackPlannerFor(MediaItem item, {MediaServerClient? client}) =>
      _trackHabits?.plannerFor(item, client: client);

  /// The viewer pressed [audio] or [subtitle].
  void _noteTrackChosen({AudioTrack? audio, SubtitleTrack? subtitle}) {
    final habits = _trackHabits;
    final currentPlayer = player;
    if (habits == null || currentPlayer == null || widget.isLive) return;
    final state = currentPlayer.state;
    final info = _currentMediaInfo;
    // What the server sends over holds the chosen sound alone, unnamed.
    final source = _isTranscoding ? info : null;
    final playingRow = source?.audioTracks.where((row) => row.selected).firstOrNull;
    unawaited(
      _learnTrack(
        habits,
        pressedAudio: audio != null,
        pressedSubtitle: subtitle != null,
        audio:
            audio ??
            (source == null
                ? state.track.audio
                : playingRow == null
                ? null
                : PlaybackSubtitleResolver.audioTrackForSource(playingRow)),
        subtitle:
            subtitle ?? (source == null ? state.track.subtitle : _playbackSession?.subtitleSelection.primaryTrack),
        sounds: source == null ? state.tracks.audio : PlaybackSubtitleResolver.audioTracksForSource(source),
        hasSubtitles:
            (info?.subtitleTracks.isNotEmpty ?? false) ||
            state.tracks.subtitle.any((track) => track.id != SubtitleTrack.auto.id && track.id != SubtitleTrack.off.id),
      ),
    );
  }

  Future<void> _learnTrack(
    TrackHabits habits, {
    required bool pressedAudio,
    required bool pressedSubtitle,
    required AudioTrack? audio,
    required SubtitleTrack? subtitle,
    required List<AudioTrack> sounds,
    required bool hasSubtitles,
  }) async {
    final item = _currentMetadata;
    final client = _isOfflinePlayback ? null : _tryMediaServerClient();
    final changed = await habits.chose(
      item,
      pressedAudio: pressedAudio,
      pressedSubtitle: pressedSubtitle,
      audio: audio,
      subtitle: subtitle,
      sounds: sounds,
      hasSubtitles: hasSubtitles,
      client: client,
    );
    if (!mounted || changed == null) return;
    if (_newHabit?.kind != changed.kind) _newHabit = changed;
    _newHabitTimer?.cancel();
    _newHabitTimer = Timer(_habitSettles, () => _tellNewHabit(habits, item));
  }

  void _tellNewHabit(TrackHabits habits, MediaItem item) {
    final news = _newHabit;
    _newHabit = null;
    if (!mounted || news == null) return;
    final now = habitInWords(news.kind, habits.of(news.kind));
    if (now == news.before || _currentMetadata.id != item.id) return;
    _habitNotice.value = HabitNews(news.kind, now, onlyHere: () => habits.setOnlyHere(item, true));
  }

  /// What is no longer so, as after pressing the switch in the card, is not
  /// said any longer either.
  void _dropOldHabitNews() {
    final news = _habitNotice.value;
    final habits = _trackHabits;
    if (news == null || habits == null) return;
    if (habitInWords(news.kind, habits.of(news.kind)) != news.words) _habitNotice.value = null;
  }

  MediaServerClient? _tryMediaServerClient() {
    try {
      return _getMediaServerClient(context);
    } catch (_) {
      return null;
    }
  }
}
