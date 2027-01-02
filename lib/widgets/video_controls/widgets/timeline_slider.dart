import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../../../media/media_source_info.dart';
import '../../../mpv/models.dart';
import '../../../i18n/strings.g.dart';
import '../../../focus/focusable_wrapper.dart';
import '../../../focus/input_mode_tracker.dart';
import '../../../services/scrub_preview_source.dart';
import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/formatters.dart';
import '../../../utils/platform_detector.dart';
import '../helpers/eager_horizontal_drag_recognizer.dart';
import '../helpers/render_geometry.dart';
import '../painters/timeline_track_painter.dart';
import 'scrub_preview.dart';

/// Timeline slider with chapter markers for video playback
///
/// Displays a horizontal slider showing playback position and duration,
/// with optional chapter markers overlaid at their respective positions.
class TimelineSlider extends StatefulWidget {
  final Duration position;
  final Duration duration;
  final List<BufferRange> bufferRanges;
  final List<MediaChapter> chapters;
  final bool chaptersLoaded;
  final bool showChapterMarkersOnTimeline;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<Duration> onSeekEnd;
  final VoidCallback? onScrubStart;
  final VoidCallback? onScrubEnd;

  /// The time under the mouse, while it moves over the bar.
  final ValueChanged<Duration>? onHover;

  /// Where the time and picture above the bar are, or null once they are gone.
  /// Called after the frame that shows them.
  final ValueChanged<PreviewSpan?>? onPreview;

  /// Optional FocusNode for D-pad/keyboard navigation.
  final FocusNode? focusNode;

  /// Custom key event handler for focus navigation.
  final KeyEventResult Function(FocusNode, KeyEvent)? onKeyEvent;

  /// Called when focus changes.
  final ValueChanged<bool>? onFocusChange;

  /// Whether the slider is enabled for interaction.
  final bool enabled;

  /// Optional callback that returns the picture for a given timestamp.
  final ScrubFrame? Function(Duration time)? thumbnailDataBuilder;

  /// When true, show the preview thumbnail at the current playback position.
  /// Intended for sustained dpad/keyboard seeking where the decoder cannot
  /// keep up with accumulated seeks. Single presses should leave this false.
  final bool showKeyRepeatThumbnail;

  const TimelineSlider({
    super.key,
    required this.position,
    required this.duration,
    this.bufferRanges = const [],
    required this.chapters,
    required this.chaptersLoaded,
    this.showChapterMarkersOnTimeline = true,
    required this.onSeek,
    required this.onSeekEnd,
    this.onScrubStart,
    this.onScrubEnd,
    this.onHover,
    this.onPreview,
    this.focusNode,
    this.onKeyEvent,
    this.onFocusChange,
    this.enabled = true,
    this.thumbnailDataBuilder,
    this.showKeyRepeatThumbnail = false,
  });

  @override
  State<TimelineSlider> createState() => _TimelineSliderState();
}

class _TimelineSliderState extends State<TimelineSlider> {
  double? _dragValue;

  /// Where the mouse is on the bar. Only the preview follows it: the mouse
  /// moves far more often than the rest of the bar changes.
  final ValueNotifier<double?> _mouseX = ValueNotifier(null);
  bool _isFocused = false;
  bool _scrubbing = false;
  PreviewSpan? _span;
  bool _telling = false;
  final GlobalKey _previewKey = GlobalKey();

  static const _sliderPadding = 0.0;

  /// Taller than the line it draws, so a near miss still lands on the bar.
  static const _height = 28.0;

  @override
  void dispose() {
    if (_scrubbing) widget.onScrubEnd?.call();
    if (_span != null) {
      // What made way for the preview cannot come back while the tree changes.
      final tell = widget.onPreview;
      WidgetsBinding.instance.addPostFrameCallback((_) => tell?.call(null));
    }
    _mouseX.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(TimelineSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled && _scrubbing) {
      // The gestures map is only registered while enabled, so the swap
      // disposes the recognizer without firing onCancel; finalize after this
      // frame so the parent isn't notified mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleScrubEnd();
      });
    }
  }

  void _handleScrubStart(DragStartDetails details, BuildContext sliderContext) {
    if (widget.duration.inMilliseconds <= 0) return;
    _scrubbing = true;
    widget.onScrubStart?.call();
    _applyScrub(details.localPosition.dx, sliderContext);
  }

  void _handleScrubUpdate(DragUpdateDetails details, BuildContext sliderContext) {
    if (!_scrubbing) return;
    _applyScrub(details.localPosition.dx, sliderContext);
  }

  void _applyScrub(double dx, BuildContext sliderContext) {
    final durationMs = widget.duration.inMilliseconds;
    final trackWidth = renderBoxSizeOf(sliderContext).width - 2 * _sliderPadding;
    if (durationMs <= 0 || trackWidth <= 0) return;
    final fraction = ((dx - _sliderPadding) / trackWidth).clamp(0.0, 1.0);
    final value = fraction * durationMs;
    setState(() => _dragValue = value);
    widget.onSeek(Duration(milliseconds: value.round()));
  }

  /// Shared by onEnd and onCancel: a cancelled scrub still finalizes at the
  /// last position (Material Slider parity) so `_dragValue` is never stuck.
  void _handleScrubEnd() {
    if (!_scrubbing) return;
    _scrubbing = false;
    final value = _dragValue;
    setState(() => _dragValue = null);
    try {
      if (value != null) widget.onSeekEnd(Duration(milliseconds: value.round()));
    } finally {
      widget.onScrubEnd?.call();
    }
  }

  /// Discrete a11y step (VoiceOver/TalkBack swipe): a complete seek.
  void _semanticSeekBy(Duration delta) {
    final durationMs = widget.duration.inMilliseconds;
    if (durationMs <= 0) return;
    final base = _dragValue ?? widget.position.inMilliseconds.toDouble();
    final target = (base + delta.inMilliseconds).clamp(0.0, durationMs.toDouble());
    widget.onSeekEnd(Duration(milliseconds: target.round()));
  }

  void _moveMouse(double? x) {
    final came = (x == null) != (_mouseX.value == null);
    _mouseX.value = x;
    // The line grows under the mouse.
    if (came) setState(() {});
  }

  void _updateHoverPosition(double x, double trackWidth, int durationMs) {
    if (durationMs <= 0 || trackWidth <= 0) return _moveMouse(null);
    widget.onHover?.call(_timeAt(x, trackWidth, durationMs));
    _moveMouse(x);
  }

  Duration _timeAt(double x, double trackWidth, int durationMs) =>
      Duration(milliseconds: ((x / trackWidth).clamp(0.0, 1.0) * durationMs).round());

  /// Tells where the preview is, [span] being where it is on the bar.
  void _tellPreview(PreviewSpan? span) {
    if (widget.onPreview == null || span == _span) return;
    _span = span;
    if (_telling) return;
    _telling = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _telling = false;
      if (!mounted) return;
      final bar = _previewKey.currentContext?.findRenderObject();
      final span = _span;
      if (span == null || bar is! RenderBox || !bar.hasSize) return widget.onPreview?.call(null);
      final start = bar.localToGlobal(Offset.zero).dx;
      widget.onPreview?.call((left: start + span.left, right: start + span.right));
    });
  }

  /// The time and picture of the place somebody is looking for, if they are.
  Widget _buildPreview(double width, int durationMs, double displayValue) {
    final mouseX = _mouseX.value;
    ({double x, Duration time})? place;
    if (durationMs > 0 && width > 0) {
      if (_dragValue != null ||
          (mouseX == null && widget.showKeyRepeatThumbnail && widget.thumbnailDataBuilder != null)) {
        place = (x: displayValue / durationMs * width, time: Duration(milliseconds: displayValue.toInt()));
      } else if (mouseX != null) {
        place = (x: mouseX, time: _timeAt(mouseX, width, durationMs));
      }
    }
    final frame = place == null ? null : widget.thumbnailDataBuilder?.call(place.time);
    _tellPreview(place == null ? null : ScrubPreview.span(place.x, width, picture: frame != null));
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 120),
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [...previous, ?current]),
      child: place == null
          ? const SizedBox.shrink()
          : ScrubPreview(key: const ValueKey('preview'), x: place.x, time: place.time, frame: frame),
    );
  }

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.duration.inMilliseconds;
    final max = durationMs > 0 ? durationMs.toDouble() : 0.0;
    final displayValue = max > 0
        ? (_dragValue ?? widget.position.inMilliseconds.toDouble()).clamp(0.0, max).toDouble()
        : 0.0;
    final displayPosition = Duration(milliseconds: displayValue.toInt());
    final isKeyboardMode = InputModeTracker.isKeyboardMode(context);
    final showFocus = _isFocused && isKeyboardMode;

    // The element tree below is structurally identical on every build: an
    // in-flight drag must never be disposed mid-gesture by a tree flip, and
    // the eager recognizer claims the arena at pointer-down so ancestor
    // recognizers (content-strip swipe, long-press 2x) can't steal a scrub
    // (#1302).
    Widget slider = Builder(
      builder: (sliderContext) => RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: widget.enabled
            ? <Type, GestureRecognizerFactory>{
                EagerHorizontalDragGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<EagerHorizontalDragGestureRecognizer>(
                      () =>
                          EagerHorizontalDragGestureRecognizer(debugOwner: this)
                            ..dragStartBehavior = DragStartBehavior.down,
                      (instance) {
                        instance.onStart = (details) => _handleScrubStart(details, sliderContext);
                        instance.onUpdate = (details) => _handleScrubUpdate(details, sliderContext);
                        instance.onEnd = (_) => _handleScrubEnd();
                        instance.onCancel = _handleScrubEnd;
                      },
                    ),
              }
            : const <Type, GestureRecognizerFactory>{},
        child: Stack(
          clipBehavior: Clip.none,
          alignment: .center,
          children: [
            Semantics(
              label: t.videoControls.timelineSlider,
              slider: true,
              value: formatDurationTimestamp(displayPosition),
              increasedValue: formatDurationTimestamp(
                Duration(milliseconds: (displayValue + 10000).clamp(0.0, max).round()),
              ),
              decreasedValue: formatDurationTimestamp(
                Duration(milliseconds: (displayValue - 10000).clamp(0.0, max).round()),
              ),
              enabled: widget.enabled,
              onIncrease: widget.enabled && durationMs > 0 ? () => _semanticSeekBy(const Duration(seconds: 10)) : null,
              onDecrease: widget.enabled && durationMs > 0 ? () => _semanticSeekBy(const Duration(seconds: -10)) : null,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: widget.enabled && (_mouseX.value != null || _dragValue != null) ? 1 : 0),
                duration: const Duration(milliseconds: 120),
                builder: (context, emphasis, _) => CustomPaint(
                  size: const Size(double.infinity, _height),
                  painter: TimelineTrackPainter(
                    progress: max > 0 ? displayValue / max : 0,
                    ranges: widget.bufferRanges,
                    duration: widget.duration,
                    chapters: widget.chaptersLoaded && widget.showChapterMarkersOnTimeline ? widget.chapters : const [],
                    playedColors: tokens(context).auroraLine.colors,
                    emphasis: emphasis,
                    // A finger needs to see what it is about to grab; a mouse
                    // finds the knob by pointing at the bar.
                    idleKnobRadius: PlatformDetector.isMobile(context) ? 6 : 0,
                    focused: showFocus,
                  ),
                ),
              ),
            ),
            // A permanent child, so that the preview coming and going never
            // changes the structure around the slider.
            Positioned.fill(
              child: IgnorePointer(
                key: _previewKey,
                child: RepaintBoundary(
                  child: LayoutBuilder(
                    builder: (context, constraints) => ListenableBuilder(
                      listenable: _mouseX,
                      builder: (context, _) => _buildPreview(constraints.maxWidth, durationMs, displayValue),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    // Wrap with FocusableWrapper when focusNode is provided
    if (widget.focusNode != null) {
      slider = FocusableWrapper(
        focusNode: widget.focusNode,
        onKeyEvent: widget.enabled ? widget.onKeyEvent : null,
        onFocusChange: (hasFocus) {
          setState(() => _isFocused = hasFocus);
          widget.onFocusChange?.call(hasFocus);
        },
        borderRadius: 8,
        autoScroll: false,
        disableScale: true,
        focusColor: Colors.transparent,
        descendantsAreFocusable: false,
        child: slider,
      );
    }

    return Builder(
      builder: (context) => MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onHover: (event) {
          final trackWidth = renderBoxSizeOf(context).width - 2 * _sliderPadding;
          _updateHoverPosition(event.localPosition.dx, trackWidth, durationMs);
        },
        onExit: (_) => _moveMouse(null),
        child: slider,
      ),
    );
  }
}
