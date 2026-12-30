part of '../../video_player_screen.dart';

/// Who is in the film, for the pause screen: when it may open, and the cast.
extension _VideoPlayerPauseScreen on VideoPlayerScreenState {
  /// Not while a film is starting: its first seconds need the connection.
  static const Duration _castDelay = Duration(seconds: 4);

  /// An episode's own cast is often only its guests.
  static const int _fewInEpisode = 5;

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
  }

  /// Tells the pause screen how things stand. Reads only, so that it never
  /// stands between a press and the pause.
  void _syncPauseScreen() {
    final currentPlayer = player;
    if (!mounted || currentPlayer == null) return;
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
    _pauseScreen.sync(paused: paused, allowed: allowed);
    if (allowed) _loadCastSoon(now: paused);
  }

  void _loadCastSoon({required bool now}) {
    final item = _currentMetadata;
    if (_castOf != item.id) {
      _castOf = item.id;
      _castAsked = false;
      _castTimer?.cancel();
      _castTimer = null;
      _pauseScreen.setCast(_namesOnly(item.roles), directors: item.directors ?? const []);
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
      fills: (filter?.boxFitMode ?? 0) != 0 || (filter?.zoomScale ?? 1.0) != 1.0,
      // Its light around the picture is drawn into the video itself.
      movesPicture: PictureShift.supported && !(_ambientLightingService?.isEnabled ?? false),
      touch: PlatformDetector.isMobile(context) && !PlatformDetector.isTV(),
      child: child,
    );
  }
}
