import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter/services.dart';

import '../window_frame.dart';
import '../../focus/dpad_navigator.dart';
import '../../media/media_item.dart';
import '../../media/stepped_seek.dart';
import '../../mpv/mpv.dart';
import '../../media/media_source_info.dart';
import '../../services/fullscreen_state_manager.dart';
import '../../services/live_seek_accumulator.dart';
import '../../services/scrub_preview_source.dart';
import '../../services/video_volume_controller.dart';
import '../../utils/desktop_window_padding.dart';
import '../../utils/platform_detector.dart';
import '../../i18n/strings.g.dart';
import '../../models/livetv_capture_buffer.dart';
import 'models/track_controls_state.dart';
import 'pause_screen/pause_screen_scope.dart';
import 'player_chrome_controller.dart';
import 'widgets/content_strip.dart';
import 'widgets/content_strip_panel.dart';
import 'widgets/live_timeline_bar.dart';
import 'widgets/first_frame_guard.dart';
import 'widgets/play_pause_stream_builder.dart';
import 'widgets/scrub_preview.dart';
import 'widgets/player_play_button.dart';
import 'widgets/player_title_block.dart';
import 'widgets/video_controls_header.dart';
import 'widgets/video_timeline_bar.dart';
import 'widgets/volume_control.dart';
import 'widgets/track_chapter_controls.dart';
import 'video_control_button.dart';

/// Desktop-specific video controls layout with top bar and bottom controls
class DesktopVideoControls extends StatefulWidget {
  final Player player;
  final VideoVolumeController volumeController;
  final MediaItem metadata;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;
  final VoidCallback onPlayPause;

  /// The play state a press just asked for, until the player confirms it.
  final ValueListenable<bool?>? requestedPlaying;
  final List<MediaChapter> chapters;
  final bool chaptersLoaded;
  final bool showChapterMarkersOnTimeline;
  final int seekTimeSmall;
  final VoidCallback? onSeekBackward;
  final VoidCallback? onSeekForward;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<Duration> onSeekEnd;
  final VoidCallback? onScrubStart;
  final VoidCallback? onScrubEnd;

  /// The time under the mouse, while it moves over the timeline.
  final ValueChanged<Duration>? onTimelineHover;
  final IconData Function(int) getReplayIcon;
  final IconData Function(int) getForwardIcon;

  /// Called when focus activity occurs (to reset hide timer)
  final VoidCallback? onFocusActivity;

  /// Called to request focus on play/pause button (e.g., when controls shown via keyboard)
  final VoidCallback? onRequestPlayPauseFocus;

  /// Called when user navigates up from timeline (to hide controls)
  final VoidCallback? onHideControls;

  final TrackControlsState trackControlsState;
  final VoidCallback? onBack;

  /// Notifier for whether first video frame has rendered (shows loading state when false).
  final ValueNotifier<bool>? hasFirstFrame;

  /// Optional callback that returns thumbnail image bytes for a given timestamp.
  final ScrubFrame? Function(Duration time)? thumbnailDataBuilder;

  final String? liveChannelName;

  // Live TV time-shift
  final CaptureBuffer? captureBuffer;
  final bool isAtLiveEdge;
  final int Function(Duration position)? liveEpochForPosition;
  final ValueChanged<int>? onLiveSeek;

  /// Relative live-TV skip entry point (delta seconds); the parent accumulates
  /// and debounces, and reports back the seconds it actually applied.
  final LiveSeekBy? onLiveSeekBy;
  final VoidCallback? onJumpToLive;

  /// Whether to use dpad navigation for content strip (TV or keyboard nav mode)
  final bool useDpadNavigation;

  final String? serverId;

  final bool showQueueTab;

  /// Called when a queue item is selected in the content strip
  final Function(MediaItem)? onQueueItemSelected;

  /// Called to cancel auto-hide timer (e.g., when content strip is shown)
  final VoidCallback? onCancelAutoHide;

  final VoidCallback? onStartAutoHide;

  /// Called when content strip visibility changes
  final ValueChanged<bool>? onContentStripVisibilityChanged;
  final PlayerChromeController? chromeController;

  /// Called when a seek should be executed by the owning screen.
  final Future<void> Function(Duration position)? onSeekRequested;

  /// Moves a step on the timeline to a spot close by that is quicker to reach.
  final Duration Function(Duration target, Duration from)? aimStep;

  /// Called when a seek operation completes successfully.
  final Function(Duration position)? onSeekCompleted;

  const DesktopVideoControls({
    super.key,
    required this.player,
    required this.volumeController,
    required this.metadata,
    this.onNext,
    this.onPrevious,
    required this.onPlayPause,
    this.requestedPlaying,
    required this.chapters,
    required this.chaptersLoaded,
    this.showChapterMarkersOnTimeline = true,
    required this.seekTimeSmall,
    this.onSeekBackward,
    this.onSeekForward,
    required this.onSeek,
    required this.onSeekEnd,
    this.onScrubStart,
    this.onScrubEnd,
    this.onTimelineHover,
    required this.getReplayIcon,
    required this.getForwardIcon,
    this.onFocusActivity,
    this.onRequestPlayPauseFocus,
    this.onHideControls,
    this.trackControlsState = const TrackControlsState(),
    this.onBack,
    this.hasFirstFrame,
    this.thumbnailDataBuilder,
    this.liveChannelName,
    this.captureBuffer,
    this.isAtLiveEdge = true,
    this.liveEpochForPosition,
    this.onLiveSeek,
    this.onLiveSeekBy,
    this.onJumpToLive,
    required this.useDpadNavigation,
    this.serverId,
    this.showQueueTab = false,
    this.onQueueItemSelected,
    this.onCancelAutoHide,
    this.onStartAutoHide,
    this.onContentStripVisibilityChanged,
    this.chromeController,
    this.onSeekRequested,
    this.aimStep,
    this.onSeekCompleted,
  });

  @override
  State<DesktopVideoControls> createState() => DesktopVideoControlsState();
}

class DesktopVideoControlsState extends State<DesktopVideoControls> {
  TrackControlsState get _trackControlsState => widget.trackControlsState;
  bool get _canControl => _trackControlsState.canControl;
  bool get _isLive => _trackControlsState.isLive;

  late final FocusNode _prevItemFocusNode;
  late final FocusNode _skipBackFocusNode;
  late final FocusNode _playPauseFocusNode;
  late final FocusNode _skipForwardFocusNode;
  late final FocusNode _nextItemFocusNode;
  late final FocusNode _goToLiveFocusNode;
  late final FocusNode _timelineFocusNode;

  late final FocusNode _volumeFocusNode;

  late final List<FocusNode> _trackControlFocusNodes;

  late final List<FocusNode> _buttonFocusNodes;

  LogicalKeyboardKey? _seekDirection; // Current direction being held
  int _seekRepeatCount = 0; // Consecutive key repeats for acceleration

  bool _showKeyRepeatThumbnail = false;
  Timer? _keyRepeatThumbnailTimer;
  late final DebouncedSeekAccumulator _timelineSeek;
  static const _keyRepeatThumbnailTimeout = Duration(milliseconds: 400);

  bool _contentStripVisible = false;
  final GlobalKey<ContentStripState> _contentStripKey = GlobalKey<ContentStripState>();

  FocusNode? _lastFocusedButtonNode;

  /// While the timeline shows the time under the mouse.
  final ValueNotifier<bool> _timeShown = ValueNotifier(false);

  /// While that, or the picture above it, is in front of the title.
  final ValueNotifier<bool> _titleCovered = ValueNotifier(false);
  final GlobalKey _titleKey = GlobalKey();
  final GlobalKey _timelineKey = GlobalKey();
  bool _onTimeline = false;
  bool _scrubbing = false;

  void _tellTimeShown({bool? onTimeline, bool? scrubbing}) {
    _onTimeline = onTimeline ?? _onTimeline;
    _scrubbing = scrubbing ?? _scrubbing;
    _timeShown.value = _onTimeline || _scrubbing;
    if (!_timeShown.value) _titleCovered.value = false;
  }

  void _lookAt(Duration time) {
    final title = _titleKey.currentContext?.findRenderObject();
    final timeline = _timelineKey.currentContext?.findRenderObject();
    final duration = widget.player.state.duration;
    if (title is! RenderBox || timeline is! RenderBox || duration <= Duration.zero) return;
    final width = timeline.size.width;
    final x = width * (time.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    final reach = ScrubPreview.reach(width, picture: widget.thumbnailDataBuilder?.call(time) != null);
    final left = timeline.localToGlobal(Offset((x - reach).clamp(0, width - reach * 2), 0)).dx;
    _titleCovered.value = left < title.localToGlobal(Offset(title.size.width, 0)).dx + 12;
  }

  bool get _hasStripContent {
    return widget.chapters.isNotEmpty || (widget.showQueueTab && widget.onQueueItemSelected != null);
  }

  @override
  void initState() {
    super.initState();
    _prevItemFocusNode = FocusNode(debugLabel: 'PrevItem');
    _skipBackFocusNode = FocusNode(debugLabel: 'SkipBack');
    _playPauseFocusNode = FocusNode(debugLabel: 'PlayPause');
    _skipForwardFocusNode = FocusNode(debugLabel: 'SkipForward');
    _nextItemFocusNode = FocusNode(debugLabel: 'NextItem');
    _goToLiveFocusNode = FocusNode(debugLabel: 'GoToLive');
    _timelineFocusNode = FocusNode(debugLabel: 'Timeline');
    _volumeFocusNode = FocusNode(debugLabel: 'Volume');

    // Create focus nodes for track controls (up to 8 buttons)
    _trackControlFocusNodes = List.generate(8, (i) => FocusNode(debugLabel: 'TrackControl$i'));

    _buttonFocusNodes = [
      _prevItemFocusNode,
      _skipBackFocusNode,
      _playPauseFocusNode,
      _skipForwardFocusNode,
      _nextItemFocusNode,
      _goToLiveFocusNode,
    ];
    widget.chromeController?.addListener(_onChromeControllerChanged);
    _timelineSeek = DebouncedSeekAccumulator(
      currentPosition: () => widget.player.state.position,
      duration: () => widget.player.state.duration,
      seek: widget.onSeekEnd,
      aim: widget.aimStep,
      playheadJumps: widget.player.streams.playheadJump,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
  }

  /// Drop a coalesced timeline burst that will never be committed, because what
  /// it was seeking through is being replaced.
  void abandonPendingSeek() => _timelineSeek.cancel();

  @override
  void didUpdateWidget(DesktopVideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      _timelineSeek.attachPlayheadJumps(widget.player.streams.playheadJump);
    }
    if (oldWidget.chromeController != widget.chromeController) {
      oldWidget.chromeController?.removeListener(_onChromeControllerChanged);
      widget.chromeController?.addListener(_onChromeControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.chromeController?.removeListener(_onChromeControllerChanged);
    _keyRepeatThumbnailTimer?.cancel();
    _timelineSeek.dispose();
    _timeShown.dispose();
    _titleCovered.dispose();
    _prevItemFocusNode.dispose();
    _skipBackFocusNode.dispose();
    _playPauseFocusNode.dispose();
    _skipForwardFocusNode.dispose();
    _nextItemFocusNode.dispose();
    _goToLiveFocusNode.dispose();
    _timelineFocusNode.dispose();
    _volumeFocusNode.dispose();
    for (final node in _trackControlFocusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _onChromeControllerChanged() {
    if (widget.chromeController?.contentStripVisible == false) {
      hideContentStrip();
    }
  }

  /// Move focus to the play/pause button.
  ///
  /// Raw mechanism: it does not decide whether focus *should* enter the chrome.
  /// A key that raises the chrome makes that decision with
  /// `eventRequestsFocusNavigation` before queueing a play/pause focus request
  /// on the chrome; internal hand-offs (the skip-marker button's
  /// ArrowDown, an item swap) are already inside a focus session.
  void requestPlayPauseFocus() {
    _playPauseFocusNode.requestFocus();
  }

  /// Hide content strip (called by parent when controls hide)
  void hideContentStrip() {
    if (_contentStripVisible) {
      setState(() {
        _contentStripVisible = false;
      });
      widget.onContentStripVisibilityChanged?.call(false);
    }
  }

  /// Dismiss content strip and restore focus (called by parent on BACK key)
  void dismissContentStrip() {
    if (!_contentStripVisible) return;
    _onContentStripNavigateUp();
  }

  /// Focus the control nearest the end of the centre group.
  void _focusLastButton() {
    final last = _buttonFocusNodes.lastWhere((node) => node.context != null, orElse: () => _playPauseFocusNode);
    last.requestFocus();
    widget.onFocusActivity?.call();
  }

  void _onFocusChange(bool hasFocus) {
    if (hasFocus) {
      widget.onFocusActivity?.call();
    } else {
      // Reset progressive seek state when timeline loses focus
      _timelineSeek.flush();
      _resetSeekState();
    }
  }

  /// Track the last focused button node for returning from content strip
  void _onButtonRowFocusChange(bool hasFocus) {
    if (hasFocus) {
      widget.onFocusActivity?.call();
      // Find which button or track control has focus
      for (final node in _buttonFocusNodes) {
        if (node.hasFocus) {
          _lastFocusedButtonNode = node;
          return;
        }
      }
      for (final node in _trackControlFocusNodes) {
        if (node.hasFocus) {
          _lastFocusedButtonNode = node;
          return;
        }
      }
      if (_volumeFocusNode.hasFocus) {
        _lastFocusedButtonNode = _volumeFocusNode;
      }
    }
  }

  void _showContentStrip() {
    if (!widget.useDpadNavigation || !_hasStripContent) return;
    if (_contentStripVisible) {
      // Already visible - focus into it
      _contentStripKey.currentState?.requestInitialFocus();
      return;
    }

    setState(() {
      _contentStripVisible = true;
    });
    // It takes the timeline's place, and the mouse is no longer on that.
    _tellTimeShown(onTimeline: false);
    widget.onContentStripVisibilityChanged?.call(true);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _contentStripKey.currentState?.requestInitialFocus();
    });
  }

  void _onContentStripNavigateUp() {
    // Hide content strip and show normal controls again
    setState(() {
      _contentStripVisible = false;
    });
    widget.onContentStripVisibilityChanged?.call(false);

    // Return focus to the last focused button (or play/pause as fallback)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _lastFocusedButtonNode;
      if (target != null && target.context != null) {
        target.requestFocus();
      } else {
        _playPauseFocusNode.requestFocus();
      }
      widget.onFocusActivity?.call();
    });
  }

  /// Handle directional navigation for bottom control row.
  ///
  /// Returns [KeyEventResult.handled] if the key was processed,
  /// [KeyEventResult.ignored] otherwise.
  /// UP always navigates to timeline.
  KeyEventResult _handleDirectionalNavigation(KeyEvent event, {FocusNode? leftTarget, FocusNode? rightTarget}) {
    if (!event.isActionable) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.arrowLeft) {
      leftTarget?.requestFocus();
      widget.onFocusActivity?.call();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowRight) {
      rightTarget?.requestFocus();
      widget.onFocusActivity?.call();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp) {
      _timelineFocusNode.requestFocus();
      widget.onFocusActivity?.call();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown) {
      if (widget.useDpadNavigation && _hasStripContent) {
        _showContentStrip();
        return KeyEventResult.handled;
      }
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  /// Handle key events for horizontal button navigation
  KeyEventResult _handleButtonKeyEvent(FocusNode _, KeyEvent event, int index) {
    // Find nearest mounted left neighbor
    FocusNode? leftTarget;
    for (int i = index - 1; i >= 0; i--) {
      if (_buttonFocusNodes[i].context != null) {
        leftTarget = _buttonFocusNodes[i];
        break;
      }
    }

    // The volume stands before the first button; TV has no volume control.
    if (!PlatformDetector.isTV()) leftTarget ??= _volumeFocusNode;

    // Find nearest mounted right neighbor, falling through to track controls
    FocusNode? rightTarget;
    for (int i = index + 1; i < _buttonFocusNodes.length; i++) {
      if (_buttonFocusNodes[i].context != null) {
        rightTarget = _buttonFocusNodes[i];
        break;
      }
    }
    rightTarget ??= _trackControlFocusNodes.first;

    return _handleDirectionalNavigation(event, leftTarget: leftTarget, rightTarget: rightTarget);
  }

  /// Handle key events for volume control navigation
  KeyEventResult _handleVolumeKeyEvent(FocusNode _, KeyEvent event) {
    return _handleDirectionalNavigation(
      event,
      rightTarget: _buttonFocusNodes.firstWhere((node) => node.context != null, orElse: () => _playPauseFocusNode),
    );
  }

  void _resetSeekState() {
    _seekDirection = null;
    _seekRepeatCount = 0;
    _keyRepeatThumbnailTimer?.cancel();
    _keyRepeatThumbnailTimer = null;
    if (_showKeyRepeatThumbnail) {
      setState(() => _showKeyRepeatThumbnail = false);
      _tellTimeShown();
    }
  }

  /// Show the timeline preview thumbnail during sustained key-repeat seeking.
  /// Arms a short timer that hides the thumbnail once repeats stop.
  void _triggerKeyRepeatThumbnail() {
    if (!_showKeyRepeatThumbnail) {
      setState(() => _showKeyRepeatThumbnail = true);
    }
    if (_timelineSeek.pendingPosition case final time?) _lookAt(time);
    _keyRepeatThumbnailTimer?.cancel();
    _keyRepeatThumbnailTimer = Timer(_keyRepeatThumbnailTimeout, () {
      if (!mounted) return;
      setState(() => _showKeyRepeatThumbnail = false);
      _tellTimeShown();
    });
  }

  /// Handle key events for timeline navigation
  KeyEventResult _handleTimelineKeyEvent(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;

    // Handle key release: commit the accumulated scrub target with a single
    // seek (a no-op when nothing is pending) and reset progressive seek state.
    if (event is KeyUpEvent) {
      if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
        _timelineSeek.flush();
        _resetSeekState();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (!event.isActionable) {
      return KeyEventResult.ignored;
    }

    final duration = widget.player.state.duration;

    // UP arrow - hide controls and reset seek state
    if (key == LogicalKeyboardKey.arrowUp) {
      _timelineSeek.flush();
      _resetSeekState();
      widget.onHideControls?.call();
      return KeyEventResult.handled;
    }

    // DOWN arrow - move focus to play/pause button and reset seek state
    if (key == LogicalKeyboardKey.arrowDown) {
      _timelineSeek.flush();
      _resetSeekState();
      _playPauseFocusNode.requestFocus();
      widget.onFocusActivity?.call();
      return KeyEventResult.handled;
    }

    // LEFT/RIGHT for smooth scrubbing with progressive acceleration
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      // Ignore seeking if user cannot control
      if (!_canControl) return KeyEventResult.handled;

      // Track direction change - reset if direction changes
      if (_seekDirection != key) {
        _seekDirection = key;
        _seekRepeatCount = 0;
      }
      if (event is KeyRepeatEvent) {
        _seekRepeatCount++;
        _triggerKeyRepeatThumbnail();
      }

      final isForward = key == LogicalKeyboardKey.arrowRight;
      final effectiveMultiplier = event is KeyRepeatEvent ? steppedSeekMultiplier(_seekRepeatCount) : 1.0;

      // Live TV: relative epoch-based seeking via the parent accumulator, which
      // coalesces a rapid/held burst into one transcode re-open (#1253). The
      // acceleration multiplier still grows the per-press step; the accumulator
      // sums them.
      if (_isLive && widget.onLiveSeekBy != null) {
        final stepSeconds = (widget.seekTimeSmall * effectiveMultiplier).clamp(1, 300).round();
        widget.onLiveSeekBy!(isForward ? stepSeconds : -stepSeconds);
        widget.onFocusActivity?.call();
        return KeyEventResult.handled;
      }

      if (duration.inMilliseconds <= 0) return KeyEventResult.handled;

      final baseStepMs = widget.seekTimeSmall * 1000;
      final stepMs = (baseStepMs * effectiveMultiplier).clamp(500, 120_000).toInt();
      final step = Duration(milliseconds: stepMs);

      _timelineSeek.seekBy(isForward ? step : -step);

      // Move only the preview while the key is held; commit a single seek once
      // the burst pauses (debounce) or the key is released. Firing a real seek
      // per key-repeat floods a direct/progressive stream with overlapping range
      // requests and wedges low-power devices (e.g. Fire TV Stick) in BUFFERING.
      // The player's `buffering` flag lags the key-repeat rate, so it can't gate
      // this reliably — coalescing unconditionally matches the existing transcode
      // path and cannot flood regardless of hardware.
      widget.onFocusActivity?.call();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Top bar with back button and title (always visible)
        _buildTopBar(context),
        FirstFrameGuard(
          hasFirstFrame: widget.hasFirstFrame,
          placeholder: const Expanded(child: SizedBox.shrink()),
          builder: (context) => Expanded(
            child: Column(
              children: [
                const Spacer(),
                // When content strip is visible, hide the normal controls (like mobile)
                if (!_contentStripVisible)
                  LayoutBuilder(
                    builder: (context, constraints) => Stack(
                      clipBehavior: Clip.none,
                      children: [
                        _buildBottomControls(constraints.maxWidth),
                        // Down arrow hint when strip content is available
                        if (widget.useDpadNavigation && _hasStripContent)
                          const ContentStripHint(Symbols.keyboard_arrow_down_rounded),
                      ],
                    ),
                  ),
                // Content strip (TV/dpad only) — replaces normal controls
                if (_contentStripVisible && widget.useDpadNavigation)
                  _absorbMissedClicks(
                    ContentStripPanel(
                      padding: const EdgeInsets.only(left: 8, right: 8, bottom: 8, top: 32),
                      chevron: Symbols.keyboard_arrow_up_rounded,
                      child: ContentStrip(
                        key: _contentStripKey,
                        player: widget.player,
                        chapters: widget.chapters,
                        serverId: widget.serverId,
                        canControl: _canControl,
                        showQueueTab: widget.showQueueTab,
                        onQueueItemSelected: widget.onQueueItemSelected,
                        onSeekRequested: widget.onSeekRequested,
                        onSeekCompleted: widget.onSeekCompleted,
                        useFocusNavigation: true,
                        onNavigateUp: _onContentStripNavigateUp,
                        onFocusActivity: widget.onFocusActivity,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// A bar is chrome, not video. The controls overlay behind it treats every
  /// tap no control claims as a click on the video — play/pause, fullscreen on
  /// a double click, or hiding the chrome — so a click that misses a button or
  /// the seek bar by a few pixels would act on playback (#2578). This claims
  /// those taps without acting on them; the bar's own controls sit deeper in
  /// the hit-test path and still win the gesture arena.
  Widget _absorbMissedClicks(Widget bar) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    // ignore: no-empty-block - claims taps that miss every control in the bar
    onTap: () {},
    child: bar,
  );

  Widget _buildTopBar(BuildContext _) {
    // Use global fullscreen state for padding
    return ListenableBuilder(
      listenable: FullscreenStateManager(),
      builder: (context, _) {
        // On macOS the traffic lights need clearing in normal mode; they auto-hide in fullscreen.
        final leftPadding = Platform.isMacOS ? DesktopWindowPadding.macOSLeftCurrent : 0.0;

        return _buildTopBarContent(context, leftPadding);
      },
    );
  }

  Widget _buildTopBarContent(BuildContext _, double leftPadding) {
    final topBar = Padding(
      padding: .only(
        left: leftPadding,
        right: WindowFrame.enabled && !FullscreenStateManager().isFullscreen ? WindowFrame.controlsWidth + 8 : 16,
      ),
      child: Row(
        children: [
          Expanded(
            child: VideoControlsHeader(
              metadata: widget.metadata,
              showTitle: false,
              // A computer has a clock of its own, and the title says when
              // playback ends.
              showClock: PlatformDetector.isTV(),
              onBack: widget.onBack,
              onCancelAutoHide: widget.onCancelAutoHide,
              onStartAutoHide: widget.onStartAutoHide,
            ),
          ),
          if (_isLive && (widget.captureBuffer == null || widget.isAtLiveEdge)) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: const BoxDecoration(color: Colors.red, borderRadius: BorderRadius.all(Radius.circular(4))),
              child: Text(
                t.liveTv.live,
                style: const TextStyle(color: Colors.white, fontWeight: .bold, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );

    return DesktopAppBarHelper.wrapWithGestureDetector(_absorbMissedClicks(topBar), opaque: true);
  }

  /// Below this width the volume slider goes, and the controls no longer keep
  /// the play button on the centre line.
  static const double _compactWidth = 760;

  Widget _buildBottomControls(double width) {
    final compact = width < _compactWidth;
    final side = compact ? 20.0 : 40.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTitle(width, side: side, compact: compact),
        _absorbMissedClicks(
          Padding(
            padding: EdgeInsets.fromLTRB(side, compact ? 4 : 10, side, compact ? 12 : 22),
            child: Column(
              children: [
                _buildTimeline(),
                const SizedBox(height: 6),
                Focus(
                  onFocusChange: _onButtonRowFocusChange,
                  skipTraversal: true,
                  child: _buildButtonRow(compact: compact),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The title, and beside it what a pause shows. The title keeps its place
  /// either way.
  Widget _buildTitle(double width, {required double side, required bool compact}) {
    return Builder(
      builder: (context) {
        final pause = PauseScreenScope.maybeOf(context);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // The space at its end is where a skip button appears.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: math.max(0, width - (compact ? side : 260))),
              child: Padding(
                padding: EdgeInsets.only(left: side),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (pause?.extras case final extras?) ...[extras, const SizedBox(height: 12)],
                    // It is part of the picture: a click on it plays or pauses.
                    IgnorePointer(
                      child: ValueListenableBuilder(
                        valueListenable: _titleCovered,
                        builder: (context, covered, title) => AnimatedOpacity(
                          opacity: covered ? 0 : 1,
                          duration: const Duration(milliseconds: 120),
                          child: title,
                        ),
                        child: PlayerTitleBlock(
                          key: _titleKey,
                          metadata: widget.metadata,
                          player: widget.player,
                          large: !compact,
                          isLive: _isLive,
                          endTimeGone: pause?.endTimeGone,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (pause?.scenes case final scenes?)
              Expanded(
                child: Padding(
                  // Inside of what the title leaves, which can be less.
                  padding: const EdgeInsets.only(left: 32),
                  child: ValueListenableBuilder(
                    valueListenable: _timeShown,
                    builder: (context, shown, child) => TimelineTimeShown(
                      shown: shown || (_showKeyRepeatThumbnail && widget.thumbnailDataBuilder != null),
                      child: child!,
                    ),
                    child: scenes,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildTimeline() {
    if (_isLive) {
      final captureBuffer = widget.captureBuffer;
      if (captureBuffer == null) return const SizedBox.shrink();
      return LiveTimelineBar(
        player: widget.player,
        captureBuffer: captureBuffer,
        epochForPosition: widget.liveEpochForPosition!,
        isAtLiveEdge: widget.isAtLiveEdge,
        onSeekEnd: widget.onLiveSeek,
        horizontalLayout: true,
        focusNode: _timelineFocusNode,
        onKeyEvent: _handleTimelineKeyEvent,
        onFocusChange: _onFocusChange,
        enabled: _canControl,
      );
    }
    return MouseRegion(
      opaque: false,
      onExit: (_) => _tellTimeShown(onTimeline: false),
      child: VideoTimelineBar(
        sliderKey: _timelineKey,
        player: widget.player,
        chapters: widget.chapters,
        chaptersLoaded: widget.chaptersLoaded,
        showChapterMarkersOnTimeline: widget.showChapterMarkersOnTimeline,
        onSeek: (time) {
          _lookAt(time);
          widget.onSeek(time);
        },
        onSeekEnd: widget.onSeekEnd,
        onScrubStart: () {
          _tellTimeShown(scrubbing: true);
          widget.onScrubStart?.call();
        },
        onScrubEnd: () {
          if (mounted) _tellTimeShown(scrubbing: false);
          widget.onScrubEnd?.call();
        },
        onHover: (time) {
          _tellTimeShown(onTimeline: true);
          _lookAt(time);
          widget.onTimelineHover?.call(time);
        },
        horizontalLayout: true,
        focusNode: _timelineFocusNode,
        onKeyEvent: _handleTimelineKeyEvent,
        onFocusChange: _onFocusChange,
        enabled: _canControl,
        thumbnailDataBuilder: widget.thumbnailDataBuilder,
        showKeyRepeatThumbnail: _showKeyRepeatThumbnail,
        previewPosition: _timelineSeek.pendingPosition,
      ),
    );
  }

  Widget _buildButtonRow({required bool compact}) {
    // Hidden on TV, whose remote handles the volume.
    final volume = PlatformDetector.isTV()
        ? const SizedBox.shrink()
        : VolumeControl(
            volumeController: widget.volumeController,
            focusNode: _volumeFocusNode,
            onKeyEvent: _handleVolumeKeyEvent,
            onFocusChange: _onFocusChange,
            onFocusActivity: widget.onFocusActivity,
            showSlider: !compact,
          );
    final tracks = TrackChapterControls(
      player: widget.player,
      chapters: widget.chapters,
      chaptersLoaded: widget.chaptersLoaded,
      trackControlsState: _trackControlsState,
      onSeekRequested: widget.onSeekRequested,
      onSeekCompleted: widget.onSeekCompleted,
      focusNodes: _trackControlFocusNodes,
      onFocusChange: _onFocusChange,
      onNavigateLeft: _focusLastButton,
      onNavigateUp: () {
        _timelineFocusNode.requestFocus();
        widget.onFocusActivity?.call();
      },
      onNavigateDown: () {
        if (widget.useDpadNavigation && _hasStripContent) {
          _showContentStrip();
        }
      },
      hideChaptersAndQueue: widget.useDpadNavigation && _hasStripContent,
    );
    if (compact) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          volume,
          _buildTransport(gap: 0),
          Flexible(
            child: FittedBox(fit: BoxFit.scaleDown, child: tracks),
          ),
        ],
      );
    }
    // Equal sides keep the play button on the centre line.
    return Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: volume),
        ),
        _buildTransport(gap: 10),
        Expanded(
          child: Align(alignment: Alignment.centerRight, child: tracks),
        ),
      ],
    );
  }

  /// Previous, back, play, forward and next, each only while it can do
  /// something.
  Widget _buildTransport({required double gap}) {
    final canSeek = !_isLive || widget.captureBuffer != null;
    final showGoToLive = _isLive && canSeek && !widget.isAtLiveEdge && widget.onJumpToLive != null;
    final hasPrevious = !_isLive && widget.onPrevious != null;
    final hasNext = !_isLive && widget.onNext != null;
    // Stands in for a missing neighbour, so that the first and last episode
    // keep the play button where every other one has it.
    const absent = SizedBox(width: 44);
    return Opacity(
      opacity: _canControl ? 1.0 : 0.5,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasPrevious)
            _buildFocusableButton(
              focusNode: _prevItemFocusNode,
              index: 0,
              icon: Symbols.skip_previous_rounded,
              iconSize: 28,
              onPressed: _canControl ? widget.onPrevious : null,
              semanticLabel: t.videoControls.previousButton,
              tooltip: t.videoControls.previousButton,
            )
          else if (hasNext)
            absent,
          if (canSeek) ...[
            SizedBox(width: gap),
            _buildFocusableButton(
              focusNode: _skipBackFocusNode,
              index: 1,
              icon: widget.getReplayIcon(widget.seekTimeSmall),
              iconSize: 30,
              onPressed: _canControl ? widget.onSeekBackward : null,
              actOnMousePress: true,
              semanticLabel: t.videoControls.seekBackwardButton(seconds: widget.seekTimeSmall),
            ),
          ],
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 8 + gap),
            child: PlayPauseStreamBuilder(
              player: widget.player,
              requested: widget.requestedPlaying,
              builder: (context, isPlaying) => PlayerPlayButton(
                isPlaying: isPlaying,
                focusNode: _playPauseFocusNode,
                onKeyEvent: (node, event) => _handleButtonKeyEvent(node, event, 2),
                onFocusChange: _onFocusChange,
                onPressed: _canControl ? widget.onPlayPause : null,
              ),
            ),
          ),
          if (canSeek) ...[
            _buildFocusableButton(
              focusNode: _skipForwardFocusNode,
              index: 3,
              icon: widget.getForwardIcon(widget.seekTimeSmall),
              iconSize: 30,
              onPressed: _canControl ? widget.onSeekForward : null,
              actOnMousePress: true,
              semanticLabel: t.videoControls.seekForwardButton(seconds: widget.seekTimeSmall),
            ),
            SizedBox(width: gap),
          ],
          if (hasNext)
            _buildFocusableButton(
              focusNode: _nextItemFocusNode,
              index: 4,
              icon: Symbols.skip_next_rounded,
              iconSize: 28,
              onPressed: _canControl ? widget.onNext : null,
              semanticLabel: t.videoControls.nextButton,
              tooltip: t.videoControls.nextButton,
            )
          else if (hasPrevious)
            absent,
          // Only while time-shifted behind the live edge. A labelled pill,
          // since no glyph names this action and a tooltip never shows under
          // D-pad focus.
          if (showGoToLive)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: _buildFocusableButton(
                focusNode: _goToLiveFocusNode,
                index: 5,
                icon: Symbols.fiber_manual_record_rounded,
                iconSize: 12,
                label: t.liveTv.goToLive,
                onPressed: _canControl ? widget.onJumpToLive : null,
                semanticLabel: t.liveTv.goToLive,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFocusableButton({
    required FocusNode focusNode,
    required int index,
    required IconData icon,
    required VoidCallback? onPressed,
    required String semanticLabel,
    Color color = Colors.white,
    double iconSize = 24,
    String? tooltip,
    String? label,
    bool actOnMousePress = false,
  }) {
    return VideoControlButton(
      icon: icon,
      iconSize: iconSize,
      color: color,
      tooltip: tooltip,
      label: label,
      semanticLabel: semanticLabel,
      focusNode: focusNode,
      onKeyEvent: (node, event) => _handleButtonKeyEvent(node, event, index),
      onFocusChange: _onFocusChange,
      onPressed: onPressed,
      actOnMousePress: actOnMousePress,
    );
  }
}
