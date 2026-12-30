part of '../../video_player_screen.dart';

/// The pause screen: when it may open, the scenes kept for it, the episodes
/// that follow, and the cast.
extension _VideoPlayerPauseScreen on VideoPlayerScreenState {
  /// Not while a film is starting: its first seconds need the connection.
  static const Duration _castDelay = Duration(seconds: 4);

  /// An episode's own cast is often only its guests.
  static const int _fewInEpisode = 5;

  /// Nobody plans further than this.
  static const int _mostEpisodes = 12;

  /// Close to the end the next thing on screen is the next episode.
  static const Duration _end = Duration(seconds: 2);

  void _bindPauseScreen() {
    for (final listenable in <Listenable>[
      _firstFrame.uiReady,
      _isExiting,
      _chromeController,
      PipService().isPipActive,
      SettingsService.instance.listenable(SettingsService.pauseScreen),
    ]) {
      bindListenable(listenable, _syncPauseScreen);
    }
    bindListenable(_firstFrame.uiReady, () {
      if (_firstFrame.uiReady.value && _mayTakeScene()) _filmScenes.getReady();
    });
  }

  /// Every profile has its own: one may be at the start of what another ends.
  void _followFilm() {
    if (widget.isLive) return;
    final wanted = SettingsService.instance.read(SettingsService.pauseScreen);
    final profile = context.read<ActiveProfileProvider?>()?.activeId;
    _filmScenes.follow(player, wanted ? '$profile\n${_currentMetadata.globalKey}' : null);
  }

  bool _mayTakeScene() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return mounted &&
        !_shuttingDown &&
        !widget.isLive &&
        SettingsService.instance.read(SettingsService.pauseScreen) &&
        _firstFrame.uiReady.value &&
        !_isExiting.value &&
        !_hasFatalPlaybackError &&
        !PipService().isPipActive.value &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed || lifecycle == AppLifecycleState.inactive);
  }

  /// The last keyframe up to [position], for a scene that is quick to go back
  /// to.
  Duration? _keyframeBefore(Duration position) {
    final keyframes = _keyframes;
    if (keyframes == null || _currentMediaInfo?.partTimeline?.covers(position) == false) return null;
    final time = keyframes.index.lastBefore(position - keyframes.offset);
    return time == null ? null : time + keyframes.offset;
  }

  /// Tells the pause screen how things stand. Reads only, so that it never
  /// stands between a press and the pause.
  void _syncPauseScreen() {
    final currentPlayer = player;
    if (!mounted || currentPlayer == null) return;
    _followFilm();
    final state = currentPlayer.state;
    final allowed =
        SettingsService.instance.read(SettingsService.pauseScreen) &&
        !widget.isLive &&
        !PlatformDetector.isAutomotive() &&
        _firstFrame.uiReady.value &&
        !_hasFatalPlaybackError &&
        !_isExiting.value &&
        !state.completed &&
        (state.duration <= Duration.zero || state.duration - state.position > _end) &&
        !_episode.showPlayNextDialog &&
        !_showStillWatchingPrompt &&
        !_chromeController.contentStripVisible &&
        !_chromeController.isHeld(PlayerChromeHold.card) &&
        !PipService().isPipActive.value;
    // A stream that waits for data is not a pause.
    final paused = !state.playing && (!_playbackIntentShouldPlay || _followedRoom()?.room?.phase == owp.Phase.paused);
    _pauseScreen.sync(paused: paused, allowed: allowed, position: state.position);
    if (allowed) _loadCastSoon(now: paused);
  }

  void _loadCastSoon({required bool now}) {
    final item = _currentMetadata;
    if (_castOf != item.id) {
      _castOf = item.id;
      _castAsked = false;
      _castTimer?.cancel();
      _castTimer = null;
      _pauseScreen
        ..forget()
        ..setCast(_namesOnly(item.roles), directors: item.directors ?? const []);
    }
    if (_castAsked) return;
    if (now) {
      _castTimer?.cancel();
      unawaited(_loadCast(item));
    } else {
      _castTimer ??= Timer(_castDelay, () => unawaited(_loadCast(item)));
    }
  }

  Future<void> _loadCast(MediaItem item) async {
    if (!mounted || _castAsked) return;
    _castAsked = true;
    final client = _getOnlineMediaServerClient(context);
    if (client == null) return;
    try {
      // Lists leave out who is in a title.
      final full = (item.roles?.isNotEmpty ?? false) ? item : await client.fetchItem(item.id) ?? item;
      var cast = _namesOnly(full.roles);
      final series = item.kind == MediaKind.episode ? item.grandparentId : null;
      if (series != null && cast.length < _fewInEpisode) {
        cast = _namesOnly([...cast, ...?(await client.fetchItem(series))?.roles]);
      }
      if (!mounted || _currentMetadata.id != item.id) return;
      _pauseScreen.setCast(cast, directors: full.directors ?? const []);
      PauseExtras.precache(context, cast, client: client);
    } catch (error, stackTrace) {
      appLogger.w('Pause screen: cast not loaded', error: error, stackTrace: stackTrace);
      if (mounted && _castOf == item.id) _castAsked = false;
    }
  }

  /// Everybody once: a server lists somebody who plays two parts twice.
  List<MediaRole> _namesOnly(List<MediaRole>? roles) {
    final seen = <String>{};
    return [
      for (final role in roles ?? const <MediaRole>[])
        if (role.tag.isNotEmpty && seen.add(role.id ?? role.tag)) role,
    ];
  }

  /// How long each of the episodes after this one is, as far as they are known.
  List<Duration> _followingEpisodes() {
    if (_currentMetadata.kind != MediaKind.episode) return const [];
    final queue = context.read<PlaybackStateProvider>();
    var items = const <MediaItem>[];
    if (queue.isQueueActive) {
      final loaded = queue.loadedItems;
      final current = queue.currentQueueItem;
      final at = current?.globalKey == _currentMetadata.globalKey
          ? loaded.indexOf(current!)
          : loaded.indexWhere((item) => item.globalKey == _currentMetadata.globalKey);
      if (at >= 0) items = loaded.sublist(at + 1);
    }
    if (items.isEmpty) items = [?_episode.next];
    return [
      for (final item in items.take(_mostEpisodes).takeWhile((item) => item.kind == MediaKind.episode))
        if (item.durationMs case final length? when length > 0) Duration(milliseconds: length),
    ];
  }

  /// Plays on from a scene of the film.
  Future<void> _backToScene(Duration time) async {
    if (!_canControlPlayback()) return;
    await _seekPlayback(time);
    if (mounted && !_playbackIntentShouldPlay) await _handleControlsTransport(TransportCommand.play);
  }

  Widget _withPauseScreen(BuildContext context, {required Widget child}) {
    // Prompts and errors arrive as rebuilds.
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncPauseScreen());
    final filter = _videoFilterManager;
    return PauseScreenHost(
      controller: _pauseScreen,
      chrome: _chromeController,
      player: player!,
      item: _currentMetadata,
      client: _getOnlineMediaServerClient(context),
      scenes: () => _filmScenes.scenes,
      following: _followingEpisodes(),
      // The light around the picture is part of it as well.
      fills:
          (filter?.boxFitMode ?? 0) != 0 ||
          (filter?.zoomScale ?? 1.0) != 1.0 ||
          (_ambientLightingService?.isEnabled ?? false),
      touch: PlatformDetector.isMobile(context) && !PlatformDetector.isTV(),
      onJump: _canControlPlayback() ? (time) => unawaited(_backToScene(time)) : null,
      child: child,
    );
  }
}
