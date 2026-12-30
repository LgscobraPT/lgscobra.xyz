part of '../../video_player_screen.dart';

/// The page a film ends on, in the place of the player.
extension _VideoPlayerFilmEndingMethods on VideoPlayerScreenState {
  /// A film watched alone, with nothing queued after it. A room goes back
  /// together, and a floating player has nobody in front of the page.
  bool _endsOnWhatNext() =>
      !widget.isLive &&
      _currentMetadata.isMovie &&
      !_offlineLibraryMode &&
      _episode.next == null &&
      _watchTogetherRoom() == null &&
      !PipService().isPipActive.value &&
      !PlatformDetector.isAutomotive();

  Future<WhatNext?> _findWhatNext(MediaItem film) async {
    final client = _getOnlineMediaServerClient(context);
    if (client == null) return null;
    final next = await NextFilmFinder(
      client: client,
      titles: context.read<ServerTitles?>(),
      watchlist: context.read<Watchlist?>()?.entries ?? const [],
      freshen: (films) => mounted ? context.readFreshWatchStateAll(films) : films,
    ).after(film);
    if (next != null && mounted) WhatNextScreen.precache(context, next);
    return next;
  }

  Future<List<MediaMarker>> _findMarkers(MediaItem film) async =>
      (await _getOnlineMediaServerClient(context)?.fetchPlaybackExtras(film.id))?.markers ?? const [];

  /// The film ran out.
  Future<void> _leaveAtEnd() async {
    final next = _endsOnWhatNext() ? await _filmEnding.ended(_currentMetadata) : null;
    // Playing again: the viewer went back into the film meanwhile.
    if (!mounted || !_episode.completionLatch.triggered) return;
    await _handleBackButton(whatNext: next);
  }

  /// The viewer leaves. Most do while the credits roll, when the film is as
  /// good as over.
  Future<void> _leaveByChoice() {
    final state = player?.state;
    final next = state != null && _endsOnWhatNext()
        ? _filmEnding.leftAt(_currentMetadata, state.position, state.duration)
        : null;
    return _handleBackButton(whatNext: next);
  }
}
