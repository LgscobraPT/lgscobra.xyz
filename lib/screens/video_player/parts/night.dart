part of '../../video_player_screen.dart';

/// Nobody has touched anything for hours, and the episodes go on: asks whether
/// anybody is there, and without an answer stops and finds the way back.
extension _VideoPlayerNightMethods on VideoPlayerScreenState {
  /// How long the question waits for an answer, in seconds.
  static const int _patience = 30;

  /// The clocks of the computer and the app are never quite the same.
  static const Duration _inexact = Duration(seconds: 2);

  void _followTheNight(Player activePlayer, Duration position) {
    if (widget.isLive ||
        _isNightOpen ||
        !activePlayer.state.playing ||
        !_firstFrame.uiReady.value ||
        _transitionGate.transition != PlaybackTransition.idle) {
      return;
    }
    _night.follow(_currentMetadata, position, source: _currentMediaInfo);
  }

  void _onSignOfLife() {
    _night.sign();
    _answerIfAsked();
  }

  /// Somebody at work in another window is awake too, with a series on their
  /// second screen.
  void _checkComputer() {
    final idle = computerIdle();
    if (idle == null || idle + _inexact >= _night.sinceLastSign) return;
    _night.sign(DateTime.now().subtract(idle));
    _answerIfAsked();
  }

  bool _noticesSleep(SettingsService settings) =>
      settings.read(SettingsService.noticeSleep) &&
      !widget.isLive &&
      !PipService().isPipActive.value &&
      !PlatformDetector.isAutomotive() &&
      _watchTogetherRoom() == null;

  /// At the end of an episode.
  bool _looksAsleep(SettingsService settings) {
    if (!_noticesSleep(settings)) return false;
    _checkComputer();
    return _night.looksAsleep;
  }

  /// After a sleep timer that nobody answered.
  bool _sleptThroughTimer(SettingsService settings) {
    if (!_noticesSleep(settings)) return false;
    _checkComputer();
    return _night.sleptThroughTimer;
  }

  /// The card of the next episode, but it asks first.
  void _askIfAwake({required bool isKeyboardMode}) {
    // A phone that goes dark now would answer in their place.
    unawaited(_wakelockController.setEnabled(true));
    _setPlayerState(() {
      _episode.showPlayNextDialog = true;
      _episode.asksIfAwake = true;
      _episode.autoPlayCountdown.value = _patience;
    });
    if (isKeyboardMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _playNextConfirmFocusNode.requestFocus();
      });
    }
    _startAutoPlayTimer();
  }

  /// There is no next episode to ask with.
  void _askIfAwakeAtTheEnd() {
    unawaited(_wakelockController.setEnabled(true));
    _endAsksIfAwake = true;
    _showStillWatchingDialog();
  }

  /// Anything at all is an answer, and then everything goes on as ever.
  void _answerIfAsked() {
    if (_episode.asksIfAwake) {
      unawaited(_wakelockController.setEnabled(false));
      _setPlayerState(() {
        _episode.asksIfAwake = false;
        // The same press may be on its way to a button of the card.
        _episode.autoPlayCountdown.value = math.max(
          5,
          SettingsService.instance.read(SettingsService.playNextCountdown),
        );
      });
    } else if (_endAsksIfAwake) {
      unawaited(_wakelockController.setEnabled(false));
      _stillWatchingTimer?.cancel();
      _unfocusStillWatchingPrompt();
      _endAsksIfAwake = false;
      _setPlayerState(() => _showStillWatchingPrompt = false);
      unawaited(_leaveAtEnd());
    }
  }

  /// When the next episode would be over, if that is late, or past the hour
  /// they want to stop at.
  ({DateTime finish, Duration? past})? _lateFinishOfNext() {
    final length = _episode.next?.durationMs;
    if (length == null || _watchTogetherRoom() != null) return null;
    final now = DateTime.now();
    final rate = player?.state.rate ?? 1;
    final duration = Duration(milliseconds: length ~/ (rate > 0 ? rate : 1));
    final stop = PauseEvening.hourNear(now, SettingsService.instance.read(SettingsService.pauseStopAt));
    final past = stop == null ? Duration.zero : now.add(duration).difference(stop);
    final isPast = past.inMinutes > 0;
    final finish = lateFinish(now, duration) ?? (isPast ? now.add(duration) : null);
    return finish == null ? null : (finish: finish, past: isPast ? Duration(minutes: past.inMinutes) : null);
  }

  Future<void> _fallAsleep() async {
    final night = _night.night;
    final currentPlayer = player;
    if (night == null || currentPlayer == null || _isNightOpen || _shuttingDown) return;
    // Nothing at the end of an episode.
    final stoppedAt = _episode.completionLatch.triggered ? null : currentPlayer.state.position;
    final guess = night.marks[night.guess];
    appLogger.i('Nobody is there: ${night.titles.length} titles since ${night.lastSign}');

    _episode.autoPlayTimer?.cancel();
    _stillWatchingTimer?.cancel();
    _unfocusPlayNextPrompt();
    _unfocusStillWatchingPrompt();
    _endAsksIfAwake = false;
    _setPlayerState(() {
      _isNightOpen = true;
      _episode.showPlayNextDialog = false;
      _episode.asksIfAwake = false;
      _showStillWatchingPrompt = false;
    });
    unawaited(_wakelockController.setEnabled(false));

    final client = _playbackContext?.reportingClient ?? _getOnlineMediaServerClient(context);
    _progressTracker?.stopTracking();
    final repair = NightRepair(
      night,
      client: client,
      offline: context.read<OfflineWatchSyncService?>(),
      after: _sendStoppedProgressOnce(positionOverride: stoppedAt),
    );
    // Right away: by the morning the app may be gone, and it may be their phone
    // that they go on with.
    unawaited(repair.goBackTo(guess));
    final asleepIn = night.titles[guess.title].item;
    _tellOtherDevices(asleepIn, 'paused', guess.position, Duration(milliseconds: asleepIn.durationMs ?? 0));

    final pictures = NightPictures(
      night,
      sourceOf: (title) async => switch (title.source) {
        final source? => client?.createScrubPreviewSource(item: title.item, mediaSource: source),
        null => null,
      },
    );
    unawaited(pictures.load());

    final answer = await Navigator.of(context).push(NightPage.route(night: night, pictures: pictures, client: client));
    if (!mounted || _shuttingDown) return;
    _setPlayerState(() => _isNightOpen = false);
    _night.sign();
    if (answer == null) {
      await _handleBackButton();
      // A television that was off meanwhile has told about the last one again.
      await repair.goBackTo(guess);
      return;
    }
    if (answer.mark case final mark?) {
      _playbackIntentShouldPlay = true;
      final outcome = await _navigateToEpisode(night.titles[mark.title].item, from: mark.position);
      if (outcome == MediaReloadOutcome.failed && mounted) await _handleBackButton();
      await repair.goBackTo(mark);
      return;
    }
    unawaited(repair.undo(last: stoppedAt));
    if (stoppedAt == null) {
      await (_episode.next == null ? _handleBackButton() : _playNext());
      return;
    }
    _progressTracker
      ?..resumeAfterStoppedReport()
      ..startTracking();
    _dispatchPlaybackIntent(_playWithPlaybackIntent(currentPlayer), source: 'Awake');
  }
}
