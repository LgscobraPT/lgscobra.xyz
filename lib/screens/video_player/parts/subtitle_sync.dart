part of '../../video_player_screen.dart';

extension _VideoPlayerSubtitleSyncMethods on VideoPlayerScreenState {
  /// Says how it went to who closed the menu meanwhile.
  void _tellSubtitleSyncEnded() {
    if (!mounted) return;
    final done = _subtitleSync.phase == SubtitleSyncPhase.done;
    _toastController.show(
      done ? Symbols.check_rounded : Symbols.voice_selection_off_rounded,
      done ? t.subtitleVoices.done : t.subtitleVoices.failed,
      duration: const Duration(milliseconds: 2500),
    );
  }

  /// What [SubtitleSync] works on: the subtitles on show and where their film
  /// comes from.
  SubtitleSyncSubject? _subtitleSyncSubject() {
    final session = _playbackSession, currentPlayer = player;
    if (!mounted || session == null || currentPlayer == null || widget.isLive) return null;
    final info = session.mediaInfo;
    final trackId = session.subtitleSelection.primarySourceStreamId;
    final client = session.isOffline ? null : _getOnlineMediaServerClient(context);
    return SubtitleSyncSubject(
      item: session.metadata,
      sourceId: session.mediaSourceId,
      track: trackId == null ? null : info?.subtitleTracks.where((track) => track.id == trackId).firstOrNull,
      source: client is VoiceSource ? client as VoiceSource : null,
      length: Duration(milliseconds: session.metadata.durationMs ?? currentPlayer.state.duration.inMilliseconds),
      audioStreamIndex: info == null ? null : _heardAudioStream(session, info, currentPlayer),
    );
  }

  int? _heardAudioStream(PlaybackSession session, MediaSourceInfo info, Player currentPlayer) {
    if (session.isTranscoding || info.audioTracks.any((track) => track.isExternal)) {
      // One that is a file of its own can't be asked for like this.
      final chosen =
          info.audioTracks.where((track) => track.id == session.audioStreamId).firstOrNull ??
          info.audioTracks.where((track) => track.selected).firstOrNull;
      return chosen == null || chosen.isExternal ? null : chosen.id;
    }
    return playingSourceAudioTrack(
      selectedMpvTrack: currentPlayer.state.track.audio,
      mpvTracks: currentPlayer.state.tracks.audio,
      sourceTracks: info.audioTracks,
    )?.id;
  }
}
