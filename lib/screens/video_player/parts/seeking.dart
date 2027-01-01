part of '../../video_player_screen.dart';

extension _VideoPlayerSeekingMethods on VideoPlayerScreenState {
  Future<void> _seekPlayback(Duration position) async {
    final currentPlayer = player;
    if (!mounted || _shuttingDown || currentPlayer == null) return;
    final target = clampSeekPosition(currentPlayer, position);
    // The user's seek: while a Watch Together room drives the player, the
    // room seeks everyone and then the player through its adapter.
    if (_followedRoom()?.seek(target) == true) return;
    await _performSeekPlayback(target);
  }

  Future<void> _performSeekPlayback(Duration position, {bool Function()? isCurrent}) async {
    final currentPlayer = player;
    if (!mounted || _shuttingDown || currentPlayer == null) return;
    final generation = _transitionGate.generation;

    final target = clampSeekPosition(currentPlayer, position);
    // Parked on a dead stream (#1520): a native seek would land inside the
    // drained cache — rebuild the stream at the target instead.
    if (_eofRecovery.parked && !widget.isLive && _transitionGate.transition == PlaybackTransition.idle) {
      await _eofRecovery.retry(reason: 'seek', resumePosition: target);
      return;
    }
    // A stacked item's other file: a native seek cannot leave the open one.
    final partTimeline = _currentMediaInfo?.partTimeline;
    if (!widget.isLive && partTimeline != null && !partTimeline.covers(target)) {
      if (!(isCurrent?.call() ?? true)) return;
      await _openStackedPartAt(target, reason: 'stacked part seek');
      return;
    }
    // Finish an already-dispatched seek before issuing a newer target; an old
    // native completion must not land after the user's superseding seek.
    while (_nativeSeekDrain != null) {
      await _nativeSeekDrain!.future;
    }
    if (!_isCurrentPlaybackGeneration(generation, currentPlayer) || !(isCurrent?.call() ?? true)) return;
    _nativeSeekDrain = Completer<void>();
    try {
      await currentPlayer.seek(target);
    } finally {
      _nativeSeekDrain!.complete();
      _nativeSeekDrain = null;
    }
  }

  /// Open the file of a stacked item that holds [target] in place of the one
  /// playing: a seek past the open file's span, or the open file playing out
  /// with another one after it. The item, its session and its selections
  /// carry on; only the file changes.
  Future<MediaReloadOutcome> _openStackedPartAt(Duration target, {required String reason}) {
    return _reloadMediaInPlace(
      metadata: _currentMetadata,
      resumePosition: target,
      preserveCurrentTrackSelection: true,
      startPaused: !_playbackIntentShouldPlay,
      reason: reason,
    );
  }

  /// The open file of a stacked item played out and another one follows:
  /// open it rather than finishing the item. False when there is no next
  /// file, so the caller runs the normal completion flow.
  bool _advanceStackedPart() {
    final partTimeline = _currentMediaInfo?.partTimeline;
    if (widget.isLive || partTimeline == null || !partTimeline.hasNext) return false;
    if (_transitionGate.transition != PlaybackTransition.idle) return false;
    final next = partTimeline.parts[partTimeline.currentIndex + 1];
    appLogger.i(
      'Stacked part ${partTimeline.currentIndex + 1}/${partTimeline.parts.length} ended; '
      'opening part ${partTimeline.currentIndex + 2} at ${next.start.inMilliseconds}ms',
    );
    unawaited(_openStackedPartAt(next.start, reason: 'stacked part advance'));
    return true;
  }

  /// Puts a [FilmRelay] between the player and [url]. Null where there is none:
  /// the player then goes to the server itself.
  Future<FilmRelay?> _startRelay({
    required Player player,
    required String url,
    required bool isTranscoding,
    required bool isLocalMedia,
    Map<String, String>? headers,
  }) async {
    if (isLocalMedia || isTranscoding || widget.isLive) return null;
    if (!PlatformDetector.isDesktopOS() || player.playerType != 'mpv') return null;
    // A proxy would be asked for an address on this computer.
    final proxied = _appliedCustomMpvConfig.containsKey('http-proxy') || Platform.environment.containsKey('http_proxy');
    if (proxied) return null;
    return FilmRelay.start(url, headers: headers);
  }

  void _useRelay(FilmRelay? relay) {
    if (!mounted) {
      relay?.close();
      return;
    }
    if (identical(relay, _relay)) return;
    _relay?.close();
    _relay = relay;
  }

  /// Learns where the keyframes of the file at [url] are, once it plays: the
  /// few small reads must not hold up its start. Through a relay they are the
  /// ones the player makes as well, so there is nothing to wait for.
  void _loadKeyframes({
    required String url,
    required bool relayed,
    required Map<String, String>? headers,
    required Duration offset,
    required MediaVersion? version,
  }) {
    final request = _keyframesRequest = Object();
    bool stillWanted() => mounted && identical(request, _keyframesRequest);
    unawaited(
      (relayed ? Future<void>.value() : _untilFirstFrameUi()).then((_) async {
        if (!stillWanted()) return;
        final index = await loadKeyframes(url, headers: headers, beforeLarge: _untilFirstFrameUi);
        if (index == null || !stillWanted()) return;
        // More than 1440p.
        final heavy = (version?.width ?? 0) > 2560 || (version?.height ?? 0) > 1440;
        _keyframes = (index: index, offset: offset, heavy: heavy);
      }),
    );
  }

  void _forgetKeyframes() {
    _keyframesRequest = null;
    _keyframes = null;
    _warmTimer?.cancel();
    _warmedOffset = null;
  }

  /// The mouse rests on [time] of the timeline: a click there may follow, so
  /// what it needs is fetched already.
  void _warmSeek(Duration time) {
    final relay = _relay;
    final keyframes = _keyframes;
    final currentPlayer = player;
    if (relay == null || keyframes == null || currentPlayer == null) return;
    final target = _aimSeek(clampSeekPosition(currentPlayer, time), picture: _chromeController.flight.isFlying);
    final stretch = keyframes.index.stretchFor(target - keyframes.offset);
    if (stretch == null || stretch.offset == _warmedOffset) return;
    _warmTimer?.cancel();
    _warmTimer = Timer(const Duration(milliseconds: 80), () {
      final state = currentPlayer.state;
      _warmedOffset = stretch.offset;
      if (state.bufferRanges.any((range) => range.start <= target && range.end > target)) return;
      // With this much at hand the film can do without the line for a moment.
      final comfortable = state.buffer - state.position >= const Duration(seconds: 10);
      relay.warm(stretch.offset, stretch.length, first: comfortable || !state.playing);
    });
  }

  /// See [AimSeek].
  Duration _aimSeek(Duration target, {Duration? from, bool precise = false, bool picture = false}) {
    final keyframes = _keyframes;
    final currentPlayer = player;
    if (keyframes == null || currentPlayer == null) return target;
    // In another file of a stacked item, these keyframes say nothing.
    if (_currentMediaInfo?.partTimeline?.covers(target) == false) return target;
    final offset = keyframes.offset;
    if (picture) {
      final shown = keyframes.index.before(target - offset, reach: const Duration(seconds: 10));
      return clampSeekPosition(currentPlayer, shown + offset);
    }
    // What the player reports and what the file says differ by a few pictures.
    const slack = Duration(milliseconds: 200);
    final aimed = keyframes.index.aim(
      target - offset,
      from: from == null ? null : from - offset,
      heavy: keyframes.heavy,
      reach: precise ? const Duration(milliseconds: 1500) : KeyframeIndex.defaultReach,
      isLoaded: (start, end) => currentPlayer.state.bufferRanges.any(
        (range) => range.start - slack <= start + offset && range.end >= end + offset,
      ),
    );
    return clampSeekPosition(currentPlayer, aimed + offset);
  }

  /// One skip step, as the viewer configured it.
  ///
  /// Every OS skip command carries the interval the platform advertised —
  /// Android's MediaSession hardcodes 15 s — and it is deliberately ignored:
  /// a lock-screen skip, a companion-remote skip and an in-app skip all move
  /// the playhead by the same amount.
  Duration get _configuredSkipStep => Duration(seconds: SettingsService.instance.read(SettingsService.seekTimeSmall));

  /// Skip one configured step in [forward]'s direction.
  void _skipByConfiguredStep({required bool forward}) {
    final step = _configuredSkipStep;
    _seekRelative(forward ? step : -step);
  }

  /// Relative seek shared by the companion remote, the OS media-control skip
  /// commands and the screen's own transport keys, including the live-TV
  /// capture-buffer branch.
  ///
  /// Off live TV the step is accumulated rather than dispatched: all three
  /// sources arrive in bursts faster than a native seek completes, and
  /// [_performSeekPlayback] serialises on the in-flight one — so a seek per
  /// event would have every queued event rebase off the same stale position.
  void _seekRelative(Duration delta) {
    final currentPlayer = player;
    if (currentPlayer == null) return;
    // Live TV keeps its own epoch accumulator: an absolute target is
    // meaningless against a moving live edge (#1253). Without a capture
    // buffer there is no window to step through at all, so the skip is
    // dropped rather than handed to the VOD accumulator.
    if (widget.isLive) {
      if (_live.captureBuffer != null) _liveSeek.seekBy(delta.inSeconds);
      return;
    }
    _relativeSkip.seekBy(delta);
  }
}
