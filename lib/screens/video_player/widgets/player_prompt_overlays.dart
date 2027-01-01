import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../focus/focusable_button.dart';
import '../../../focus/input_mode_tracker.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../providers/playback_state_provider.dart';
import '../../../services/download_artwork_service.dart';
import '../../../services/download_storage_service.dart';
import '../../../services/pip_service.dart';
import '../../../utils/formatters.dart';
import '../../../utils/platform_detector.dart';
import '../../../utils/provider_extensions.dart';
import '../../../watch_together/providers/watch_together_provider.dart';
import '../../../watch_together/widgets/watch_together_overlay.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/spoiler_veil.dart';
import '../../../widgets/video_controls/player_chrome_controller.dart';

class VideoPlayerMacPipPlaceholder extends StatelessWidget {
  const VideoPlayerMacPipPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: PipService().isPipActive,
      builder: (context, isInPip, child) {
        if (!isInPip) return const SizedBox.shrink();
        return Positioned.fill(
          child: Container(
            color: Colors.black,
            child: Center(
              child: Column(
                mainAxisSize: .min,
                children: [
                  AppIcon(Symbols.picture_in_picture_alt_rounded, size: 48, color: Colors.white.withValues(alpha: 0.5)),
                  const SizedBox(height: 12),
                  Text(
                    t.videoControls.pipActive,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The player's loading spinner.
///
/// Labelled rather than silent: a bare [CircularProgressIndicator] contributes
/// no semantics at all, so a screen reader announced nothing while the picture
/// was still coming up. The label also makes "the first frame has not rendered
/// yet" an observable state instead of something inferred from the chrome,
/// which a television no longer raises on startup (#1765).
class PlayerLoadingIndicator extends StatelessWidget {
  final double strokeWidth;

  const PlayerLoadingIndicator({super.key, this.strokeWidth = 4});

  @override
  Widget build(BuildContext context) {
    return CircularProgressIndicator(
      color: Colors.white,
      strokeWidth: strokeWidth,
      semanticsLabel: t.videoControls.loadingVideo,
    );
  }
}

class VideoPlayerBufferingOverlay extends StatelessWidget {
  final ValueListenable<bool> isBuffering;
  final ValueListenable<bool> hasFirstFrame;
  final ValueListenable<bool> isExiting;

  const VideoPlayerBufferingOverlay({
    super.key,
    required this.isBuffering,
    required this.hasFirstFrame,
    required this.isExiting,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: PipService().isPipActive,
      builder: (context, isInPip, child) {
        if (isInPip) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: isBuffering,
          builder: (context, buffering, child) {
            return ValueListenableBuilder<bool>(
              valueListenable: hasFirstFrame,
              builder: (context, hasFrame, child) {
                if ((!buffering && hasFrame) || isExiting.value) return const SizedBox.shrink();
                return Positioned.fill(
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.5), shape: BoxShape.circle),
                        child: const PlayerLoadingIndicator(strokeWidth: 3),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

/// The room's surfaces over the player: the reconnecting pill, the mismatch
/// prompt (a sheet in the player's host), and the play-blocked prompt.
class VideoPlayerWatchTogetherOverlays extends StatelessWidget {
  const VideoPlayerWatchTogetherOverlays({super.key});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Selector<WatchTogetherProvider, bool>(
            selector: (_, provider) => provider.isReconnecting,
            builder: (context, reconnecting, child) {
              if (!reconnecting) return const SizedBox.shrink();
              return Positioned(
                bottom: 120,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.all(Radius.circular(20)),
                    ),
                    child: Row(
                      mainAxisSize: .min,
                      children: [
                        if (PlatformDetector.isTV())
                          const AppIcon(Symbols.sync_rounded, size: 14, color: Colors.white)
                        else
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          ),
                        const SizedBox(width: 8),
                        Text(t.watchTogether.reconnecting, style: const TextStyle(color: Colors.white, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const WatchMismatchPromptLauncher(),
          const _WatchPlayBlockedPrompt(),
        ],
      ),
    );
  }
}

/// The player refused to start in a playing room: a Play button that starts
/// it, focused for the D-pad while it shows, and focus handed back after.
class _WatchPlayBlockedPrompt extends StatefulWidget {
  const _WatchPlayBlockedPrompt();

  @override
  State<_WatchPlayBlockedPrompt> createState() => _WatchPlayBlockedPromptState();
}

class _WatchPlayBlockedPromptState extends State<_WatchPlayBlockedPrompt> {
  final _playFocusNode = FocusNode(debugLabel: 'WatchPlayBlockedPlay');
  FocusNode? _returnFocus;
  bool _shown = false;

  @override
  void dispose() {
    _playFocusNode.dispose();
    super.dispose();
  }

  void _sync(bool visible) {
    if (visible == _shown) return;
    _shown = visible;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || visible != _shown) return;
      if (!visible) return _restoreFocus();
      if (!InputModeTracker.isKeyboardMode(context, listen: false)) return;
      final current = FocusManager.instance.primaryFocus;
      _returnFocus = identical(current, _playFocusNode) ? null : current;
      _playFocusNode.requestFocus();
    });
  }

  void _restoreFocus() {
    final target = _returnFocus;
    _returnFocus = null;
    if (!_playFocusNode.hasFocus) return;
    if (target != null && target.context != null && target.canRequestFocus) {
      target.requestFocus();
    } else {
      _playFocusNode.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    }
  }

  void _play() {
    _restoreFocus();
    unawaited(context.read<WatchTogetherProvider>().playBlockedPlayer());
  }

  @override
  Widget build(BuildContext context) {
    final visible = context.select<WatchTogetherProvider, bool>((provider) => provider.playBlocked);
    _sync(visible);
    if (!visible) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: PipService().isPipActive,
      builder: (context, inPip, child) => inPip ? const SizedBox.shrink() : child!,
      child: Positioned(
        right: 24,
        bottom: 100,
        child: _VideoPlayerPromptCard(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            children: [
              Text(
                t.watchTogether.playBlockedTitle,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12, fontWeight: .w500),
              ),
              const SizedBox(height: 4),
              Text(
                t.watchTogether.playBlockedDescription,
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: .w600),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FocusableButton(
                  focusNode: _playFocusNode,
                  onPressed: _play,
                  autoScroll: false,
                  onNavigateUp: () {},
                  onNavigateDown: () {},
                  useBackgroundFocus: true,
                  child: FilledButton.icon(
                    onPressed: _play,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const AppIcon(Symbols.play_arrow_rounded, fill: 1),
                    label: Text(t.common.play),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class VideoPlayerExitOverlay extends StatelessWidget {
  final ValueListenable<bool> isExiting;

  const VideoPlayerExitOverlay({super.key, required this.isExiting});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: isExiting,
      builder: (context, exiting, child) {
        if (!exiting) return const SizedBox.shrink();
        return const Positioned.fill(child: ColoredBox(color: Colors.black));
      },
    );
  }
}

class VideoPlayerPlayNextOverlay extends StatelessWidget {
  final bool visible;
  final MediaItem? nextEpisode;
  final ValueListenable<int> autoPlayCountdown;
  final FocusNode cancelFocusNode;
  final FocusNode confirmFocusNode;
  final PlayerChromeController chromeController;
  final VoidCallback onCancel;
  final VoidCallback onPlayNext;

  /// Nobody has touched anything for a long time.
  final bool asksIfAwake;

  /// When this episode would be over, if that is late. Cancelling then means
  /// that it is time to sleep.
  final DateTime? lateFinish;

  /// How far that is past the hour they want to stop at.
  final Duration? pastHour;

  const VideoPlayerPlayNextOverlay({
    super.key,
    required this.visible,
    required this.nextEpisode,
    required this.autoPlayCountdown,
    required this.cancelFocusNode,
    required this.confirmFocusNode,
    required this.chromeController,
    required this.onCancel,
    required this.onPlayNext,
    this.asksIfAwake = false,
    this.lateFinish,
    this.pastHour,
  });

  @override
  Widget build(BuildContext context) {
    final episode = nextEpisode;
    if (episode == null) return const SizedBox.shrink();
    // Resolved only while shown: the overlay sits in the player build with
    // visible=false for the whole episode, and the lookup hashes the artwork
    // path per call.
    final backdrop = visible ? _buildThumbnailBackdrop(context, episode) : null;
    return _VideoPlayerPromptShell(
      visible: visible,
      chromeController: chromeController,
      focusNodes: [cancelFocusNode, confirmFocusNode],
      backdrop: backdrop,
      episode: episode,
      children: [
        // Clear region that keeps the still visible above the scrimmed text.
        if (backdrop != null) const SizedBox(height: 110),
        _PlayNextEpisodeHeader(episode: episode, asksIfAwake: asksIfAwake),
        if (lateFinish case final finish?) ...[const SizedBox(height: 8), _LateFinish(finish: finish, past: pastHour)],
        const SizedBox(height: 12),
        _VideoPlayerPromptActions(
          cancelLabel: lateFinish == null ? t.common.cancel : t.night.sleep,
          cancelFocusNode: cancelFocusNode,
          onCancel: onCancel,
          confirmFocusNode: confirmFocusNode,
          onConfirm: onPlayNext,
          confirmChildren: [
            ValueListenableBuilder<int>(
              valueListenable: autoPlayCountdown,
              builder: (context, countdown, child) {
                if (countdown <= 0) return Text(t.videoControls.playNext);
                return Row(
                  mainAxisSize: .min,
                  children: [
                    Text('$countdown'),
                    const SizedBox(width: 4),
                    const AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 18),
                  ],
                );
              },
            ),
          ],
        ),
      ],
    );
  }

  /// The next episode's 16:9 video-frame still, painted edge-to-edge behind
  /// the prompt text under the card's scrim (#2166).
  ///
  /// Null keeps the original text-only card: the item has no thumb, or
  /// nothing could serve one (no live client and no artwork directory for a
  /// downloaded copy). A load that starts and fails degrades to the dark card
  /// via the shrinking placeholder/error widgets instead of a fallback icon.
  Widget? _buildThumbnailBackdrop(BuildContext context, MediaItem episode) {
    final thumbPath = episode.thumbPath;
    if (thumbPath == null) return null;
    final serverId = serverIdOrNull(episode.serverId);
    final client = context.tryGetMediaClientForServer(serverId);
    final localFilePath = serverId == null
        ? null
        : DownloadArtworkService.localPathSync(DownloadStorageService.instance, serverId, thumbPath);
    if (client == null && localFilePath == null) return null;
    // The next episode is unwatched by definition, so its still is veiled here
    // as it is in the queue strip and on episode cards.
    return SpoilerVeil(
      child: OptimizedMediaImage.thumb(
        client: client,
        imagePath: thumbPath,
        localFilePath: localFilePath,
        fit: BoxFit.cover,
        placeholder: (_, _) => const SizedBox.shrink(),
        errorWidget: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }
}

class _PlayNextEpisodeHeader extends StatelessWidget {
  final MediaItem episode;
  final bool asksIfAwake;

  const _PlayNextEpisodeHeader({required this.episode, required this.asksIfAwake});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Consumer<PlaybackStateProvider>(
                builder: (context, playbackState, child) {
                  final isShuffleActive = playbackState.isShuffleActive;
                  return Row(
                    children: [
                      Text(
                        asksIfAwake ? t.night.stillThere : t.videoControls.nextEpisode,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12, fontWeight: .w500),
                      ),
                      if (isShuffleActive) ...[
                        const SizedBox(width: 4),
                        AppIcon(Symbols.shuffle_rounded, fill: 1, size: 12, color: Colors.white.withValues(alpha: 0.7)),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 4),
              if (episode.parentIndex != null && episode.index != null)
                Text(
                  'S${episode.parentIndex} E${episode.index} · ${episode.title}',
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: .w600),
                  maxLines: 2,
                  overflow: .ellipsis,
                )
              else
                Text(
                  episode.title!,
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: .w600),
                  maxLines: 2,
                  overflow: .ellipsis,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// When they would get to sleep.
class _LateFinish extends StatelessWidget {
  const _LateFinish({required this.finish, required this.past});

  final DateTime finish;
  final Duration? past;

  @override
  Widget build(BuildContext context) {
    final time = formatClockTime(finish, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context));
    return Row(
      crossAxisAlignment: .start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: AppIcon(Symbols.bedtime_rounded, fill: 1, size: 15, color: Color(0xFFFFE9B8)),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            toBulletedString([
              t.night.finishAt(time: time),
              if (past case final past?) t.pauseScreen.past(time: formatDurationTextual(past.inMilliseconds)),
            ]),
            maxLines: 2,
            overflow: .ellipsis,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.86), fontSize: 13, height: 1.35),
          ),
        ),
      ],
    );
  }
}

class VideoPlayerStillWatchingOverlay extends StatelessWidget {
  final bool visible;
  final ValueListenable<int> countdown;
  final FocusNode pauseFocusNode;
  final FocusNode continueFocusNode;
  final PlayerChromeController chromeController;
  final VoidCallback onPause;
  final VoidCallback onContinue;

  /// Set when it is over and nothing follows: there is nothing to pause then,
  /// and only whether anybody is there.
  final MediaItem? ended;

  const VideoPlayerStillWatchingOverlay({
    super.key,
    required this.visible,
    required this.countdown,
    required this.pauseFocusNode,
    required this.continueFocusNode,
    required this.chromeController,
    required this.onPause,
    required this.onContinue,
    this.ended,
  });

  @override
  Widget build(BuildContext context) {
    if (ended case final item?) return _buildEnded(item);
    return _VideoPlayerPromptShell(
      visible: visible,
      chromeController: chromeController,
      focusNodes: [pauseFocusNode, continueFocusNode],
      children: [
        Text(
          t.videoControls.stillWatching,
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12, fontWeight: .w500),
        ),
        const SizedBox(height: 4),
        ValueListenableBuilder<int>(
          valueListenable: countdown,
          builder: (context, seconds, child) => Text(
            t.videoControls.pausingIn(seconds: '$seconds'),
            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: .w600),
          ),
        ),
        const SizedBox(height: 12),
        _VideoPlayerPromptActions(
          cancelLabel: t.videoControls.pauseButton,
          cancelFocusNode: pauseFocusNode,
          onCancel: onPause,
          confirmFocusNode: continueFocusNode,
          onConfirm: onContinue,
          confirmChildren: [
            ValueListenableBuilder<int>(
              valueListenable: countdown,
              builder: (context, seconds, child) => Text('$seconds'),
            ),
            const SizedBox(width: 4),
            Text(t.videoControls.continueWatching),
          ],
        ),
      ],
    );
  }

  Widget _buildEnded(MediaItem item) => _VideoPlayerPromptShell(
    visible: visible,
    chromeController: chromeController,
    focusNodes: [continueFocusNode],
    children: [
      _PlayNextEpisodeHeader(episode: item, asksIfAwake: true),
      const SizedBox(height: 12),
      _VideoPlayerPromptActions(
        confirmFocusNode: continueFocusNode,
        onConfirm: onContinue,
        confirmChildren: [
          ValueListenableBuilder<int>(
            valueListenable: countdown,
            builder: (context, seconds, child) => Text('$seconds'),
          ),
          const SizedBox(width: 8),
          Text(t.night.here),
        ],
      ),
    ],
  );
}

class _VideoPlayerPromptShell extends StatelessWidget {
  final bool visible;
  final PlayerChromeController chromeController;
  final List<FocusNode> focusNodes;

  /// Full-bleed artwork painted behind [children] under a darkening scrim.
  final Widget? backdrop;

  /// The episode [backdrop] is from, for as long as that is a spoiler.
  final MediaItem? episode;
  final List<Widget> children;

  const _VideoPlayerPromptShell({
    required this.visible,
    required this.chromeController,
    required this.focusNodes,
    this.backdrop,
    this.episode,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: PipService().isPipActive,
      builder: (context, isInPip, child) {
        if (isInPip || !visible) {
          return const SizedBox.shrink();
        }
        return _VideoPlayerPromptPosition(
          chromeController: chromeController,
          child: _VideoPlayerPromptInteractionHold(
            chromeController: chromeController,
            focusNodes: focusNodes,
            child: SpoilerArea(
              item: episode,
              child: _VideoPlayerPromptCard(
                backdrop: backdrop,
                child: Column(mainAxisSize: .min, crossAxisAlignment: .start, children: children),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VideoPlayerPromptActions extends StatelessWidget {
  final String? cancelLabel;
  final FocusNode? cancelFocusNode;
  final VoidCallback? onCancel;
  final FocusNode confirmFocusNode;
  final VoidCallback onConfirm;
  final List<Widget> confirmChildren;

  const _VideoPlayerPromptActions({
    this.cancelLabel,
    this.cancelFocusNode,
    this.onCancel,
    required this.confirmFocusNode,
    required this.onConfirm,
    required this.confirmChildren,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (cancelLabel case final label?) ...[
          Expanded(
            child: FocusableButton(
              focusNode: cancelFocusNode,
              onPressed: onCancel,
              autoScroll: false,
              onNavigateRight: () => confirmFocusNode.requestFocus(),
              onNavigateUp: () {},
              onNavigateDown: () {},
              child: OutlinedButton(
                onPressed: onCancel,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: Text(label),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: FocusableButton(
            focusNode: confirmFocusNode,
            onPressed: onConfirm,
            autoScroll: false,
            onNavigateLeft: () => cancelFocusNode?.requestFocus(),
            onNavigateUp: () {},
            onNavigateDown: () {},
            useBackgroundFocus: true,
            child: FilledButton(
              onPressed: onConfirm,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              child: Row(mainAxisAlignment: .center, children: confirmChildren),
            ),
          ),
        ),
      ],
    );
  }
}

class _VideoPlayerPromptPosition extends StatelessWidget {
  final PlayerChromeController chromeController;
  final Widget child;

  const _VideoPlayerPromptPosition({required this.chromeController, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: chromeController,
      builder: (context, controlsShown, child) {
        return AnimatedPositioned(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          right: 24,
          bottom: controlsShown ? 100 : 24,
          child: child!,
        );
      },
      child: child,
    );
  }
}

class _VideoPlayerPromptCard extends StatelessWidget {
  /// See [_VideoPlayerPromptShell.backdrop].
  final Widget? backdrop;
  final Widget child;

  const _VideoPlayerPromptCard({this.backdrop, required this.child});

  @override
  Widget build(BuildContext context) {
    final backdrop = this.backdrop;
    final content = Padding(padding: const EdgeInsets.all(16), child: child);
    final decoration = BoxDecoration(
      color: Colors.black.withValues(alpha: 0.9),
      borderRadius: const BorderRadius.all(Radius.circular(12)),
    );
    if (backdrop == null) {
      return Container(width: 320, decoration: decoration, child: content);
    }
    return Container(
      width: 320,
      clipBehavior: Clip.antiAlias,
      decoration: decoration,
      child: Stack(
        children: [
          Positioned.fill(child: backdrop),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.35, 0.78],
                  colors: [
                    Colors.black.withValues(alpha: 0.05),
                    Colors.black.withValues(alpha: 0.25),
                    Colors.black.withValues(alpha: 0.92),
                  ],
                ),
              ),
            ),
          ),
          content,
        ],
      ),
    );
  }
}

class _VideoPlayerPromptInteractionHold extends StatefulWidget {
  final PlayerChromeController chromeController;
  final List<FocusNode> focusNodes;
  final Widget child;

  const _VideoPlayerPromptInteractionHold({
    required this.chromeController,
    required this.focusNodes,
    required this.child,
  });

  @override
  State<_VideoPlayerPromptInteractionHold> createState() => _VideoPlayerPromptInteractionHoldState();
}

class _VideoPlayerPromptInteractionHoldState extends State<_VideoPlayerPromptInteractionHold> {
  bool _hovered = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _addFocusListeners(widget.focusNodes);
    _syncFocusState();
  }

  @override
  void didUpdateWidget(_VideoPlayerPromptInteractionHold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.focusNodes, widget.focusNodes)) {
      _removeFocusListeners(oldWidget.focusNodes);
      _addFocusListeners(widget.focusNodes);
      _syncFocusState();
    }
    if (oldWidget.chromeController != widget.chromeController) {
      oldWidget.chromeController.release(PlayerChromeHold.promptInteraction);
      _syncHold();
    }
  }

  @override
  void dispose() {
    _removeFocusListeners(widget.focusNodes);
    widget.chromeController.release(PlayerChromeHold.promptInteraction, notify: false, restartAutoHide: false);
    super.dispose();
  }

  void _addFocusListeners(List<FocusNode> nodes) {
    for (final node in nodes) {
      node.addListener(_syncFocusState);
    }
  }

  void _removeFocusListeners(List<FocusNode> nodes) {
    for (final node in nodes) {
      node.removeListener(_syncFocusState);
    }
  }

  void _syncFocusState() {
    final focused = widget.focusNodes.any((node) => node.hasFocus);
    if (_focused == focused) return;
    _focused = focused;
    _syncHold();
  }

  void _setHovered(bool hovered) {
    if (_hovered == hovered) return;
    _hovered = hovered;
    if (hovered) widget.chromeController.recordPointerActivity();
    _syncHold();
  }

  void _syncHold() {
    if (_hovered || _focused) {
      widget.chromeController.hold(PlayerChromeHold.promptInteraction);
    } else {
      widget.chromeController.release(PlayerChromeHold.promptInteraction);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _setHovered(true),
      onHover: (_) => widget.chromeController.recordPointerActivity(),
      onExit: (_) => _setHovered(false),
      child: widget.child,
    );
  }
}
